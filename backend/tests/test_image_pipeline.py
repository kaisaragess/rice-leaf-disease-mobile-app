"""Unit tests for the P1 image processing & 140-feature extraction pipeline."""

from __future__ import annotations

import base64
from pathlib import Path

import cv2
import numpy as np
import pytest
from scipy.stats import skew
from skimage.feature import graycomatrix, graycoprops

from app.image_pipeline import (
    IMG_SIZE,
    decode_image_bytes,
    detect_lesion_mask,
    get_clean_leaf_mask,
    run_pipeline_p1,
)


def make_synthetic_rice_leaf_bgr(width: int = 640, height: int = 240) -> np.ndarray:
    """Create a synthetic rice leaf image on white background with brown spots & edge shadow."""
    img = np.full((height, width, 3), 245, dtype=np.uint8)  # White paper background

    # Subtle gray shadow strip along bottom edge (should be suppressed by Stage 1)
    img[height - 30 : height - 10, 40 : width - 40] = (180, 175, 180)

    # Green horizontal rice leaf in center (BGR: low B, high G, medium R -> Lab b > 133, HSV S > 35)
    cv2.ellipse(
        img,
        center=(width // 2, height // 2),
        axes=(width // 2 - 40, height // 4),
        angle=0,
        startAngle=0,
        endAngle=360,
        color=(40, 155, 65),
        thickness=-1,
    )

    # Add realistic brown/dark lesion spots inside the leaf
    cv2.ellipse(img, (width // 3, height // 2), (24, 10), 0, 0, 360, (25, 65, 130), -1)
    cv2.circle(img, (width // 2 + 40, height // 2 - 5), 14, (20, 45, 95), -1)
    cv2.ellipse(img, (2 * width // 3, height // 2 + 6), (30, 8), 10, 0, 360, (60, 145, 185), -1)

    return img


def test_pipeline_p1_feature_count_and_visuals():
    img = make_synthetic_rice_leaf_bgr()
    result = run_pipeline_p1(img)

    assert result.features.shape == (140,)
    assert result.features.dtype == np.float32
    assert np.all(np.isfinite(result.features))
    assert 0.1 < result.leaf_area_ratio < 0.8
    assert result.lesion_severity_ratio > 0.0

    # Verify all 4 Base64 visualizations decode to 384x128 images
    for b64_str in [
        result.step_1_original_b64,
        result.step_2_leaf_mask_b64,
        result.step_3_lesion_mask_b64,
        result.step_4_overlay_b64,
    ]:
        raw = base64.b64decode(b64_str)
        decoded = cv2.imdecode(np.frombuffer(raw, np.uint8), cv2.IMREAD_UNCHANGED)
        assert decoded is not None
        assert decoded.shape[0] == IMG_SIZE[1]  # height = 128
        assert decoded.shape[1] == IMG_SIZE[0]  # width = 384


def test_pipeline_p1_exact_parity_with_fungsi_reference():
    """Ensure run_pipeline_p1 matches fungsi-fungsi.txt extract_features_from_image(mode='P1')."""
    fungsi_path = Path(__file__).resolve().parents[2] / "fungsi-fungsi.txt"
    if not fungsi_path.is_file():
        pytest.skip("fungsi-fungsi.txt not found in repository root")

    namespace = {
        "cv2": cv2,
        "np": np,
        "skew": skew,
        "graycomatrix": graycomatrix,
        "graycoprops": graycoprops,
    }
    exec(fungsi_path.read_text(encoding="utf-8"), namespace)
    ref_extract = namespace["extract_features_from_image"]

    img = make_synthetic_rice_leaf_bgr()
    ref_features = ref_extract(img, mode="P1")
    app_result = run_pipeline_p1(img)

    assert app_result.features.shape == ref_features.shape == (140,)
    np.testing.assert_allclose(app_result.features, ref_features, rtol=1e-5, atol=1e-5)


def test_stage1_and_stage2_edge_cases():
    # Pure white image (no leaf) should produce zero leaf mask and finite 140 features
    white = np.full((128, 384, 3), 255, dtype=np.uint8)
    res_white = run_pipeline_p1(white)
    assert res_white.features.shape == (140,)
    assert np.all(np.isfinite(res_white.features))
    assert res_white.leaf_area_ratio == 0.0
    assert res_white.lesion_severity_ratio == 0.0

    # Pure black image
    black = np.zeros((100, 100, 3), dtype=np.uint8)
    res_black = run_pipeline_p1(black)
    assert res_black.features.shape == (140,)
    assert np.all(np.isfinite(res_black.features))

    # Leaf mask & lesion mask helper checks
    leaf = make_synthetic_rice_leaf_bgr(384, 128)
    leaf_mask = get_clean_leaf_mask(leaf)
    lesion_mask = detect_lesion_mask(leaf, leaf_mask)
    assert leaf_mask.shape == (128, 384)
    assert lesion_mask.shape == (128, 384)
    assert np.count_nonzero(leaf_mask) > 0
    assert np.count_nonzero(lesion_mask) > 0


def test_decode_image_bytes_validation():
    with pytest.raises(ValueError, match="kosong"):
        decode_image_bytes(b"")

    with pytest.raises(ValueError, match="tidak valid"):
        decode_image_bytes(b"not-a-valid-image-content")
