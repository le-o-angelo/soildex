import unittest
from datetime import datetime, timezone
from types import SimpleNamespace

from fastapi import HTTPException
from fastapi.routing import APIRoute
from pydantic import ValidationError
from sqlalchemy import create_engine, inspect, text
from sqlalchemy.orm import sessionmaker

from db import ensure_user_registration_order
from main import (
    SurveyResponseInput,
    app,
    get_admin_user,
)
from models import SoilScan, SurveyInvitation, SurveyResponse, SurveySettings, User
from survey import (
    SURVEY_COHORT_LIMIT,
    allocate_registration_order,
    build_survey_analytics,
    ensure_first_scan_invitation,
    survey_status_response,
)


class FakeSurveySession:
    def __init__(self, user=None, scan=None, active=True, responses=()):
        self.user = user
        self.scan = scan
        self.invitation = None
        self.settings = SimpleNamespace(
            accept_new_survey_responses=active,
            next_registration_order=1,
        )
        self.responses = list(responses)

    def scalar(self, query):
        entity = query.column_descriptions[0]["entity"]
        if entity is User:
            return self.user
        if entity is SurveyInvitation:
            return self.invitation
        if entity is SoilScan:
            return self.scan.id if self.scan is not None else None
        if entity is SurveySettings:
            return self.settings
        return 0

    def get(self, model, _identifier):
        if _identifier != 1:
            return None
        if model is SurveySettings:
            return self.settings
        return None

    def add(self, invitation):
        self.invitation = invitation

    def flush(self):
        if self.invitation is not None:
            self.invitation.id = 1

    def execute(self, _query):
        if _query is None:
            raise AssertionError("Analytics query is required")
        return SimpleNamespace(all=lambda: self.responses)


class SurveyFeatureTests(unittest.TestCase):
    def test_registration_order_allocator_advances_the_persisted_counter(self):
        db = FakeSurveySession()

        self.assertEqual(allocate_registration_order(db), 1)
        self.assertEqual(allocate_registration_order(db), 2)
        self.assertEqual(db.settings.next_registration_order, 3)

    def test_registration_order_migration_tracks_existing_signup_cohort(self):
        engine = create_engine("sqlite:///:memory:")
        try:
            with engine.begin() as connection:
                connection.execute(
                    text(
                        "CREATE TABLE users ("
                        "id INTEGER PRIMARY KEY, role VARCHAR(20), "
                        "created_at VARCHAR(40))"
                    )
                )
                connection.execute(
                    text(
                        "INSERT INTO users (id, role, created_at) VALUES "
                        "(1, 'user', '2025-01-02'), "
                        "(2, 'admin', '2025-01-01'), "
                        "(3, 'expert', '2025-01-03'), "
                        "(4, 'user', '2025-01-04')"
                    )
                )
            ensure_user_registration_order(engine)
            with engine.connect() as connection:
                orders = dict(
                    connection.execute(
                        text("SELECT id, registration_order FROM users ORDER BY id")
                    ).all()
                )
            self.assertEqual(orders, {1: 1, 2: None, 3: 2, 4: 3})
            self.assertIn(
                "ix_users_registration_order",
                {index["name"] for index in inspect(engine).get_indexes("users")},
            )
        finally:
            engine.dispose()

    def test_only_first_twenty_active_registered_users_receive_one_invitation(self):
        user = SimpleNamespace(id=5, registration_order=20)
        scan = SimpleNamespace(id=81)
        db = FakeSurveySession(user=user, scan=scan)

        first_status = survey_status_response(db, user)
        second_status = survey_status_response(db, user)

        self.assertTrue(first_status["available"])
        self.assertEqual(first_status["scan_id"], scan.id)
        self.assertEqual(second_status["invitation_status"], "pending")
        self.assertEqual(db.invitation.scan_id, scan.id)

        outside_cohort = SimpleNamespace(id=21, registration_order=21)
        outside_db = FakeSurveySession(user=outside_cohort, scan=scan)
        self.assertIsNone(ensure_first_scan_invitation(outside_db, outside_cohort))

        inactive_db = FakeSurveySession(user=user, scan=scan, active=False)
        self.assertIsNone(ensure_first_scan_invitation(inactive_db, user))
        self.assertIsNone(inactive_db.invitation)
        self.assertEqual(SURVEY_COHORT_LIMIT, 20)

    def test_likert_inputs_are_bounded_and_comments_are_normalized(self):
        valid = SurveyResponseInput(
            scan_flow_ease=1,
            ranking_clarity=2,
            map_usability=3,
            decision_usefulness=4,
            overall_satisfaction=5,
            comment="  Helpful feedback  ",
        )
        self.assertEqual(valid.comment, "Helpful feedback")
        self.assertIsNone(
            SurveyResponseInput(
                scan_flow_ease=1,
                ranking_clarity=2,
                map_usability=3,
                decision_usefulness=4,
                overall_satisfaction=5,
                comment="   ",
            ).comment
        )
        with self.assertRaises(ValidationError):
            SurveyResponseInput(
                scan_flow_ease=0,
                ranking_clarity=2,
                map_usability=3,
                decision_usefulness=4,
                overall_satisfaction=5,
            )

    def test_admin_analytics_aggregates_ratings_and_response_rate(self):
        now = datetime.now(timezone.utc)
        responses = [
            (
                SimpleNamespace(
                    id=1,
                    scan_id=10,
                    submitted_at=now,
                    scan_flow_ease=4,
                    ranking_clarity=5,
                    map_usability=3,
                    decision_usefulness=4,
                    overall_satisfaction=5,
                    comment="Clear and useful",
                ),
                SimpleNamespace(username="farmer-one"),
            ),
            (
                SimpleNamespace(
                    id=2,
                    scan_id=11,
                    submitted_at=now,
                    scan_flow_ease=2,
                    ranking_clarity=3,
                    map_usability=4,
                    decision_usefulness=4,
                    overall_satisfaction=3,
                    comment=None,
                ),
                SimpleNamespace(username="farmer-two"),
            ),
        ]
        db = FakeSurveySession(responses=responses)
        db.scalar = lambda query: 4 if query is not None else 0
        analytics = build_survey_analytics(db)

        self.assertEqual(analytics["eligible_cohort_count"], 4)
        self.assertEqual(analytics["total_submissions"], 2)
        self.assertEqual(analytics["response_rate_percent"], 50)
        self.assertEqual(analytics["questions"][0]["average_score"], 3)
        self.assertEqual(analytics["questions"][0]["distribution"]["4"], 1)
        self.assertEqual(analytics["recent_responses"][0]["username"], "farmer-one")

    def test_survey_invitation_and_response_persist_in_database(self):
        engine = create_engine("sqlite:///:memory:")
        try:
            with engine.begin() as connection:
                User.__table__.create(connection)
                connection.execute(
                    text(
                        "CREATE TABLE soil_scans ("
                        "id INTEGER PRIMARY KEY, user_id INTEGER, created_at DATETIME)"
                    )
                )
                SurveySettings.__table__.create(connection)
                SurveyInvitation.__table__.create(connection)
                SurveyResponse.__table__.create(connection)

            session_factory = sessionmaker(
                bind=engine,
                autoflush=False,
                expire_on_commit=False,
            )
            with session_factory() as db:
                user = User(
                    username="cohort-user",
                    email="cohort@example.com",
                    password_hash="not-used",
                    role="user",
                    registration_order=1,
                )
                db.add_all(
                    [
                        user,
                        SurveySettings(
                            id=1,
                            next_registration_order=2,
                            accept_new_survey_responses=True,
                        ),
                    ]
                )
                db.commit()
                db.execute(
                    text(
                        "INSERT INTO soil_scans (id, user_id, created_at) "
                        "VALUES (101, :user_id, :created_at)"
                    ),
                    {"user_id": user.id, "created_at": datetime.now(timezone.utc)},
                )
                db.commit()

                status = survey_status_response(db, user)
                db.commit()
                invitation_id = db.scalar(
                    text("SELECT id FROM survey_invitations WHERE user_id = :user_id"),
                    {"user_id": user.id},
                )
                invitation = db.get(SurveyInvitation, invitation_id)
                self.assertTrue(status["available"])
                self.assertEqual(status["scan_id"], 101)

                invitation.status = "submitted"
                db.add(
                    SurveyResponse(
                        invitation_id=invitation.id,
                        user_id=user.id,
                        scan_id=invitation.scan_id,
                        scan_flow_ease=5,
                        ranking_clarity=4,
                        map_usability=3,
                        decision_usefulness=5,
                        overall_satisfaction=4,
                    )
                )
                db.commit()

                analytics = build_survey_analytics(db)
                self.assertEqual(analytics["eligible_cohort_count"], 1)
                self.assertEqual(analytics["total_submissions"], 1)
                self.assertEqual(analytics["response_rate_percent"], 100)
                self.assertEqual(analytics["recent_responses"][0]["scan_id"], 101)
        finally:
            engine.dispose()

    def test_survey_analytics_routes_require_admin_role(self):
        admin_routes = {
            route.path: route
            for route in app.routes
            if isinstance(route, APIRoute)
            and route.path in {"/admin/survey/analytics", "/admin/survey/settings"}
        }
        self.assertEqual(len(admin_routes), 2)
        for route in admin_routes.values():
            self.assertIn(
                get_admin_user,
                [dependency.call for dependency in route.dependant.dependencies],
            )

        with self.assertRaises(HTTPException) as error:
            get_admin_user(SimpleNamespace(role="user"))
        self.assertEqual(error.exception.status_code, 403)


if __name__ == "__main__":
    unittest.main()
