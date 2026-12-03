import os
from pathlib import Path
from typing import Generator

from dotenv import load_dotenv
from sqlalchemy import Engine, create_engine, inspect, text
from sqlalchemy.orm import DeclarativeBase, Session, sessionmaker


load_dotenv(Path(__file__).with_name(".env"))

DATABASE_URL = os.getenv("DATABASE_URL")
if not DATABASE_URL:
    raise RuntimeError("DATABASE_URL must be set in backend/.env")

engine = create_engine(DATABASE_URL, pool_pre_ping=True)
SessionLocal = sessionmaker(bind=engine, autoflush=False, expire_on_commit=False)


class Base(DeclarativeBase):
    pass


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
        columns = {
            column["name"] for column in inspector.get_columns("soil_scans")
        }
        additions = {
            "crop_type": "VARCHAR(80)",
            "plant_category": "VARCHAR(20)",
            "crop_ratings": "JSON",
        }
        for column, sql_type in additions.items():
            if column not in columns:
                connection.execute(
                    text(f"ALTER TABLE soil_scans ADD COLUMN {column} {sql_type}")
                )
