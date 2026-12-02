import calendar
import os
import re
from contextlib import asynccontextmanager
from datetime import date, datetime, time, timedelta, timezone
from typing import AsyncGenerator, Literal, Optional

import jwt
from fastapi import Depends, FastAPI, HTTPException, Query, status
from fastapi.middleware.cors import CORSMiddleware
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from geoalchemy2.elements import WKTElement
import joblib
import pandas as pd
from passlib.context import CryptContext
from pydantic import BaseModel, ConfigDict, Field, field_validator
from sqlalchemy import func, or_, select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session, selectinload

from audit import write_audit_log
from db import Base, SessionLocal, engine, get_db
from models import AuditLog, IssueReport, Notification, SoilScan, User

@asynccontextmanager
async def lifespan(_: FastAPI) -> AsyncGenerator[None, None]:
    get_jwt_secret()
    Base.metadata.create_all(bind=engine)
    seed_default_admin()
    yield


app = FastAPI(title="Soil Quality Rating API", lifespan=lifespan)
password_context = CryptContext(schemes=["bcrypt"], deprecated="auto")
bearer_scheme = HTTPBearer(auto_error=False)


@app.get("/")
def health_check():
    return {"status": "ok", "service": "SoilDex API"}


# Allow your Flutter Web/Mobile app to connect without browser security blocks
app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_methods=["*"],
    allow_headers=["*"],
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
    ph: float
    moisture: float
    ec: float
    temperature: float
    plant: Optional[str] = None  # Optional! Leave empty/null for general rating
    latitude: Optional[float] = Field(default=None, ge=-90, le=90)
    longitude: Optional[float] = Field(default=None, ge=-180, le=180)
    submit_for_review: bool = False


class RegisterInput(BaseModel):
    model_config = ConfigDict(extra="forbid")

    username: str = Field(min_length=3, max_length=80)
    email: str = Field(min_length=3, max_length=255)
    password: str = Field(min_length=8, max_length=72)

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

    ph: Optional[float] = None
    ec: Optional[float] = None
    moisture: Optional[float] = None
    temperature: Optional[float] = None
    latitude: Optional[float] = Field(default=None, ge=-90, le=90)
    longitude: Optional[float] = Field(default=None, ge=-180, le=180)
    submission_status: Optional[
        Literal["personal_only", "pending_review", "approved", "rejected"]
    ] = None
    review_notes: Optional[str] = Field(default=None, max_length=4000)


class SubmitScanForReviewInput(BaseModel):
    model_config = ConfigDict(extra="forbid")

    latitude: Optional[float] = Field(default=None, ge=-90, le=90)
    longitude: Optional[float] = Field(default=None, ge=-180, le=180)


class LoginInput(BaseModel):
    username: str = Field(min_length=1, max_length=255)
    password: str = Field(min_length=1, max_length=72)

    @field_validator("password")
    @classmethod
    def validate_password_bytes(cls, password: str) -> str:
        if len(password.encode("utf-8")) > 72:
            raise ValueError("Password must be at most 72 UTF-8 bytes")
        return password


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
    return {
        "id": scan.id,
        "user_id": scan.user_id,
        "ph": scan.ph,
        "moisture": scan.moisture,
        "ec": scan.ec,
        "temperature": scan.temperature,
        "plant": scan.plant,
        "latitude": scan.latitude,
        "longitude": scan.longitude,
        "submission_status": scan.submission_status,
        "reviewed_by": scan.reviewed_by,
        "reviewed_at": scan.reviewed_at,
        "review_notes": scan.review_notes,
        "result": scan.result,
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


def recalculate_scan_result(scan: SoilScan) -> None:
    data = SoilInput(
        ph=scan.ph,
        moisture=scan.moisture,
        ec=scan.ec,
        temperature=scan.temperature,
        plant=scan.plant,
    )
    category_scores = {
        category: predict_for_category(data, category)
        for category in ("cereal", "legume", "vegetable")
    }
    general_score = round(sum(category_scores.values()) / len(category_scores), 1)
    category = scan.result.get("category_used")
    if category not in category_scores and scan.plant:
        category = CROP_TO_CATEGORY.get(scan.plant.lower())
    score = category_scores.get(category, general_score)
    grade = score_to_grade(score)
    general_grade = score_to_grade(general_score)
    result = dict(scan.result)
    result.update(
        {
            "rating_percent": score,
            "grade": grade,
            "general_rating_percent": general_score,
            "general_grade": general_grade,
            "status": (
                "Optimal" if score >= 75 else ("Moderate" if score >= 50 else "Poor")
            ),
            "remediation_tip": build_remediation_tip(data),
        }
    )
    if result.get("mode") == "general":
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
        {"sub": str(user.id), "iat": now, "exp": now + timedelta(minutes=expires_minutes)},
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
    db: Session = Depends(get_db),
    _: User = Depends(get_expert_user),
):
    issues = db.scalars(
        select(IssueReport)
        .options(
            selectinload(IssueReport.reporter),
            selectinload(IssueReport.scan),
            selectinload(IssueReport.resolver),
        )
        .order_by(IssueReport.created_at.desc(), IssueReport.id.desc())
    ).all()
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
    row = pd.DataFrame([{
        "soil_ph": data.ph,
        "soil_moisture_pct": data.moisture,
        "salinity_ec": data.ec,
        "soil_temp_c": data.temperature,
        "plant_category_cereal": 1 if category == "cereal" else 0,
        "plant_category_legume": 1 if category == "legume" else 0,
        "plant_category_vegetable": 1 if category == "vegetable" else 0,
    }])[feature_columns]
    score = float(model.predict(row)[0])
    return round(score * 100, 1)  # Convert 0.0-1.0 to 0-100%


def score_to_grade(score: float) -> str:
    if score >= 85:
        return "A"
    elif score >= 70:
        return "B"
    elif score >= 50:
        return "C"
    else:
        return "D"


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
        tips.append("Soil temperature is high; surface mulch can help cool the root zone.")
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
    if data.submit_for_review and (
        data.latitude is None or data.longitude is None
    ):
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            detail="Latitude and longitude are required to submit for review",
        )

    category_scores = {
        cat: predict_for_category(data, cat)
        for cat in ["cereal", "legume", "vegetable"]
    }
    general_score = round(sum(category_scores.values()) / len(category_scores), 1)
    general_grade = score_to_grade(general_score)
    tip = build_remediation_tip(data)

    # MODE 1: User selected a specific plant
    if data.plant and data.plant.strip():
        clean_plant = data.plant.strip().lower()
        category = CROP_TO_CATEGORY.get(clean_plant)

        if not category:
            return {
                "error": (
                    f"Unknown plant '{data.plant}'. Supported:"
                    f" {list(CROP_TO_CATEGORY.keys())}"
                )
            }

        score = category_scores[category]

        result = {
            "mode": "plant_specific",
            "plant": data.plant,
            "category_used": category,
            "rating_percent": score,
            "grade": score_to_grade(score),
            "general_rating_percent": general_score,
            "general_grade": general_grade,
            "status": (
                "Optimal"
                if score >= 75
                else ("Moderate" if score >= 50 else "Poor")
            ),
            "remediation_tip": tip,
        }
    else:
        # MODE 2: General soil quality (no plant chosen)
        best_category = max(category_scores, key=category_scores.get)
        result = {
            "mode": "general",
            "rating_percent": general_score,
            "grade": general_grade,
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
        plant=data.plant.strip() if data.plant and data.plant.strip() else None,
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
    db.commit()
    db.refresh(scan)
    return {**result, "scan_id": scan.id}


@app.get("/scans")
def get_scans(
    scope: str = Query(default="mine", pattern="^(mine|all)$"),
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
):
    if scope == "all" and user.role != "admin":
        raise HTTPException(status_code=403, detail="Admin role required")
    statement = select(SoilScan).order_by(
        SoilScan.created_at.desc(), SoilScan.id.desc()
    )
    if scope != "all":
        statement = statement.where(SoilScan.user_id == user.id)
    return [scan_response(scan) for scan in db.scalars(statement).all()]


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


@app.get("/admin/users")
def admin_users(
    db: Session = Depends(get_db),
    _: User = Depends(get_admin_user),
):
    users = db.scalars(
        select(User).order_by(User.created_at.desc(), User.id.desc())
    ).all()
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
    db: Session = Depends(get_db),
    _: User = Depends(get_admin_user),
):
    scans = db.scalars(
        select(SoilScan)
        .options(selectinload(SoilScan.user), selectinload(SoilScan.reviewer))
        .order_by(SoilScan.created_at.desc(), SoilScan.id.desc())
    ).all()
    return [
        {
            **scan_response(scan),
            "submitter_username": scan.user.username if scan.user else None,
            "submitter_email": scan.user.email if scan.user else None,
            "reviewer_username": scan.reviewer.username if scan.reviewer else None,
            "reviewer_email": scan.reviewer.email if scan.reviewer else None,
        }
        for scan in scans
    ]


@app.get("/admin/audit-logs")
def admin_audit_logs(
    limit: int = Query(default=100, ge=1, le=1000),
    db: Session = Depends(get_db),
    _: User = Depends(get_admin_user),
):
    logs = db.scalars(
        select(AuditLog)
        .order_by(AuditLog.created_at.desc(), AuditLog.id.desc())
        .limit(limit)
    ).all()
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
    db: Session = Depends(get_db),
    _: User = Depends(get_expert_user),
):
    scans = db.scalars(
        select(SoilScan)
        .where(SoilScan.submission_status == "pending_review")
        .order_by(SoilScan.created_at.asc(), SoilScan.id.asc())
    ).all()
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
    if data.status == "rejected" and (
        review_notes is None or not review_notes.strip()
    ):
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            detail="A rejection reason is required when rejecting a scan",
        )
    if review_notes is not None:
        review_notes = review_notes.strip()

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
                    "Your submitted scanned record has been rejected: "
                    f"{review_notes}"
                )
            ),
            action_route="/my-logs",
            reference_id=scan.id,
        )

    if data.status == "approved":
        heatmap_recipients = db.scalars(select(User)).all()
        formatted_review_time = scan.reviewed_at.strftime(
            "%B %d, %Y at %I:%M %p UTC"
        )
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
    db: Session = Depends(get_db),
):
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
    reviewed_or_created_at = func.coalesce(
        SoilScan.reviewed_at, SoilScan.created_at
    )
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
    return {
        "scans": [
            {
                "id": scan.id,
                "latitude": scan.latitude,
                "longitude": scan.longitude,
                "grade": scan.result.get("grade"),
                "score": scan.result.get(
                    "score",
                    scan.result.get("rating_percent", scan.result.get("rating")),
                ),
                "rating": scan.result.get(
                    "rating",
                    scan.result.get("rating_percent", scan.result.get("score")),
                ),
                "ph": scan.ph,
                "ec": scan.ec,
                "moisture": scan.moisture,
                "temperature": scan.temperature,
                "created_at": _utc_datetime(scan.created_at).isoformat(),
                "reviewed_at": (
                    _utc_datetime(scan.reviewed_at).isoformat()
                    if scan.reviewed_at is not None
                    else None
                ),
                "review_notes": scan.review_notes,
            }
            for scan in scans
        ],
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
    end_bound = _parse_heatmap_bound(
        end_date, label="end_date", is_end=True
    )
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
            1
            if month_start_date.month == 12
            else month_start_date.month + 1
        )
        next_month = date(next_month_year, next_month_number, 1)
        month_start = datetime.combine(
            month_start_date, time.min, tzinfo=timezone.utc
        )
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
        week_start = datetime.combine(
            week_start_date, time.min, tzinfo=timezone.utc
        )
        week_end = datetime.combine(week_end_date, time.min, tzinfo=timezone.utc)
        start_bound = max(filter(None, (start_bound, week_start)), default=None)
        end_bound = min(filter(None, (end_bound, week_end)), default=None)

    if selected_window in ("6m", "12m"):
        window_start = _subtract_months(now, 6 if selected_window == "6m" else 12)
        start_bound = max(filter(None, (start_bound, window_start)), default=None)
    elif not selected_window and not any(
        (start_date, end_date, month, week)
    ):
        start_bound = _subtract_months(now, 12)

    return start_bound, end_bound
