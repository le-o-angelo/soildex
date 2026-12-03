import unittest

from sqlalchemy import create_engine

from db import ensure_postgis_extension, normalize_database_url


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


if __name__ == "__main__":
    unittest.main()
