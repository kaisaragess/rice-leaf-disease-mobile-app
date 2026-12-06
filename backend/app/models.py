"""SQLAlchemy ORM models for the 3-table normalized SQLite database (3NF).

Tables:
1. diseases             - Master table of the 3 rice leaf diseases.
2. predictions          - ML inference results & Pipeline P1 visual/timing metrics.
3. field_verifications  - Human field notes, plot location, and expert verification.
"""

from __future__ import annotations

from datetime import datetime, timezone

from sqlalchemy import JSON, DateTime, Float, ForeignKey, Integer, String, Text
from sqlalchemy.orm import Mapped, mapped_column, relationship

from app.database import Base


def _utc_now() -> datetime:
    return datetime.now(timezone.utc)


class Disease(Base):
    """Master table storing reference data for the 3 target rice leaf diseases."""

    __tablename__ = "diseases"

    id: Mapped[int] = mapped_column(Integer, primary_key=True, index=True, autoincrement=True)
    name: Mapped[str] = mapped_column(String(128), unique=True, index=True, nullable=False)
    pathogen: Mapped[str] = mapped_column(String(128), nullable=False)
    description: Mapped[str] = mapped_column(Text, nullable=False)
    recommendation: Mapped[str] = mapped_column(Text, nullable=False)

    predictions: Mapped[list["Prediction"]] = relationship(
        back_populates="disease",
        foreign_keys="Prediction.disease_id",
    )
    verifications: Mapped[list["FieldVerification"]] = relationship(
        back_populates="verified_disease",
        foreign_keys="FieldVerification.verified_disease_id",
    )


class Prediction(Base):
    """Stores each rice leaf classification output from Pipeline P1 + Ensemble_Voting."""

    __tablename__ = "predictions"

    id: Mapped[int] = mapped_column(Integer, primary_key=True, index=True, autoincrement=True)
    disease_id: Mapped[int] = mapped_column(
        Integer,
        ForeignKey("diseases.id", ondelete="RESTRICT"),
        index=True,
        nullable=False,
    )
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=_utc_now, nullable=False
    )
    pipeline: Mapped[str] = mapped_column(String(64), default="P1", nullable=False)
    classifier: Mapped[str] = mapped_column(
        String(64), default="Ensemble_Voting", nullable=False
    )
    confidence: Mapped[float] = mapped_column(Float, nullable=False)
    probabilities: Mapped[dict] = mapped_column(JSON, nullable=False)
    leaf_area_ratio: Mapped[float] = mapped_column(Float, nullable=False)
    lesion_ratio: Mapped[float] = mapped_column(Float, nullable=False)
    preprocessing_ms: Mapped[float] = mapped_column(Float, nullable=False)
    prediction_ms: Mapped[float] = mapped_column(Float, nullable=False)
    image_path: Mapped[str | None] = mapped_column(String(255), nullable=True)

    disease: Mapped["Disease"] = relationship(
        back_populates="predictions",
        foreign_keys=[disease_id],
    )
    verification: Mapped["FieldVerification | None"] = relationship(
        back_populates="prediction",
        uselist=False,
        cascade="all, delete-orphan",
        passive_deletes=True,
    )


class FieldVerification(Base):
    """Stores editable field metadata and expert verification linked 1-to-1 to a prediction."""

    __tablename__ = "field_verifications"

    id: Mapped[int] = mapped_column(Integer, primary_key=True, index=True, autoincrement=True)
    prediction_id: Mapped[int] = mapped_column(
        Integer,
        ForeignKey("predictions.id", ondelete="CASCADE"),
        unique=True,
        index=True,
        nullable=False,
    )
    verified_disease_id: Mapped[int | None] = mapped_column(
        Integer,
        ForeignKey("diseases.id", ondelete="SET NULL"),
        index=True,
        nullable=True,
    )
    location_label: Mapped[str | None] = mapped_column(String(120), nullable=True)
    notes: Mapped[str | None] = mapped_column(Text, nullable=True)
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=_utc_now, onupdate=_utc_now, nullable=False
    )

    prediction: Mapped["Prediction"] = relationship(back_populates="verification")
    verified_disease: Mapped["Disease | None"] = relationship(
        back_populates="verifications",
        foreign_keys=[verified_disease_id],
    )
