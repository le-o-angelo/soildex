from datetime import datetime, timezone
from typing import Any, Optional

from sqlalchemy import (
    CheckConstraint,
    Boolean,
    DateTime,
    Float,
    ForeignKey,
    Index,
    Integer,
    JSON,
    String,
    Text,
    func,
)
from sqlalchemy.dialects.postgresql import JSONB
from geoalchemy2 import Geography
from sqlalchemy.orm import Mapped, mapped_column, relationship

from db import Base


class User(Base):
    __tablename__ = "users"
    __table_args__ = (
        CheckConstraint(
            "role IN ('user', 'expert', 'admin')",
            name="ck_users_role",
        ),
        Index(
            "ix_users_registration_order",
            "registration_order",
        ),
    )

    id: Mapped[int] = mapped_column(Integer, primary_key=True, index=True)
    username: Mapped[str] = mapped_column(String(80), unique=True, index=True)
    email: Mapped[str] = mapped_column(String(255), unique=True, index=True)
    password_hash: Mapped[str] = mapped_column(String(255))
    role: Mapped[str] = mapped_column(
        String(20), default="user", server_default="user", nullable=False
    )
    registration_order: Mapped[Optional[int]] = mapped_column(Integer, nullable=True)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), server_default=func.now(), nullable=False
    )
    scans: Mapped[list["SoilScan"]] = relationship(
        back_populates="user",
        cascade="all, delete-orphan",
        foreign_keys="SoilScan.user_id",
    )
    reviewed_scans: Mapped[list["SoilScan"]] = relationship(
        back_populates="reviewer",
        foreign_keys="SoilScan.reviewed_by",
    )


class SoilScan(Base):
    __tablename__ = "soil_scans"
    __table_args__ = (
        CheckConstraint(
            "submission_status IN "
            "('personal_only', 'pending_review', 'approved', 'rejected')",
            name="ck_soil_scans_submission_status",
        ),
        CheckConstraint(
            "plant_category IS NULL OR plant_category IN "
            "('cereal', 'legume', 'vegetable')",
            name="ck_soil_scans_plant_category",
        ),
    )

    id: Mapped[int] = mapped_column(Integer, primary_key=True, index=True)
    user_id: Mapped[Optional[int]] = mapped_column(
        ForeignKey("users.id", ondelete="CASCADE"), nullable=True, index=True
    )
    ph: Mapped[float] = mapped_column(Float, nullable=False)
    moisture: Mapped[float] = mapped_column(Float, nullable=False)
    ec: Mapped[float] = mapped_column(Float, nullable=False)
    temperature: Mapped[float] = mapped_column(Float, nullable=False)
    plant: Mapped[Optional[str]] = mapped_column(String(120), nullable=True)
    crop_type: Mapped[Optional[str]] = mapped_column(String(80), nullable=True)
    plant_category: Mapped[Optional[str]] = mapped_column(String(20), nullable=True)
    crop_ratings: Mapped[dict[str, Any]] = mapped_column(
        JSON().with_variant(JSONB, "postgresql"), nullable=False, default=dict
    )
    latitude: Mapped[Optional[float]] = mapped_column(Float, nullable=True)
    longitude: Mapped[Optional[float]] = mapped_column(Float, nullable=True)
    location: Mapped[Optional[Any]] = mapped_column(
        Geography(geometry_type="POINT", srid=4326), nullable=True
    )
    submission_status: Mapped[str] = mapped_column(
        String(20),
        default="personal_only",
        server_default="personal_only",
        nullable=False,
    )
    reviewed_by: Mapped[Optional[int]] = mapped_column(
        ForeignKey("users.id", ondelete="SET NULL"), nullable=True
    )
    reviewed_at: Mapped[Optional[datetime]] = mapped_column(
        DateTime(timezone=True), nullable=True
    )
    review_notes: Mapped[Optional[str]] = mapped_column(Text, nullable=True)
    result: Mapped[dict] = mapped_column(JSON, nullable=False)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), server_default=func.now(), nullable=False
    )
    user: Mapped[Optional[User]] = relationship(
        back_populates="scans", foreign_keys=[user_id]
    )
    reviewer: Mapped[Optional[User]] = relationship(
        back_populates="reviewed_scans", foreign_keys=[reviewed_by]
    )


class AuditLog(Base):
    __tablename__ = "audit_logs"

    id: Mapped[int] = mapped_column(Integer, primary_key=True, index=True)
    actor_id: Mapped[Optional[int]] = mapped_column(
        ForeignKey("users.id", ondelete="SET NULL"), nullable=True, index=True
    )
    actor_email: Mapped[Optional[str]] = mapped_column(String(255), nullable=True)
    actor_role: Mapped[Optional[str]] = mapped_column(String(20), nullable=True)
    action: Mapped[str] = mapped_column(String(80), nullable=False, index=True)
    target_type: Mapped[str] = mapped_column(String(80), nullable=False)
    target_id: Mapped[Optional[int]] = mapped_column(Integer, nullable=True, index=True)
    details: Mapped[Optional[str]] = mapped_column(Text, nullable=True)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        default=lambda: datetime.now(timezone.utc),
        server_default=func.now(),
        nullable=False,
        index=True,
    )


class Notification(Base):
    __tablename__ = "notifications"

    id: Mapped[int] = mapped_column(Integer, primary_key=True, index=True)
    user_id: Mapped[int] = mapped_column(
        ForeignKey("users.id", ondelete="CASCADE"), nullable=False, index=True
    )
    event_type: Mapped[str] = mapped_column(String(40), nullable=False, index=True)
    title: Mapped[str] = mapped_column(String(200), nullable=False)
    message: Mapped[str] = mapped_column(Text, nullable=False)
    action_route: Mapped[Optional[str]] = mapped_column(String(255), nullable=True)
    reference_id: Mapped[Optional[int]] = mapped_column(Integer, nullable=True)
    is_read: Mapped[bool] = mapped_column(
        Boolean, default=False, server_default="false", nullable=False, index=True
    )
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        default=lambda: datetime.now(timezone.utc),
        server_default=func.now(),
        nullable=False,
        index=True,
    )


class IssueReport(Base):
    __tablename__ = "issue_reports"

    id: Mapped[int] = mapped_column(Integer, primary_key=True, index=True)
    reporter_id: Mapped[int] = mapped_column(
        ForeignKey("users.id", ondelete="CASCADE"), nullable=False, index=True
    )
    scan_id: Mapped[Optional[int]] = mapped_column(
        ForeignKey("soil_scans.id", ondelete="SET NULL"), nullable=True, index=True
    )
    category: Mapped[str] = mapped_column(String(80), nullable=False)
    description: Mapped[str] = mapped_column(Text, nullable=False)
    status: Mapped[str] = mapped_column(
        String(20), default="open", server_default="open", nullable=False, index=True
    )
    resolution_notes: Mapped[Optional[str]] = mapped_column(Text, nullable=True)
    resolved_by: Mapped[Optional[int]] = mapped_column(
        ForeignKey("users.id", ondelete="SET NULL"), nullable=True, index=True
    )
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        default=lambda: datetime.now(timezone.utc),
        server_default=func.now(),
        nullable=False,
        index=True,
    )
    resolved_at: Mapped[Optional[datetime]] = mapped_column(
        DateTime(timezone=True), nullable=True
    )
    reporter: Mapped["User"] = relationship(foreign_keys=[reporter_id])
    scan: Mapped[Optional["SoilScan"]] = relationship(foreign_keys=[scan_id])
    resolver: Mapped[Optional["User"]] = relationship(foreign_keys=[resolved_by])


class SurveySettings(Base):
    __tablename__ = "survey_settings"

    id: Mapped[int] = mapped_column(Integer, primary_key=True)
    accept_new_survey_responses: Mapped[bool] = mapped_column(
        Boolean, default=True, server_default="true", nullable=False
    )
    next_registration_order: Mapped[int] = mapped_column(
        Integer, default=1, server_default="1", nullable=False
    )
    updated_by: Mapped[Optional[int]] = mapped_column(
        ForeignKey("users.id", ondelete="SET NULL"), nullable=True
    )
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        default=lambda: datetime.now(timezone.utc),
        server_default=func.now(),
        onupdate=func.now(),
        nullable=False,
    )


class SurveyInvitation(Base):
    __tablename__ = "survey_invitations"
    __table_args__ = (
        CheckConstraint(
            "status IN ('pending', 'dismissed', 'submitted')",
            name="ck_survey_invitations_status",
        ),
    )

    id: Mapped[int] = mapped_column(Integer, primary_key=True, index=True)
    user_id: Mapped[int] = mapped_column(
        ForeignKey("users.id", ondelete="CASCADE"),
        unique=True,
        nullable=False,
        index=True,
    )
    scan_id: Mapped[Optional[int]] = mapped_column(
        ForeignKey("soil_scans.id", ondelete="SET NULL"),
        nullable=True,
        index=True,
    )
    status: Mapped[str] = mapped_column(
        String(20), default="pending", server_default="pending", nullable=False
    )
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), server_default=func.now(), nullable=False
    )
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        default=lambda: datetime.now(timezone.utc),
        server_default=func.now(),
        onupdate=func.now(),
        nullable=False,
    )


class SurveyResponse(Base):
    __tablename__ = "survey_responses"
    __table_args__ = (
        CheckConstraint(
            "scan_flow_ease BETWEEN 1 AND 5",
            name="ck_survey_scan_flow_ease",
        ),
        CheckConstraint(
            "ranking_clarity BETWEEN 1 AND 5",
            name="ck_survey_ranking_clarity",
        ),
        CheckConstraint(
            "map_usability BETWEEN 1 AND 5",
            name="ck_survey_map_usability",
        ),
        CheckConstraint(
            "decision_usefulness BETWEEN 1 AND 5",
            name="ck_survey_decision_usefulness",
        ),
        CheckConstraint(
            "overall_satisfaction BETWEEN 1 AND 5",
            name="ck_survey_overall_satisfaction",
        ),
    )

    id: Mapped[int] = mapped_column(Integer, primary_key=True, index=True)
    invitation_id: Mapped[int] = mapped_column(
        ForeignKey("survey_invitations.id", ondelete="CASCADE"),
        unique=True,
        nullable=False,
        index=True,
    )
    user_id: Mapped[int] = mapped_column(
        ForeignKey("users.id", ondelete="CASCADE"),
        unique=True,
        nullable=False,
        index=True,
    )
    scan_id: Mapped[Optional[int]] = mapped_column(
        ForeignKey("soil_scans.id", ondelete="SET NULL"),
        nullable=True,
        index=True,
    )
    scan_flow_ease: Mapped[int] = mapped_column(Integer, nullable=False)
    ranking_clarity: Mapped[int] = mapped_column(Integer, nullable=False)
    map_usability: Mapped[int] = mapped_column(Integer, nullable=False)
    decision_usefulness: Mapped[int] = mapped_column(Integer, nullable=False)
    overall_satisfaction: Mapped[int] = mapped_column(Integer, nullable=False)
    comment: Mapped[Optional[str]] = mapped_column(String(1000), nullable=True)
    submitted_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), server_default=func.now(), nullable=False, index=True
    )
