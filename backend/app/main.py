"""FastAPI entry point for Rice Leaf Disease Classification Backend."""

from __future__ import annotations

import logging
import os
import time
import uuid
from contextlib import asynccontextmanager
from datetime import datetime, timezone
from pathlib import Path

import cv2
from fastapi import Depends, FastAPI, File, HTTPException, Query, UploadFile, status
from fastapi.middleware.cors import CORSMiddleware
from fastapi.staticfiles import StaticFiles
from sqlalchemy import asc, desc, func, select
from sqlalchemy.orm import Session, joinedload

from app.database import BACKEND_DIR, check_db_connection, get_db, init_db
from app.image_pipeline import IMG_SIZE, decode_image_bytes, run_pipeline_p1
from app.model_loader import ACTIVE_CLASSIFIER, ACTIVE_PIPELINE, model_service
from app.models import Disease, FieldVerification, Prediction
from app.schemas import (
    BenchmarkMetrics25Fold,
    DeleteHistoryResponse,
    DiseaseItem,
    DiseaseListResponse,
    HealthResponse,
    HistoryItem,
    HistoryListResponse,
    HistoryUpdateRequest,
    HistoryUpdateResponse,
    InputImageSize,
    ModelInfo,
    PredictionDetail,
    PredictResponse,
    TimingMetrics,
    VisualMetrics,
    VisualizationStep,
)

logger = logging.getLogger("rice_leaf_api")

UPLOADS_DIR = Path(os.getenv("UPLOADS_DIR", str(BACKEND_DIR / "uploads")))
MAX_UPLOAD_BYTES = int(os.getenv("MAX_UPLOAD_BYTES", str(15 * 1024 * 1024)))  # 15 MB
ALLOWED_EXTENSIONS = {".jpg", ".jpeg", ".png", ".bmp", ".webp"}


@asynccontextmanager
async def lifespan(_app: FastAPI):
    """Initialize 3-table SQLite database, upload directory, and load ML model bundle once."""
    UPLOADS_DIR.mkdir(parents=True, exist_ok=True)
    init_db()
    model_service.load()
    logger.info(
        "Model %s + %s loaded from %s (classes=%s)",
        model_service.pipeline_name,
        model_service.classifier_name,
        model_service.bundle_path,
        model_service.class_names,
    )
    yield


app = FastAPI(
    title="Rice Leaf Disease Classification API",
    description=(
        "REST API untuk klasifikasi 3 penyakit daun padi "
        "(Bacterial leaf blight, Brown spot, Leaf smut) menggunakan "
        "Pipeline P1 (2-Stage Segmentation + ROI Color/Contrast Enhancement + 140 Fitur) "
        "dan model Ensemble_Voting (Soft Voting), dengan 3 tabel relasional SQLite "
        "(diseases, predictions, field_verifications)."
    ),
    version="1.1.0",
    lifespan=lifespan,
)

app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_credentials=False,
    allow_methods=["*"],
    allow_headers=["*"],
)

UPLOADS_DIR.mkdir(parents=True, exist_ok=True)
app.mount("/uploads", StaticFiles(directory=str(UPLOADS_DIR)), name="uploads")


def _to_history_item(record: Prediction) -> HistoryItem:
    image_url = f"/uploads/{Path(record.image_path).name}" if record.image_path else None
    verification = record.verification
    verified_class = (
        verification.verified_disease.name
        if (verification is not None and verification.verified_disease is not None)
        else None
    )
    return HistoryItem(
        id=record.id,
        created_at=record.created_at,
        updated_at=verification.updated_at if verification is not None else None,
        pipeline=record.pipeline,
        classifier=record.classifier,
        predicted_class=record.disease.name if record.disease is not None else "",
        confidence=record.confidence,
        probabilities=record.probabilities,
        leaf_area_ratio=record.leaf_area_ratio,
        lesion_ratio=record.lesion_ratio,
        preprocessing_ms=record.preprocessing_ms,
        prediction_ms=record.prediction_ms,
        total_ms=round(record.preprocessing_ms + record.prediction_ms, 2),
        image_path=record.image_path,
        image_url=image_url,
        location_label=verification.location_label if verification is not None else None,
        notes=verification.notes if verification is not None else None,
        verified_class=verified_class,
    )


def _get_prediction_with_relations(db: Session, history_id: int) -> Prediction | None:
    stmt = (
        select(Prediction)
        .options(
            joinedload(Prediction.disease),
            joinedload(Prediction.verification).joinedload(FieldVerification.verified_disease),
        )
        .where(Prediction.id == history_id)
    )
    return db.scalars(stmt).first()


@app.get("/health", response_model=HealthResponse, tags=["System"])
def health_check() -> HealthResponse:
    """Check server health, SQLite database connectivity, and active model status."""
    db_ok = check_db_connection()
    loaded = model_service.is_loaded
    return HealthResponse(
        status="ok" if (db_ok and loaded) else "degraded",
        database="connected" if db_ok else "disconnected",
        model_loaded=loaded,
        active_model=ModelInfo(
            pipeline=model_service.pipeline_name,
            classifier=model_service.classifier_name,
        ),
        class_names=model_service.class_names,
        input_image_size=InputImageSize(width=IMG_SIZE[0], height=IMG_SIZE[1]),
    )


@app.get("/diseases", response_model=DiseaseListResponse, tags=["Master Data"])
def list_diseases(db: Session = Depends(get_db)) -> DiseaseListResponse:
    """Return master reference data of the 3 target rice leaf diseases."""
    rows = db.scalars(select(Disease).order_by(asc(Disease.id))).all()
    return DiseaseListResponse(
        status="success",
        total=len(rows),
        items=[DiseaseItem.model_validate(row) for row in rows],
    )


@app.post("/predict", response_model=PredictResponse, tags=["Classification"])
async def predict_disease(
    file: UploadFile = File(..., description="File citra daun padi (JPG/PNG)"),
    db: Session = Depends(get_db),
) -> PredictResponse:
    """Classify a rice leaf image using Pipeline P1 + Ensemble_Voting and persist to `predictions`."""
    if not model_service.is_loaded:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="Model belum siap digunakan.",
        )

    if file.filename:
        ext = Path(file.filename).suffix.lower()
        if ext and ext not in ALLOWED_EXTENSIONS:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail=f"Ekstensi file '{ext}' tidak didukung. Gunakan JPG, PNG, BMP, atau WEBP.",
            )

    raw_bytes = await file.read()
    if not raw_bytes:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="File gambar kosong.",
        )
    if len(raw_bytes) > MAX_UPLOAD_BYTES:
        raise HTTPException(
            status_code=status.HTTP_413_CONTENT_TOO_LARGE,
            detail=f"Ukuran file melebihi batas maksimal ({MAX_UPLOAD_BYTES // (1024 * 1024)} MB).",
        )

    # 1. Preprocessing, 140-feature extraction, and 4-step Base64 visualization
    t_prep_start = time.perf_counter()
    try:
        img_bgr = decode_image_bytes(raw_bytes)
        p1_result = run_pipeline_p1(img_bgr)
    except ValueError as exc:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail=str(exc),
        ) from exc
    preprocessing_ms = round((time.perf_counter() - t_prep_start) * 1000.0, 2)

    # 2. Model inference
    inference = model_service.predict(p1_result.features)
    prediction_ms = inference.prediction_ms
    total_ms = round(preprocessing_ms + prediction_ms, 2)

    # 3. Resolve master disease foreign key
    disease = db.scalar(select(Disease).where(Disease.name == inference.predicted_class))
    if disease is None:
        disease = Disease(
            name=inference.predicted_class,
            pathogen="Unknown pathogen",
            description="Hasil klasifikasi penyakit daun padi.",
            recommendation="Lakukan pemeriksaan lanjutan bersama penyuluh pertanian.",
        )
        db.add(disease)
        db.flush()

    # 4. Save overlay image to uploads/ for history reference
    UPLOADS_DIR.mkdir(parents=True, exist_ok=True)
    saved_filename = f"{uuid.uuid4().hex}.png"
    saved_full_path = UPLOADS_DIR / saved_filename
    cv2.imwrite(str(saved_full_path), p1_result.overlay_bgr)
    relative_image_path = f"uploads/{saved_filename}"

    # 5. Persist prediction record in `predictions` table
    prediction_record = Prediction(
        disease_id=disease.id,
        pipeline=ACTIVE_PIPELINE,
        classifier=ACTIVE_CLASSIFIER,
        confidence=inference.confidence,
        probabilities=inference.probabilities,
        leaf_area_ratio=p1_result.leaf_area_ratio,
        lesion_ratio=p1_result.lesion_severity_ratio,
        preprocessing_ms=preprocessing_ms,
        prediction_ms=prediction_ms,
        image_path=relative_image_path,
    )
    db.add(prediction_record)
    db.commit()
    db.refresh(prediction_record)

    visualizations = [
        VisualizationStep(
            step=1,
            title="Citra Asli",
            subtitle=f"Input Resized ({IMG_SIZE[0]}x{IMG_SIZE[1]})",
            image_base64=p1_result.step_1_original_b64,
        ),
        VisualizationStep(
            step=2,
            title="Mask Daun (ROI)",
            subtitle=f"Luas Daun: {p1_result.leaf_area_ratio:.2f}",
            image_base64=p1_result.step_2_leaf_mask_b64,
        ),
        VisualizationStep(
            step=3,
            title="Mask Bercak",
            subtitle=f"Rasio Bercak: {p1_result.lesion_severity_ratio:.2f}",
            image_base64=p1_result.step_3_lesion_mask_b64,
        ),
        VisualizationStep(
            step=4,
            title="Overlay Deteksi",
            subtitle=f"Prediksi: {inference.predicted_class}",
            image_base64=p1_result.step_4_overlay_b64,
        ),
    ]

    return PredictResponse(
        status="success",
        history_id=prediction_record.id,
        model_info=ModelInfo(
            pipeline=ACTIVE_PIPELINE,
            classifier=ACTIVE_CLASSIFIER,
        ),
        prediction=PredictionDetail(
            predicted_class=inference.predicted_class,
            confidence=inference.confidence,
            probabilities=inference.probabilities,
        ),
        visual_metrics=VisualMetrics(
            leaf_area_ratio=p1_result.leaf_area_ratio,
            lesion_severity_ratio=p1_result.lesion_severity_ratio,
        ),
        timing_ms=TimingMetrics(
            preprocessing_ms=preprocessing_ms,
            prediction_ms=prediction_ms,
            total_ms=total_ms,
        ),
        benchmark_metrics_25fold=BenchmarkMetrics25Fold(**model_service.benchmark_metrics),
        visualizations_base64=visualizations,
    )


@app.get("/history", response_model=HistoryListResponse, tags=["History"])
def list_history(
    limit: int = Query(default=50, ge=1, le=200, description="Jumlah maksimal data yang dikembalikan"),
    offset: int = Query(default=0, ge=0, description="Jumlah data yang dilewati untuk paginasi"),
    db: Session = Depends(get_db),
) -> HistoryListResponse:
    """List prediction history ordered from newest to oldest (JOIN across 3 tables)."""
    total = db.scalar(select(func.count()).select_from(Prediction)) or 0
    rows = db.scalars(
        select(Prediction)
        .options(
            joinedload(Prediction.disease),
            joinedload(Prediction.verification).joinedload(FieldVerification.verified_disease),
        )
        .order_by(desc(Prediction.created_at), desc(Prediction.id))
        .offset(offset)
        .limit(limit)
    ).all()

    return HistoryListResponse(
        status="success",
        total=total,
        limit=limit,
        offset=offset,
        items=[_to_history_item(row) for row in rows],
    )


@app.get("/history/{history_id}", response_model=HistoryItem, tags=["History"])
def get_history_detail(
    history_id: int,
    db: Session = Depends(get_db),
) -> HistoryItem:
    """Retrieve a single prediction history entry by ID."""
    record = _get_prediction_with_relations(db, history_id)
    if record is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail=f"Riwayat prediksi dengan ID {history_id} tidak ditemukan.",
        )
    return _to_history_item(record)


@app.put("/history/{history_id}", response_model=HistoryUpdateResponse, tags=["History"])
def update_history(
    history_id: int,
    payload: HistoryUpdateRequest,
    db: Session = Depends(get_db),
) -> HistoryUpdateResponse:
    """Upsert field metadata (location_label, notes, verified_class) in `field_verifications`."""
    record = _get_prediction_with_relations(db, history_id)
    if record is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail=f"Riwayat prediksi dengan ID {history_id} tidak ditemukan.",
        )

    def _clean_optional(val: str | None) -> str | None:
        if val is None:
            return None
        stripped = val.strip()
        return stripped if stripped else None

    location_label = _clean_optional(payload.location_label)
    notes = _clean_optional(payload.notes)
    verified_class = _clean_optional(payload.verified_class)

    verified_disease_id: int | None = None
    if verified_class is not None:
        verified_disease = db.scalar(select(Disease).where(Disease.name == verified_class))
        if verified_disease is None:
            allowed_names = db.scalars(select(Disease.name).order_by(asc(Disease.id))).all()
            allowed = ", ".join(allowed_names)
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail=f"Nilai verified_class '{verified_class}' tidak valid. Pilih salah satu: {allowed}.",
            )
        verified_disease_id = verified_disease.id

    now = datetime.now(timezone.utc)
    if record.verification is None:
        record.verification = FieldVerification(
            prediction_id=record.id,
            verified_disease_id=verified_disease_id,
            location_label=location_label,
            notes=notes,
            updated_at=now,
        )
    else:
        record.verification.verified_disease_id = verified_disease_id
        record.verification.location_label = location_label
        record.verification.notes = notes
        record.verification.updated_at = now

    db.commit()
    refreshed = _get_prediction_with_relations(db, history_id)
    assert refreshed is not None

    return HistoryUpdateResponse(
        status="success",
        message=f"Riwayat prediksi ID {history_id} berhasil diperbarui.",
        item=_to_history_item(refreshed),
    )


@app.delete("/history/{history_id}", response_model=DeleteHistoryResponse, tags=["History"])
def delete_history(
    history_id: int,
    db: Session = Depends(get_db),
) -> DeleteHistoryResponse:
    """Delete a prediction entry (cascading to `field_verifications`) and remove its image file."""
    record = db.get(Prediction, history_id)
    if record is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail=f"Riwayat prediksi dengan ID {history_id} tidak ditemukan.",
        )

    image_path = record.image_path
    db.delete(record)
    db.commit()

    if image_path:
        candidate = UPLOADS_DIR / Path(image_path).name
        if candidate.is_file():
            try:
                candidate.unlink()
            except OSError as exc:
                logger.warning("Gagal menghapus file %s: %s", candidate, exc)

    return DeleteHistoryResponse(
        status="success",
        message=f"Riwayat prediksi ID {history_id} berhasil dihapus.",
        deleted_id=history_id,
    )
