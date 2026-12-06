# Dokumentasi REST API — Klasifikasi Penyakit Daun Padi (FastAPI)

Backend REST API untuk klasifikasi **3 penyakit daun padi** (*Bacterial leaf blight*, *Brown spot*, dan *Leaf smut*) menggunakan **Pipeline P1** (*2-Stage Segmentation* + *ROI-based Damped Gray World & CLAHE Lab* + ekstraksi 140 fitur) dan model **Ensemble_Voting** (*Soft Voting*).

---

## 1. Informasi Umum & Konfigurasi Model

| Parameter | Nilai |
| :--- | :--- |
| **Base URL (Lokal)** | `http://127.0.0.1:8000` (Android Emulator: `http://10.0.2.2:8000`) |
| **Swagger UI (Interaktif)** | `GET /docs` |
| **ReDoc** | `GET /redoc` |
| **OpenAPI JSON** | `GET /openapi.json` |
| **Pipeline Aktif** | `P1` |
| **Classifier Aktif** | `Ensemble_Voting` (*Soft Voting*) |
| **Kelas Target (3 Kelas)** | `Bacterial leaf blight`, `Brown spot`, `Leaf smut` |
| **Ukuran Input Pipeline** | `384 x 128` piksel (`width x height`) |
| **Jumlah Fitur** | `140` (38 HSV Histogram + 30 Color Moments + 60 GLCM + 12 Geometri Lesi) |
| **Database** | SQLite (`backend/rice_leaf_history.db`) via SQLAlchemy |
| **CORS** | Aktif (`Access-Control-Allow-Origin: *`) |
| **Autentikasi** | Tidak diperlukan (akses terbuka untuk klien mobile/web lokal) |

### Metrik Benchmark 25-Fold Cross-Validation (`P1 + Ensemble_Voting`)

Nilai benchmark statis yang disertakan pada setiap response `POST /predict` (terverifikasi dari bundel model dan `eksperimen_25fold_lengkap_dengan_ablation.csv`):

| Metrik | Nilai |
| :--- | :---: |
| **Macro F1 / F1-Score** | `0.8542` |
| **Balanced Accuracy** | `0.8567` |
| **Accuracy** | `0.8567` |
| **Precision** | `0.8610` |
| **Recall** | `0.8567` |

---

## 2. Menjalankan Server Backend

### Prasyarat & Instalasi

```powershell
cd d:\PengolahanCitraApp\backend

# Aktifkan virtual environment
.\.venv\Scripts\Activate.ps1

# (Jika belum terinstal) Instal dependensi
pip install -r requirements.txt
```

### Menjalankan Server Development

```powershell
uvicorn app.main:app --host 0.0.0.0 --port 8000 --reload
```

### Variabel Lingkungan (Opsional)

| Variable | Default | Keterangan |
| :--- | :--- | :--- |
| `DATABASE_URL` | `sqlite:///.../backend/rice_leaf_history.db` | Connection string SQLAlchemy |
| `MODEL_BUNDLE_PATH` | `backend/models/rice_leaf_backend_bundle.joblib` | Lokasi file bundel model `.joblib` |
| `UPLOADS_DIR` | `backend/uploads` | Direktori penyimpanan gambar overlay riwayat |
| `MAX_UPLOAD_BYTES` | `15728640` (`15 MB`) | Batas maksimum ukuran file gambar unggahan |

---

## 3. Daftar Endpoint

| Method | Endpoint | Deskripsi |
| :---: | :--- | :--- |
| `GET` | `/health` | Cek kesehatan server, koneksi SQLite, dan status model aktif |
| `GET` | `/diseases` | Ambil data master 3 penyakit daun padi dari tabel `diseases` |
| `POST` | `/predict` | Unggah gambar daun padi, jalankan Pipeline P1 + prediksi, dan simpan ke `predictions` |
| `GET` | `/history` | Ambil daftar riwayat prediksi (terbaru dulu, JOIN 3 tabel, mendukung `limit` & `offset`) |
| `GET` | `/history/{history_id}` | Ambil detail satu entri riwayat prediksi berdasarkan ID |
| `PUT` | `/history/{history_id}` | Perbarui catatan lapangan, lokasi petak, dan label verifikasi pakar (`field_verifications`) |
| `DELETE` | `/history/{history_id}` | Hapus satu entri riwayat prediksi (`CASCADE` ke `field_verifications`) beserta file overlay di `uploads/` |
| `GET` | `/uploads/{filename}` | Akses file gambar overlay PNG yang tersimpan untuk thumbnail riwayat |

---

## 4. Detail Endpoint

### 4.1. `GET /health`

Memeriksa status server, koneksi database SQLite, status pemuatan model di memori, serta daftar kelas target.

#### Contoh Request

```bash
curl -X GET http://127.0.0.1:8000/health
```

#### Response `200 OK`

```json
{
  "status": "ok",
  "database": "connected",
  "model_loaded": true,
  "active_model": {
    "pipeline": "P1",
    "classifier": "Ensemble_Voting"
  },
  "class_names": [
    "Bacterial leaf blight",
    "Brown spot",
    "Leaf smut"
  ],
  "input_image_size": {
    "width": 384,
    "height": 128
  }
}
```

---

### 4.2. `POST /predict`

Melakukan klasifikasi penyakit daun padi menggunakan **Pipeline P1 + Ensemble_Voting**, mengembalikan 4 gambar tahapan pengolahan citra dalam format Base64 PNG, metrik rasio daun/bercak, metrik waktu inferensi real-time, metrik benchmark 25-Fold CV, dan otomatis menyimpan hasil ke tabel `prediction_history`.

#### Request

- **Content-Type:** `multipart/form-data`
- **Form Field:**

| Field | Tipe | Wajib | Keterangan |
| :--- | :--- | :---: | :--- |
| `file` | File (binary) | Ya | Gambar daun padi dengan format `.jpg`, `.jpeg`, `.png`, `.bmp`, atau `.webp` (maks. 15 MB) |

#### Contoh Request (`curl`)

```bash
curl -X POST http://127.0.0.1:8000/predict \
  -F "file=@contoh_daun.jpg"
```

#### Response `200 OK`

```json
{
  "status": "success",
  "history_id": 1,
  "model_info": {
    "pipeline": "P1",
    "classifier": "Ensemble_Voting"
  },
  "prediction": {
    "predicted_class": "Bacterial leaf blight",
    "confidence": 0.9124,
    "probabilities": {
      "Bacterial leaf blight": 0.9124,
      "Brown spot": 0.0612,
      "Leaf smut": 0.0264
    }
  },
  "visual_metrics": {
    "leaf_area_ratio": 0.4215,
    "lesion_severity_ratio": 0.3702
  },
  "timing_ms": {
    "preprocessing_ms": 84.52,
    "prediction_ms": 6.18,
    "total_ms": 90.70
  },
  "benchmark_metrics_25fold": {
    "note": "Metrik evaluasi statis 25-Fold CV untuk P1 + Ensemble_Voting",
    "macro_f1": 0.8542,
    "balanced_accuracy": 0.8567,
    "accuracy": 0.8567,
    "precision": 0.8610,
    "recall": 0.8567,
    "f1_score": 0.8542
  },
  "visualizations_base64": [
    {
      "step": 1,
      "title": "Citra Asli",
      "subtitle": "Input Resized (384x128)",
      "image_base64": "<base64_png_string>"
    },
    {
      "step": 2,
      "title": "Mask Daun (ROI)",
      "subtitle": "Luas Daun: 0.42",
      "image_base64": "<base64_png_string>"
    },
    {
      "step": 3,
      "title": "Mask Bercak",
      "subtitle": "Rasio Bercak: 0.37",
      "image_base64": "<base64_png_string>"
    },
    {
      "step": 4,
      "title": "Overlay Deteksi",
      "subtitle": "Prediksi: Bacterial leaf blight",
      "image_base64": "<base64_png_string>"
    }
  ]
}
```

#### Penjelasan Field `visualizations_base64`

| `step` | `title` | Format Visual | Keterangan |
| :---: | :--- | :--- | :--- |
| `1` | `Citra Asli` | BGR -> PNG (`384x128`) | Citra input setelah di-resize (`cv2.INTER_AREA`) |
| `2` | `Mask Daun (ROI)` | Grayscale -> PNG (`384x128`) | Hasil segmentasi daun anti-bayangan Tahap 1 |
| `3` | `Mask Bercak` | Colormap `HOT` -> PNG (`384x128`) | Hasil isolasi bercak penyakit Tahap 2 |
| `4` | `Overlay Deteksi` | BGR -> PNG (`384x128`) | Daun terisolasi dengan highlight merah semi-transparan & kontur kuning |

> **Catatan untuk Flutter:** Setiap string `image_base64` dikirim sebagai Base64 murni (tanpa prefix `data:image/png;base64,`), sehingga bisa langsung di-decode dengan `base64Decode(step.imageBase64)` dan ditampilkan menggunakan `Image.memory(...)` dengan animasi jeda `500 ms` per tahap.

#### Response Error

| Kode | Kondisi | Contoh Body |
| :---: | :--- | :--- |
| `400` | File kosong, ekstensi tidak didukung, atau file gambar rusak | `{"detail": "Format gambar tidak valid atau file gambar rusak."}` |
| `413` | Ukuran file melebihi `MAX_UPLOAD_BYTES` (15 MB) | `{"detail": "Ukuran file melebihi batas maksimal (15 MB)."}` |
| `422` | Field `file` tidak disertakan pada form-data | Validasi standar FastAPI |
| `503` | Model belum dimuat ke memori | `{"detail": "Model belum siap digunakan."}` |

---

### 4.3. `GET /history`

Mengembalikan daftar riwayat prediksi dari SQLite yang diurutkan dari yang terbaru (`created_at DESC, id DESC`).

#### Query Parameters

| Parameter | Tipe | Default | Batasan | Keterangan |
| :--- | :---: | :---: | :---: | :--- |
| `limit` | `integer` | `50` | `1 – 200` | Jumlah maksimal item yang dikembalikan |
| `offset` | `integer` | `0` | `>= 0` | Jumlah item yang dilewati untuk paginasi |

#### Contoh Request

```bash
curl -X GET "http://127.0.0.1:8000/history?limit=20&offset=0"
```

#### Response `200 OK`

```json
{
  "status": "success",
  "total": 2,
  "limit": 20,
  "offset": 0,
  "items": [
    {
      "id": 2,
      "created_at": "2026-12-01T01:50:12.482190Z",
      "pipeline": "P1",
      "classifier": "Ensemble_Voting",
      "predicted_class": "Brown spot",
      "confidence": 0.8745,
      "probabilities": {
        "Bacterial leaf blight": 0.0521,
        "Brown spot": 0.8745,
        "Leaf smut": 0.0734
      },
      "leaf_area_ratio": 0.412,
      "lesion_ratio": 0.289,
      "preprocessing_ms": 62.14,
      "prediction_ms": 5.42,
      "total_ms": 67.56,
      "image_path": "uploads/9c1b4a6e0f8d4e159c8b4e3c5a6d7e8f.png",
      "image_url": "/uploads/9c1b4a6e0f8d4e159c8b4e3c5a6d7e8f.png"
    }
  ]
}
```

---

### 4.4. `GET /history/{history_id}`

Mengambil satu entri riwayat prediksi berdasarkan `history_id`.

#### Contoh Request

```bash
curl -X GET http://127.0.0.1:8000/history/1
```

#### Response

- **`200 OK`**: Mengembalikan objek `HistoryItem` (struktur sama dengan elemen pada `items` di `GET /history`).
- **`404 Not Found`**: `{"detail": "Riwayat prediksi dengan ID 1 tidak ditemukan."}`

---

### 4.5. `PUT /history/{history_id}`

Memperbarui metadata lapangan (`location_label`, `notes`, dan `verified_class`) pada satu entri riwayat prediksi tanpa mengubah hasil inferensi asli model (`predicted_class`, `confidence`, `probabilities`).

#### Request Body (`application/json`)

| Field | Tipe | Wajib | Keterangan |
| :--- | :--- | :---: | :--- |
| `location_label` | `string \| null` | Tidak | Nama petak atau lokasi sawah (maks. 120 karakter) |
| `notes` | `string \| null` | Tidak | Catatan lapangan atau tindakan penanganan (maks. 1000 karakter) |
| `verified_class` | `string \| null` | Tidak | Label verifikasi manual pakar (`Bacterial leaf blight`, `Brown spot`, atau `Leaf smut`) |

#### Contoh Request

```bash
curl -X PUT http://127.0.0.1:8000/history/1 \
  -H "Content-Type: application/json" \
  -d '{
    "location_label": "Petak B2 - Varietas Ciherang",
    "notes": "Sudah dilakukan penyemprotan, pantau kembali 3 hari lagi.",
    "verified_class": "Bacterial leaf blight"
  }'
```

#### Response `200 OK`

```json
{
  "status": "success",
  "message": "Riwayat prediksi ID 1 berhasil diperbarui.",
  "item": {
    "id": 1,
    "created_at": "2026-12-01T01:50:12.482190Z",
    "updated_at": "2026-12-05T00:05:10.120000Z",
    "pipeline": "P1",
    "classifier": "Ensemble_Voting",
    "predicted_class": "Bacterial leaf blight",
    "confidence": 0.9124,
    "probabilities": {
      "Bacterial leaf blight": 0.9124,
      "Brown spot": 0.0612,
      "Leaf smut": 0.0264
    },
    "leaf_area_ratio": 0.4215,
    "lesion_ratio": 0.3702,
    "preprocessing_ms": 84.52,
    "prediction_ms": 6.18,
    "total_ms": 90.70,
    "image_path": "uploads/9c1b4a6e0f8d4e159c8b4e3c5a6d7e8f.png",
    "image_url": "/uploads/9c1b4a6e0f8d4e159c8b4e3c5a6d7e8f.png",
    "location_label": "Petak B2 - Varietas Ciherang",
    "notes": "Sudah dilakukan penyemprotan, pantau kembali 3 hari lagi.",
    "verified_class": "Bacterial leaf blight"
  }
}
```

#### Response Error

- **`400 Bad Request`**: Nilai `verified_class` bukan salah satu dari 3 kelas target.
- **`404 Not Found`**: `{"detail": "Riwayat prediksi dengan ID 1 tidak ditemukan."}`

---

### 4.6. `DELETE /history/{history_id}`

Menghapus satu entri riwayat prediksi berdasarkan `history_id` dari database SQLite sekaligus menghapus file gambar overlay terkait di folder `uploads/`.

#### Contoh Request

```bash
curl -X DELETE http://127.0.0.1:8000/history/1
```

#### Response `200 OK`

```json
{
  "status": "success",
  "message": "Riwayat prediksi ID 1 berhasil dihapus.",
  "deleted_id": 1
}
```

#### Response Error

- **`404 Not Found`**: `{"detail": "Riwayat prediksi dengan ID 1 tidak ditemukan."}`

---

## 5. Skema Database SQLite (3 Tabel Relasional — 3NF)

Database SQLite (`backend/rice_leaf_history.db`) terdiri dari **3 tabel ternormalisasi** yang dibuat & di-seed otomatis saat startup (`app/models.py`, `app/database.py`):

1. **`diseases`** — Tabel master 3 penyakit daun padi (`id`, `name`, `pathogen`, `description`, `recommendation`).
2. **`predictions`** — Hasil klasifikasi ML & metrik Pipeline P1 (`id`, `disease_id` FK → `diseases.id`, `created_at`, `pipeline`, `classifier`, `confidence`, `probabilities`, `leaf_area_ratio`, `lesion_ratio`, `preprocessing_ms`, `prediction_ms`, `image_path`).
3. **`field_verifications`** — Metadata lapangan & verifikasi ahli (`id`, `prediction_id` FK → `predictions.id` `ON DELETE CASCADE`, `verified_disease_id` FK → `diseases.id`, `location_label`, `notes`, `updated_at`).

Untuk ERD lengkap, kamus data, dan contoh query SQL, lihat **[DATABASE_DOCUMENTATION.md](DATABASE_DOCUMENTATION.md)**.

---

## 6. Menjalankan Pengujian Otomatis (`pytest`)

```powershell
cd d:\PengolahanCitraApp\backend
.\.venv\Scripts\python.exe -m pytest -v
```

Suite pengujian mencakup:
- **Unit Test (`tests/test_image_pipeline.py`)**: Validasi jumlah 140 fitur, paritas persis (`allclose`) terhadap `fungsi-fungsi.txt`, validasi 4 output gambar Base64 berukuran `384x128`, dan *edge cases* citra kosong/rusak.
- **Integration Test (`tests/test_api.py`)**: Validasi endpoint `GET /health`, CORS header, `POST /predict` (PNG & JPG), format metrik & benchmark 25-Fold CV, paginasi `GET /history`, `GET /history/{id}`, penghapusan record & file di `DELETE /history/{id}`, serta error handling (`400`, `404`, `413`, `422`).
