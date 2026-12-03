import unittest
from datetime import datetime, timezone
from types import SimpleNamespace
from unittest.mock import patch

from fastapi import Request

from main import (
    admin_audit_logs,
    admin_scans,
    admin_users,
    get_scans,
    get_issue_reports,
    pending_expert_scans,
)


class FakeScalars:
    def __init__(self, items):
        self.items = items

    def all(self):
        return self.items


class FakeSession:
    def __init__(self, items, total=23):
        self.items = items
        self.total = total

    def scalar(self, _query):
        return self.total

    def scalars(self, _query):
        return FakeScalars(self.items)


def make_request(path, query_string=b"page=2&page_size=5"):
    return Request(
        {
            "type": "http",
            "http_version": "1.1",
            "method": "GET",
            "scheme": "http",
            "path": path,
            "raw_path": path.encode("ascii"),
            "query_string": query_string,
            "headers": [],
            "client": ("127.0.0.1", 1234),
            "server": ("test", 80),
        }
    )


class PaginationRouteTests(unittest.TestCase):
    def test_all_admin_and_expert_lists_return_pagination_metadata(self):
        now = datetime.now(timezone.utc)
        user = SimpleNamespace(
            id=3,
            username="demo-user",
            email="demo@example.com",
            role="user",
            created_at=now,
        )
        scan = SimpleNamespace(
            id=9,
            user=None,
            reviewer=None,
            created_at=now,
        )
        audit_log = SimpleNamespace(
            id=12,
            actor_id=user.id,
            actor_email=user.email,
            actor_role=user.role,
            action="USER_LOGIN",
            target_type="user",
            target_id=user.id,
            details="demo",
            created_at=now,
        )
        issue = SimpleNamespace(id=15)

        def page_request(path):
            return make_request(path)

        with (
            patch("main.user_response", return_value={"id": user.id}),
            patch("main.scan_response", side_effect=lambda item: {"id": item.id}),
            patch("main.issue_response", return_value={"id": issue.id}),
        ):
            responses = [
                get_scans(
                    request=page_request("/scans"),
                    scope="mine",
                    page=2,
                    page_size=5,
                    db=FakeSession([scan]),
                    user=user,
                ),
                admin_users(
                    request=page_request("/admin/users"),
                    page=2,
                    page_size=5,
                    search=None,
                    role=None,
                    db=FakeSession([user]),
                    _=user,
                ),
                admin_scans(
                    request=page_request("/admin/scans"),
                    page=2,
                    page_size=5,
                    search=None,
                    status_filter=None,
                    db=FakeSession([scan]),
                    _=user,
                ),
                admin_audit_logs(
                    request=page_request("/admin/audit-logs"),
                    page=2,
                    page_size=5,
                    search=None,
                    action=None,
                    limit=100,
                    db=FakeSession([audit_log]),
                    _=user,
                ),
                pending_expert_scans(
                    request=page_request("/expert/scans/pending"),
                    page=2,
                    page_size=5,
                    search=None,
                    db=FakeSession([scan]),
                    _=user,
                ),
                get_issue_reports(
                    request=page_request("/issues"),
                    page=2,
                    page_size=5,
                    search=None,
                    status_filter=None,
                    category=None,
                    db=FakeSession([issue]),
                    _=user,
                ),
            ]

        for response in responses:
            with self.subTest(items=response["items"]):
                self.assertEqual(response["total"], 23)
                self.assertEqual(response["page"], 2)
                self.assertEqual(response["page_size"], 5)
                self.assertEqual(response["total_pages"], 5)
                self.assertTrue(response["has_next"])
                self.assertTrue(response["has_prev"])
                self.assertEqual(len(response["items"]), 1)

    def test_legacy_admin_user_request_still_returns_a_list(self):
        user = SimpleNamespace(
            id=3,
            username="demo-user",
            email="demo@example.com",
            role="user",
            created_at=datetime.now(timezone.utc),
        )
        with patch("main.user_response", return_value={"id": user.id}):
            response = admin_users(
                request=make_request("/admin/users", query_string=b""),
                page=1,
                page_size=15,
                search=None,
                role=None,
                db=FakeSession([user]),
                _=user,
            )
        self.assertEqual(response, [{"id": user.id}])

    def test_my_scans_legacy_response_stays_a_list_without_page_parameters(self):
        user = SimpleNamespace(id=3, role="user")
        scan = SimpleNamespace(id=9)
        with patch("main.scan_response", return_value={"id": scan.id}):
            response = get_scans(
                request=make_request("/scans", query_string=b""),
                scope="mine",
                page=1,
                page_size=10,
                db=FakeSession([scan]),
                user=user,
            )
        self.assertEqual(response, [{"id": scan.id}])


if __name__ == "__main__":
    unittest.main()
