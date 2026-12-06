"""Model bundle loader and inference service for P1 + Ensemble_Voting."""

from __future__ import annotations

import os
import time
from dataclasses import dataclass
from pathlib import Path
from typing import Any

import joblib
import numpy as np

ACTIVE_PIPELINE = "P1"
ACTIVE_CLASSIFIER = "Ensemble_Voting"

BACKEND_DIR = Path(__file__).resolve().parent.parent
DEFAULT_BUNDLE_CANDIDATES = [
    BACKEND_DIR / "models" / "rice_leaf_backend_bundle.joblib",
    BACKEND_DIR / "models" / "rice_leaf_backend_bundle_fix.joblib",
    BACKEND_DIR.parent / "rice_leaf_backend_bundle_fix.joblib",
]

# Static 25-Fold CV benchmark metrics (P1 + Ensemble_Voting) verified from
# eksperimen_25fold_lengkap_dengan_ablation.csv and model bundle metadata.
DEFAULT_BENCHMARK_METRICS = {
    "note": "Metrik evaluasi statis 25-Fold CV untuk P1 + Ensemble_Voting",
    "macro_f1": 0.8542,
    "balanced_accuracy": 0.8567,
    "accuracy": 0.8567,
    "precision": 0.8610,
    "recall": 0.8567,
    "f1_score": 0.8542,
}


@dataclass
class InferenceResult:
    predicted_class: str
    confidence: float
    probabilities: dict[str, float]
    prediction_ms: float


class RiceLeafModelService:
    """Holds the active scikit-learn estimator and metadata in memory."""

    def __init__(self) -> None:
        self.estimator: Any = None
        self.class_names: list[str] = []
        self.label_encoder: Any = None
        self.pipeline_name: str = ACTIVE_PIPELINE
        self.classifier_name: str = ACTIVE_CLASSIFIER
        self.benchmark_metrics: dict[str, Any] = dict(DEFAULT_BENCHMARK_METRICS)
        self.bundle_path: Path | None = None

    @property
    def is_loaded(self) -> bool:
        return self.estimator is not None and len(self.class_names) > 0

    def _resolve_bundle_path(self, explicit_path: str | Path | None = None) -> Path:
        env_path = os.getenv("MODEL_BUNDLE_PATH")
        if explicit_path:
            p = Path(explicit_path)
            if p.is_file():
                return p
            raise FileNotFoundError(f"Model bundle tidak ditemukan di: {p}")

        if env_path:
            p = Path(env_path)
            if p.is_file():
                return p
            raise FileNotFoundError(f"MODEL_BUNDLE_PATH tidak ditemukan: {p}")

        for candidate in DEFAULT_BUNDLE_CANDIDATES:
            if candidate.is_file():
                return candidate

        searched = ", ".join(str(c) for c in DEFAULT_BUNDLE_CANDIDATES)
        raise FileNotFoundError(f"Model bundle tidak ditemukan. Lokasi yang dicek: {searched}")

    def load(self, explicit_path: str | Path | None = None) -> None:
        """Load rice_leaf_backend_bundle.joblib once into memory."""
        bundle_path = self._resolve_bundle_path(explicit_path)
        bundle = joblib.load(bundle_path)

        try:
            model_entry = bundle["models"][ACTIVE_PIPELINE][ACTIVE_CLASSIFIER]
            estimator = model_entry["estimator"]
        except KeyError as exc:
            raise RuntimeError(
                f"Model {ACTIVE_PIPELINE} + {ACTIVE_CLASSIFIER} tidak ditemukan di bundel {bundle_path}."
            ) from exc

        class_names = list(bundle["class_names"])
        self.estimator = estimator
        self.class_names = class_names
        self.label_encoder = bundle.get("label_encoder")
        self.bundle_path = bundle_path

        # Update benchmark metrics from bundle if available
        cv_macro_f1 = model_entry.get("cv_best_score")
        cv_bal_acc = model_entry.get("cv_balanced_acc")
        metrics = dict(DEFAULT_BENCHMARK_METRICS)
        if cv_macro_f1 is not None:
            metrics["macro_f1"] = round(float(cv_macro_f1), 4)
            metrics["f1_score"] = round(float(cv_macro_f1), 4)
        if cv_bal_acc is not None:
            metrics["balanced_accuracy"] = round(float(cv_bal_acc), 4)
            metrics["accuracy"] = round(float(cv_bal_acc), 4)
            metrics["recall"] = round(float(cv_bal_acc), 4)
        self.benchmark_metrics = metrics

    def _map_class_label(self, raw_label: Any) -> str:
        if isinstance(raw_label, (int, np.integer)):
            idx = int(raw_label)
            if 0 <= idx < len(self.class_names):
                return self.class_names[idx]
        if self.label_encoder is not None:
            try:
                return str(self.label_encoder.inverse_transform([raw_label])[0])
            except Exception:
                pass
        return str(raw_label)

    def predict(self, features: np.ndarray) -> InferenceResult:
        """Run inference on a 1D (140,) or 2D (1, 140) feature vector."""
        if not self.is_loaded:
            raise RuntimeError("Model belum dimuat ke memori.")

        x = np.asarray(features, dtype=np.float32)
        if x.ndim == 1:
            x = x.reshape(1, -1)

        t0 = time.perf_counter()
        pred_raw = self.estimator.predict(x)[0]
        proba_row = self.estimator.predict_proba(x)[0]
        prediction_ms = (time.perf_counter() - t0) * 1000.0

        estimator_classes = getattr(self.estimator, "classes_", list(range(len(self.class_names))))
        probabilities: dict[str, float] = {}
        for cls_id, prob in zip(estimator_classes, proba_row):
            label = self._map_class_label(cls_id)
            probabilities[label] = round(float(prob), 4)

        # Ensure consistent ordering following bundle['class_names']
        ordered_probabilities = {
            name: probabilities.get(name, 0.0) for name in self.class_names
        }

        predicted_class = self._map_class_label(pred_raw)
        confidence = round(float(max(proba_row)), 4)

        return InferenceResult(
            predicted_class=predicted_class,
            confidence=confidence,
            probabilities=ordered_probabilities,
            prediction_ms=round(prediction_ms, 2),
        )


model_service = RiceLeafModelService()
