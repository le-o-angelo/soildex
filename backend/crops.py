import re
from dataclasses import dataclass
from typing import Optional


@dataclass(frozen=True)
class Crop:
    id: str
    name: str
    plant_category: str
    note: str
    ideal_ph: tuple[float, float]
    ideal_moisture: tuple[float, float]
    ideal_ec: tuple[float, float]
    ideal_temperature: tuple[float, float]
    aliases: tuple[str, ...] = ()


CROP_GROUPS = {
    "cereal": (
        Crop(
            "palay",
            "Palay (Paddy Rice)",
            "cereal",
            "Thrives in warm, consistently moist paddy soils.",
            (5.5, 6.5),
            (45, 85),
            (0.0, 1.5),
            (24, 32),
            ("rice", "paddy rice"),
        ),
        Crop(
            "mais",
            "Mais (Corn)",
            "cereal",
            "Prefers fertile, well-drained soil and moderate moisture.",
            (5.8, 7.0),
            (24, 48),
            (0.0, 1.5),
            (22, 32),
            ("corn", "maize"),
        ),
        Crop(
            "sorghum",
            "Sorghum",
            "cereal",
            "A heat-tolerant grain suited to drier field conditions.",
            (5.5, 7.5),
            (24, 48),
            (0.0, 2.0),
            (24, 35),
            ("batad",),
        ),
        Crop(
            "adlai",
            "Adlai (Job's Tears)",
            "cereal",
            "A tropical grain that does best in warm, well-drained soil.",
            (5.5, 7.0),
            (24, 44),
            (0.0, 1.5),
            (20, 30),
            ("jobs tears", "job's tears"),
        ),
    ),
    "legume": (
        Crop(
            "munggo",
            "Munggo (Mung Bean)",
            "legume",
            "A short-season legume that prefers moderate moisture.",
            (5.5, 7.0),
            (24, 44),
            (0.0, 1.0),
            (25, 32),
            ("mung bean", "mung beans"),
        ),
        Crop(
            "mani",
            "Mani (Peanut)",
            "legume",
            "Forms well in loose, well-drained soil with modest salinity.",
            (5.8, 6.8),
            (24, 44),
            (0.0, 1.0),
            (22, 30),
            ("peanut", "groundnut"),
        ),
        Crop(
            "sitaw",
            "Sitaw (String Beans)",
            "legume",
            "A warm-season climbing bean needing steady, not saturated, moisture.",
            (5.5, 6.5),
            (24, 48),
            (0.0, 1.5),
            (23, 32),
            ("string beans", "yardlong bean", "yard long bean"),
        ),
        Crop(
            "sitao_bataw",
            "Sitao / Bataw (Hyacinth Bean)",
            "legume",
            "A tropical pod crop suited to warm, moderately moist soil.",
            (5.5, 6.5),
            (24, 48),
            (0.0, 1.5),
            (23, 32),
            ("sitao", "bataw", "hyacinth bean"),
        ),
        Crop(
            "soybean",
            "Soybean",
            "legume",
            "Prefers slightly acidic to neutral soil and even moisture.",
            (6.0, 7.0),
            (24, 44),
            (0.0, 1.5),
            (20, 30),
        ),
    ),
    "vegetable": (
        Crop(
            "kamote",
            "Kamote (Sweet Potato / Tops)",
            "vegetable",
            "Root growth favors loose, well-drained, slightly acidic soil.",
            (5.2, 6.5),
            (24, 44),
            (0.0, 2.0),
            (22, 30),
            ("sweet potato", "sweet potato tops"),
        ),
        Crop(
            "kangkong",
            "Kangkong (Water Spinach)",
            "vegetable",
            "A leafy crop tolerant of wet soil and frequent water.",
            (5.5, 7.0),
            (45, 90),
            (0.0, 2.0),
            (24, 32),
            ("water spinach",),
        ),
        Crop(
            "talong",
            "Talong (Eggplant)",
            "vegetable",
            "Warm conditions and evenly moist, drained soil support fruiting.",
            (5.5, 6.8),
            (24, 48),
            (0.0, 1.5),
            (22, 32),
            ("eggplant",),
        ),
        Crop(
            "kamatis",
            "Kamatis (Tomato)",
            "vegetable",
            "Prefers well-drained soil and avoids waterlogged roots.",
            (6.0, 6.8),
            (24, 44),
            (0.0, 1.0),
            (18, 28),
            ("tomato",),
        ),
        Crop(
            "pechay",
            "Pechay (Native Bok Choy)",
            "vegetable",
            "Leafy growth favors fertile soil with regular moisture.",
            (6.0, 7.0),
            (24, 44),
            (0.0, 1.5),
            (18, 28),
            ("bok choy", "pak choi"),
        ),
        Crop(
            "okra",
            "Okra",
            "vegetable",
            "A heat-loving crop that tolerates moderate soil moisture.",
            (5.5, 7.0),
            (24, 48),
            (0.0, 2.0),
            (24, 32),
        ),
        Crop(
            "ampalaya",
            "Ampalaya (Bitter Gourd)",
            "vegetable",
            "A warm-season vine suited to fertile, evenly moist soil.",
            (5.5, 6.7),
            (24, 48),
            (0.0, 1.5),
            (24, 32),
            ("bitter gourd", "bitter melon"),
        ),
    ),
}

CROP_CATALOG = tuple(crop for group in CROP_GROUPS.values() for crop in group)


def _normalize_crop_identifier(value: str) -> str:
    return re.sub(r"[^a-z0-9]+", " ", value.casefold()).strip()


_CROP_IDENTIFIERS = {
    _normalize_crop_identifier(identifier): crop
    for crop in CROP_CATALOG
    for identifier in (crop.id, crop.name, *crop.aliases)
}


def resolve_crop(value: Optional[str]) -> Optional[Crop]:
    if value is None:
        return None
    return _CROP_IDENTIFIERS.get(_normalize_crop_identifier(value))


def crop_catalog_response() -> dict:
    return {
        "groups": [
            {
                "plant_category": category,
                "crops": [
                    {
                        "id": crop.id,
                        "name": crop.name,
                        "plant_category": crop.plant_category,
                        "note": crop.note,
                        "ideal_ph_range": {
                            "min": crop.ideal_ph[0],
                            "max": crop.ideal_ph[1],
                        },
                        "ideal_moisture_range": {
                            "min": crop.ideal_moisture[0],
                            "max": crop.ideal_moisture[1],
                        },
                    }
                    for crop in crops
                ],
            }
            for category, crops in CROP_GROUPS.items()
        ]
    }


def _range_suitability(
    value: float,
    ideal: tuple[float, float],
    tolerance: tuple[float, float],
) -> float:
    minimum, maximum = ideal
    if minimum <= value <= maximum:
        return 100.0
    if value < minimum:
        return max(0.0, 100.0 * (1 - (minimum - value) / tolerance[0]))
    return max(0.0, 100.0 * (1 - (value - maximum) / tolerance[1]))


def general_soil_score(
    ph: float, ec: float, moisture: float, temperature: float
) -> float:
    scores = (
        _range_suitability(ph, (5.8, 7.0), (1.8, 1.8)),
        _range_suitability(ec, (0.0, 1.5), (2.5, 2.5)),
        _range_suitability(moisture, (35.0, 65.0), (35.0, 35.0)),
        _range_suitability(temperature, (20.0, 32.0), (12.0, 12.0)),
    )
    return round(sum(scores) / len(scores), 1)


def score_to_grade(score: float) -> str:
    if score >= 97:
        return "A+"
    if score >= 93:
        return "A"
    if score >= 90:
        return "A-"
    if score >= 87:
        return "B+"
    if score >= 83:
        return "B"
    if score >= 80:
        return "B-"
    if score >= 77:
        return "C+"
    if score >= 73:
        return "C"
    if score >= 70:
        return "C-"
    if score >= 65:
        return "D+"
    if score >= 60:
        return "D"
    if score >= 50:
        return "D-"
    return "F"


def crop_suitability_grade(score: float) -> str:
    if score >= 97:
        return "A+"
    if score >= 90:
        return "A"
    if score >= 83:
        return "B+"
    if score >= 75:
        return "B"
    if score >= 60:
        return "C"
    if score >= 45:
        return "D"
    return "F"


def crop_environment_score(
    ph: float, ec: float, moisture: float, temperature: float, crop: Crop
) -> float:
    scores = (
        _range_suitability(ph, crop.ideal_ph, (1.5, 1.5)),
        _range_suitability(ec, crop.ideal_ec, (1.0, 1.0)),
        _range_suitability(moisture, crop.ideal_moisture, (12.0, 12.0)),
        _range_suitability(
            temperature, crop.ideal_temperature, (12.0, 12.0)
        ),
    )
    return round(
        scores[0] * 0.15
        + scores[1] * 0.25
        + scores[2] * 0.55
        + scores[3] * 0.05,
        1,
    )


def crop_suitability_reason(
    ph: float, ec: float, moisture: float, temperature: float, crop: Crop
) -> str:
    if moisture > crop.ideal_moisture[1]:
        return "Too wet for ideal root growth"
    if moisture < crop.ideal_moisture[0]:
        return "Moisture is below the preferred range"
    if ph < crop.ideal_ph[0] or ph > crop.ideal_ph[1]:
        return "pH is outside the preferred range"
    if ec > crop.ideal_ec[1]:
        return "Salinity is above the preferred range"
    if (
        temperature < crop.ideal_temperature[0]
        or temperature > crop.ideal_temperature[1]
    ):
        return "Soil temperature is outside the preferred range"
    return "Optimal pH and moisture"
