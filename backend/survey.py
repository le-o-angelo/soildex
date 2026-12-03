from sqlalchemy import func, select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from models import (
    SoilScan,
    SurveyInvitation,
    SurveyResponse,
    SurveySettings,
    User,
)

SURVEY_COHORT_LIMIT = 20
SURVEY_QUESTIONS = (
    ("scan_flow_ease", "Ease of scan and pinning"),
    ("ranking_clarity", "Clarity of crop rankings"),
    ("map_usability", "Map and location usability"),
    ("decision_usefulness", "Usefulness for soil and crop decisions"),
    ("overall_satisfaction", "Overall satisfaction"),
)


def ensure_survey_settings(db: Session) -> SurveySettings:
    settings = db.get(SurveySettings, 1)
    if settings is not None:
        return settings

    next_order = (
        int(
            db.scalar(
                select(func.coalesce(func.max(User.registration_order), 0)).where(
                    User.registration_order > 0
                )
            )
            or 0
        )
        + 1
    )
    settings = SurveySettings(id=1, next_registration_order=next_order)
    db.add(settings)
    try:
        db.commit()
    except IntegrityError:
        db.rollback()
    settings = db.get(SurveySettings, 1)
    if settings is None:
        raise RuntimeError("Could not initialize survey settings")
    return settings


def allocate_registration_order(db: Session) -> int:
    settings = db.scalar(
        select(SurveySettings).where(SurveySettings.id == 1).with_for_update()
    )
    if settings is None:
        settings = SurveySettings(id=1)
        db.add(settings)
        db.flush()

    order = settings.next_registration_order
    settings.next_registration_order += 1
    return order


def ensure_first_scan_invitation(db: Session, user: User) -> SurveyInvitation | None:
    registration_order = user.registration_order
    if registration_order is None or not (
        1 <= registration_order <= SURVEY_COHORT_LIMIT
    ):
        return None

    locked_user = db.scalar(select(User).where(User.id == user.id).with_for_update())
    if locked_user is None:
        return None

    invitation = db.scalar(
        select(SurveyInvitation).where(SurveyInvitation.user_id == user.id)
    )
    if invitation is not None:
        return invitation

    registration_order = locked_user.registration_order
    if registration_order is None or not (
        1 <= registration_order <= SURVEY_COHORT_LIMIT
    ):
        return None

    settings = db.get(SurveySettings, 1)
    if settings is None or not settings.accept_new_survey_responses:
        return None

    first_scan_id = db.scalar(
        select(SoilScan.id)
        .where(SoilScan.user_id == user.id)
        .order_by(SoilScan.id)
        .limit(1)
    )
    if first_scan_id is None:
        return None

    invitation = SurveyInvitation(
        user_id=user.id,
        scan_id=first_scan_id,
        status="pending",
    )
    db.add(invitation)
    db.flush()
    return invitation


def survey_status_response(db: Session, user: User) -> dict:
    invitation = ensure_first_scan_invitation(db, user)
    settings = db.get(SurveySettings, 1)
    registration_order = user.registration_order
    eligible = registration_order is not None and (
        1 <= registration_order <= SURVEY_COHORT_LIMIT
    )
    active = settings is None or settings.accept_new_survey_responses
    return {
        "eligible": eligible,
        "survey_active": active,
        "invitation_status": invitation.status if invitation else None,
        "available": invitation is not None and invitation.status == "pending",
        "scan_id": invitation.scan_id if invitation else None,
    }


def set_survey_acceptance(
    db: Session, *, accepted: bool, admin_id: int
) -> SurveySettings:
    settings = db.scalar(
        select(SurveySettings).where(SurveySettings.id == 1).with_for_update()
    )
    if settings is None:
        settings = SurveySettings(id=1)
        db.add(settings)
        db.flush()
    settings.accept_new_survey_responses = accepted
    settings.updated_by = admin_id
    db.flush()
    return settings


def build_survey_analytics(db: Session) -> dict:
    settings = db.get(SurveySettings, 1)
    active = settings is None or settings.accept_new_survey_responses
    eligible_count = int(
        db.scalar(
            select(func.count(User.id)).where(
                User.registration_order.between(1, SURVEY_COHORT_LIMIT)
            )
        )
        or 0
    )
    rows = db.execute(
        select(SurveyResponse, User)
        .join(User, User.id == SurveyResponse.user_id)
        .where(User.registration_order.between(1, SURVEY_COHORT_LIMIT))
        .order_by(SurveyResponse.submitted_at.desc(), SurveyResponse.id.desc())
        .limit(SURVEY_COHORT_LIMIT)
    ).all()
    responses = [response for response, _ in rows]
    questions = []
    for key, label in SURVEY_QUESTIONS:
        scores = [getattr(response, key) for response in responses]
        questions.append(
            {
                "key": key,
                "label": label,
                "average_score": (
                    round(sum(scores) / len(scores), 2) if scores else None
                ),
                "distribution": {
                    str(score): sum(value == score for value in scores)
                    for score in range(1, 6)
                },
            }
        )

    return {
        "eligible_cohort_count": eligible_count,
        "cohort_limit": SURVEY_COHORT_LIMIT,
        "total_submissions": len(responses),
        "response_rate_percent": (
            round(len(responses) * 100 / eligible_count, 1) if eligible_count else 0.0
        ),
        "survey_active": active,
        "accept_new_survey_responses": active,
        "questions": questions,
        "recent_responses": [
            {
                "id": response.id,
                "username": user.username,
                "scan_id": response.scan_id,
                "submitted_at": response.submitted_at,
                "ratings": {key: getattr(response, key) for key, _ in SURVEY_QUESTIONS},
                "comment": response.comment,
            }
            for response, user in rows
        ],
    }
