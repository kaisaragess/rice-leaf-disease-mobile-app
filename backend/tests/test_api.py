"""End-to-end API & 3-table relational database tests for Rice Leaf Backend."""

from __future__ import annotations

import base64
from pathlib import Path

import cv2
import numpy as np
import pytest
from fastapi.testclient import TestClient
from sqlalchemy import create_engine, func, select, text
from sqlalchemy.orm import sessionmaker

from app import database as db_module
from app import main as main_module
from app.database import get_db, init_db
from app.models import Disease, FieldVerification, Prediction


def _encode_synthetic_leaf_bytes(ext: str = ".png") -> bytes:
    width, height = 480, 200
    img = np.full((height, width, 3), 245, dtype=np.uint8)
    cv2.ellipse(img, (width // 2, height // 2), (190, 50), 0, 0, 360, (38, 150, 62), -1)
    cv2.ellipse(img, (width // 2 - 40, height // 2), (25, 10), 0, 0, 360, (25, 60, 130), -1)
    cv2.circle(img, (width // 2 + 50, height // 2 + 4), 12, (20, 45, 90), -1)
    ok, buf = cv2.imencode(ext, img)
    assert ok
    return buf.tobytes()


@pytest.fixture()
def client(tmp_path: Path, monkeypatch: pytest.MonkeyPatch):
    """Create a TestClient backed by an isolated 3-table SQLite DB and uploads dir."""
    test_db_path = tmp_path / "test_history.db"
    test_uploads_dir = tmp_path / "uploads"
    test_uploads_dir.mkdir(parents=True, exist_ok=True)

    test_engine = create_engine(
        f"sqlite:///{test_db_path.as_posix()}",
        connect_args={"check_same_thread": False},
    )
    TestingSessionLocal = sessionmaker(autocommit=False, autoflush=False, bind=test_engine)

    monkeypatch.setattr(db_module, "engine", test_engine)
    monkeypatch.setattr(db_module, "SessionLocal", TestingSessionLocal)
    monkeypatch.setattr(main_module, "UPLOADS_DIR", test_uploads_dir)

    init_db(test_engine)

    def override_get_db():
        db = TestingSessionLocal()
        try:
            yield db
        finally:
            db.close()

    main_module.app.dependency_overrides[get_db] = override_get_db

    with TestClient(main_module.app) as test_client:
        yield test_client, test_uploads_dir, TestingSessionLocal

    main_module.app.dependency_overrides.clear()
    test_engine.dispose()


def test_health_and_diseases_master_endpoint(client):
    test_client, _, _ = client
    resp = test_client.get("/health", headers={"Origin": "http://localhost:3000"})
    assert resp.status_code == 200
    assert resp.headers.get("access-control-allow-origin") == "*"

    data = resp.json()
    assert data["status"] == "ok"
    assert data["database"] == "connected"
    assert data["model_loaded"] is True
    assert data["active_model"] == {"pipeline": "P1", "classifier": "Ensemble_Voting"}
    assert data["class_names"] == ["Bacterial leaf blight", "Brown spot", "Leaf smut"]
    assert data["input_image_size"] == {"width": 384, "height": 128}

    # Verify master table `diseases` via GET /diseases
    dis_resp = test_client.get("/diseases")
    assert dis_resp.status_code == 200
    dis_data = dis_resp.json()
    assert dis_data["total"] == 3
    names = [d["name"] for d in dis_data["items"]]
    assert names == ["Bacterial leaf blight", "Brown spot", "Leaf smut"]
    assert all(d["pathogen"] and d["description"] and d["recommendation"] for d in dis_data["items"])


def test_predict_endpoint_and_history_lifecycle(client):
    test_client, uploads_dir, SessionFactory = client
    png_bytes = _encode_synthetic_leaf_bytes(".png")
    jpg_bytes = _encode_synthetic_leaf_bytes(".jpg")

    # 1. Predict PNG image
    resp1 = test_client.post(
        "/predict",
        files={"file": ("leaf_sample_1.png", png_bytes, "image/png")},
    )
    assert resp1.status_code == 200
    body1 = resp1.json()

    assert body1["status"] == "success"
    assert isinstance(body1["history_id"], int) and body1["history_id"] >= 1
    assert body1["model_info"] == {"pipeline": "P1", "classifier": "Ensemble_Voting"}

    pred = body1["prediction"]
    expected_classes = {"Bacterial leaf blight", "Brown spot", "Leaf smut"}
    assert pred["predicted_class"] in expected_classes
    assert 0.0 <= pred["confidence"] <= 1.0
    assert set(pred["probabilities"].keys()) == expected_classes
    assert pytest.approx(sum(pred["probabilities"].values()), abs=0.01) == 1.0

    vm = body1["visual_metrics"]
    assert 0.0 < vm["leaf_area_ratio"] < 1.0
    assert vm["lesion_severity_ratio"] >= 0.0

    tm = body1["timing_ms"]
    assert tm["preprocessing_ms"] > 0
    assert tm["prediction_ms"] >= 0
    assert tm["total_ms"] == pytest.approx(tm["preprocessing_ms"] + tm["prediction_ms"], abs=0.02)

    bm = body1["benchmark_metrics_25fold"]
    assert bm["macro_f1"] == 0.8542
    assert bm["balanced_accuracy"] == 0.8567
    assert bm["accuracy"] == 0.8567
    assert bm["precision"] == 0.861
    assert bm["recall"] == 0.8567
    assert bm["f1_score"] == 0.8542

    visuals = body1["visualizations_base64"]
    assert len(visuals) == 4
    assert [v["step"] for v in visuals] == [1, 2, 3, 4]
    assert [v["title"] for v in visuals] == [
        "Citra Asli",
        "Mask Daun (ROI)",
        "Mask Bercak",
        "Overlay Deteksi",
    ]
    for v in visuals:
        raw = base64.b64decode(v["image_base64"])
        img = cv2.imdecode(np.frombuffer(raw, np.uint8), cv2.IMREAD_UNCHANGED)
        assert img is not None
        assert img.shape[:2] == (128, 384)

    # 2. Predict second JPG image
    resp2 = test_client.post(
        "/predict",
        files={"file": ("leaf_sample_2.jpg", jpg_bytes, "image/jpeg")},
    )
    assert resp2.status_code == 200
    body2 = resp2.json()
    assert body2["history_id"] > body1["history_id"]

    # 3. List history (newest first + pagination)
    hist_resp = test_client.get("/history?limit=10&offset=0")
    assert hist_resp.status_code == 200
    hist_data = hist_resp.json()
    assert hist_data["status"] == "success"
    assert hist_data["total"] == 2
    assert len(hist_data["items"]) == 2
    assert hist_data["items"][0]["id"] == body2["history_id"]
    assert hist_data["items"][1]["id"] == body1["history_id"]

    page_resp = test_client.get("/history?limit=1&offset=1")
    assert page_resp.status_code == 200
    page_data = page_resp.json()
    assert page_data["total"] == 2
    assert len(page_data["items"]) == 1
    assert page_data["items"][0]["id"] == body1["history_id"]

    # 4. Get history detail and verify overlay file saved in uploads/
    detail_resp = test_client.get(f"/history/{body1['history_id']}")
    assert detail_resp.status_code == 200
    detail_item = detail_resp.json()
    assert detail_item["location_label"] is None
    assert detail_item["notes"] is None
    assert detail_item["verified_class"] is None
    assert detail_item["updated_at"] is None
    saved_filename = Path(detail_item["image_path"]).name
    saved_file = uploads_dir / saved_filename
    assert saved_file.is_file()

    # 4b. Update history metadata (PUT /history/{history_id} -> writes to `field_verifications`)
    upd_resp = test_client.put(
        f"/history/{body1['history_id']}",
        json={
            "location_label": "Petak B2 - Varietas Ciherang",
            "notes": "Sudah dilakukan penyemprotan, pantau 3 hari lagi.",
            "verified_class": "Brown spot",
        },
    )
    assert upd_resp.status_code == 200
    upd_data = upd_resp.json()
    assert upd_data["status"] == "success"
    assert upd_data["item"]["location_label"] == "Petak B2 - Varietas Ciherang"
    assert upd_data["item"]["notes"] == "Sudah dilakukan penyemprotan, pantau 3 hari lagi."
    assert upd_data["item"]["verified_class"] == "Brown spot"
    assert upd_data["item"]["updated_at"] is not None

    with SessionFactory() as db:
        assert db.scalar(select(func.count()).select_from(FieldVerification)) == 1

    # Verify update persisted on GET /history/{id}
    after_upd = test_client.get(f"/history/{body1['history_id']}").json()
    assert after_upd["location_label"] == "Petak B2 - Varietas Ciherang"
    assert after_upd["verified_class"] == "Brown spot"

    # Invalid verified_class -> 400
    bad_upd = test_client.put(
        f"/history/{body1['history_id']}",
        json={"verified_class": "Unknown disease"},
    )
    assert bad_upd.status_code == 400

    # Nonexistent ID -> 404
    missing_upd = test_client.put(
        "/history/999999",
        json={"notes": "test"},
    )
    assert missing_upd.status_code == 404

    # Clearing fields with empty/null values works cleanly
    clear_upd = test_client.put(
        f"/history/{body1['history_id']}",
        json={"location_label": "   ", "notes": None, "verified_class": ""},
    )
    assert clear_upd.status_code == 200
    assert clear_upd.json()["item"]["location_label"] is None
    assert clear_upd.json()["item"]["notes"] is None
    assert clear_upd.json()["item"]["verified_class"] is None

    # 5. Delete history item & confirm CASCADE delete on `field_verifications` + file cleanup
    del_resp = test_client.delete(f"/history/{body1['history_id']}")
    assert del_resp.status_code == 200
    del_data = del_resp.json()
    assert del_data["status"] == "success"
    assert del_data["deleted_id"] == body1["history_id"]
    assert not saved_file.exists()

    with SessionFactory() as db:
        assert db.scalar(select(func.count()).select_from(FieldVerification)) == 0
        assert db.scalar(select(func.count()).select_from(Prediction)) == 1

    # Confirm 404 after deletion
    assert test_client.get(f"/history/{body1['history_id']}").status_code == 404
    assert test_client.delete(f"/history/{body1['history_id']}").status_code == 404


def test_predict_validation_errors(client, monkeypatch: pytest.MonkeyPatch):
    test_client, _, _ = client

    resp_empty = test_client.post(
        "/predict",
        files={"file": ("empty.jpg", b"", "image/jpeg")},
    )
    assert resp_empty.status_code == 400

    resp_ext = test_client.post(
        "/predict",
        files={"file": ("notes.txt", b"hello world", "text/plain")},
    )
    assert resp_ext.status_code == 400

    resp_corrupt = test_client.post(
        "/predict",
        files={"file": ("broken.jpg", b"not-a-jpeg-file", "image/jpeg")},
    )
    assert resp_corrupt.status_code == 400

    monkeypatch.setattr(main_module, "MAX_UPLOAD_BYTES", 100)
    resp_large = test_client.post(
        "/predict",
        files={"file": ("big.png", _encode_synthetic_leaf_bytes(".png"), "image/png")},
    )
    assert resp_large.status_code == 413

    resp_missing = test_client.post("/predict")
    assert resp_missing.status_code == 422


def test_legacy_single_table_migration(tmp_path: Path):
    """Verify legacy `prediction_history` table migrates cleanly to the 3 normalized tables."""
    db_path = tmp_path / "legacy.db"
    eng = create_engine(
        f"sqlite:///{db_path.as_posix()}",
        connect_args={"check_same_thread": False},
    )
    with eng.begin() as conn:
        conn.execute(
            text(
                """
                CREATE TABLE prediction_history (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    created_at DATETIME NOT NULL,
                    pipeline VARCHAR(64) NOT NULL,
                    classifier VARCHAR(64) NOT NULL,
                    predicted_class VARCHAR(128) NOT NULL,
                    confidence FLOAT NOT NULL,
                    probabilities JSON NOT NULL,
                    leaf_area_ratio FLOAT NOT NULL,
                    lesion_ratio FLOAT NOT NULL,
                    preprocessing_ms FLOAT NOT NULL,
                    prediction_ms FLOAT NOT NULL,
                    image_path VARCHAR(255),
                    updated_at DATETIME,
                    location_label VARCHAR(120),
                    notes TEXT,
                    verified_class VARCHAR(128)
                )
                """
            )
        )
        conn.execute(
            text(
                """
                INSERT INTO prediction_history (
                    id, created_at, pipeline, classifier, predicted_class, confidence,
                    probabilities, leaf_area_ratio, lesion_ratio, preprocessing_ms,
                    prediction_ms, image_path, updated_at, location_label, notes, verified_class
                ) VALUES (
                    1, '2026-12-04 16:54:00', 'P1', 'Ensemble_Voting', 'Bacterial leaf blight', 0.931,
                    '{"Bacterial leaf blight": 0.931, "Brown spot": 0.06, "Leaf smut": 0.009}',
                    0.386, 0.165, 92.6, 60.5, 'uploads/sample.png',
                    '2026-12-04 17:00:00', 'DWS', 'Sudah aman', 'Bacterial leaf blight'
                )
                """
            )
        )

    init_db(eng)

    with eng.connect() as conn:
        tables = sorted(
            r[0]
            for r in conn.execute(
                text("SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%'")
            ).fetchall()
        )
        assert tables == ["diseases", "field_verifications", "predictions"]

    SessionFactory = sessionmaker(bind=eng)
    with SessionFactory() as db:
        assert db.scalar(select(func.count()).select_from(Disease)) == 3
        pred = db.get(Prediction, 1)
        assert pred is not None
        assert pred.disease.name == "Bacterial leaf blight"
        assert pred.verification is not None
        assert pred.verification.location_label == "DWS"
        assert pred.verification.notes == "Sudah aman"
        assert pred.verification.verified_disease is not None
        assert pred.verification.verified_disease.name == "Bacterial leaf blight"

    eng.dispose()
