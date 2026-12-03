import unittest

from sqlalchemy import create_engine
from sqlalchemy.dialects import postgresql
from sqlalchemy.dialects.postgresql import JSONB

from db import ensure_postgis_extension, normalize_database_url
from models import SoilScan


class DatabaseConfigurationTests(unittest.TestCase):
    def test_normalizes_cloud_postgres_url_prefixes(self):
        self.assertEqual(
            normalize_database_url("postgres://demo@db.example/app"),
            "postgresql://demo@db.example/app",
        )
        self.assertEqual(
            normalize_database_url("postgresql://demo@db.example/app"),
            "postgresql://demo@db.example/app",
        )

    def test_postgis_extension_setup_is_skipped_for_sqlite(self):
        engine = create_engine("sqlite:///:memory:")
        try:
            ensure_postgis_extension(engine)
        finally:
            engine.dispose()

    def test_crop_ratings_uses_jsonb_for_postgresql(self):
        column_type = SoilScan.__table__.c.crop_ratings.type.dialect_impl(
            postgresql.dialect()
        )
        self.assertIsInstance(column_type, JSONB)


if __name__ == "__main__":
    unittest.main()
