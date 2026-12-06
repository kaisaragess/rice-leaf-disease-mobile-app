"""Database configuration, SQLite FK enforcement, seeding, and legacy migration."""

from __future__ import annotations

import json
import os
from datetime import datetime, timezone
from pathlib import Path
from typing import Generator

from sqlalchemy import create_engine, event, select, text
from sqlalchemy.engine import Engine
from sqlalchemy.orm import DeclarativeBase, Session, sessionmaker

BACKEND_DIR = Path(__file__).resolve().parent.parent
DEFAULT_DB_PATH = BACKEND_DIR / "rice_leaf_history.db"
DATABASE_URL = os.getenv("DATABASE_URL", f"sqlite:///{DEFAULT_DB_PATH.as_posix()}")

DEFAULT_DISEASES = [
    {
        "name": "Bacterial leaf blight",
        "pathogen": "Xanthomonas oryzae",
        "description": (
            "Disebabkan oleh bakteri Xanthomonas oryzae. Ditandai garis kekuningan "
            "hingga kering memanjang dari ujung atau tepi daun padi."
        ),
        "recommendation": (
            "Kurangi pemupukan nitrogen berlebih, jaga drainase sawah agar tidak "
            "tergenang terus-menerus, dan gunakan varietas tahan hawar daun."
        ),
    },
    {
        "name": "Brown spot",
        "pathogen": "Bipolaris oryzae",
        "description": (
            "Disebabkan oleh jamur Bipolaris oryzae. Ditandai bercak bulat atau oval "
            "berwarna cokelat tua dengan tepi kekuningan pada permukaan daun."
        ),
        "recommendation": (
            "Perbaiki keseimbangan hara (terutama kalium dan silikon), gunakan benih "
            "sehat bersertifikat, dan lakukan sanitasi sisa tanaman terinfeksi."
        ),
    },
    {
        "name": "Leaf smut",
        "pathogen": "Entyloma oryzae",
        "description": (
            "Disebabkan oleh jamur Entyloma oryzae. Ditandai bintik-bintik kecil "
            "kehitaman atau abu gelap memanjang yang tersebar di helai daun."
        ),
        "recommendation": (
            "Bersihkan jerami dan gulma inang pascapanen, atur jarak tanam agar "
            "sirkulasi udara baik, dan hindari kelembapan kanopi berlebih."
        ),
    },
]


def enable_sqlite_foreign_keys(target_engine: Engine) -> None:
    """Attach PRAGMA foreign_keys=ON listener to any SQLite engine."""
    if not str(target_engine.url).startswith("sqlite"):
        return

    @event.listens_for(target_engine, "connect")
    def _set_sqlite_pragma(dbapi_connection, _connection_record):
        cursor = dbapi_connection.cursor()
        cursor.execute("PRAGMA foreign_keys=ON")
        cursor.close()


def _create_engine(url: str) -> Engine:
    connect_args = {"check_same_thread": False} if url.startswith("sqlite") else {}
    eng = create_engine(url, connect_args=connect_args)
    enable_sqlite_foreign_keys(eng)
    return eng


engine = _create_engine(DATABASE_URL)
SessionLocal = sessionmaker(autocommit=False, autoflush=False, bind=engine)


class Base(DeclarativeBase):
    """Base class for SQLAlchemy ORM models."""


def seed_default_diseases(db: Session) -> dict[str, int]:
    """Ensure the 3 master rice leaf diseases exist and return {name: id}."""
    from app.models import Disease

    existing = {d.name: d for d in db.scalars(select(Disease)).all()}
    for item in DEFAULT_DISEASES:
        if item["name"] not in existing:
            disease = Disease(**item)
            db.add(disease)
            db.flush()
            existing[disease.name] = disease
    db.commit()
    return {name: d.id for name, d in existing.items()}


def _parse_sqlite_datetime(raw_value) -> datetime:
    if isinstance(raw_value, datetime):
        return raw_value
    if isinstance(raw_value, str) and raw_value.strip():
        try:
            return datetime.fromisoformat(raw_value.replace("Z", "+00:00"))
        except ValueError:
            pass
    return datetime.now(timezone.utc)


def _migrate_legacy_prediction_history(target_engine: Engine, disease_map: dict[str, int]) -> None:
    """Migrate rows from legacy single table `prediction_history` into the 3 normalized tables."""
    if not str(target_engine.url).startswith("sqlite"):
        return

    with target_engine.connect() as conn:
        legacy_exists = conn.execute(
            text("SELECT name FROM sqlite_master WHERE type='table' AND name='prediction_history'")
        ).fetchone()
        if not legacy_exists:
            return

        cols = [r[1] for r in conn.execute(text("PRAGMA table_info(prediction_history)")).fetchall()]
        legacy_rows = conn.execute(text("SELECT * FROM prediction_history ORDER BY id ASC")).fetchall()

    from app.models import FieldVerification, Prediction

    session_factory = sessionmaker(autocommit=False, autoflush=False, bind=target_engine)
    with session_factory() as db:
        existing_pred_ids = set(db.scalars(select(Prediction.id)).all())
        fallback_disease_id = next(iter(disease_map.values()))

        for row in legacy_rows:
            row_dict = dict(zip(cols, row))
            pred_id = int(row_dict["id"])
            if pred_id in existing_pred_ids:
                continue

            pred_class = str(row_dict.get("predicted_class") or "")
            disease_id = disease_map.get(pred_class, fallback_disease_id)

            raw_probs = row_dict.get("probabilities")
            if isinstance(raw_probs, str):
                try:
                    probs = json.loads(raw_probs)
                except json.JSONDecodeError:
                    probs = {}
            elif isinstance(raw_probs, dict):
                probs = raw_probs
            else:
                probs = {}

            prediction = Prediction(
                id=pred_id,
                disease_id=disease_id,
                created_at=_parse_sqlite_datetime(row_dict.get("created_at")),
                pipeline=str(row_dict.get("pipeline") or "P1"),
                classifier=str(row_dict.get("classifier") or "Ensemble_Voting"),
                confidence=float(row_dict.get("confidence") or 0.0),
                probabilities=probs,
                leaf_area_ratio=float(row_dict.get("leaf_area_ratio") or 0.0),
                lesion_ratio=float(row_dict.get("lesion_ratio") or 0.0),
                preprocessing_ms=float(row_dict.get("preprocessing_ms") or 0.0),
                prediction_ms=float(row_dict.get("prediction_ms") or 0.0),
                image_path=row_dict.get("image_path"),
            )
            db.add(prediction)
            db.flush()

            location_label = row_dict.get("location_label")
            notes = row_dict.get("notes")
            verified_class = row_dict.get("verified_class")
            updated_at = row_dict.get("updated_at")
            if any(v is not None and str(v).strip() != "" for v in (location_label, notes, verified_class, updated_at)):
                verified_disease_id = (
                    disease_map.get(str(verified_class)) if verified_class else None
                )
                db.add(
                    FieldVerification(
                        prediction_id=pred_id,
                        verified_disease_id=verified_disease_id,
                        location_label=location_label,
                        notes=notes,
                        updated_at=_parse_sqlite_datetime(updated_at or row_dict.get("created_at")),
                    )
                )

        db.commit()

    with target_engine.begin() as conn:
        conn.execute(text("DROP TABLE IF EXISTS prediction_history"))


def init_db(target_engine: Engine | None = None) -> None:
    """Create the 3 normalized tables, seed master diseases, and migrate legacy table if present."""
    from app import models  # noqa: F401 - ensures ORM models are registered

    eng = target_engine or engine
    enable_sqlite_foreign_keys(eng)
    Base.metadata.create_all(bind=eng)

    session_factory = sessionmaker(autocommit=False, autoflush=False, bind=eng)
    with session_factory() as db:
        disease_map = seed_default_diseases(db)

    _migrate_legacy_prediction_history(eng, disease_map)


def get_db() -> Generator[Session, None, None]:
    """FastAPI dependency providing a scoped SQLAlchemy session."""
    db = SessionLocal()
    try:
        yield db
    finally:
        db.close()


def check_db_connection() -> bool:
    """Verify database connectivity with a lightweight query."""
    try:
        with engine.connect() as conn:
            conn.execute(text("SELECT 1"))
        return True
    except Exception:
        return False
