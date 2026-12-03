import os
from pathlib import Path
from typing import Generator

from dotenv import load_dotenv
from sqlalchemy import Engine, create_engine, inspect, text
from sqlalchemy.dialects.postgresql import JSONB
from sqlalchemy.orm import DeclarativeBase, Session, sessionmaker


load_dotenv(Path(__file__).with_name(".env"))


def normalize_database_url(database_url: str) -> str:
    if database_url.startswith("postgres://"):
        return "postgresql://" + database_url[len("postgres://") :]
    return database_url


DATABASE_URL = os.getenv("DATABASE_URL")
if not DATABASE_URL:
    raise RuntimeError("Set DATABASE_URL in the environment or backend/.env")
DATABASE_URL = normalize_database_url(DATABASE_URL)

engine = create_engine(DATABASE_URL, pool_pre_ping=True)
SessionLocal = sessionmaker(bind=engine, autoflush=False, expire_on_commit=False)


class Base(DeclarativeBase):
    pass


def ensure_postgis_extension(bind: Engine = engine) -> None:
    if bind.dialect.name != "postgresql":
        return
    with bind.begin() as connection:
        connection.execute(text("CREATE EXTENSION IF NOT EXISTS postgis"))


def get_db() -> Generator[Session, None, None]:
    db = SessionLocal()
    try:
        yield db
    finally:
        db.close()


def ensure_soil_scan_crop_columns(bind: Engine = engine) -> None:
    with bind.begin() as connection:
        inspector = inspect(connection)
        if not inspector.has_table("soil_scans"):
            return
        existing_columns = inspector.get_columns("soil_scans")
        columns = {column["name"] for column in existing_columns}
        additions = {
            "crop_type": "VARCHAR(80)",
            "plant_category": "VARCHAR(20)",
            "crop_ratings": ("JSONB" if bind.dialect.name == "postgresql" else "JSON"),
        }
        for column, sql_type in additions.items():
            if column not in columns:
                connection.execute(
                    text(f"ALTER TABLE soil_scans ADD COLUMN {column} {sql_type}")
                )

        crop_ratings_column = next(
            (column for column in existing_columns if column["name"] == "crop_ratings"),
            None,
        )
        if (
            bind.dialect.name == "postgresql"
            and crop_ratings_column is not None
            and not isinstance(crop_ratings_column["type"], JSONB)
        ):
            connection.execute(
                text(
                    "ALTER TABLE soil_scans "
                    "ALTER COLUMN crop_ratings TYPE JSONB "
                    "USING crop_ratings::jsonb"
                )
            )


def ensure_user_registration_order(bind: Engine = engine) -> None:
    with bind.begin() as connection:
        inspector = inspect(connection)
        if not inspector.has_table("users"):
            return

        columns = {column["name"] for column in inspector.get_columns("users")}
        if "registration_order" not in columns:
            connection.execute(
                text("ALTER TABLE users ADD COLUMN registration_order INTEGER")
            )

        next_order = int(
            connection.scalar(
                text(
                    "SELECT COALESCE(MAX(registration_order), 0) "
                    "FROM users WHERE registration_order > 0"
                )
            )
            or 0
        )
        untracked_users = connection.execute(
            text(
                "SELECT id FROM users "
                "WHERE registration_order IS NULL AND role IN ('user', 'expert') "
                "ORDER BY created_at, id"
            )
        ).scalars()
        for user_id in untracked_users:
            next_order += 1
            connection.execute(
                text(
                    "UPDATE users SET registration_order = :registration_order "
                    "WHERE id = :user_id"
                ),
                {"registration_order": next_order, "user_id": user_id},
            )

        connection.execute(
            text(
                "CREATE INDEX IF NOT EXISTS ix_users_registration_order "
                "ON users (registration_order)"
            )
        )
