"""Additive demo seeder; run once after provisioning, never from app startup."""

import json
import os
from dataclasses import dataclass
from datetime import datetime, timedelta, timezone
from typing import Optional

from geoalchemy2.elements import WKTElement
from passlib.context import CryptContext
from sqlalchemy import or_, select
from sqlalchemy.orm import Session

from crops import CROP_CATALOG, Crop, general_soil_score, score_to_grade
from db import (
    Base,
    SessionLocal,
    engine,
    ensure_postgis_extension,
    ensure_soil_scan_crop_columns,
)
from main import backfill_scan_crop_ratings, build_crop_ratings
from models import AuditLog, IssueReport, Notification, SoilScan, User


PASSWORD_CONTEXT = CryptContext(schemes=["bcrypt"], deprecated="auto")
DEMO_USERS = (
    ("maria.panganiban", "maria.panganiban@example.com", "user"),
    ("jose.reyes", "jose.reyes@example.com", "user"),
    ("ana.santos", "ana.santos@example.com", "user"),
    ("pedro.cruz", "pedro.cruz@example.com", "user"),
    ("agronomist.luz", "agronomist.luz@example.com", "expert"),
    ("agronomist.ramon", "agronomist.ramon@example.com", "expert"),
    ("admin.demo", "admin.demo@example.com", "admin"),
)

BARANGAYS = (
    ("Poblacion", 9.1215, 125.5350),
    ("Tolosa", 9.1370, 125.5500),
    ("Del Pilar", 9.1510, 125.5420),
    ("Calibunan", 9.1600, 125.5650),
    ("Comagascas", 9.1460, 125.5750),
    ("La Union", 9.1320, 125.5700),
    ("Sanghan", 9.1580, 125.5350),
)

SAMPLE_OFFSETS = (
    (-0.0040, -0.0040),
    (-0.0025, 0.0020),
    (-0.0005, -0.0015),
    (0.0015, 0.0030),
    (0.0030, -0.0025),
    (0.0040, 0.0010),
)
PH_BASE = (5.1, 5.7, 6.1, 6.7, 7.1, 6.5, 5.5)
EC_BASE = (2.4, 1.9, 1.3, 0.7, 0.5, 0.9, 1.7)
MOISTURE_BASE = (32, 38, 47, 55, 59, 45, 34)
TEMPERATURE_BASE = (27.5, 28.0, 29.0, 30.0, 27.0, 28.5, 26.5)
PH_OFFSETS = (-0.2, -0.1, 0.0, 0.15, 0.25, 0.5)
EC_OFFSETS = (-0.15, -0.1, 0.0, 0.15, 0.25, 0.5)
MOISTURE_OFFSETS = (-8, -4, 0, 4, 9, 9)
TEMPERATURE_OFFSETS = (-3.0, -1.5, 0.0, 1.2, 2.4, 4.5)
RECENT_DAY_OFFSETS = (0, 2, 6, 13, 20, 34, 55, 85, 125, 175, 240, 310, 350)
HISTORICAL_DATES = (
    datetime(2025, 3, 15, 9, tzinfo=timezone.utc),
    datetime(2025, 6, 12, 9, tzinfo=timezone.utc),
    datetime(2025, 9, 22, 9, tzinfo=timezone.utc),
    datetime(2024, 12, 10, 9, tzinfo=timezone.utc),
    datetime(2024, 7, 16, 9, tzinfo=timezone.utc),
    datetime(2023, 10, 5, 9, tzinfo=timezone.utc),
)
MICRO_ZONE_OFFSETS = (
    (-0.0060, -0.0010),
    (-0.0040, 0.0060),
    (-0.0020, -0.0060),
    (0.0000, 0.0040),
    (0.0020, -0.0040),
    (0.0040, 0.0060),
    (0.0060, -0.0020),
)


@dataclass(frozen=True)
class MicroZone:
    name: str
    barangay: str
    center_latitude: float
    center_longitude: float
    ph_values: tuple[float, ...]
    ec_values: tuple[float, ...]
    moisture_values: tuple[int, ...]
    temperature_values: tuple[float, ...]
    crop_ids: tuple[Optional[str], ...]


MICRO_ZONES = (
    MicroZone(
        "Wet / Lowland Irrigated",
        "Poblacion",
        9.1215,
        125.5350,
        (6.0, 6.1, 6.2, 6.3, 6.4, 6.5, 6.6),
        (0.4, 0.45, 0.5, 0.55, 0.6, 0.65, 0.7),
        (65, 66, 67, 68, 66, 67, 68),
        (25.0, 25.5, 26.0, 26.5, 27.0, 27.5, 28.0),
        ("palay", "kangkong", "palay", "kangkong", "mais", "kamote", None),
    ),
    MicroZone(
        "Slightly Acidic / Well-Drained Upland",
        "Del Pilar",
        9.1510,
        125.5420,
        (5.1, 5.1, 5.2, 5.2, 5.3, 5.3, 5.3),
        (0.3, 0.35, 0.4, 0.45, 0.5, 0.55, 0.6),
        (22, 22, 23, 24, 24, 25, 26),
        (25.0, 25.5, 26.0, 26.5, 27.0, 27.5, 28.0),
        ("kamote", "adlai", "kamote", "adlai", "palay", "kangkong", None),
    ),
    MicroZone(
        "Neutral Loamy Vegetable & Legume Belt",
        "La Union",
        9.1320,
        125.5700,
        (6.3, 6.4, 6.5, 6.6, 6.7, 6.8, 6.9),
        (0.4, 0.45, 0.5, 0.6, 0.65, 0.7, 0.8),
        (40, 40, 41, 41, 42, 42, 42),
        (25.0, 25.5, 26.0, 26.5, 27.0, 27.5, 28.0),
        ("munggo", "sitaw", "talong", "kamatis", "mais", "pechay", "soybean"),
    ),
    MicroZone(
        "Slightly Saline / Coastal-Influenced Margin",
        "Sanghan",
        9.1580,
        125.5350,
        (6.2, 6.3, 6.4, 6.5, 6.6, 6.7, 6.8),
        (1.8, 2.2, 2.4, 2.6, 2.8, 2.8, 2.6),
        (38, 40, 42, 44, 46, 48, 43),
        (25.0, 25.5, 26.0, 26.5, 27.0, 27.5, 28.0),
        ("kamatis", "munggo", "palay", "kangkong", "pechay", "mani", None),
    ),
)
_CROPS_BY_ID = {crop.id: crop for crop in CROP_CATALOG}


def build_result(
    ph: float,
    ec: float,
    moisture: float,
    temperature: float,
    crop: Optional[Crop],
) -> dict:
    score = general_soil_score(ph, ec, moisture, temperature)
    grade = score_to_grade(score)
    return {
        "mode": "general",
        "crop_type": crop.id if crop else "soil_only",
        "plant_category": crop.plant_category if crop else None,
        "rating_percent": score,
        "grade": grade,
        "overall_score": score,
        "overall_grade": grade,
        "general_rating_percent": score,
        "general_grade": grade,
        "status": "Optimal" if score >= 75 else "Moderate" if score >= 50 else "Poor",
        "best_suited_for": "cereal",
        "breakdown": {
            "cereal": score,
            "legume": round(max(35, score - 3.5), 1),
            "vegetable": round(max(35, score - 1.5), 1),
        },
        "remediation_tip": (
            "Demo soil reading for presentation; verify with a field sensor."
        ),
    }


def get_or_create_users(db: Session, password: str) -> dict[str, User]:
    password_hash = PASSWORD_CONTEXT.hash(password)
    users: dict[str, User] = {}
    for username, email, role in DEMO_USERS:
        user = db.scalar(
            select(User).where(or_(User.username == username, User.email == email))
        )
        if user is not None:
            if user.username != username or user.email != email:
                raise RuntimeError(
                    f"Demo identity conflicts with an existing user: {username}"
                )
            if user.role != role:
                raise RuntimeError(
                    f"Demo account {username} already exists with role "
                    f"{user.role!r}; expected {role!r}"
                )
            users[username] = user
            continue

        user = User(
            username=username,
            email=email,
            password_hash=password_hash,
            role=role,
        )
        db.add(user)
        db.flush()
        users[username] = user
    return users


def seed_scans(
    db: Session, users: dict[str, User]
) -> tuple[int, datetime, datetime, int, int]:
    agronomist_ids = (
        users["agronomist.luz"].id,
        users["agronomist.ramon"].id,
    )
    now = datetime.now(timezone.utc)
    demo_user_ids = [user.id for user in users.values()]
    existing_demo_scans = db.scalars(
        select(SoilScan).where(
            SoilScan.user_id.in_(demo_user_ids),
            SoilScan.review_notes.like("Demo agronomist review for %"),
        )
    ).all()
    if existing_demo_scans:
        existing_dates = [_as_utc(scan.created_at) for scan in existing_demo_scans]
        historical_cutoff = now - timedelta(days=365)
        historical_count = sum(
            created_at < historical_cutoff for created_at in existing_dates
        )
        micro_zone_count = sum(
            (scan.result or {}).get("demo_micro_zone") is not None
            for scan in existing_demo_scans
        )
        return (
            len(existing_demo_scans),
            min(existing_dates),
            max(existing_dates),
            historical_count,
            micro_zone_count,
        )

    seeded_dates: list[datetime] = []
    historical_count = 0
    seeded_count = 0

    for barangay_index, (barangay, center_lat, center_lon) in enumerate(BARANGAYS):
        for sample_index, (lat_offset, lon_offset) in enumerate(SAMPLE_OFFSETS):
            latitude = round(center_lat + lat_offset, 6)
            longitude = round(center_lon + lon_offset, 6)
            for period_index, days_ago in enumerate(RECENT_DAY_OFFSETS):
                created_at = now - timedelta(
                    days=days_ago,
                    hours=(barangay_index * 3 + sample_index * 2) % 12,
                )
                seeded_count += _add_demo_scan(
                    db,
                    users,
                    agronomist_ids,
                    barangay,
                    barangay_index,
                    sample_index,
                    period_index,
                    latitude,
                    longitude,
                    created_at,
                )
                seeded_dates.append(created_at)

            for historical_index, historical_date in enumerate(HISTORICAL_DATES):
                period_index = len(RECENT_DAY_OFFSETS) + historical_index
                created_at = historical_date + timedelta(
                    days=(barangay_index + sample_index) % 7,
                    hours=(barangay_index * 2 + sample_index) % 10,
                )
                seeded_count += _add_demo_scan(
                    db,
                    users,
                    agronomist_ids,
                    barangay,
                    barangay_index,
                    sample_index,
                    period_index,
                    latitude,
                    longitude,
                    created_at,
                )
                seeded_dates.append(created_at)
                historical_count += 1

    micro_zone_count = seed_micro_zone_scans(db, users, agronomist_ids, now)
    seeded_count += micro_zone_count

    return (
        seeded_count,
        min(seeded_dates),
        max(seeded_dates),
        historical_count,
        micro_zone_count,
    )


def verify_seeded_crop_ratings(db: Session, users: dict[str, User]) -> int:
    crop_ids = {crop.id for crop in CROP_CATALOG}
    demo_user_ids = [user.id for user in users.values()]
    scans = db.scalars(
        select(SoilScan).where(
            SoilScan.user_id.in_(demo_user_ids),
            or_(
                SoilScan.review_notes.like("Demo agronomist review for %"),
                SoilScan.review_notes.like("Demo pending curation: %"),
            ),
        )
    ).yield_per(100)
    verified_count = 0
    for scan in scans:
        ratings = scan.crop_ratings
        if not isinstance(ratings, dict) or not crop_ids.issubset(ratings):
            raise RuntimeError(
                f"Seeded scan {scan.id} is missing one or more crop ratings."
            )
        for crop_id in crop_ids:
            rating = ratings[crop_id]
            if not isinstance(rating, dict) or not {
                "score",
                "grade",
                "plant_category",
                "summary",
            }.issubset(rating):
                raise RuntimeError(
                    f"Seeded scan {scan.id} has an incomplete rating for "
                    f"{crop_id}."
                )
            if (
                not isinstance(rating["score"], (int, float))
                or not 0 <= rating["score"] <= 100
                or rating["grade"] not in {"A+", "A", "B+", "B", "C", "D", "F"}
                or rating["plant_category"]
                != _CROPS_BY_ID[crop_id].plant_category
                or not isinstance(rating["summary"], str)
                or not rating["summary"].strip()
            ):
                raise RuntimeError(
                    f"Seeded scan {scan.id} has an invalid rating for "
                    f"{crop_id}."
                )
        verified_count += 1
    return verified_count


def _as_utc(value: datetime) -> datetime:
    if value.tzinfo is None:
        return value.replace(tzinfo=timezone.utc)
    return value.astimezone(timezone.utc)


def seed_micro_zone_scans(
    db: Session,
    users: dict[str, User],
    agronomist_ids: tuple[int, int],
    now: datetime,
) -> int:
    seeded_count = 0
    for zone_index, zone in enumerate(MICRO_ZONES):
        for sample_index, (lat_offset, lon_offset) in enumerate(
            MICRO_ZONE_OFFSETS
        ):
            latitude = round(zone.center_latitude + lat_offset, 6)
            longitude = round(zone.center_longitude + lon_offset, 6)
            crop_id = zone.crop_ids[sample_index]
            crop = _CROPS_BY_ID[crop_id] if crop_id is not None else None
            created_at = now - timedelta(
                days=(zone_index + sample_index) % 4,
                hours=(zone_index * 3 + sample_index) % 12,
            )
            reviewed_at = created_at + timedelta(
                hours=1 + (zone_index + sample_index) % 8
            )
            user = users[
                DEMO_USERS[
                    (zone_index * len(MICRO_ZONE_OFFSETS) + sample_index)
                    % len(DEMO_USERS)
                ][0]
            ]
            ph = zone.ph_values[sample_index]
            ec = zone.ec_values[sample_index]
            moisture = zone.moisture_values[sample_index]
            temperature = zone.temperature_values[sample_index]
            db.add(
                SoilScan(
                    user_id=user.id,
                    ph=ph,
                    moisture=moisture,
                    ec=ec,
                    temperature=temperature,
                    plant=crop.name if crop else None,
                    crop_type=crop.id if crop else "soil_only",
                    plant_category=crop.plant_category if crop else None,
                    crop_ratings=build_crop_ratings(
                        ph, ec, moisture, temperature
                    ),
                    latitude=latitude,
                    longitude=longitude,
                    location=WKTElement(
                        f"POINT({longitude} {latitude})", srid=4326
                    ),
                    submission_status="approved",
                    reviewed_by=agronomist_ids[
                        (zone_index + sample_index) % len(agronomist_ids)
                    ],
                    reviewed_at=reviewed_at,
                    review_notes=(
                        f"Demo agronomist review for {zone.barangay}. "
                        f"{zone.name} micro-zone reading."
                    ),
                    result={
                        **build_result(ph, ec, moisture, temperature, crop),
                        "location_label": (
                            f"{zone.barangay}, Cabadbaran City "
                            f"({zone.name})"
                        ),
                        "demo_micro_zone": zone.name,
                    },
                    created_at=created_at,
                )
            )
            seeded_count += 1
    return seeded_count


def seed_pending_scans(
    db: Session,
    users: dict[str, User],
    now: datetime,
) -> list[SoilScan]:
    demo_user_ids = [user.id for user in users.values()]
    existing_scans = db.scalars(
        select(SoilScan).where(
            SoilScan.user_id.in_(demo_user_ids),
            SoilScan.review_notes.like("Demo pending curation: %"),
        )
    ).all()

    pending_profiles = (
        ("maria.panganiban", "palay", 6.2, 0.5, 64, 27.0, 9.1217, 125.5340),
        ("jose.reyes", "kamote", 5.7, 0.4, 29, 26.0, 9.1516, 125.5414),
        ("ana.santos", None, 6.4, 0.7, 39, 27.0, 9.1326, 125.5696),
        ("pedro.cruz", "munggo", 6.5, 0.6, 36, 28.0, 9.1576, 125.5357),
        ("maria.panganiban", "kangkong", 6.3, 0.5, 61, 26.0, 9.1221, 125.5362),
        ("jose.reyes", "mais", 6.1, 0.7, 34, 28.0, 9.1504, 125.5431),
        ("ana.santos", "talong", 6.6, 0.6, 40, 27.0, 9.1321, 125.5712),
        ("pedro.cruz", None, 6.8, 2.2, 44, 28.0, 9.1584, 125.5345),
        ("maria.panganiban", "mani", 6.2, 0.5, 33, 27.0, 9.1604, 125.5644),
        ("jose.reyes", "kamatis", 6.5, 0.6, 37, 28.0, 9.1315, 125.5708),
        ("ana.santos", "adlai", 5.5, 0.4, 25, 26.0, 9.1518, 125.5428),
        ("pedro.cruz", "pechay", 6.7, 0.8, 42, 27.0, 9.1588, 125.5352),
        ("maria.panganiban", "sorghum", 6.0, 0.5, 31, 28.0, 9.1467, 125.5748),
        ("jose.reyes", "okra", 6.4, 0.7, 35, 29.0, 9.1365, 125.5508),
        ("ana.santos", "soybean", 6.6, 0.5, 38, 27.0, 9.1310, 125.5698),
        ("pedro.cruz", "ampalaya", 6.3, 0.6, 41, 28.0, 9.1463, 125.5756),
    )
    scans_by_index = {}
    for scan in existing_scans:
        notes = scan.review_notes or ""
        for index in range(len(pending_profiles)):
            if f"item {index + 1:02d}" in notes:
                scans_by_index[index] = scan
                break
    unindexed_existing = [
        scan
        for scan in existing_scans
        if scan not in scans_by_index.values()
    ]
    if unindexed_existing:
        return existing_scans

    for index, profile in enumerate(pending_profiles):
        if index in scans_by_index:
            continue
        (
            username,
            crop_id,
            ph,
            ec,
            moisture,
            temperature,
            latitude,
            longitude,
        ) = profile
        crop = _CROPS_BY_ID[crop_id] if crop_id else None
        created_at = now - timedelta(
            days=index % 6,
            hours=(index * 3) % 12,
        )
        scan = SoilScan(
            user_id=users[username].id,
            ph=ph,
            moisture=moisture,
            ec=ec,
            temperature=temperature,
            plant=crop.name if crop else None,
            crop_type=crop.id if crop else "soil_only",
            plant_category=crop.plant_category if crop else None,
            crop_ratings=build_crop_ratings(ph, ec, moisture, temperature),
            latitude=latitude,
            longitude=longitude,
            location=WKTElement(f"POINT({longitude} {latitude})", srid=4326),
            submission_status="pending_review",
            review_notes=(
                f"Demo pending curation: item {index + 1:02d}: "
                "verify sensor readings."
            ),
            result={
                **build_result(ph, ec, moisture, temperature, crop),
                "location_label": "Cabadbaran City, Philippines",
            },
            created_at=created_at,
        )
        db.add(scan)
        scans_by_index[index] = scan
    db.flush()
    return [scans_by_index[index] for index in sorted(scans_by_index)]


def seed_issue_reports(
    db: Session,
    users: dict[str, User],
    scans: list[SoilScan],
    now: datetime,
) -> list[IssueReport]:
    demo_user_ids = [user.id for user in users.values()]
    existing_notifications = db.scalars(
        select(Notification).where(
            Notification.user_id.in_(demo_user_ids),
            Notification.title.like("Demo issue: %"),
        )
    ).all()
    existing_issues = db.scalars(
        select(IssueReport).where(
            IssueReport.reporter_id.in_(demo_user_ids),
            IssueReport.description.like("Demo issue report [SoilDex seed]: %"),
        )
    ).all()
    issues_by_description = {
        issue.description: issue for issue in existing_issues
    }

    templates = (
        ("Sensor / BLE Error", "BLE readings dropped during a field capture.", "open"),
        ("GPS / Map Issue", "Map pin shifted from the recorded field boundary.", "open"),
        (
            "Incorrect Soil Rating",
            "The displayed grade differs from the field test notes.",
            "resolved",
        ),
        ("App Bug", "The scan form briefly froze after saving.", "open"),
        ("Sensor / BLE Error", "Moisture probe returned an intermittent value.", "resolved"),
        ("GPS / Map Issue", "Location permission was denied on the first attempt.", "open"),
        (
            "Incorrect Soil Rating",
            "Please review the salinity interpretation for this plot.",
            "open",
        ),
        ("App Bug", "A report card did not refresh after review.", "resolved"),
        ("Sensor / BLE Error", "Probe calibration prompt appeared unexpectedly.", "open"),
        ("GPS / Map Issue", "Saved coordinates need confirmation from the farmer.", "resolved"),
        (
            "Incorrect Soil Rating",
            "The crop-specific suitability result needs expert confirmation.",
            "open",
        ),
        ("App Bug", "The history view showed an outdated timestamp.", "resolved"),
    )
    experts_and_admins = [
        users["agronomist.luz"],
        users["agronomist.ramon"],
        users["admin.demo"],
    ]
    issues = []
    for index, (category, description, issue_status) in enumerate(templates):
        seeded_description = (
            f"Demo issue report [SoilDex seed]: {description}"
        )
        existing_issue = issues_by_description.get(seeded_description)
        if existing_issue is not None:
            issues.append(existing_issue)
            continue
        reporter = users[DEMO_USERS[index % len(DEMO_USERS)][0]]
        created_at = now - timedelta(days=(index * 2) % 21, hours=index % 9)
        issue = IssueReport(
            reporter_id=reporter.id,
            scan_id=scans[index % len(scans)].id,
            category=category,
            description=seeded_description,
            status=issue_status,
            resolution_notes=(
                "Demo resolution: checked the scan record and documented the fix."
                if issue_status == "resolved"
                else None
            ),
            resolved_by=(
                experts_and_admins[index % len(experts_and_admins)].id
                if issue_status == "resolved"
                else None
            ),
            created_at=created_at,
            resolved_at=(
                created_at + timedelta(hours=2 + index % 8)
                if issue_status == "resolved"
                else None
            ),
        )
        db.add(issue)
        issues.append(issue)
    db.flush()

    notification_keys = {
        (notification.user_id, notification.event_type, notification.reference_id)
        for notification in existing_notifications
    }
    for index, issue in enumerate(issues):
        for recipient in experts_and_admins:
            notification_key = (
                recipient.id,
                "ISSUE_REPORTED",
                issue.id,
            )
            if notification_key in notification_keys:
                continue
            db.add(
                Notification(
                    user_id=recipient.id,
                    event_type="ISSUE_REPORTED",
                    title=f"Demo issue: {issue.category}",
                    message=(
                        f"Demo issue #{issue.id} is {issue.status}: "
                        f"{issue.description}"
                    ),
                    action_route="/issue-logs",
                    reference_id=issue.id,
                    is_read=index % 3 == 0,
                    created_at=issue.created_at,
                )
            )
            notification_keys.add(notification_key)
        if issue.status == "resolved":
            notification_key = (
                issue.reporter_id,
                "ISSUE_RESOLVED",
                issue.id,
            )
            if notification_key in notification_keys:
                continue
            db.add(
                Notification(
                    user_id=issue.reporter_id,
                    event_type="ISSUE_RESOLVED",
                    title="Demo issue: resolved",
                    message=(
                        f"Demo issue #{issue.id} was resolved: "
                        f"{issue.resolution_notes}"
                    ),
                    action_route="/issue-logs",
                    reference_id=issue.id,
                    is_read=False,
                    created_at=issue.resolved_at,
                )
            )
            notification_keys.add(notification_key)
    db.flush()
    return issues


def seed_audit_logs(
    db: Session,
    users: dict[str, User],
    pending_scans: list[SoilScan],
    approved_scan: SoilScan,
    issues: list[IssueReport],
    now: datetime,
) -> int:
    demo_user_ids = [user.id for user in users.values()]
    existing_logs = db.scalars(
        select(AuditLog).where(
            AuditLog.actor_id.in_(demo_user_ids),
            AuditLog.details.like("Demo seed audit [SoilDex]: %"),
        )
    ).all()
    existing_keys = {
        (log.action, log.target_type, log.target_id, log.details)
        for log in existing_logs
    }

    def add_event(
        action: str,
        actor: User,
        target_type: str,
        target_id: int,
        details: dict,
        created_at: datetime,
    ) -> None:
        details_text = "Demo seed audit [SoilDex]: " + json.dumps(
            details, sort_keys=True
        )
        key = (action, target_type, target_id, details_text)
        if key in existing_keys:
            return
        db.add(
            AuditLog(
                actor_id=actor.id,
                actor_email=actor.email,
                actor_role=actor.role,
                action=action,
                target_type=target_type,
                target_id=target_id,
                details=details_text,
                created_at=created_at,
            )
        )
        existing_keys.add(key)

    admin = users["admin.demo"]
    expert = users["agronomist.luz"]
    farmer = users["maria.panganiban"]
    events = [
        (
            "USER_LOGIN",
            farmer,
            "user",
            farmer.id,
            "Demo farmer signed in.",
            now - timedelta(days=1, hours=2),
        ),
        (
            "USER_LOGIN",
            admin,
            "user",
            admin.id,
            "Demo administrator signed in.",
            now - timedelta(hours=5),
        ),
        (
            "SCAN_CREATED",
            farmer,
            "soil_scan",
            pending_scans[0].id,
            "Demo soil scan saved with Cabadbaran coordinates.",
            pending_scans[0].created_at + timedelta(minutes=5),
        ),
        (
            "SCAN_SUBMITTED_FOR_REVIEW",
            farmer,
            "soil_scan",
            pending_scans[0].id,
            "Demo scan entered the expert curation queue.",
            pending_scans[0].created_at + timedelta(minutes=12),
        ),
        (
            "SCAN_CREATED",
            users["jose.reyes"],
            "soil_scan",
            pending_scans[1].id,
            "Demo crop-specific soil scan saved.",
            pending_scans[1].created_at + timedelta(minutes=8),
        ),
        (
            "SCAN_REVIEWED",
            expert,
            "soil_scan",
            approved_scan.id,
            "Demo scan approved after agronomist review.",
            approved_scan.reviewed_at or approved_scan.created_at,
        ),
        (
            "ROLE_CHANGED",
            admin,
            "user",
            expert.id,
            "Demo administrator granted expert access.",
            now - timedelta(days=8),
        ),
        (
            "ADMIN_SCAN_OVERRIDE",
            admin,
            "soil_scan",
            approved_scan.id,
            "Demo administrator corrected a sensor reading.",
            (approved_scan.reviewed_at or approved_scan.created_at)
            + timedelta(days=1),
        ),
    ]
    for action, actor, target_type, target_id, description, created_at in events:
        add_event(
            action,
            actor,
            target_type,
            target_id,
            {"description": description, "seeded": True},
            created_at,
        )
    for index, issue in enumerate(issues[:4]):
        actor = users[DEMO_USERS[index % len(DEMO_USERS)][0]]
        add_event(
            "ISSUE_REPORTED",
            actor,
            "issue_report",
            issue.id,
            {
                "category": issue.category,
                "description": "Demo issue submitted by a seeded user.",
                "seeded": True,
            },
            issue.created_at + timedelta(minutes=7),
        )
    db.flush()
    return len(events) + min(len(issues), 4)


def _add_demo_scan(
    db: Session,
    users: dict[str, User],
    agronomist_ids: tuple[int, int],
    barangay: str,
    barangay_index: int,
    sample_index: int,
    period_index: int,
    latitude: float,
    longitude: float,
    created_at: datetime,
) -> int:
    user = users[
        DEMO_USERS[
            (barangay_index + sample_index + period_index) % len(DEMO_USERS)
        ][0]
    ]
    reading_variation = (period_index % 5 - 2)
    ph = round(
        PH_BASE[barangay_index]
        + PH_OFFSETS[sample_index]
        + reading_variation * 0.04,
        2,
    )
    ec = round(
        max(
            0.1,
            EC_BASE[barangay_index]
            + EC_OFFSETS[sample_index]
            + (period_index % 4 - 1.5) * 0.05,
        ),
        2,
    )
    moisture = int(
        max(
            18,
            min(
                75,
                MOISTURE_BASE[barangay_index]
                + MOISTURE_OFFSETS[sample_index]
                + reading_variation * 2,
            ),
        )
    )
    temperature = round(
        max(
            24.5,
            min(
                32.0,
                TEMPERATURE_BASE[barangay_index]
                + TEMPERATURE_OFFSETS[sample_index]
                + reading_variation * 0.4,
            ),
        ),
        1,
    )
    crop_index = (
        barangay_index * len(SAMPLE_OFFSETS)
        + sample_index * len(RECENT_DAY_OFFSETS)
        + period_index
    )
    crop = (
        None
        if crop_index % 5 == 0
        else CROP_CATALOG[(crop_index * 7) % len(CROP_CATALOG)]
    )
    reviewer_id = agronomist_ids[period_index % len(agronomist_ids)]
    reviewed_at = created_at + timedelta(
        hours=1 + (barangay_index + sample_index + period_index) % 8
    )
    db.add(
        SoilScan(
            user_id=user.id,
            ph=ph,
            moisture=moisture,
            ec=ec,
            temperature=temperature,
            plant=crop.name if crop else None,
            crop_type=crop.id if crop else "soil_only",
            plant_category=crop.plant_category if crop else None,
            crop_ratings=build_crop_ratings(ph, ec, moisture, temperature),
            latitude=latitude,
            longitude=longitude,
            location=WKTElement(f"POINT({longitude} {latitude})", srid=4326),
            submission_status="approved",
            reviewed_by=reviewer_id,
            reviewed_at=reviewed_at,
            review_notes=(
                f"Demo agronomist review for {barangay}. "
                f"Seeded reading from {created_at.date().isoformat()}."
            ),
            result={
                **build_result(ph, ec, moisture, temperature, crop),
                "location_label": f"{barangay}, Cabadbaran City",
            },
            created_at=created_at,
        )
    )
    return 1


def main() -> None:
    password = os.getenv("DEMO_USER_PASSWORD", "")
    if len(password) < 8 or len(password.encode("utf-8")) > 72:
        raise RuntimeError(
            "Set DEMO_USER_PASSWORD to a password of 8-72 UTF-8 bytes before "
            "running the demo seeder."
        )

    ensure_postgis_extension()
    Base.metadata.create_all(bind=engine)
    ensure_soil_scan_crop_columns()
    with SessionLocal() as db:
        try:
            users = get_or_create_users(db, password)
            (
                seeded_scans,
                first_scan,
                last_scan,
                historical_scans,
                micro_zone_scans,
            ) = seed_scans(db, users)
            db.flush()
            pending_scans = seed_pending_scans(
                db, users, datetime.now(timezone.utc)
            )
            issues = seed_issue_reports(
                db, users, pending_scans, datetime.now(timezone.utc)
            )
            approved_scan = db.scalars(
                select(SoilScan)
                .where(
                    SoilScan.review_notes.like("Demo agronomist review for %")
                )
                .order_by(SoilScan.id.asc())
                .limit(1)
            ).first()
            if approved_scan is None:
                raise RuntimeError("The demo seeder did not create approved scans.")
            audit_log_count = seed_audit_logs(
                db,
                users,
                pending_scans,
                approved_scan,
                issues,
                datetime.now(timezone.utc),
            )
            backfill_scan_crop_ratings(db)
            verified_scans = verify_seeded_crop_ratings(db, users)
            if verified_scans != seeded_scans + len(pending_scans):
                raise RuntimeError(
                    "The seeded scan count does not match the verified count "
                    "of scans with crop ratings."
                )
            db.commit()
        except Exception:
            db.rollback()
            raise

    print(
        f"Demo data ready: {len(DEMO_USERS)} users available; "
        f"{seeded_scans} approved and {len(pending_scans)} pending demo scans "
        "present "
        f"across {len(BARANGAYS)} "
        f"barangays ({seeded_scans - historical_scans} recent and "
        f"{historical_scans} historical, including {micro_zone_scans} "
        f"micro-zone contrasts); {audit_log_count} audit events and "
        f"{len(issues)} issues seeded. "
        f"Created-date range: {first_scan.isoformat()} through "
        f"{last_scan.isoformat()}."
    )
    print(
        "Run this additive seeder once after provisioning the cloud database; "
        "do not run it on server restart. Existing demo records and live scans "
        "are preserved."
    )


if __name__ == "__main__":
    main()
