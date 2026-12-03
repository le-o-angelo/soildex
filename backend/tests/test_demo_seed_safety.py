import unittest
from datetime import datetime, timedelta, timezone
from types import SimpleNamespace
from unittest.mock import patch

from models import AuditLog, IssueReport, Notification, SoilScan
from seed_demo import (
    DEMO_USERS,
    seed_audit_logs,
    seed_issue_reports,
    seed_pending_scans,
)


class FakeResult:
    def __init__(self, rows):
        self.rows = rows

    def all(self):
        return list(self.rows)


class AdditiveSeedSession:
    def __init__(self):
        self.rows = {
            SoilScan: [],
            IssueReport: [],
            Notification: [],
            AuditLog: [],
        }

    def scalars(self, statement):
        model = statement.column_descriptions[0]["entity"]
        return FakeResult(self.rows[model])

    def add(self, row):
        model = type(row)
        row.id = len(self.rows[model]) + 1
        self.rows[model].append(row)

    def flush(self):
        pass


class DemoSeedSafetyTests(unittest.TestCase):
    def test_seeded_demo_workflows_are_reused_without_deleting_records(self):
        db = AdditiveSeedSession()
        users = {
            username: SimpleNamespace(
                id=index + 1,
                email=email,
                role=role,
            )
            for index, (username, email, role) in enumerate(DEMO_USERS)
        }
        now = datetime.now(timezone.utc)
        ratings = {"palay": {"score": 80}}

        with patch("seed_demo.build_crop_ratings", return_value=ratings):
            pending_first = seed_pending_scans(db, users, now)
            pending_ids = [scan.id for scan in pending_first]
            pending_second = seed_pending_scans(db, users, now)
            issues_first = seed_issue_reports(db, users, pending_second, now)
            issue_ids = [issue.id for issue in issues_first]
            issues_second = seed_issue_reports(db, users, pending_second, now)
            approved = SimpleNamespace(
                id=500,
                created_at=now - timedelta(days=2),
                reviewed_at=now - timedelta(days=1),
            )
            audit_first = seed_audit_logs(
                db, users, pending_second, approved, issues_second, now
            )
            audit_second = seed_audit_logs(
                db, users, pending_second, approved, issues_second, now
            )

        self.assertEqual(len(pending_first), 16)
        self.assertEqual([scan.id for scan in pending_second], pending_ids)
        self.assertEqual(len(db.rows[SoilScan]), 16)
        self.assertEqual([issue.id for issue in issues_second], issue_ids)
        self.assertEqual(len(db.rows[IssueReport]), 12)
        self.assertEqual(len(db.rows[Notification]), 41)
        self.assertEqual(audit_first, 12)
        self.assertEqual(audit_second, 12)
        self.assertEqual(len(db.rows[AuditLog]), 12)


if __name__ == "__main__":
    unittest.main()
