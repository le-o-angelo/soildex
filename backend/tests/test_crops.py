import unittest
from datetime import datetime, timezone
from types import SimpleNamespace
from unittest.mock import patch

from pydantic import ValidationError
from crops import (
    CROP_CATALOG,
    crop_catalog_response,
    general_soil_score,
    resolve_crop,
)
from db import ensure_soil_scan_crop_columns
from main import (
    RegisterInput,
    SoilInput,
    _is_cabadbaran_heatmap_scan,
    build_crop_ratings,
    cabadbaran_heatmap,
    evaluate_crop_suitability,
    get_scan_crop_rankings,
    rank_crops_for_scan,
    rate_soil,
    scan_response,
)
from models import SoilScan
from seed_demo import (
    DEMO_USERS,
    MICRO_ZONES,
    seed_scans,
    verify_seeded_crop_ratings,
)
from sqlalchemy import create_engine, inspect, text


class CropCatalogTests(unittest.TestCase):
    def test_catalog_uses_only_dataset_categories_and_all_requested_crops(self):
        catalog = crop_catalog_response()
        groups = catalog["groups"]
        self.assertEqual(
            {group["plant_category"] for group in groups},
            {"cereal", "legume", "vegetable"},
        )
        self.assertEqual(len(CROP_CATALOG), 16)
        self.assertTrue(
            all(
                crop["plant_category"] == group["plant_category"]
                for group in groups
                for crop in group["crops"]
            )
        )

    def test_crop_aliases_resolve_and_same_category_profiles_rank_differently(self):
        self.assertEqual(resolve_crop("Mais (Corn)").id, "mais")
        palay = evaluate_crop_suitability(6.2, 0.5, 80, 28, "palay")
        mais = evaluate_crop_suitability(6.2, 0.5, 80, 28, "mais")
        self.assertGreaterEqual(palay["score"], 0)
        self.assertLessEqual(palay["score"], 100)
        self.assertGreater(palay["score"], mais["score"])
        self.assertIn("grade", palay)

    def test_general_rating_is_balanced_and_bounded(self):
        ideal = general_soil_score(6.3, 0.5, 50, 28)
        poor = general_soil_score(10, 8, 100, 5)
        self.assertGreater(ideal, poor)
        self.assertGreaterEqual(poor, 0)
        self.assertLessEqual(ideal, 100)

    def test_soil_only_and_crop_type_input_aliases(self):
        soil_only = SoilInput.model_validate(
            {
                "ph": 6.2,
                "ec": 0.5,
                "moisture": 45,
                "temperature": 28,
                "crop_type": "soil_only",
            }
        )
        crop = SoilInput.model_validate(
            {
                "ph": 6.2,
                "ec": 0.5,
                "moisture": 45,
                "temperature": 28,
                "plant_type": "Mais (Corn)",
            }
        )
        self.assertEqual(soil_only.plant, "soil_only")
        self.assertEqual(crop.plant, "Mais (Corn)")

    def test_scan_inputs_reject_out_of_range_non_finite_and_partial_coordinates(self):
        valid = {
            "ph": 6.2,
            "ec": 0.5,
            "moisture": 45,
            "temperature": 28,
        }
        for field, value in (
            ("ph", 14.1),
            ("ec", -0.1),
            ("moisture", 100.1),
            ("temperature", 60.1),
            ("ph", float("nan")),
            ("ec", float("inf")),
        ):
            with self.subTest(field=field, value=value):
                with self.assertRaises(ValidationError):
                    SoilInput(**{**valid, field: value})

        with self.assertRaises(ValidationError):
            SoilInput(**valid, latitude=9.12)

    def test_registration_inputs_normalize_identity_and_reject_malformed_values(self):
        user = RegisterInput(
            username="  Field_User ",
            email="  Farmer@Example.com ",
            password="StrongPass1!",
        )
        self.assertEqual(user.username, "field_user")
        self.assertEqual(user.email, "farmer@example.com")

        with self.assertRaises(ValidationError):
            RegisterInput(
                username="field user",
                email="farmer@example.com",
                password="StrongPass1!",
            )
        with self.assertRaises(ValidationError):
            RegisterInput(
                username="field_user",
                email="not-an-email",
                password="StrongPass1!",
            )

    def test_rate_soil_persists_general_and_crop_specific_scan_metadata(self):
        class FakeSession:
            scan = None

            def add(self, scan):
                self.scan = scan
                scan.id = 42

            def flush(self):
                pass

            def commit(self):
                pass

            def refresh(self, scan):
                pass

        with patch("main.write_audit_log"):
            general_session = FakeSession()
            general_response = rate_soil(
                SoilInput(ph=6.2, ec=0.5, moisture=45, temperature=28),
                db=general_session,
                user=None,
            )
            self.assertEqual(general_session.scan.crop_type, "soil_only")
            self.assertIsNone(general_session.scan.plant_category)
            self.assertEqual(
                len(general_session.scan.crop_ratings), len(CROP_CATALOG)
            )
            self.assertEqual(
                len(general_response["crop_ratings"]), len(CROP_CATALOG)
            )
            self.assertEqual(
                general_response["overall_score"],
                general_response["rating_percent"],
            )

            crop_session = FakeSession()
            crop_response = rate_soil(
                SoilInput(
                    ph=6.2,
                    ec=0.5,
                    moisture=45,
                    temperature=28,
                    crop_type="kamote",
                ),
                db=crop_session,
                user=None,
            )
            self.assertEqual(crop_session.scan.crop_type, "kamote")
            self.assertEqual(crop_session.scan.plant_category, "vegetable")
            self.assertEqual(
                crop_response["rating_percent"],
                crop_session.scan.crop_ratings["kamote"]["score"],
            )
            self.assertNotEqual(
                crop_response["rating_percent"],
                crop_response["overall_score"],
            )

    def test_rankings_are_sorted_for_every_catalog_crop(self):
        scan = SoilScan(
            id=5,
            ph=6.2,
            ec=0.5,
            moisture=48,
            temperature=28,
            crop_ratings=build_crop_ratings(6.2, 0.5, 48, 28),
            result={},
        )
        with patch(
            "main.evaluate_crop_suitability",
            side_effect=AssertionError("rankings should use stored ratings"),
        ):
            rankings = rank_crops_for_scan(scan)
        scores = [item["suitability_score"] for item in rankings]
        self.assertEqual(len(rankings), 16)
        self.assertEqual(scores, sorted(scores, reverse=True))
        self.assertEqual(rankings[0]["rank"], 1)
        self.assertIn("crop_ratings", scan_response(scan))

    def test_heatmap_and_rankings_use_precomputed_crop_ratings(self):
        class FakeResult:
            def __init__(self, scans):
                self.scans = scans

            def all(self):
                return self.scans

        scan = SoilScan(
            id=5,
            user_id=7,
            ph=6.2,
            ec=0.5,
            moisture=34,
            temperature=26,
            latitude=9.1228,
            longitude=125.5347,
            location=object(),
            submission_status="approved",
            created_at=datetime.now(timezone.utc),
            reviewed_at=datetime.now(timezone.utc),
            result={"overall_score": 81.0, "overall_grade": "B"},
            crop_ratings=build_crop_ratings(6.2, 0.5, 34, 26),
        )

        class FakeSession:
            def scalars(self, _statement):
                return FakeResult([scan])

            def get(self, _model, scan_id):
                return scan if scan_id == scan.id else None

            def commit(self):
                pass

        db = FakeSession()
        with patch(
            "main.evaluate_crop_suitability",
            side_effect=AssertionError("heatmap should use stored ratings"),
        ):
            heatmap = cabadbaran_heatmap(
                radius_km=25,
                window=None,
                preset=None,
                start_date=None,
                end_date=None,
                month=None,
                week=None,
                crop="kamote",
                crop_id=None,
                db=db,
            )
            rankings = get_scan_crop_rankings(
                scan.id,
                db=db,
                user=SimpleNamespace(id=scan.user_id, role="user"),
            )

        point = heatmap["scans"][0]
        self.assertEqual(
            point["crop_suitability"]["suitability_score"],
            scan.crop_ratings["kamote"]["score"],
        )
        self.assertEqual(point["crop_ratings"], scan.crop_ratings)
        self.assertEqual(rankings["crop_ratings"], scan.crop_ratings)
        self.assertEqual(len(rankings["rankings"]), len(CROP_CATALOG))

    def test_only_approved_scans_within_heatmap_bounds_are_publicly_rankable(self):
        on_map = SoilScan(
            submission_status="approved",
            latitude=9.1228,
            longitude=125.5347,
            location=object(),
        )
        outside_map = SoilScan(
            submission_status="approved",
            latitude=10,
            longitude=125.5347,
            location=object(),
        )
        self.assertTrue(_is_cabadbaran_heatmap_scan(on_map))
        self.assertFalse(_is_cabadbaran_heatmap_scan(outside_map))

    def test_schema_upgrade_adds_crop_columns_to_existing_database(self):
        test_engine = create_engine("sqlite:///:memory:")
        with test_engine.begin() as connection:
            connection.execute(
                text("CREATE TABLE soil_scans (id INTEGER PRIMARY KEY)")
            )
        ensure_soil_scan_crop_columns(test_engine)
        columns = {
            column["name"]
            for column in inspect(test_engine).get_columns("soil_scans")
        }
        self.assertTrue(
            {"crop_type", "plant_category", "crop_ratings"}.issubset(columns)
        )
        test_engine.dispose()

    def test_precomputed_crop_ratings_cover_stress_profiles(self):
        catalog_ids = {crop.id for crop in CROP_CATALOG}
        cases = {
            "wet": (6.2, 0.5, 45, 26),
            "high_wet": (6.8, 0.5, 68, 28),
            "dry": (5.5, 0.5, 24, 26),
            "well_drained": (6.3, 0.5, 34, 26),
            "well_drained_low": (6.3, 0.5, 24, 26),
            "well_drained_high": (6.3, 0.5, 44, 26),
            "waterlogged": (6.3, 0.5, 56, 26),
            "saline": (6.3, 2.01, 34, 26),
        }
        ratings = {
            label: build_crop_ratings(*readings)
            for label, readings in cases.items()
        }

        for case_ratings in ratings.values():
            self.assertEqual(set(case_ratings), catalog_ids)
            for rating in case_ratings.values():
                self.assertTrue(
                    {"score", "grade", "plant_category", "summary"}
                    .issubset(rating)
                )
                self.assertGreaterEqual(rating["score"], 0)
                self.assertLessEqual(rating["score"], 100)
                self.assertIn(
                    rating["grade"], {"A+", "A", "B+", "B", "C", "D", "F"}
                )

        for crop_id in ("palay", "kangkong"):
            self.assertGreaterEqual(ratings["wet"][crop_id]["score"], 75)
            self.assertGreaterEqual(
                ratings["high_wet"][crop_id]["score"], 75
            )
            self.assertLess(ratings["dry"][crop_id]["score"], 45)

        well_drained_crops = {
            "kamote",
            "mais",
            "mani",
            "munggo",
            "sitaw",
            "sitao_bataw",
            "talong",
            "kamatis",
            "pechay",
            "okra",
            "ampalaya",
            "sorghum",
            "adlai",
            "soybean",
        }
        for crop_id in well_drained_crops:
            self.assertGreaterEqual(
                ratings["well_drained"][crop_id]["score"], 75
            )
            self.assertGreaterEqual(
                ratings["well_drained_low"][crop_id]["score"], 75
            )
            self.assertGreaterEqual(
                ratings["well_drained_high"][crop_id]["score"], 75
            )
            self.assertLess(ratings["waterlogged"][crop_id]["score"], 45)
            self.assertLess(ratings["saline"][crop_id]["score"], 45)

    def test_micro_zone_seed_is_geocoded_approved_and_idempotent(self):
        class FakeResult:
            def __init__(self, scans):
                self.scans = scans

            def all(self):
                return self.scans

            def yield_per(self, _size):
                return iter(self.scans)

        class FakeSession:
            def __init__(self):
                self.scans = []
                self.deleted = []

            def scalars(self, _statement):
                demo_scans = [
                    scan
                    for scan in self.scans
                    if scan.review_notes
                    and scan.review_notes.startswith(
                        "Demo agronomist review for "
                    )
                ]
                return FakeResult(demo_scans)

            def add(self, scan):
                self.scans.append(scan)

            def delete(self, scan):
                self.deleted.append(scan)
                self.scans.remove(scan)

            def flush(self):
                pass

        users = {
            username: SimpleNamespace(id=index + 1)
            for index, (username, _email, _role) in enumerate(DEMO_USERS)
        }
        db = FakeSession()

        seeded_ratings = {
            crop.id: {
                "name": crop.name,
                "score": 80.0,
                "grade": "B",
                "plant_category": crop.plant_category,
                "summary": "Seeded test rating.",
            }
            for crop in CROP_CATALOG
        }
        with patch("seed_demo.build_crop_ratings", return_value=seeded_ratings):
            first_result = seed_scans(db, users)
            first_scan_count = len(db.scans)
            second_result = seed_scans(db, users)

        self.assertEqual(first_result[4], 28)
        self.assertEqual(second_result[4], 28)
        self.assertEqual(len(db.scans), first_scan_count)
        self.assertEqual(db.deleted, [])
        self.assertEqual(first_scan_count, second_result[0])
        self.assertEqual(
            verify_seeded_crop_ratings(db, users), second_result[0]
        )

        micro_zone_scans = [
            scan
            for scan in db.scans
            if scan.result.get("demo_micro_zone") is not None
        ]
        self.assertEqual(len(micro_zone_scans), 28)
        self.assertTrue(
            all(
                scan.submission_status == "approved"
                and scan.latitude is not None
                and scan.longitude is not None
                and scan.location is not None
                and len(scan.crop_ratings) == len(CROP_CATALOG)
                for scan in micro_zone_scans
            )
        )

        def zone_scores(zone_name, crop_id):
            scores = []
            for scan in micro_zone_scans:
                if scan.result.get("demo_micro_zone") == zone_name:
                    scores.append(
                        evaluate_crop_suitability(
                            scan.ph,
                            scan.ec,
                            scan.moisture,
                            scan.temperature,
                            crop_id,
                        )["score"]
                    )
            return scores

        wet_zone = MICRO_ZONES[0].name
        self.assertGreaterEqual(min(zone_scores(wet_zone, "palay")), 80)
        self.assertLess(max(zone_scores(wet_zone, "mais")), 60)

        upland_zone = MICRO_ZONES[1].name
        self.assertGreaterEqual(min(zone_scores(upland_zone, "kamote")), 75)
        self.assertLess(max(zone_scores(upland_zone, "palay")), 50)

        loamy_zone = MICRO_ZONES[2].name
        for crop_id in ("munggo", "sitaw", "talong", "kamatis", "mais"):
            self.assertGreaterEqual(min(zone_scores(loamy_zone, crop_id)), 90)

        saline_reading = (6.4, 2.8, 46, 27)
        low_salinity_reading = (6.4, 0.5, 46, 27)
        saline_score = evaluate_crop_suitability(
            *saline_reading, "kamatis"
        )["score"]
        low_salinity_score = evaluate_crop_suitability(
            *low_salinity_reading, "kamatis"
        )["score"]
        self.assertGreater(low_salinity_score - saline_score, 20)


if __name__ == "__main__":
    unittest.main()
