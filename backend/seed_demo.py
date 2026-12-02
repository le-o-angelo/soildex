import os
from datetime import datetime, timedelta, timezone

from geoalchemy2.elements import WKTElement
from passlib.context import CryptContext
from sqlalchemy import or_, select
from sqlalchemy.orm import Session

from db import Base, SessionLocal, engine
from models import SoilScan, User


PASSWORD_CONTEXT = CryptContext(schemes=["bcrypt"], deprecated="auto")
DEMO_USERS = (
    ("maria.panganiban", "maria.panganiban@example.com", "user"),
    ("jose.reyes", "jose.reyes@example.com", "user"),
    ("ana.santos", "ana.santos@example.com", "user"),
    ("pedro.cruz", "pedro.cruz@example.com", "user"),
    ("agronomist.luz", "agronomist.luz@example.com", "expert"),
    ("agronomist.ramon", "agronomist.ramon@example.com", "expert"),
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


def build_result(ph: float, ec: float, moisture: float, temperature: float) -> dict:
    ph_score = 100 - abs(ph - 6.3) * 13
    ec_score = 100 - ec * 11
    moisture_score = 100 - abs(moisture - 48) * 1.1
    temperature_score = 100 - abs(temperature - 28) * 2
    score = round(
        max(35, min(98, (ph_score + ec_score + moisture_score + temperature_score) / 4)),
        1,
    )
    grade = "A" if score >= 85 else "B" if score >= 70 else "C" if score >= 50 else "D"
    return {
        "mode": "general",
        "rating_percent": score,
        "grade": grade,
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


def seed_scans(db: Session, users: dict[str, User]) -> int:
    agronomist_ids = (
        users["agronomist.luz"].id,
        users["agronomist.ramon"].id,
    )
    seeded_count = 0
    now = datetime.now(timezone.utc)

    for barangay_index, (barangay, center_lat, center_lon) in enumerate(BARANGAYS):
        for sample_index, (lat_offset, lon_offset) in enumerate(SAMPLE_OFFSETS):
            user = users[DEMO_USERS[(barangay_index + sample_index) % len(DEMO_USERS)][0]]
            latitude = round(center_lat + lat_offset, 6)
            longitude = round(center_lon + lon_offset, 6)
            existing = db.scalar(
                select(SoilScan.id).where(
                    SoilScan.user_id == user.id,
                    SoilScan.latitude == latitude,
                    SoilScan.longitude == longitude,
                )
            )
            if existing is not None:
                continue

            ph = round(PH_BASE[barangay_index] + PH_OFFSETS[sample_index], 2)
            ec = round(EC_BASE[barangay_index] + EC_OFFSETS[sample_index], 2)
            moisture = MOISTURE_BASE[barangay_index] + MOISTURE_OFFSETS[sample_index]
            temperature = round(
                max(
                    24.5,
                    min(
                        32.0,
                        TEMPERATURE_BASE[barangay_index]
                        + TEMPERATURE_OFFSETS[sample_index],
                    ),
                ),
                1,
            )
            reviewer_id = agronomist_ids[(barangay_index + sample_index) % 2]
            created_at = now - timedelta(days=barangay_index * 4 + sample_index)

            db.add(
                SoilScan(
                    user_id=user.id,
                    ph=ph,
                    moisture=moisture,
                    ec=ec,
                    temperature=temperature,
                    plant="rice",
                    latitude=latitude,
                    longitude=longitude,
                    location=WKTElement(
                        f"POINT({longitude} {latitude})", srid=4326
                    ),
                    submission_status="approved",
                    reviewed_by=reviewer_id,
                    reviewed_at=created_at,
                    review_notes=f"Demo agronomist review for {barangay}.",
                    result={
                        **build_result(ph, ec, moisture, temperature),
                        "location_label": f"{barangay}, Cabadbaran City",
                    },
                    created_at=created_at,
                )
            )
            seeded_count += 1

    return seeded_count


def main() -> None:
    password = os.getenv("DEMO_USER_PASSWORD", "")
    if len(password) < 8 or len(password.encode("utf-8")) > 72:
        raise RuntimeError(
            "Set DEMO_USER_PASSWORD to a password of 8-72 UTF-8 bytes before "
            "running the demo seeder."
        )

    Base.metadata.create_all(bind=engine)
    with SessionLocal() as db:
        try:
            users = get_or_create_users(db, password)
            seeded_scans = seed_scans(db, users)
            db.commit()
        except Exception:
            db.rollback()
            raise

    print(
        f"Demo data ready: {len(DEMO_USERS)} users available; "
        f"{seeded_scans} approved scans added across {len(BARANGAYS)} barangays."
    )


if __name__ == "__main__":
    main()
