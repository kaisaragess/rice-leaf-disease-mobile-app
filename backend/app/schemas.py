"""Pydantic request/response schemas for the Rice Leaf Disease Classification API."""

from datetime import datetime
from typing import Dict, List, Optional

from pydantic import BaseModel, ConfigDict, Field


class ModelInfo(BaseModel):
    pipeline: str = Field(..., examples=["P1"])
    classifier: str = Field(..., examples=["Ensemble_Voting"])


class InputImageSize(BaseModel):
    width: int = Field(..., examples=[384])
    height: int = Field(..., examples=[128])


class HealthResponse(BaseModel):
    status: str = Field(..., examples=["ok"])
    database: str = Field(..., examples=["connected"])
    model_loaded: bool = Field(..., examples=[True])
    active_model: ModelInfo
    class_names: List[str] = Field(
        ..., examples=[["Bacterial leaf blight", "Brown spot", "Leaf smut"]]
    )
    input_image_size: InputImageSize


class PredictionDetail(BaseModel):
    predicted_class: str = Field(..., examples=["Bacterial leaf blight"])
    confidence: float = Field(..., ge=0.0, le=1.0, examples=[0.9124])
    probabilities: Dict[str, float] = Field(
        ...,
        examples=[
            {
                "Bacterial leaf blight": 0.9124,
                "Brown spot": 0.0612,
                "Leaf smut": 0.0264,
            }
        ],
    )


class VisualMetrics(BaseModel):
    leaf_area_ratio: float = Field(..., ge=0.0, le=1.0, examples=[0.42])
    lesion_severity_ratio: float = Field(..., ge=0.0, examples=[0.37])


class TimingMetrics(BaseModel):
    preprocessing_ms: float = Field(..., ge=0.0, examples=[84.52])
    prediction_ms: float = Field(..., ge=0.0, examples=[6.18])
    total_ms: float = Field(..., ge=0.0, examples=[90.70])


class BenchmarkMetrics25Fold(BaseModel):
    note: str = Field(
        ...,
        examples=["Metrik evaluasi statis 25-Fold CV untuk P1 + Ensemble_Voting"],
    )
    macro_f1: float = Field(..., ge=0.0, le=1.0, examples=[0.8542])
    balanced_accuracy: float = Field(..., ge=0.0, le=1.0, examples=[0.8567])
    accuracy: float = Field(..., ge=0.0, le=1.0, examples=[0.8567])
    precision: float = Field(..., ge=0.0, le=1.0, examples=[0.8610])
    recall: float = Field(..., ge=0.0, le=1.0, examples=[0.8567])
    f1_score: float = Field(..., ge=0.0, le=1.0, examples=[0.8542])


class VisualizationStep(BaseModel):
    step: int = Field(..., ge=1, le=4, examples=[1])
    title: str = Field(..., examples=["Citra Asli"])
    subtitle: str = Field(..., examples=["Input Resized (384x128)"])
    image_base64: str = Field(..., description="Base64-encoded PNG image")


class PredictResponse(BaseModel):
    status: str = Field(default="success", examples=["success"])
    history_id: int = Field(..., examples=[1])
    model_info: ModelInfo
    prediction: PredictionDetail
    visual_metrics: VisualMetrics
    timing_ms: TimingMetrics
    benchmark_metrics_25fold: BenchmarkMetrics25Fold
    visualizations_base64: List[VisualizationStep]


class HistoryItem(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: int
    created_at: datetime
    updated_at: Optional[datetime] = None
    pipeline: str
    classifier: str
    predicted_class: str
    confidence: float
    probabilities: Dict[str, float]
    leaf_area_ratio: float
    lesion_ratio: float
    preprocessing_ms: float
    prediction_ms: float
    total_ms: float
    image_path: Optional[str] = None
    image_url: Optional[str] = None
    location_label: Optional[str] = None
    notes: Optional[str] = None
    verified_class: Optional[str] = None


class HistoryUpdateRequest(BaseModel):
    location_label: Optional[str] = Field(
        default=None,
        max_length=120,
        description="Nama petak atau lokasi sawah",
        examples=["Petak B2 - Varietas Ciherang"],
    )
    notes: Optional[str] = Field(
        default=None,
        max_length=1000,
        description="Catatan lapangan atau tindakan penanganan",
        examples=["Sudah diberi perlakuan, pantau kembali 3 hari lagi."],
    )
    verified_class: Optional[str] = Field(
        default=None,
        description="Label verifikasi manual oleh pakar/pengguna (salah satu dari 3 kelas target)",
        examples=["Bacterial leaf blight"],
    )


class HistoryUpdateResponse(BaseModel):
    status: str = Field(default="success", examples=["success"])
    message: str = Field(..., examples=["Riwayat prediksi berhasil diperbarui."])
    item: HistoryItem


class HistoryListResponse(BaseModel):
    status: str = Field(default="success", examples=["success"])
    total: int = Field(..., ge=0, examples=[12])
    limit: int = Field(..., ge=1, examples=[50])
    offset: int = Field(..., ge=0, examples=[0])
    items: List[HistoryItem]


class DeleteHistoryResponse(BaseModel):
    status: str = Field(default="success", examples=["success"])
    message: str = Field(..., examples=["Riwayat prediksi berhasil dihapus."])
    deleted_id: int = Field(..., examples=[1])


class DiseaseItem(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: int = Field(..., examples=[1])
    name: str = Field(..., examples=["Bacterial leaf blight"])
    pathogen: str = Field(..., examples=["Xanthomonas oryzae"])
    description: str
    recommendation: str


class DiseaseListResponse(BaseModel):
    status: str = Field(default="success", examples=["success"])
    total: int = Field(..., ge=0, examples=[3])
    items: List[DiseaseItem]
