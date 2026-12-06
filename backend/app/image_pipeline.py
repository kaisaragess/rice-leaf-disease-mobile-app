"""Image processing pipeline P1 for Rice Leaf Disease Classification.

Replicates the exact P1 2-stage segmentation + ROI-based color/contrast enhancement
+ 140-feature extraction pipeline used during model training, and generates the
4 Base64-encoded visualization stages for the client UI.
"""

from __future__ import annotations

import base64
from dataclasses import dataclass

import cv2
import numpy as np
from scipy.stats import skew
from skimage.feature import graycomatrix, graycoprops

IMG_SIZE = (384, 128)  # (Width, Height) proportional to rice leaves


@dataclass
class PipelineP1Result:
    """Output container for the P1 preprocessing and feature extraction pipeline."""

    features: np.ndarray
    leaf_area_ratio: float
    lesion_severity_ratio: float
    step_1_original_b64: str
    step_2_leaf_mask_b64: str
    step_3_lesion_mask_b64: str
    step_4_overlay_b64: str
    overlay_bgr: np.ndarray


def decode_image_bytes(image_bytes: bytes) -> np.ndarray:
    """Decode raw uploaded image bytes into an OpenCV BGR numpy array."""
    if not image_bytes:
        raise ValueError("File gambar kosong.")
    arr = np.frombuffer(image_bytes, dtype=np.uint8)
    img_bgr = cv2.imdecode(arr, cv2.IMREAD_COLOR)
    if img_bgr is None or img_bgr.size == 0:
        raise ValueError("Format gambar tidak valid atau file gambar rusak.")
    return img_bgr


def encode_image_base64(img: np.ndarray, ext: str = ".png") -> str:
    """Encode an OpenCV image array to a Base64 string (without data URI prefix)."""
    ok, buffer = cv2.imencode(ext, img)
    if not ok:
        raise RuntimeError(f"Gagal meng-encode gambar ke format {ext}.")
    return base64.b64encode(buffer.tobytes()).decode("ascii")


def get_clean_leaf_mask(img_bgr: np.ndarray) -> np.ndarray:
    """Stage 1: Shadow-resistant and orientation-safe leaf segmentation."""
    hsv = cv2.cvtColor(img_bgr, cv2.COLOR_BGR2HSV)
    lab = cv2.cvtColor(img_bgr, cv2.COLOR_BGR2LAB)

    s_ch = hsv[:, :, 1]
    v_ch = hsv[:, :, 2]
    b_ch = lab[:, :, 2]  # Lab 'b' channel: >128 indicates yellow/green leaf pigment

    _, mask_s = cv2.threshold(s_ch, 0, 255, cv2.THRESH_BINARY + cv2.THRESH_OTSU)
    _, mask_b = cv2.threshold(b_ch, 0, 255, cv2.THRESH_BINARY + cv2.THRESH_OTSU)

    if np.mean(np.concatenate([mask_s[:3, :].flatten(), mask_s[-3:, :].flatten()])) > 127:
        mask_s = cv2.bitwise_not(mask_s)
    if np.mean(np.concatenate([mask_b[:3, :].flatten(), mask_b[-3:, :].flatten()])) > 127:
        mask_b = cv2.bitwise_not(mask_b)

    # Anti-shadow gate: genuine leaf has yellow-green pigment (b > 133) & saturation (S > 35)
    non_shadow = (s_ch > 35) & (b_ch > 133) & (v_ch < 245)
    mask_non_shadow = np.where(non_shadow, 255, 0).astype(np.uint8)

    combined = cv2.bitwise_and(cv2.bitwise_or(mask_s, mask_b), mask_non_shadow)

    kernel_open = cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (5, 5))
    kernel_close = cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (9, 9))
    opened = cv2.morphologyEx(combined, cv2.MORPH_OPEN, kernel_open, iterations=1)
    closed = cv2.morphologyEx(opened, cv2.MORPH_CLOSE, kernel_close, iterations=2)

    num_labels, labels, stats_cc, centroids = cv2.connectedComponentsWithStats(closed, connectivity=8)
    if num_labels > 1:
        h_img = img_bgr.shape[0]
        best_label = 1 + int(
            np.argmax(
                [
                    stats_cc[i, cv2.CC_STAT_AREA]
                    * (1.0 - 0.5 * abs(centroids[i][1] - h_img / 2.0) / (h_img / 2.0))
                    for i in range(1, num_labels)
                ]
            )
        )
        leaf_mask = np.where(labels == best_label, 255, 0).astype(np.uint8)
    else:
        leaf_mask = closed

    contours, _ = cv2.findContours(leaf_mask, cv2.RETR_EXTERNAL, cv2.CHAIN_APPROX_SIMPLE)
    leaf_mask_filled = np.zeros_like(leaf_mask)
    cv2.drawContours(leaf_mask_filled, contours, -1, 255, thickness=cv2.FILLED)
    return leaf_mask_filled


def detect_lesion_mask(img_bgr: np.ndarray, leaf_mask: np.ndarray) -> np.ndarray:
    """Stage 2: Lesion segmentation with vertical edge erosion to suppress leaf border shadows."""
    hsv = cv2.cvtColor(img_bgr, cv2.COLOR_BGR2HSV)
    lab = cv2.cvtColor(img_bgr, cv2.COLOR_BGR2LAB)

    kernel_edge_vertical = cv2.getStructuringElement(cv2.MORPH_RECT, (3, 9))
    inner_leaf_mask = cv2.erode(leaf_mask, kernel_edge_vertical, iterations=1)
    if np.count_nonzero(inner_leaf_mask) < 200:
        inner_leaf_mask = leaf_mask.copy()

    leaf_px = inner_leaf_mask > 0
    if np.count_nonzero(leaf_px) < 50:
        return np.zeros_like(leaf_mask)

    h_ch, s_ch = hsv[:, :, 0].astype(np.float32), hsv[:, :, 1].astype(np.float32)
    l_ch, a_ch = lab[:, :, 0].astype(np.float32), lab[:, :, 1].astype(np.float32)

    med_a, std_a = np.median(a_ch[leaf_px]), max(float(np.std(a_ch[leaf_px])), 2.5)
    med_l, std_l = np.median(l_ch[leaf_px]), max(float(np.std(l_ch[leaf_px])), 4.0)

    cond_brown_hsv = (h_ch < 28) & (s_ch > 45)
    cond_brown_lab = a_ch > (med_a + max(3.5, 0.90 * std_a))
    cond_blight_pale = (h_ch < 32) & (l_ch > (med_l + 0.5 * std_l)) & (a_ch > (med_a + 1.8))
    cond_dark_spot = (l_ch < (med_l - max(12.0, 1.45 * std_l))) & (a_ch > (med_a + 1.0))

    lesion_combined = (cond_brown_hsv | cond_brown_lab | cond_blight_pale | cond_dark_spot) & leaf_px
    lesion_mask = np.where(lesion_combined, 255, 0).astype(np.uint8)

    k_clean = cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (3, 3))
    lesion_mask = cv2.morphologyEx(lesion_mask, cv2.MORPH_OPEN, k_clean, iterations=1)
    lesion_mask = cv2.morphologyEx(lesion_mask, cv2.MORPH_CLOSE, k_clean, iterations=1)
    return lesion_mask


def create_lesion_overlay(
    img_bgr: np.ndarray, leaf_mask: np.ndarray, lesion_mask: np.ndarray
) -> np.ndarray:
    """Create isolated leaf visualization with semi-transparent red lesion highlight and yellow contour."""
    isolated = cv2.bitwise_and(img_bgr, img_bgr, mask=leaf_mask)
    overlay = isolated.copy()

    red_layer = np.zeros_like(isolated)
    red_layer[:, :] = (0, 0, 255)  # Red in BGR
    lesion_bool = lesion_mask > 0
    if np.any(lesion_bool):
        overlay[lesion_bool] = cv2.addWeighted(isolated, 0.55, red_layer, 0.45, 0)[lesion_bool]

    contours, _ = cv2.findContours(lesion_mask, cv2.RETR_EXTERNAL, cv2.CHAIN_APPROX_SIMPLE)
    cv2.drawContours(overlay, contours, -1, (0, 255, 255), 1)
    return overlay


def apply_gray_world(img_bgr: np.ndarray, mask: np.ndarray | None = None) -> np.ndarray:
    """Damped Gray World illumination normalization with gain clamping (0.80 - 1.20)."""
    img_float = img_bgr.astype(np.float32)
    if mask is not None and np.count_nonzero(mask) > 200:
        m = mask > 0
        avg_b = float(np.mean(img_float[:, :, 0][m]))
        avg_g = float(np.mean(img_float[:, :, 1][m]))
        avg_r = float(np.mean(img_float[:, :, 2][m]))
    else:
        avg_b = float(np.mean(img_float[:, :, 0]))
        avg_g = float(np.mean(img_float[:, :, 1]))
        avg_r = float(np.mean(img_float[:, :, 2]))

    avg_gray = (avg_b + avg_g + avg_r) / 3.0

    gain_b = float(np.clip(avg_gray / (avg_b + 1e-6), 0.80, 1.20))
    gain_g = float(np.clip(avg_gray / (avg_g + 1e-6), 0.80, 1.20))
    gain_r = float(np.clip(avg_gray / (avg_r + 1e-6), 0.80, 1.20))

    out = img_float.copy()
    out[:, :, 0] = np.clip(img_float[:, :, 0] * gain_b, 0, 255)
    out[:, :, 1] = np.clip(img_float[:, :, 1] * gain_g, 0, 255)
    out[:, :, 2] = np.clip(img_float[:, :, 2] * gain_r, 0, 255)
    out = out.astype(np.uint8)

    if mask is not None:
        out = np.where(mask[:, :, None] > 0, out, img_bgr)
    return out


def apply_clahe_lab(img_bgr: np.ndarray) -> np.ndarray:
    """Apply CLAHE contrast enhancement on the L channel in CIELAB space."""
    lab = cv2.cvtColor(img_bgr, cv2.COLOR_BGR2LAB)
    l_ch, a_ch, b_ch = cv2.split(lab)
    clahe = cv2.createCLAHE(clipLimit=2.0, tileGridSize=(8, 4))
    l_clahe = clahe.apply(l_ch)
    return cv2.cvtColor(cv2.merge((l_clahe, a_ch, b_ch)), cv2.COLOR_LAB2BGR)


def segment_leaf_and_lesion(img_bgr: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """Helper returning leaf_mask and lesion_mask."""
    leaf_mask = get_clean_leaf_mask(img_bgr)
    lesion_mask = detect_lesion_mask(img_bgr, leaf_mask)
    return leaf_mask, lesion_mask


def run_pipeline_p1(img_bgr: np.ndarray) -> PipelineP1Result:
    """Execute full P1 preprocessing, 140-feature extraction, and 4-step visualization encoding."""
    img_resized = cv2.resize(img_bgr, IMG_SIZE, interpolation=cv2.INTER_AREA)
    h_img, w_img = img_resized.shape[:2]

    # Stage 1: Clean leaf mask (ROI)
    leaf_mask = get_clean_leaf_mask(img_resized)

    # ROI-based color & contrast enhancement
    img_enhanced = apply_gray_world(img_resized, mask=leaf_mask)
    img_enhanced = apply_clahe_lab(img_enhanced)

    # Stage 2: Lesion mask
    lesion_mask = detect_lesion_mask(img_enhanced, leaf_mask)

    # Visual overlay (red highlight + yellow contours on background-cleaned leaf)
    overlay_bgr = create_lesion_overlay(img_enhanced, leaf_mask, lesion_mask)

    # Isolated leaf for feature extraction (exact parity with fungsi-fungsi.txt)
    img_isolated = cv2.bitwise_and(img_enhanced, img_enhanced, mask=leaf_mask)

    hsv = cv2.cvtColor(img_isolated, cv2.COLOR_BGR2HSV)
    lab = cv2.cvtColor(img_isolated, cv2.COLOR_BGR2LAB)

    # 1. Masked HSV Color Histogram (38 features: H=18, S=12, V=8)
    hist_features: list[float] = []
    for ch, bins, max_val in zip([0, 1, 2], [18, 12, 8], [180, 256, 256]):
        hist = cv2.calcHist([hsv], [ch], leaf_mask, [bins], [0, max_val])
        hist_features.extend(cv2.normalize(hist, hist).flatten().tolist())

    # 2. HSV & CIELAB Color Moments on ROI (30 features: Mean, Std, Skew, P15, P85)
    color_stats: list[float] = []
    mask_bool = leaf_mask > 0
    for space in [hsv, lab]:
        for ch in range(3):
            px = space[:, :, ch][mask_bool].astype(np.float32)
            if len(px) > 10:
                color_stats.extend(
                    [
                        float(np.mean(px)),
                        float(np.std(px)),
                        float(skew(px)),
                        float(np.percentile(px, 15)),
                        float(np.percentile(px, 85)),
                    ]
                )
            else:
                color_stats.extend([0.0] * 5)

    # 3. Multi-distance & Multi-angle GLCM Texture (60 features)
    gray = cv2.cvtColor(img_isolated, cv2.COLOR_BGR2GRAY)
    ys, xs = np.where(leaf_mask > 0)
    gray_roi = (
        gray[ys.min() : ys.max() + 1, xs.min() : xs.max() + 1]
        if (len(ys) > 10 and len(xs) > 10)
        else gray
    )
    glcm = graycomatrix(
        (gray_roi // 8).astype(np.uint8),
        distances=[1, 2, 4],
        angles=[0, np.pi / 4, np.pi / 2, 3 * np.pi / 4],
        levels=32,
        symmetric=True,
        normed=True,
    )
    glcm_features: list[float] = []
    for prop in ["contrast", "dissimilarity", "homogeneity", "energy", "correlation"]:
        glcm_features.extend(graycoprops(glcm, prop).flatten().tolist())

    # 4. Lesion Geometry & Characteristics (12 features)
    leaf_area = float(np.count_nonzero(leaf_mask))
    lesion_area = float(np.count_nonzero(lesion_mask))
    leaf_area_ratio = leaf_area / float(h_img * w_img)
    lesion_ratio = lesion_area / (leaf_area + 1e-6)

    if lesion_area > 10:
        les_bool = lesion_mask > 0
        lh_m = float(np.mean(hsv[:, :, 0][les_bool]))
        lh_s = float(np.std(hsv[:, :, 0][les_bool]))
        ls_m = float(np.mean(hsv[:, :, 1][les_bool]))
        lv_m = float(np.mean(hsv[:, :, 2][les_bool]))
        ll_m = float(np.mean(lab[:, :, 0][les_bool]))
        la_m = float(np.mean(lab[:, :, 1][les_bool]))
        lb_m = float(np.mean(lab[:, :, 2][les_bool]))

        n_les, _, l_stats, _ = cv2.connectedComponentsWithStats(lesion_mask, connectivity=8)
        blobs = l_stats[1:, cv2.CC_STAT_AREA] if n_les > 1 else np.array([0])
        blobs = blobs[blobs >= 4]
        b_count = float(len(blobs)) / (leaf_area / 1000.0 + 1e-6)
        max_b = float(blobs.max()) / (lesion_area + 1e-6) if len(blobs) > 0 else 0.0
        mean_b = float(blobs.mean()) if len(blobs) > 0 else 0.0
    else:
        lh_m = lh_s = ls_m = lv_m = ll_m = la_m = lb_m = b_count = max_b = mean_b = 0.0

    geom_les = [
        leaf_area_ratio,
        lesion_ratio,
        lh_m,
        lh_s,
        ls_m,
        lv_m,
        ll_m,
        la_m,
        lb_m,
        b_count,
        max_b,
        mean_b,
    ]
    features = np.nan_to_num(
        np.array(hist_features + color_stats + glcm_features + geom_les, dtype=np.float32)
    )

    # Encode 4 visualization panels to Base64 PNG
    lesion_hot = cv2.applyColorMap(lesion_mask, cv2.COLORMAP_HOT)
    step_1_b64 = encode_image_base64(img_resized)
    step_2_b64 = encode_image_base64(leaf_mask)
    step_3_b64 = encode_image_base64(lesion_hot)
    step_4_b64 = encode_image_base64(overlay_bgr)

    return PipelineP1Result(
        features=features,
        leaf_area_ratio=round(float(leaf_area_ratio), 4),
        lesion_severity_ratio=round(float(lesion_ratio), 4),
        step_1_original_b64=step_1_b64,
        step_2_leaf_mask_b64=step_2_b64,
        step_3_lesion_mask_b64=step_3_b64,
        step_4_overlay_b64=step_4_b64,
        overlay_bgr=overlay_bgr,
    )
