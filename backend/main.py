import calendar
import math
import os
import re
from contextlib import asynccontextmanager
from datetime import date, datetime, time, timedelta, timezone
from typing import AsyncGenerator, Literal, Optional

import jwt
from fastapi import Depends, FastAPI, HTTPException, Query, Request, status
from fastapi.middleware.cors import CORSMiddleware
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from geoalchemy2.elements import WKTElement
import joblib
import pandas as pd
from passlib.context import CryptContext
from pydantic import (
    AliasChoices,
    BaseModel,
    ConfigDict,
    Field,
    field_validator,
    model_validator,
)
from sqlalchemy import func, or_, select, text
from sqlalchemy.exc import IntegrityError, SQLAlchemyError
from sqlalchemy.orm import Session, selectinload

from audit import write_audit_log
from crops import (
    CROP_CATALOG,
    Crop,
    crop_catalog_response,
    crop_environment_score,
    crop_suitability_reason,
    crop_suitability_grade,
    general_soil_score,
    resolve_crop,
    score_to_grade,
)
from db import (
    Base,
    SessionLocal,
    engine,
    ensure_postgis_extension,
    ensure_soil_scan_crop_columns,
    ensure_user_registration_order,
    get_db,
)
from models import (
    AuditLog,
    IssueReport,
    Notification,
    SoilScan,
    SurveyInvitation,
    SurveyResponse,
    User,
)
from survey import (
    allocate_registration_order,
    build_survey_analytics,
    ensure_first_scan_invitation,
    ensure_survey_settings,
    set_survey_acceptance,
    survey_status_response,
)


@asynccontextmanager
async def lifespan(_: FastAPI) -> AsyncGenerator[None, None]:
    get_jwt_secret()
    ensure_postgis_extension()
    Base.metadata.create_all(bind=engine)
    ensure_soil_scan_crop_columns()
    ensure_user_registration_order()
    with SessionLocal() as db:
        ensure_survey_settings(db)
        backfill_scan_crop_ratings(db)
    seed_default_admin()
    yield


app = FastAPI(title="Soil Quality Rating API", lifespan=lifespan)
password_context = CryptContext(schemes=["bcrypt"], deprecated="auto")
bearer_scheme = HTTPBearer(auto_error=False)
CORS_ORIGINS = [
    origin.strip().rstrip("/")
    for origin in os.getenv("CORS_ORIGINS", "*").split(",")
    if origin.strip()
]
if not CORS_ORIGINS:
    CORS_ORIGINS = ["*"]


@app.get("/")
def health_check():
    return {"status": "ok", "service": "SoilDex API"}


@app.get("/health")
def deployment_health_check(db: Session = Depends(get_db)):
    try:
        db.execute(text("SELECT 1"))
    except SQLAlchemyError as exc:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="Database health check failed",
        ) from exc
    return {"status": "ok"}


@app.get("/crops")
def get_crops():
    return crop_catalog_response()


# Allow your Flutter Web/Mobile app to connect without browser security blocks
app.add_middleware(
    CORSMiddleware,
    allow_origins=CORS_ORIGINS,
    allow_methods=["*"],
    allow_headers=["*"],
    # Token-based Flutter clients do not need cookie credentials.
    allow_credentials=False,
)

# Load the saved brain once when the server starts
bundle = joblib.load("soil_rating_model.joblib")
model = bundle["model"]
feature_columns = bundle["feature_columns"]

# Map specific user-selected crops to your dataset's 3 categories
CROP_TO_CATEGORY = {
    # Cereals
    "rice": "cereal",
    "palay": "cereal",
    "maize": "cereal",
    "corn": "cereal",
    "mais": "cereal",
    "wheat": "cereal",
    "sorghum": "cereal",
    "batad": "cereal",  # Native sorghum
    "adlai": "cereal",  # Job's tears (heirloom grain)
    # Legumes & Tree/Pod Crops
    "soybean": "legume",
    "chickpea": "legume",
    "lentil": "legume",
    "beans": "legume",
    "mung bean": "legume",
    "munggo": "legume",
    "string beans": "legume",
    "sitaw": "legume",
    "winged bean": "legume",
    "sigarilyas": "legume",
    "hyacinth bean": "legume",
    "bataw": "legume",
    "lima bean": "legume",
    "patani": "legume",
    "pigeon pea": "legume",
    "kadyos": "legume",
    "peanut": "legume",
    "mani": "legume",
    "cacao": "legume",
    "kakaw": "legume",
    # Vegetables (including traditional root crops and gourds)
    "tomato": "vegetable",
    "kamatis": "vegetable",
    "lettuce": "vegetable",
    "potato": "vegetable",
    "patatas": "vegetable",
    "carrot": "vegetable",
    "eggplant": "vegetable",
    "talong": "vegetable",
    "bitter gourd": "vegetable",
    "ampalaya": "vegetable",
    "squash": "vegetable",
    "kalabasa": "vegetable",
    "bottle gourd": "vegetable",
    "upo": "vegetable",
    "sponge gourd": "vegetable",
    "patola": "vegetable",
    "okra": "vegetable",
    "water spinach": "vegetable",
    "kangkong": "vegetable",
    "bok choy": "vegetable",
    "pechay": "vegetable",
    "malunggay": "vegetable",
    "moringa": "vegetable",
    "taro": "vegetable",
    "gabi": "vegetable",
    "sweet potato": "vegetable",
    "kamote": "vegetable",
    "cassava": "vegetable",
    "kamoteng kahoy": "vegetable",
    "purple yam": "vegetable",
    "ube": "vegetable",
    # Direct category pass-throughs
    "cereal": "cereal",
    "legume": "legume",
    "vegetable": "vegetable",
}


# Define the exact JSON data Flutter will send
class SoilInput(BaseModel):
    model_config = ConfigDict(extra="forbid")

    ph: float = Field(ge=0, le=14, allow_inf_nan=False)
    moisture: float = Field(ge=0, le=100, allow_inf_nan=False)
    ec: float = Field(ge=0, le=20, allow_inf_nan=False)
    temperature: float = Field(ge=-10, le=60, allow_inf_nan=False)
    plant: Optional[str] = Field(
        default=None,
        validation_alias=AliasChoices("plant", "crop_type", "plant_type"),
    )
    latitude: Optional[float] = Field(default=None, ge=-90, le=90, allow_inf_nan=False)
    longitude: Optional[float] = Field(
        default=None, ge=-180, le=180, allow_inf_nan=False
    )
    submit_for_review: bool = False

    @model_validator(mode="after")
    def validate_coordinate_pair(self):
        if (self.latitude is None) != (self.longitude is None):
            raise ValueError("Latitude and longitude must be provided together")
        return self


class RegisterInput(BaseModel):
    model_config = ConfigDict(extra="forbid")

    username: str = Field(min_length=3, max_length=80)
    email: str = Field(min_length=3, max_length=255)
    password: str = Field(min_length=8, max_length=72)

    @field_validator("username")
    @classmethod
    def normalize_username(cls, username: str) -> str:
        normalized = username.strip().lower()
        if not re.fullmatch(r"[a-z0-9._-]{3,80}", normalized):
            raise ValueError(
                "Username must contain 3 to 80 letters, numbers, dots, "
                "underscores, or hyphens"
            )
        return normalized

    @field_validator("email")
    @classmethod
    def normalize_email(cls, email: str) -> str:
        normalized = email.strip().lower()
        if not re.fullmatch(r"[^@\s]+@[^@\s]+\.[^@\s]+", normalized):
            raise ValueError("Enter a valid email address")
        return normalized

    @field_validator("password")
    @classmethod
    def validate_password_bytes(cls, password: str) -> str:
        if len(password.encode("utf-8")) > 72:
            raise ValueError("Password must be at most 72 UTF-8 bytes")
        return password


class UpdateUserRoleInput(BaseModel):
    model_config = ConfigDict(extra="forbid")

    role: Literal["user", "expert", "admin"]


class ReviewScanInput(BaseModel):
    model_config = ConfigDict(extra="forbid")

    status: Literal["approved", "rejected"]
    review_notes: Optional[str] = Field(default=None, max_length=4000)
    rejection_reason: Optional[str] = Field(default=None, max_length=4000)


class IssueReportInput(BaseModel):
    model_config = ConfigDict(extra="forbid")

    category: Literal[
        "Sensor / BLE Error",
        "GPS / Map Issue",
        "Incorrect Soil Rating",
        "App Bug",
    ]
    description: str = Field(min_length=1, max_length=5000)
    scan_id: Optional[int] = Field(default=None, gt=0)

    @field_validator("description")
    @classmethod
    def validate_description(cls, description: str) -> str:
        if not description.strip():
            raise ValueError("Description cannot be blank")
        return description.strip()


class ResolveIssueInput(BaseModel):
    model_config = ConfigDict(extra="forbid")

    resolution_notes: str = Field(min_length=1, max_length=4000)

    @field_validator("resolution_notes")
    @classmethod
    def validate_resolution_notes(cls, notes: str) -> str:
        if not notes.strip():
            raise ValueError("Resolution notes cannot be blank")
        return notes.strip()


class AdminScanOverrideInput(BaseModel):
    model_config = ConfigDict(extra="forbid")

    ph: Optional[float] = Field(default=None, ge=0, le=14, allow_inf_nan=False)
    ec: Optional[float] = Field(default=None, ge=0, le=20, allow_inf_nan=False)
    moisture: Optional[float] = Field(default=None, ge=0, le=100, allow_inf_nan=False)
    temperature: Optional[float] = Field(
        default=None, ge=-10, le=60, allow_inf_nan=False
    )
    latitude: Optional[float] = Field(default=None, ge=-90, le=90, allow_inf_nan=False)
    longitude: Optional[float] = Field(
        default=None, ge=-180, le=180, allow_inf_nan=False
    )
    submission_status: Optional[
        Literal["personal_only", "pending_review", "approved", "rejected"]
    ] = None
    review_notes: Optional[str] = Field(default=None, max_length=4000)


class SubmitScanForReviewInput(BaseModel):
    model_config = ConfigDict(extra="forbid")

    latitude: Optional[float] = Field(default=None, ge=-90, le=90, allow_inf_nan=False)
    longitude: Optional[float] = Field(
        default=None, ge=-180, le=180, allow_inf_nan=False
    )

    @model_validator(mode="after")
    def validate_coordinate_pair(self):
        if (self.latitude is None) != (self.longitude is None):
            raise ValueError("Latitude and longitude must be provided together")
        return self


class LoginInput(BaseModel):
    model_config = ConfigDict(extra="forbid")

    username: str = Field(min_length=1, max_length=255)
    password: str = Field(min_length=1, max_length=72)

    @field_validator("password")
    @classmethod
    def validate_password_bytes(cls, password: str) -> str:
        if len(password.encode("utf-8")) > 72:
            raise ValueError("Password must be at most 72 UTF-8 bytes")
        return password


class SurveyResponseInput(BaseModel):
    model_config = ConfigDict(extra="forbid")

    scan_flow_ease: int = Field(ge=1, le=5)
    ranking_clarity: int = Field(ge=1, le=5)
    map_usability: int = Field(ge=1, le=5)
    decision_usefulness: int = Field(ge=1, le=5)
    overall_satisfaction: int = Field(ge=1, le=5)
    comment: Optional[str] = Field(default=None, max_length=1000)

    @field_validator("comment")
    @classmethod
    def normalize_comment(cls, comment: Optional[str]) -> Optional[str]:
        if comment is None:
            return None
        normalized = comment.strip()
        return normalized or None


class SurveySettingsInput(BaseModel):
    model_config = ConfigDict(extra="forbid")

    accept_new_survey_responses: bool


def get_jwt_secret() -> str:
    secret = os.getenv("JWT_SECRET_KEY")
    if not secret:
        raise RuntimeError("JWT_SECRET_KEY must be set in backend/.env")
    if len(secret.encode("utf-8")) < 32:
        raise RuntimeError("JWT_SECRET_KEY must contain at least 32 UTF-8 bytes")
    return secret


def user_response(user: User) -> dict:
    return {
        "id": user.id,
        "username": user.username,
        "email": user.email,
        "role": user.role,
        "created_at": user.created_at,
    }


def scan_response(scan: SoilScan) -> dict:
    result = scan.result or {}
    overall_score = result.get(
        "overall_score",
        result.get("general_rating_percent", result.get("rating_percent")),
    )
    overall_grade = result.get(
        "overall_grade", result.get("general_grade", result.get("grade"))
    )
    crop = resolve_crop(scan.plant or scan.crop_type)
    return {
        "id": scan.id,
        "user_id": scan.user_id,
        "ph": scan.ph,
        "moisture": scan.moisture,
        "ec": scan.ec,
        "temperature": scan.temperature,
        "plant": scan.plant,
        "crop_type": scan.crop_type
        or (crop.id if crop else ("soil_only" if not scan.plant else scan.plant)),
        "plant_category": scan.plant_category
        or (crop.plant_category if crop else None)
        or result.get("plant_category", result.get("category_used")),
        "overall_score": overall_score,
        "overall_grade": overall_grade,
        "latitude": scan.latitude,
        "longitude": scan.longitude,
        "submission_status": scan.submission_status,
        "reviewed_by": scan.reviewed_by,
        "reviewed_at": scan.reviewed_at,
        "review_notes": scan.review_notes,
        "crop_ratings": scan.crop_ratings or {},
        "result": result,
        "created_at": scan.created_at,
    }


def create_notification(
    db: Session,
    *,
    user_id: int,
    event_type: str,
    title: str,
    message: str,
    action_route: Optional[str] = None,
    reference_id: Optional[int] = None,
) -> Notification:
    notification = Notification(
        user_id=user_id,
        event_type=event_type,
        title=title,
        message=message,
        action_route=action_route,
        reference_id=reference_id,
    )
    db.add(notification)
    return notification


def notification_response(notification: Notification) -> dict:
    return {
        "id": notification.id,
        "event_type": notification.event_type,
        "title": notification.title,
        "message": notification.message,
        "action_route": notification.action_route,
        "reference_id": notification.reference_id,
        "is_read": notification.is_read,
        "created_at": notification.created_at,
    }


def issue_response(issue: IssueReport) -> dict:
    scan = issue.scan
    return {
        "id": issue.id,
        "reporter_id": issue.reporter_id,
        "reporter": {
            "id": issue.reporter.id,
            "username": issue.reporter.username,
            "email": issue.reporter.email,
        },
        "scan_id": issue.scan_id,
        "scan": (
            {
                "id": scan.id,
                "ph": scan.ph,
                "ec": scan.ec,
                "moisture": scan.moisture,
                "temperature": scan.temperature,
                "latitude": scan.latitude,
                "longitude": scan.longitude,
                "submission_status": scan.submission_status,
                "created_at": scan.created_at,
            }
            if scan
            else None
        ),
        "category": issue.category,
        "description": issue.description,
        "status": issue.status,
        "resolution_notes": issue.resolution_notes,
        "resolved_by": issue.resolved_by,
        "resolved_by_username": issue.resolver.username if issue.resolver else None,
        "created_at": issue.created_at,
        "resolved_at": issue.resolved_at,
    }


def _wants_paginated_response(
    request: Request, filters: tuple[Optional[str], ...] = ()
) -> bool:
    return (
        "page" in request.query_params
        or "page_size" in request.query_params
        or any(value is not None for value in filters)
    )


def _paginate_query(
    db: Session,
    query,
    count_query,
    *,
    page: int,
    page_size: int,
) -> tuple[list, dict]:
    total = int(db.scalar(count_query) or 0)
    total_pages = (total + page_size - 1) // page_size
    current_page = min(page, max(total_pages, 1))
    items = db.scalars(
        query.offset((current_page - 1) * page_size).limit(page_size)
    ).all()
    return items, {
        "total": total,
        "page": current_page,
        "page_size": page_size,
        "total_pages": total_pages,
        "has_next": current_page < total_pages,
        "has_prev": current_page > 1,
    }


def recalculate_scan_result(scan: SoilScan) -> None:
    data = SoilInput(
        ph=scan.ph,
        moisture=scan.moisture,
        ec=scan.ec,
        temperature=scan.temperature,
        plant=scan.plant,
    )
    category_scores = _predict_category_scores(
        scan.ph,
        scan.ec,
        scan.moisture,
        scan.temperature,
        ("cereal", "legume", "vegetable"),
    )
    scan.crop_ratings = _build_crop_ratings(
        scan.ph, scan.ec, scan.moisture, scan.temperature, category_scores
    )
    general_score = general_soil_score(
        scan.ph, scan.ec, scan.moisture, scan.temperature
    )
    crop = resolve_crop(scan.crop_type or scan.plant)
    category = (
        scan.plant_category
        or (crop.plant_category if crop else None)
        or (CROP_TO_CATEGORY.get(scan.plant.casefold()) if scan.plant else None)
    )
    is_soil_only = (scan.crop_type or "").casefold() == "soil_only" or (
        scan.plant or ""
    ).casefold() == "soil_only"
    stored_crop_type = scan.crop_type
    if is_soil_only:
        stored_crop_type = "soil_only"
    elif crop is not None:
        stored_crop_type = crop.id
    elif scan.plant:
        stored_crop_type = scan.crop_type or re.sub(
            r"[^a-z0-9]+", "_", scan.plant.casefold()
        ).strip("_")
    scan.crop_type = stored_crop_type
    scan.plant_category = None if is_soil_only else category
    if crop is not None and not is_soil_only:
        score = scan.crop_ratings[crop.id]["score"]
        grade = scan.crop_ratings[crop.id]["grade"]
    else:
        score = category_scores.get(category, general_score)
        grade = score_to_grade(score)
    general_grade = score_to_grade(general_score)
    result = dict(scan.result)
    result.update(
        {
            "rating_percent": score,
            "grade": grade,
            "overall_score": general_score,
            "overall_grade": general_grade,
            "general_rating_percent": general_score,
            "general_grade": general_grade,
            "crop_type": stored_crop_type,
            "plant_category": None if is_soil_only else category,
            "suitability_reason": (
                scan.crop_ratings[crop.id]["summary"]
                if crop is not None and not is_soil_only
                else None
            ),
            "status": (
                "Optimal" if score >= 75 else ("Moderate" if score >= 50 else "Poor")
            ),
            "remediation_tip": build_remediation_tip(data),
        }
    )
    if is_soil_only or result.get("mode") == "general":
        result["rating_percent"] = general_score
        result["grade"] = general_grade
        result["status"] = (
            "Optimal"
            if general_score >= 75
            else ("Moderate" if general_score >= 50 else "Poor")
        )
        result["best_suited_for"] = max(category_scores, key=category_scores.get)
        result["breakdown"] = category_scores
    scan.result = result


def create_access_token(user: User) -> str:
    secret = get_jwt_secret()
    expires_minutes = int(os.getenv("ACCESS_TOKEN_EXPIRE_MINUTES", "60"))
    now = datetime.now(timezone.utc)
    return jwt.encode(
        {
            "sub": str(user.id),
            "iat": now,
            "exp": now + timedelta(minutes=expires_minutes),
        },
        secret,
        algorithm="HS256",
    )


def get_optional_current_user(
    credentials: Optional[HTTPAuthorizationCredentials] = Depends(bearer_scheme),
    db: Session = Depends(get_db),
) -> Optional[User]:
    if credentials is None:
        return None

    token = credentials.credentials
    unauthorized = HTTPException(
        status_code=status.HTTP_401_UNAUTHORIZED,
        detail="Invalid or expired authentication token",
        headers={"WWW-Authenticate": "Bearer"},
    )
    try:
        payload = jwt.decode(token, get_jwt_secret(), algorithms=["HS256"])
        subject = payload.get("sub")
        if not isinstance(subject, str):
            raise unauthorized
        user_id = int(subject)
    except (jwt.InvalidTokenError, ValueError, RuntimeError) as exc:
        if isinstance(exc, RuntimeError):
            raise
        raise unauthorized from exc

    user = db.get(User, user_id)
    if user is None:
        raise unauthorized
    return user


def get_current_user(
    user: Optional[User] = Depends(get_optional_current_user),
) -> User:
    if user is None:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Authentication required",
            headers={"WWW-Authenticate": "Bearer"},
        )
    return user


def get_admin_user(user: User = Depends(get_current_user)) -> User:
    if user.role != "admin":
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Admin role required",
        )
    return user


def get_expert_user(user: User = Depends(get_current_user)) -> User:
    if user.role not in {"expert", "admin"}:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Expert or admin role required",
        )
    return user


def seed_default_admin() -> None:
    username = os.getenv("DEFAULT_ADMIN_USERNAME", "").strip().lower()
    email = os.getenv("DEFAULT_ADMIN_EMAIL", "").strip().lower()
    password = os.getenv("DEFAULT_ADMIN_PASSWORD")
    if not username or not email or not password:
        raise RuntimeError(
            "DEFAULT_ADMIN_USERNAME, DEFAULT_ADMIN_EMAIL, and "
            "DEFAULT_ADMIN_PASSWORD must be set in backend/.env"
        )
    if len(password) < 8 or len(password.encode("utf-8")) > 72:
        raise RuntimeError(
            "DEFAULT_ADMIN_PASSWORD must be 8 or more characters and at most "
            "72 UTF-8 bytes"
        )

    with SessionLocal() as db:
        existing = db.scalar(
            select(User).where(or_(User.username == username, User.email == email))
        )
        if existing:
            if (
                existing.username != username
                or existing.email != email
                or existing.role != "admin"
            ):
                raise RuntimeError(
                    "Default admin credentials conflict with an existing user"
                )
            return

        db.add(
            User(
                username=username,
                email=email,
                password_hash=password_context.hash(password),
                role="admin",
            )
        )
        db.commit()


@app.post("/auth/register", status_code=status.HTTP_201_CREATED)
def register(data: RegisterInput, db: Session = Depends(get_db)):
    username = data.username.strip().lower()
    email = data.email.strip().lower()
    if not username or not email or "@" not in email:
        raise HTTPException(
            status_code=422, detail="A valid username and email are required"
        )

    user = User(
        username=username,
        email=email,
        password_hash=password_context.hash(data.password),
        role="user",
        registration_order=allocate_registration_order(db),
    )
    db.add(user)
    try:
        db.flush()
        write_audit_log(
            db,
            actor=user,
            action="USER_REGISTERED",
            target_type="user",
            target_id=user.id,
            details={"username": user.username},
        )
        db.commit()
        db.refresh(user)
    except IntegrityError as exc:
        db.rollback()
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="Username or email is already registered",
        ) from exc
    return user_response(user)


@app.post("/auth/login")
def login(data: LoginInput, db: Session = Depends(get_db)):
    identity = data.username.strip().lower()
    user = db.scalar(
        select(User).where(or_(User.username == identity, User.email == identity))
    )
    if user is None or not password_context.verify(data.password, user.password_hash):
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Incorrect username/email or password",
            headers={"WWW-Authenticate": "Bearer"},
        )
    write_audit_log(
        db,
        actor=user,
        action="USER_LOGIN",
        target_type="user",
        target_id=user.id,
    )
    db.commit()
    return {
        "access_token": create_access_token(user),
        "token_type": "bearer",
        "user": user_response(user),
    }


@app.get("/auth/me")
def get_me(user: User = Depends(get_current_user)):
    return user_response(user)


@app.get("/survey/status")
def get_survey_status(
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
):
    result = survey_status_response(db, user)
    db.commit()
    return result


@app.post("/survey/dismiss")
def dismiss_survey(
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
):
    invitation = db.scalar(
        select(SurveyInvitation)
        .where(SurveyInvitation.user_id == user.id)
        .with_for_update()
    )
    if invitation is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="No feedback survey invitation is available",
        )
    if invitation.status == "submitted":
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="This feedback survey has already been submitted",
        )
    invitation.status = "dismissed"
    db.commit()
    return {"dismissed": True}


@app.post("/survey/responses", status_code=status.HTTP_201_CREATED)
def submit_survey_response(
    data: SurveyResponseInput,
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
):
    invitation = db.scalar(
        select(SurveyInvitation)
        .where(SurveyInvitation.user_id == user.id)
        .with_for_update()
    )
    if invitation is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="No feedback survey invitation is available",
        )
    if invitation.status != "pending":
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="This feedback survey is no longer available",
        )

    response = SurveyResponse(
        invitation_id=invitation.id,
        user_id=user.id,
        scan_id=invitation.scan_id,
        **data.model_dump(),
    )
    invitation.status = "submitted"
    db.add(response)
    db.flush()
    write_audit_log(
        db,
        actor=user,
        action="SURVEY_RESPONSE_SUBMITTED",
        target_type="survey_response",
        target_id=response.id,
        details={"scan_id": invitation.scan_id},
    )
    db.commit()
    return {"submitted": True}


@app.get("/notifications")
def get_notifications(
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
):
    notifications = db.scalars(
        select(Notification)
        .where(Notification.user_id == user.id)
        .order_by(Notification.created_at.desc(), Notification.id.desc())
    ).all()
    unread_count = db.scalar(
        select(func.count(Notification.id)).where(
            Notification.user_id == user.id,
            Notification.is_read.is_(False),
        )
    )
    return {
        "notifications": [
            notification_response(notification) for notification in notifications
        ],
        "unread_count": unread_count or 0,
    }


@app.patch("/notifications/read-all")
def read_all_notifications(
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
):
    unread_notifications = db.scalars(
        select(Notification).where(
            Notification.user_id == user.id,
            Notification.is_read.is_(False),
        )
    ).all()
    for notification in unread_notifications:
        notification.is_read = True
    db.commit()
    return {"updated_count": len(unread_notifications)}


@app.patch("/notifications/{notification_id}/read")
def read_notification(
    notification_id: int,
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
):
    notification = db.get(Notification, notification_id)
    if notification is None or notification.user_id != user.id:
        raise HTTPException(status_code=404, detail="Notification not found")
    notification.is_read = True
    db.commit()
    db.refresh(notification)
    return notification_response(notification)


@app.post("/issues", status_code=status.HTTP_201_CREATED)
def create_issue_report(
    data: IssueReportInput,
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
):
    if data.scan_id is not None and db.get(SoilScan, data.scan_id) is None:
        raise HTTPException(status_code=404, detail="Scan not found")

    issue = IssueReport(
        reporter_id=user.id,
        scan_id=data.scan_id,
        category=data.category,
        description=data.description,
    )
    db.add(issue)
    db.flush()

    recipients = db.scalars(
        select(User).where(User.role.in_(("expert", "admin")))
    ).all()
    for recipient in recipients:
        create_notification(
            db,
            user_id=recipient.id,
            event_type="ISSUE_REPORTED",
            title="New issue reported",
            message=(
                f"User {user.username} has submitted an error entry for "
                "administrators to look into. Do you want to open the issue logs "
                "to resolve?"
            ),
            action_route="/admin/issues",
            reference_id=issue.id,
        )

    write_audit_log(
        db,
        actor=user,
        action="ISSUE_REPORTED",
        target_type="issue_report",
        target_id=issue.id,
        details={
            "category": issue.category,
            "scan_id": issue.scan_id,
            "notified_user_count": len(recipients),
        },
    )
    db.commit()
    db.refresh(issue)
    return issue_response(issue)


@app.get("/issues")
def get_issue_reports(
    request: Request,
    page: int = Query(default=1, ge=1),
    page_size: int = Query(default=15, ge=1, le=100),
    search: Optional[str] = Query(default=None, min_length=1, max_length=100),
    status_filter: Optional[Literal["open", "resolved"]] = Query(
        default=None, alias="status"
    ),
    category: Optional[str] = Query(default=None, min_length=1, max_length=80),
    db: Session = Depends(get_db),
    _: User = Depends(get_expert_user),
):
    query = (
        select(IssueReport)
        .join(User, User.id == IssueReport.reporter_id)
        .options(
            selectinload(IssueReport.reporter),
            selectinload(IssueReport.scan),
            selectinload(IssueReport.resolver),
        )
    )
    count_query = select(func.count(IssueReport.id)).join(
        User, User.id == IssueReport.reporter_id
    )
    filters = []
    if status_filter is not None:
        filters.append(IssueReport.status == status_filter)
    if category is not None:
        filters.append(IssueReport.category == category)
    search_term = search.strip() if search else ""
    if search_term:
        pattern = f"%{search_term}%"
        filters.append(
            or_(
                IssueReport.category.ilike(pattern),
                IssueReport.description.ilike(pattern),
                User.username.ilike(pattern),
                User.email.ilike(pattern),
            )
        )
    if filters:
        query = query.where(*filters)
        count_query = count_query.where(*filters)
    ordered_query = query.order_by(IssueReport.created_at.desc(), IssueReport.id.desc())
    if _wants_paginated_response(
        request, (search_term or None, status_filter, category)
    ):
        issues, metadata = _paginate_query(
            db, ordered_query, count_query, page=page, page_size=page_size
        )
        return {**metadata, "items": [issue_response(issue) for issue in issues]}
    issues = db.scalars(ordered_query).all()
    return [issue_response(issue) for issue in issues]


@app.patch("/issues/{issue_id}/resolve")
def resolve_issue_report(
    issue_id: int,
    data: ResolveIssueInput,
    db: Session = Depends(get_db),
    resolver: User = Depends(get_expert_user),
):
    issue = db.get(IssueReport, issue_id)
    if issue is None:
        raise HTTPException(status_code=404, detail="Issue report not found")
    if issue.status == "resolved":
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="Issue report is already resolved",
        )

    issue.status = "resolved"
    issue.resolution_notes = data.resolution_notes
    issue.resolved_by = resolver.id
    issue.resolved_at = datetime.now(timezone.utc)
    create_notification(
        db,
        user_id=issue.reporter_id,
        event_type="ISSUE_RESOLVED",
        title="Issue report resolved",
        message=f"Your reported issue has been resolved: {data.resolution_notes}",
        reference_id=issue.id,
    )
    write_audit_log(
        db,
        actor=resolver,
        action="ISSUE_RESOLVED",
        target_type="issue_report",
        target_id=issue.id,
        details={"resolution_notes": issue.resolution_notes},
    )
    db.commit()
    db.refresh(issue)
    return issue_response(issue)


def predict_for_category(data: SoilInput, category: str) -> float:
    return _predict_sensor_values(
        data.ph, data.ec, data.moisture, data.temperature, category
    )


def _predict_sensor_values(
    ph: float, ec: float, moisture: float, temperature: float, category: str
) -> float:
    return _predict_category_scores(ph, ec, moisture, temperature, (category,))[
        category
    ]


def _predict_category_scores(
    ph: float,
    ec: float,
    moisture: float,
    temperature: float,
    categories: tuple[str, ...],
) -> dict[str, float]:
    rows = pd.DataFrame(
        [
            {
                "soil_ph": ph,
                "soil_moisture_pct": moisture,
                "salinity_ec": ec,
                "soil_temp_c": temperature,
                "plant_category_cereal": 1 if category == "cereal" else 0,
                "plant_category_legume": 1 if category == "legume" else 0,
                "plant_category_vegetable": (1 if category == "vegetable" else 0),
            }
            for category in categories
        ]
    )[feature_columns]
    predictions = model.predict(rows)
    return {
        category: round(
            max(0.0, min(1.0, float(prediction))) * 100,
            1,
        )
        for category, prediction in zip(categories, predictions)
    }


def evaluate_crop_suitability(
    ph: float, ec: float, moisture: float, temperature: float, crop_id: str
) -> dict:
    crop = resolve_crop(crop_id)
    if crop is None:
        raise ValueError(f"Unknown crop identifier: {crop_id}")
    model_score = _predict_sensor_values(
        ph, ec, moisture, temperature, crop.plant_category
    )
    score = _score_crop_conditions(ph, ec, moisture, temperature, crop, model_score)
    return {
        "score": score,
        "grade": crop_suitability_grade(score),
        "reason": crop_suitability_reason(ph, ec, moisture, temperature, crop),
    }


_WET_TOLERANT_CROP_IDS = {"palay", "kangkong"}
_SALINITY_SENSITIVE_CROP_IDS = {
    crop.id for crop in CROP_CATALOG
} - _WET_TOLERANT_CROP_IDS


def _score_crop_conditions(
    ph: float,
    ec: float,
    moisture: float,
    temperature: float,
    crop: Crop,
    model_score: float,
) -> float:
    environment_score = crop_environment_score(ph, ec, moisture, temperature, crop)
    score = model_score * 0.30 + environment_score * 0.70
    # Cap severe drought, waterlogging, and salinity so stress is visible.
    if crop.id in _WET_TOLERANT_CROP_IDS and moisture < 25:
        score = min(score, 44.9)
    elif crop.id not in _WET_TOLERANT_CROP_IDS and moisture > 55:
        score = min(score, 44.9)
    if ec > 2.0 and crop.id in _SALINITY_SENSITIVE_CROP_IDS:
        score = min(score, 44.9)
    return round(max(0.0, min(100.0, score)), 1)


def _build_crop_ratings(
    ph: float,
    ec: float,
    moisture: float,
    temperature: float,
    category_scores: dict[str, float],
) -> dict[str, dict]:
    ratings = {}
    for crop in CROP_CATALOG:
        score = _score_crop_conditions(
            ph,
            ec,
            moisture,
            temperature,
            crop,
            category_scores[crop.plant_category],
        )
        ratings[crop.id] = {
            "name": crop.name,
            "score": score,
            "grade": crop_suitability_grade(score),
            "plant_category": crop.plant_category,
            "summary": crop_suitability_reason(ph, ec, moisture, temperature, crop),
        }
    return ratings


def build_crop_ratings(
    ph: float, ec: float, moisture: float, temperature: float
) -> dict[str, dict]:
    category_scores = _predict_category_scores(
        ph,
        ec,
        moisture,
        temperature,
        ("cereal", "legume", "vegetable"),
    )
    return _build_crop_ratings(ph, ec, moisture, temperature, category_scores)


def ensure_scan_crop_ratings(scan: SoilScan) -> bool:
    required_crop_ids = {crop.id for crop in CROP_CATALOG}
    if isinstance(scan.crop_ratings, dict) and required_crop_ids.issubset(
        scan.crop_ratings
    ):
        return False
    scan.crop_ratings = build_crop_ratings(
        scan.ph, scan.ec, scan.moisture, scan.temperature
    )
    return True


def backfill_scan_crop_ratings(db: Session) -> int:
    missing_scans = db.scalars(
        select(SoilScan).where(SoilScan.crop_ratings.is_(None))
    ).yield_per(100)
    count = 0
    for scan in missing_scans:
        ensure_scan_crop_ratings(scan)
        count += 1
    if count:
        db.commit()
    return count


def build_remediation_tip(data: SoilInput) -> str:
    tips = []

    if data.ph < 5.5:
        tips.append("Soil is acidic; consider agricultural lime and re-test pH.")
    elif data.ph > 7.5:
        tips.append("Soil is alkaline; organic matter or compost can help buffer pH.")

    if data.moisture < 30:
        tips.append("Moisture is low; consider irrigation or mulching to retain water.")
    elif data.moisture > 80:
        tips.append("Moisture is very high; check drainage to avoid waterlogging.")

    if data.ec > 2.0:
        tips.append("Salinity (EC) is elevated; leaching with clean water may help.")

    if data.temperature > 35:
        tips.append(
            "Soil temperature is high; surface mulch can help cool the root zone."
        )
    elif data.temperature < 15:
        tips.append("Soil temperature is cool; germination or growth may slow down.")

    if not tips:
        return "Sensor readings look balanced within general ranges; maintain regular monitoring."

    return " ".join(tips)


@app.post("/rate-soil")
def rate_soil(
    data: SoilInput,
    db: Session = Depends(get_db),
    user: Optional[User] = Depends(get_optional_current_user),
):
    if data.submit_for_review and (data.latitude is None or data.longitude is None):
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            detail="Latitude and longitude are required to submit for review",
        )

    requested_plant = data.plant.strip() if data.plant else ""
    is_soil_only = not requested_plant or requested_plant.casefold() == "soil_only"
    crop = resolve_crop(None if is_soil_only else requested_plant)
    category = (
        crop.plant_category
        if crop is not None
        else CROP_TO_CATEGORY.get(requested_plant.casefold())
    )
    if not is_soil_only and category is None:
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            detail=(
                f"Unknown crop '{requested_plant}'. Choose a crop from GET /crops "
                "or a previously supported crop name."
            ),
        )

    category_scores = _predict_category_scores(
        data.ph,
        data.ec,
        data.moisture,
        data.temperature,
        ("cereal", "legume", "vegetable"),
    )
    crop_ratings = _build_crop_ratings(
        data.ph, data.ec, data.moisture, data.temperature, category_scores
    )
    general_score = general_soil_score(
        data.ph, data.ec, data.moisture, data.temperature
    )
    general_grade = score_to_grade(general_score)
    tip = build_remediation_tip(data)

    if not is_soil_only:
        score_data = (
            crop_ratings[crop.id]
            if crop is not None
            else {
                "score": category_scores[category],
                "grade": score_to_grade(category_scores[category]),
            }
        )
        crop_type = crop.id if crop is not None else requested_plant.casefold()
        result = {
            "mode": "plant_specific",
            "plant": requested_plant,
            "crop_type": crop_type,
            "category_used": category,
            "plant_category": category,
            "rating_percent": score_data["score"],
            "grade": score_data["grade"],
            "overall_score": general_score,
            "overall_grade": general_grade,
            "general_rating_percent": general_score,
            "general_grade": general_grade,
            **({"suitability_reason": score_data["summary"]} if crop else {}),
            "status": (
                "Optimal"
                if score_data["score"] >= 75
                else ("Moderate" if score_data["score"] >= 50 else "Poor")
            ),
            "remediation_tip": tip,
        }
    else:
        best_category = max(category_scores, key=category_scores.get)
        result = {
            "mode": "general",
            "crop_type": "soil_only",
            "plant_category": None,
            "rating_percent": general_score,
            "grade": general_grade,
            "overall_score": general_score,
            "overall_grade": general_grade,
            "general_rating_percent": general_score,
            "general_grade": general_grade,
            "best_suited_for": best_category,
            "breakdown": category_scores,
            "status": (
                "Optimal"
                if general_score >= 75
                else ("Moderate" if general_score >= 50 else "Poor")
            ),
            "remediation_tip": tip,
        }

    scan = SoilScan(
        user_id=user.id if user else None,
        ph=data.ph,
        moisture=data.moisture,
        ec=data.ec,
        temperature=data.temperature,
        plant=requested_plant if not is_soil_only else None,
        crop_type=result["crop_type"],
        plant_category=category if not is_soil_only else None,
        crop_ratings=crop_ratings,
        latitude=data.latitude,
        longitude=data.longitude,
        location=(
            WKTElement(f"POINT({data.longitude} {data.latitude})", srid=4326)
            if data.latitude is not None and data.longitude is not None
            else None
        ),
        submission_status=(
            "pending_review" if data.submit_for_review else "personal_only"
        ),
        result=result,
    )
    db.add(scan)
    db.flush()
    write_audit_log(
        db,
        actor=user,
        action="SCAN_CREATED",
        target_type="soil_scan",
        target_id=scan.id,
        details={
            "submission_status": scan.submission_status,
            "ph": scan.ph,
            "ec": scan.ec,
            "moisture": scan.moisture,
            "temperature": scan.temperature,
            "plant": scan.plant,
            "crop_type": scan.crop_type,
            "plant_category": scan.plant_category,
            "latitude": scan.latitude,
            "longitude": scan.longitude,
        },
    )
    if data.submit_for_review:
        write_audit_log(
            db,
            actor=user,
            action="SCAN_SUBMITTED_FOR_REVIEW",
            target_type="soil_scan",
            target_id=scan.id,
            details={"submission_status": scan.submission_status},
        )
    invitation = ensure_first_scan_invitation(db, user) if user is not None else None
    db.commit()
    db.refresh(scan)
    return {
        **result,
        "scan_id": scan.id,
        "crop_ratings": crop_ratings,
        "survey_invitation_available": (
            invitation is not None and invitation.status == "pending"
        ),
    }


@app.get("/scans")
def get_scans(
    request: Request,
    scope: str = Query(default="mine", pattern="^(mine|all)$"),
    page: int = Query(default=1, ge=1),
    page_size: int = Query(default=10, ge=1, le=100),
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
):
    if scope == "all" and user.role != "admin":
        raise HTTPException(status_code=403, detail="Admin role required")
    statement = select(SoilScan).order_by(
        SoilScan.created_at.desc(), SoilScan.id.desc()
    )
    count_query = select(func.count(SoilScan.id))
    if scope != "all":
        statement = statement.where(SoilScan.user_id == user.id)
        count_query = count_query.where(SoilScan.user_id == user.id)
    if _wants_paginated_response(request):
        scans, metadata = _paginate_query(
            db, statement, count_query, page=page, page_size=page_size
        )
        return {**metadata, "items": [scan_response(scan) for scan in scans]}
    return [scan_response(scan) for scan in db.scalars(statement).all()]


def rank_crops_for_scan(scan: SoilScan) -> list[dict]:
    ensure_scan_crop_ratings(scan)
    ranked = []
    for crop in CROP_CATALOG:
        rating = scan.crop_ratings[crop.id]
        ranked.append(
            {
                "crop_id": crop.id,
                "name": crop.name,
                "plant_category": crop.plant_category,
                "suitability_score": rating["score"],
                "grade": rating["grade"],
                "reason": rating["summary"],
            }
        )
    ranked.sort(key=lambda item: -item["suitability_score"])
    return [{**item, "rank": rank} for rank, item in enumerate(ranked, start=1)]


def _is_cabadbaran_heatmap_scan(scan: SoilScan) -> bool:
    if (
        scan.submission_status != "approved"
        or scan.location is None
        or scan.latitude is None
        or scan.longitude is None
        or not -90 <= scan.latitude <= 90
        or not -180 <= scan.longitude <= 180
    ):
        return False
    latitude = math.radians(scan.latitude)
    center_latitude = math.radians(9.1228)
    latitude_delta = latitude - center_latitude
    longitude_delta = math.radians(scan.longitude - 125.5347)
    haversine = (
        math.sin(latitude_delta / 2) ** 2
        + math.cos(latitude)
        * math.cos(center_latitude)
        * math.sin(longitude_delta / 2) ** 2
    )
    distance_meters = 6_371_000 * 2 * math.asin(math.sqrt(haversine))
    return distance_meters <= 25_000


@app.get("/scans/{scan_id}/crop-rankings")
def get_scan_crop_rankings(
    scan_id: int,
    db: Session = Depends(get_db),
    user: Optional[User] = Depends(get_optional_current_user),
):
    scan = db.get(SoilScan, scan_id)
    if scan is None:
        raise HTTPException(status_code=404, detail="Scan not found")
    is_owner_or_admin = user is not None and (
        scan.user_id == user.id or user.role == "admin"
    )
    if not is_owner_or_admin and not _is_cabadbaran_heatmap_scan(scan):
        raise HTTPException(status_code=404, detail="Scan not found")
    ratings_were_missing = ensure_scan_crop_ratings(scan)
    rankings = rank_crops_for_scan(scan)
    if ratings_were_missing:
        db.commit()
    return {
        "scan_id": scan.id,
        "crop_ratings": scan.crop_ratings,
        "rankings": rankings,
    }


@app.patch("/scans/{scan_id}/submit-for-review")
def submit_scan_for_review(
    scan_id: int,
    data: Optional[SubmitScanForReviewInput] = None,
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
):
    scan = db.get(SoilScan, scan_id)
    if scan is None:
        raise HTTPException(status_code=404, detail="Scan not found")
    if scan.user_id != user.id:
        raise HTTPException(status_code=403, detail="Scan belongs to another user")
    if scan.submission_status in {"pending_review", "approved"}:
        raise HTTPException(
            status_code=400,
            detail=f"Scan is already {scan.submission_status.replace('_', ' ')}",
        )

    previous_values = {
        "submission_status": scan.submission_status,
        "latitude": scan.latitude,
        "longitude": scan.longitude,
    }
    has_valid_coordinates = (
        scan.latitude is not None
        and scan.longitude is not None
        and -90 <= scan.latitude <= 90
        and -180 <= scan.longitude <= 180
    )
    if (
        not has_valid_coordinates
        and data is not None
        and data.latitude is not None
        and data.longitude is not None
    ):
        scan.latitude = data.latitude
        scan.longitude = data.longitude
        scan.location = WKTElement(
            f"POINT({data.longitude} {data.latitude})", srid=4326
        )
        has_valid_coordinates = True

    if not has_valid_coordinates:
        raise HTTPException(
            status_code=400,
            detail=(
                "GPS coordinates are required for expert review; provide valid "
                "latitude and longitude."
            ),
        )

    ensure_scan_crop_ratings(scan)
    scan.submission_status = "pending_review"
    write_audit_log(
        db,
        actor=user,
        action="SCAN_SUBMITTED_FOR_REVIEW",
        target_type="soil_scan",
        target_id=scan.id,
        details={
            "before": previous_values,
            "after": {
                "submission_status": scan.submission_status,
                "latitude": scan.latitude,
                "longitude": scan.longitude,
            },
        },
    )
    db.commit()
    db.refresh(scan)
    return scan_response(scan)


@app.delete("/scans/{scan_id}", status_code=status.HTTP_204_NO_CONTENT)
def delete_scan(
    scan_id: int,
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
):
    scan = db.get(SoilScan, scan_id)
    if scan is None or (user.role != "admin" and scan.user_id != user.id):
        raise HTTPException(status_code=404, detail="Scan not found")
    db.delete(scan)
    db.commit()


@app.get("/admin/overview")
def admin_overview(
    db: Session = Depends(get_db),
    _: User = Depends(get_admin_user),
):
    return {
        "total_users": db.scalar(select(func.count(User.id))) or 0,
        "total_scans": db.scalar(select(func.count(SoilScan.id))) or 0,
        "users_by_role": {
            role: count
            for role, count in db.execute(
                select(User.role, func.count(User.id)).group_by(User.role)
            ).all()
        },
    }


@app.get("/admin/survey/analytics")
def admin_survey_analytics(
    db: Session = Depends(get_db),
    _: User = Depends(get_admin_user),
):
    return build_survey_analytics(db)


@app.patch("/admin/survey/settings")
def update_survey_settings(
    data: SurveySettingsInput,
    db: Session = Depends(get_db),
    admin: User = Depends(get_admin_user),
):
    settings = set_survey_acceptance(
        db,
        accepted=data.accept_new_survey_responses,
        admin_id=admin.id,
    )
    write_audit_log(
        db,
        actor=admin,
        action="SURVEY_ACCEPTANCE_CHANGED",
        target_type="survey_settings",
        target_id=settings.id,
        details={"accept_new_survey_responses": (settings.accept_new_survey_responses)},
    )
    db.commit()
    return {
        "survey_active": settings.accept_new_survey_responses,
        "accept_new_survey_responses": settings.accept_new_survey_responses,
    }


@app.get("/admin/users")
def admin_users(
    request: Request,
    page: int = Query(default=1, ge=1),
    page_size: int = Query(default=15, ge=1, le=100),
    search: Optional[str] = Query(default=None, min_length=1, max_length=100),
    role: Optional[Literal["user", "expert", "admin"]] = None,
    db: Session = Depends(get_db),
    _: User = Depends(get_admin_user),
):
    query = select(User)
    count_query = select(func.count(User.id))
    filters = []
    search_term = search.strip() if search else ""
    if search_term:
        pattern = f"%{search_term}%"
        filters.append(or_(User.username.ilike(pattern), User.email.ilike(pattern)))
    if role is not None:
        filters.append(User.role == role)
    if filters:
        query = query.where(*filters)
        count_query = count_query.where(*filters)
    ordered_query = query.order_by(User.created_at.desc(), User.id.desc())
    if _wants_paginated_response(request, (search_term or None, role)):
        users, metadata = _paginate_query(
            db, ordered_query, count_query, page=page, page_size=page_size
        )
        return {**metadata, "items": [user_response(user) for user in users]}
    users = db.scalars(ordered_query).all()
    return [user_response(user) for user in users]


@app.patch(
    "/admin/users/{user_id}/role",
    summary="Update a user's role",
    description=(
        "Admin-only. Assign one of `user`, `expert`, or `admin` to the specified "
        "user. Self-registration cannot assign elevated roles."
    ),
)
def update_user_role(
    user_id: int,
    data: UpdateUserRoleInput,
    db: Session = Depends(get_db),
    admin: User = Depends(get_admin_user),
):
    user = db.get(User, user_id)
    if user is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND, detail="User not found"
        )

    old_role = user.role
    user.role = data.role
    if old_role != user.role:
        write_audit_log(
            db,
            actor=admin,
            action="ROLE_CHANGED",
            target_type="user",
            target_id=user.id,
            details={
                "before": {"role": old_role},
                "after": {"role": user.role},
                "notification_event": (
                    "ROLE_PROMOTED" if user.role == "expert" else None
                ),
            },
        )
    if old_role != "expert" and user.role == "expert":
        create_notification(
            db,
            user_id=user.id,
            event_type="ROLE_PROMOTED",
            title="Expert status granted",
            message="You have been granted Expert status",
            reference_id=user.id,
        )
    db.commit()
    db.refresh(user)
    return user_response(user)


@app.get("/admin/scans")
def admin_scans(
    request: Request,
    page: int = Query(default=1, ge=1),
    page_size: int = Query(default=15, ge=1, le=100),
    search: Optional[str] = Query(default=None, min_length=1, max_length=100),
    status_filter: Optional[
        Literal["personal_only", "pending_review", "approved", "rejected"]
    ] = Query(default=None, alias="status"),
    db: Session = Depends(get_db),
    _: User = Depends(get_admin_user),
):
    query = (
        select(SoilScan)
        .outerjoin(User, SoilScan.user_id == User.id)
        .options(selectinload(SoilScan.user), selectinload(SoilScan.reviewer))
    )
    count_query = select(func.count(SoilScan.id)).outerjoin(
        User, SoilScan.user_id == User.id
    )
    filters = []
    search_term = search.strip() if search else ""
    if search_term:
        pattern = f"%{search_term}%"
        filters.append(
            or_(
                SoilScan.plant.ilike(pattern),
                SoilScan.crop_type.ilike(pattern),
                User.username.ilike(pattern),
                User.email.ilike(pattern),
            )
        )
    if status_filter is not None:
        filters.append(SoilScan.submission_status == status_filter)
    if filters:
        query = query.where(*filters)
        count_query = count_query.where(*filters)
    ordered_query = query.order_by(SoilScan.created_at.desc(), SoilScan.id.desc())

    def serialize(scans: list[SoilScan]) -> list[dict]:
        return [
            {
                **scan_response(scan),
                "submitter_username": scan.user.username if scan.user else None,
                "submitter_email": scan.user.email if scan.user else None,
                "reviewer_username": (
                    scan.reviewer.username if scan.reviewer else None
                ),
                "reviewer_email": (scan.reviewer.email if scan.reviewer else None),
            }
            for scan in scans
        ]

    if _wants_paginated_response(request, (search_term or None, status_filter)):
        scans, metadata = _paginate_query(
            db, ordered_query, count_query, page=page, page_size=page_size
        )
        return {**metadata, "items": serialize(scans)}
    return serialize(db.scalars(ordered_query).all())


@app.get("/admin/audit-logs")
def admin_audit_logs(
    request: Request,
    page: int = Query(default=1, ge=1),
    page_size: int = Query(default=15, ge=1, le=100),
    search: Optional[str] = Query(default=None, min_length=1, max_length=100),
    action: Optional[str] = Query(default=None, min_length=1, max_length=80),
    limit: int = Query(default=100, ge=1, le=1000),
    db: Session = Depends(get_db),
    _: User = Depends(get_admin_user),
):
    query = select(AuditLog)
    count_query = select(func.count(AuditLog.id))
    filters = []
    search_term = search.strip() if search else ""
    action_term = action.strip() if action else ""
    if search_term:
        pattern = f"%{search_term}%"
        filters.append(
            or_(
                AuditLog.actor_email.ilike(pattern),
                AuditLog.action.ilike(pattern),
                AuditLog.target_type.ilike(pattern),
                AuditLog.details.ilike(pattern),
            )
        )
    if action_term:
        filters.append(AuditLog.action == action_term)
    if filters:
        query = query.where(*filters)
        count_query = count_query.where(*filters)
    ordered_query = query.order_by(AuditLog.created_at.desc(), AuditLog.id.desc())

    def serialize(logs: list[AuditLog]) -> list[dict]:
        return [
            {
                "id": entry.id,
                "actor_id": entry.actor_id,
                "actor_email": entry.actor_email,
                "actor_role": entry.actor_role,
                "action": entry.action,
                "target_type": entry.target_type,
                "target_id": entry.target_id,
                "details": entry.details,
                "created_at": entry.created_at,
            }
            for entry in logs
        ]

    if _wants_paginated_response(request, (search_term or None, action_term or None)):
        logs, metadata = _paginate_query(
            db, ordered_query, count_query, page=page, page_size=page_size
        )
        return {**metadata, "items": serialize(logs)}
    logs = db.scalars(ordered_query.limit(limit)).all()
    return serialize(logs)


@app.patch("/admin/scans/{scan_id}/override")
def admin_override_scan(
    scan_id: int,
    data: AdminScanOverrideInput,
    db: Session = Depends(get_db),
    admin: User = Depends(get_admin_user),
):
    if not data.model_fields_set:
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            detail="At least one scan field must be provided",
        )

    scan = db.get(SoilScan, scan_id)
    if scan is None:
        raise HTTPException(status_code=404, detail="Scan not found")

    provided_values = data.model_dump(exclude_unset=True)
    for field in ("ph", "ec", "moisture", "temperature"):
        if field in provided_values and provided_values[field] is None:
            raise HTTPException(
                status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
                detail=f"{field} cannot be null",
            )
    if (
        "submission_status" in provided_values
        and provided_values["submission_status"] is None
    ):
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            detail="submission_status cannot be null",
        )
    latitude = provided_values.get("latitude", scan.latitude)
    longitude = provided_values.get("longitude", scan.longitude)
    if (latitude is None) != (longitude is None):
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            detail="Latitude and longitude must be set or cleared together",
        )

    before = {field: getattr(scan, field) for field in provided_values}
    before_result = dict(scan.result)
    for field, value in provided_values.items():
        setattr(scan, field, value)

    if {"latitude", "longitude"}.intersection(provided_values):
        scan.location = (
            WKTElement(f"POINT({scan.longitude} {scan.latitude})", srid=4326)
            if scan.latitude is not None and scan.longitude is not None
            else None
        )

    changed_readings = {"ph", "ec", "moisture", "temperature"}.intersection(
        provided_values
    )
    if changed_readings:
        recalculate_scan_result(scan)

    after = {field: getattr(scan, field) for field in provided_values}
    write_audit_log(
        db,
        actor=admin,
        action="ADMIN_SCAN_OVERRIDE",
        target_type="soil_scan",
        target_id=scan.id,
        details={
            "before": {**before, "result": before_result},
            "after": {**after, "result": scan.result},
        },
    )
    db.commit()
    db.refresh(scan)
    return scan_response(scan)


@app.get("/expert/scans/pending")
def pending_expert_scans(
    request: Request,
    page: int = Query(default=1, ge=1),
    page_size: int = Query(default=15, ge=1, le=100),
    search: Optional[str] = Query(default=None, min_length=1, max_length=100),
    db: Session = Depends(get_db),
    _: User = Depends(get_expert_user),
):
    query = (
        select(SoilScan)
        .outerjoin(User, SoilScan.user_id == User.id)
        .where(SoilScan.submission_status == "pending_review")
    )
    count_query = (
        select(func.count(SoilScan.id))
        .outerjoin(User, SoilScan.user_id == User.id)
        .where(SoilScan.submission_status == "pending_review")
    )
    search_term = search.strip() if search else ""
    if search_term:
        pattern = f"%{search_term}%"
        search_filter = or_(
            SoilScan.plant.ilike(pattern),
            SoilScan.crop_type.ilike(pattern),
            User.username.ilike(pattern),
            User.email.ilike(pattern),
        )
        query = query.where(search_filter)
        count_query = count_query.where(search_filter)
    ordered_query = query.order_by(SoilScan.created_at.asc(), SoilScan.id.asc())
    if _wants_paginated_response(request, (search_term or None,)):
        scans, metadata = _paginate_query(
            db, ordered_query, count_query, page=page, page_size=page_size
        )
        return {**metadata, "items": [scan_response(scan) for scan in scans]}
    scans = db.scalars(ordered_query).all()
    return [scan_response(scan) for scan in scans]


@app.patch("/expert/scans/{scan_id}/review")
def review_expert_scan(
    scan_id: int,
    data: ReviewScanInput,
    db: Session = Depends(get_db),
    reviewer: User = Depends(get_expert_user),
):
    scan = db.get(SoilScan, scan_id)
    if scan is None:
        raise HTTPException(status_code=404, detail="Scan not found")
    if scan.submission_status != "pending_review":
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="Only pending scans can be reviewed",
        )

    review_notes = data.rejection_reason or data.review_notes
    if data.status == "rejected" and (review_notes is None or not review_notes.strip()):
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            detail="A rejection reason is required when rejecting a scan",
        )
    if review_notes is not None:
        review_notes = review_notes.strip()

    ensure_scan_crop_ratings(scan)
    before = {
        "submission_status": scan.submission_status,
        "review_notes": scan.review_notes,
        "reviewed_by": scan.reviewed_by,
    }
    scan.submission_status = data.status
    scan.review_notes = review_notes
    scan.reviewed_by = reviewer.id
    scan.reviewed_at = datetime.now(timezone.utc)

    notification_event = (
        "SCAN_APPROVED" if data.status == "approved" else "SCAN_REJECTED"
    )
    if scan.user_id is not None:
        create_notification(
            db,
            user_id=scan.user_id,
            event_type=notification_event,
            title="Scan approved" if data.status == "approved" else "Scan rejected",
            message=(
                "Your submitted scanned record has been approved"
                if data.status == "approved"
                else (
                    f"Your submitted scanned record has been rejected: {review_notes}"
                )
            ),
            action_route="/my-logs",
            reference_id=scan.id,
        )

    if data.status == "approved":
        heatmap_recipients = db.scalars(select(User)).all()
        formatted_review_time = scan.reviewed_at.strftime("%B %d, %Y at %I:%M %p UTC")
        heatmap_message = (
            f"SoilDex has updated the heatmap ({formatted_review_time}). Check it out."
        )
        for recipient in heatmap_recipients:
            create_notification(
                db,
                user_id=recipient.id,
                event_type="HEATMAP_UPDATED",
                title="Heatmap updated",
                message=heatmap_message,
                action_route="/heatmap",
                reference_id=scan.id,
            )
        write_audit_log(
            db,
            actor=reviewer,
            action="HEATMAP_UPDATED",
            target_type="soil_scan",
            target_id=scan.id,
            details={"notified_user_count": len(heatmap_recipients)},
        )

    write_audit_log(
        db,
        actor=reviewer,
        action="SCAN_REVIEWED",
        target_type="soil_scan",
        target_id=scan.id,
        details={
            "before": before,
            "after": {
                "submission_status": scan.submission_status,
                "review_notes": scan.review_notes,
                "reviewed_by": scan.reviewed_by,
            },
            "notification_event": notification_event,
        },
    )
    db.commit()
    db.refresh(scan)
    return scan_response(scan)


@app.get("/heatmap/cabadbaran")
def cabadbaran_heatmap(
    radius_km: float = Query(default=25, gt=0, le=100),
    window: Optional[str] = Query(default=None),
    preset: Optional[str] = Query(default=None),
    start_date: Optional[str] = Query(default=None),
    end_date: Optional[str] = Query(default=None),
    month: Optional[str] = Query(default=None),
    week: Optional[str] = Query(default=None),
    crop: Optional[str] = Query(default=None),
    crop_id: Optional[str] = Query(default=None),
    db: Session = Depends(get_db),
):
    if crop and crop_id:
        selected_crop = resolve_crop(crop)
        selected_crop_id = resolve_crop(crop_id)
        if (
            selected_crop is None
            or selected_crop_id is None
            or selected_crop.id != selected_crop_id.id
        ):
            raise HTTPException(
                status_code=422,
                detail="Use one valid crop value in either crop or crop_id.",
            )
    else:
        selected_crop = resolve_crop(crop or crop_id)
        if (crop or crop_id) and selected_crop is None:
            raise HTTPException(status_code=422, detail="Unknown crop filter.")

    now = datetime.now(timezone.utc)
    start_bound, end_bound = _heatmap_time_bounds(
        now=now,
        window=window,
        preset=preset,
        start_date=start_date,
        end_date=end_date,
        month=month,
        week=week,
    )
    reviewed_or_created_at = func.coalesce(SoilScan.reviewed_at, SoilScan.created_at)
    cabadbaran = WKTElement("POINT(125.5347 9.1228)", srid=4326)
    filters = [
        SoilScan.submission_status == "approved",
        SoilScan.latitude.is_not(None),
        SoilScan.longitude.is_not(None),
        func.ST_DWithin(SoilScan.location, cabadbaran, radius_km * 1000),
    ]
    if start_bound is not None:
        filters.append(reviewed_or_created_at >= start_bound)
    if end_bound is not None:
        filters.append(reviewed_or_created_at < end_bound)

    scans = db.scalars(
        select(SoilScan)
        .where(*filters)
        .order_by(reviewed_or_created_at.desc(), SoilScan.id.desc())
    ).all()
    reviewed_times = [
        _utc_datetime(scan.reviewed_at)
        for scan in scans
        if scan.reviewed_at is not None
    ]
    updated_as_of = max(reviewed_times) if reviewed_times else now
    response_scans = []
    for scan in scans:
        result = scan.result or {}
        overall_score = result.get(
            "overall_score",
            result.get("general_rating_percent", result.get("rating_percent")),
        )
        overall_grade = result.get(
            "overall_grade", result.get("general_grade", result.get("grade"))
        )
        crop_rating = (
            (scan.crop_ratings or {}).get(selected_crop.id)
            if selected_crop is not None
            else None
        )
        display_score = (
            crop_rating["score"] if crop_rating is not None else overall_score
        )
        display_grade = (
            crop_rating["grade"] if crop_rating is not None else overall_grade
        )
        stored_crop = resolve_crop(scan.crop_type or scan.plant)
        response_scans.append(
            {
                "id": scan.id,
                "latitude": scan.latitude,
                "longitude": scan.longitude,
                "grade": display_grade,
                "score": display_score,
                "rating": display_score,
                "overall_grade": overall_grade,
                "overall_score": overall_score,
                "ph": scan.ph,
                "ec": scan.ec,
                "moisture": scan.moisture,
                "temperature": scan.temperature,
                "crop_type": scan.crop_type
                or (
                    stored_crop.id
                    if stored_crop
                    else ("soil_only" if not scan.plant else scan.plant)
                ),
                "plant_category": scan.plant_category
                or (stored_crop.plant_category if stored_crop else None)
                or result.get("category_used"),
                "crop_suitability": (
                    {
                        "crop_id": selected_crop.id,
                        "suitability_score": crop_rating["score"],
                        "grade": crop_rating["grade"],
                        "reason": crop_rating["summary"],
                    }
                    if crop_rating is not None
                    else None
                ),
                "crop_ratings": scan.crop_ratings or {},
                "created_at": _utc_datetime(scan.created_at).isoformat(),
                "reviewed_at": (
                    _utc_datetime(scan.reviewed_at).isoformat()
                    if scan.reviewed_at is not None
                    else None
                ),
                "review_notes": scan.review_notes,
            }
        )
    return {
        "scans": response_scans,
        "crop_filter": selected_crop.id if selected_crop is not None else None,
        "updated_as_of": updated_as_of.isoformat(),
    }


def _utc_datetime(value: datetime) -> datetime:
    if value.tzinfo is None:
        return value.replace(tzinfo=timezone.utc)
    return value.astimezone(timezone.utc)


def _parse_heatmap_bound(
    value: Optional[str], *, label: str, is_end: bool = False
) -> Optional[datetime]:
    if value is None:
        return None
    value = value.strip()
    is_date_only = bool(re.fullmatch(r"\d{4}-\d{2}-\d{2}", value))
    try:
        if is_date_only:
            parsed = datetime.combine(
                date.fromisoformat(value), time.min, tzinfo=timezone.utc
            )
        else:
            parsed = datetime.fromisoformat(value.replace("Z", "+00:00"))
            parsed = _utc_datetime(parsed)
    except ValueError as error:
        raise HTTPException(
            status_code=400,
            detail=f"{label} must be an ISO date or datetime.",
        ) from error

    if is_end:
        parsed += timedelta(days=1) if is_date_only else timedelta(microseconds=1)
    return parsed


def _subtract_months(value: datetime, months: int) -> datetime:
    month_index = value.year * 12 + value.month - 1 - months
    year, zero_based_month = divmod(month_index, 12)
    month = zero_based_month + 1
    day = min(value.day, calendar.monthrange(year, month)[1])
    return value.replace(year=year, month=month, day=day)


def _heatmap_time_bounds(
    *,
    now: datetime,
    window: Optional[str],
    preset: Optional[str],
    start_date: Optional[str],
    end_date: Optional[str],
    month: Optional[str],
    week: Optional[str],
) -> tuple[Optional[datetime], Optional[datetime]]:
    if window and preset and window.lower() != preset.lower():
        raise HTTPException(
            status_code=400,
            detail="Use either window or preset, or provide the same value for both.",
        )
    if month and week:
        raise HTTPException(
            status_code=400,
            detail="Choose either month or week, not both.",
        )

    selected_window = (window or preset or "").lower()
    if selected_window not in ("", "6m", "12m", "all"):
        raise HTTPException(
            status_code=400,
            detail="window must be one of: 6m, 12m, all.",
        )

    start_bound = _parse_heatmap_bound(start_date, label="start_date")
    end_bound = _parse_heatmap_bound(end_date, label="end_date", is_end=True)
    if start_bound is not None and end_bound is not None:
        if start_bound >= end_bound:
            raise HTTPException(
                status_code=400,
                detail="start_date must be earlier than end_date.",
            )

    if month is not None:
        if not re.fullmatch(r"\d{4}-\d{2}", month):
            raise HTTPException(
                status_code=400, detail="month must use YYYY-MM format."
            )
        try:
            month_start_date = date.fromisoformat(f"{month}-01")
        except ValueError as error:
            raise HTTPException(
                status_code=400, detail="month must use YYYY-MM format."
            ) from error
        next_month_year = month_start_date.year + (
            1 if month_start_date.month == 12 else 0
        )
        next_month_number = (
            1 if month_start_date.month == 12 else month_start_date.month + 1
        )
        next_month = date(next_month_year, next_month_number, 1)
        month_start = datetime.combine(month_start_date, time.min, tzinfo=timezone.utc)
        month_end = datetime.combine(next_month, time.min, tzinfo=timezone.utc)
        start_bound = max(filter(None, (start_bound, month_start)), default=None)
        end_bound = min(filter(None, (end_bound, month_end)), default=None)

    if week is not None:
        match = re.fullmatch(r"(\d{4})-W(\d{2})", week.upper())
        if match is None:
            raise HTTPException(
                status_code=400, detail="week must use YYYY-Www format."
            )
        try:
            week_start_date = date.fromisocalendar(
                int(match.group(1)), int(match.group(2)), 1
            )
        except ValueError as error:
            raise HTTPException(
                status_code=400, detail="week must be a valid ISO week."
            ) from error
        week_end_date = week_start_date + timedelta(days=7)
        week_start = datetime.combine(week_start_date, time.min, tzinfo=timezone.utc)
        week_end = datetime.combine(week_end_date, time.min, tzinfo=timezone.utc)
        start_bound = max(filter(None, (start_bound, week_start)), default=None)
        end_bound = min(filter(None, (end_bound, week_end)), default=None)

    if selected_window in ("6m", "12m"):
        window_start = _subtract_months(now, 6 if selected_window == "6m" else 12)
        start_bound = max(filter(None, (start_bound, window_start)), default=None)
    elif not selected_window and not any((start_date, end_date, month, week)):
        start_bound = _subtract_months(now, 12)

    return start_bound, end_bound
