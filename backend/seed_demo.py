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
RECENT_DAY_OFFSETS = (0, 2, 6, 13, 20, 34, 55, 85, 125, 175, 240, 310, 350)
HISTORICAL_DATES = (
    datetime(2025, 3, 15, 9, tzinfo=timezone.utc),
    datetime(2025, 6, 12, 9, tzinfo=timezone.utc),
    datetime(2025, 9, 22, 9, tzinfo=timezone.utc),
    datetime(2024, 12, 10, 9, tzinfo=timezone.utc),
    datetime(2024, 7, 16, 9, tzinfo=timezone.utc),
    datetime(2023, 10, 5, 9, tzinfo=timezone.utc),
)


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


def seed_scans(
    db: Session, users: dict[str, User]
) -> tuple[int, datetime, datetime, int]:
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
    for scan in existing_demo_scans:
        db.delete(scan)
    db.flush()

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

    return (
        seeded_count,
        min(seeded_dates),
        max(seeded_dates),
        historical_count,
    )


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
            plant="rice",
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
                **build_result(ph, ec, moisture, temperature),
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

    Base.metadata.create_all(bind=engine)
    with SessionLocal() as db:
        try:
            users = get_or_create_users(db, password)
            seeded_scans, first_scan, last_scan, historical_scans = seed_scans(
                db, users
            )
            db.commit()
        except Exception:
            db.rollback()
            raise

    print(
        f"Demo data ready: {len(DEMO_USERS)} users available; "
        f"{seeded_scans} approved scans seeded across {len(BARANGAYS)} "
        f"barangays ({seeded_scans - historical_scans} recent and "
        f"{historical_scans} historical). "
        f"Created-date range: {first_scan.isoformat()} through "
        f"{last_scan.isoformat()}."
    )


if __name__ == "__main__":
    main()
