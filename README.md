# RiceLeaf AI — Rice Leaf Disease Classification App (FastAPI + Flutter)

Full-stack rice leaf disease classification application (**Bacterial leaf blight**, **Brown spot**, and **Leaf smut**) built with **Python FastAPI**, **SQLite (3NF)**, and **Flutter**. Powered by **Pipeline P1** (*2-Stage Segmentation* + *ROI-based Damped Gray World & CLAHE Lab* + 140 handcrafted features) and **Ensemble Voting** (*Soft Voting*, validated with 25-Fold Cross-Validation).

---

## Fitur Utama

- **Klasifikasi Penyakit Daun Padi (`P1 + Ensemble_Voting`)**:
  - Mendeteksi 3 kelas penyakit: `Bacterial leaf blight`, `Brown spot`, dan `Leaf smut`.
  - Visualisasi bertahap 4 panel (*Citra Asli* → *Mask Daun (ROI)* → *Mask Bercak* → *Overlay Deteksi*) dengan animasi berurutan `500 ms/tahap` dan fitur *zoom* interaktif.
  - Indikator warna adaptif berbasis *confidence* (`≥80%` hijau, `40–79,99%` kuning, `<40%` merah) dan aturan selisih `7%` antar 2 kelas teratas pada grafik batang probabilitas.
  - Menampilkan metrik inferensi *real-time* (`preprocessing_ms`, `prediction_ms`, `total_ms`) dan metrik benchmark **25-Fold CV**.
- **Full CRUD & Database 3 Tabel Relasional (3NF)**:
  - `diseases` (master 3 penyakit), `predictions` (hasil inferensi), dan `field_verifications` (lokasi petak, catatan lapangan, & verifikasi pakar).
  - Mendukung `POST /predict`, `GET /diseases`, `GET /history`, `GET /history/{id}`, `PUT /history/{id}`, dan `DELETE /history/{id}`.

---

## Tangkapan Layar Aplikasi

| Tampilan | Keterangan |
| :---: | :--- |
| <img src="layout/Screenshot%202026-12-06%20153517.png" width="240" alt="Halaman Pembuka" /> | **Halaman Pembuka** |
| <img src="layout/Screenshot%202026-12-06%20153632.png" width="240" alt="Halaman Utama Deteksi" /> | **Halaman Utama (Deteksi)** |
| <img src="layout/Screenshot%202026-12-06%20153720.png" width="240" alt="Preview Citra Input" /> | **Preview Citra Input** |
| <img src="layout/Screenshot%202026-12-06%20153738.png" width="240" alt="Animasi Tahapan Pengolahan Citra" /> | **Animasi Tahapan Pengolahan Citra** |
| <img src="layout/Screenshot%202026-12-06%20153759.png" width="240" alt="Hasil Diagnosa dan Probabilitas 3 Kelas" /> | **Hasil Diagnosa & Probabilitas 3 Kelas** |
| <img src="layout/Screenshot%202026-12-06%20153838.png" width="240" alt="Proses Pengolahan Citra" /> | **Proses Pengolahan Citra** |
| <img src="layout/Screenshot%202026-12-06%20153857.png" width="240" alt="Metrik Real-Time dan Benchmark 25-Fold CV" /> | **Metrik Real-Time & Benchmark 25-Fold CV** |
| <img src="layout/Screenshot%202026-12-06%20153924.png" width="240" alt="Halaman Riwayat Deteksi" /> | **Halaman Riwayat Deteksi** |
| <img src="layout/Screenshot%202026-12-06%20153946.png" width="240" alt="Dialog Edit dan Verifikasi Riwayat" /> | **Dialog Edit & Verifikasi Riwayat** |

---

## Struktur Proyek

```text
rice-leaf-disease-mobile-app/
├── backend/                          # Python FastAPI REST API + SQLite (3NF)
│   ├── app/
│   │   ├── main.py                   # Entry point FastAPI & endpoint CRUD + /predict
│   │   ├── database.py               # Koneksi SQLite, PRAGMA foreign_keys, seeding & migrasi
│   │   ├── models.py                 # 3 ORM models: Disease, Prediction, FieldVerification
│   │   ├── model_loader.py           # Loader joblib (P1 + Ensemble_Voting)
│   │   ├── image_pipeline.py         # Pipeline P1 (2-stage seg + 140 fitur + 4 Base64 panels)
│   │   └── schemas.py                # Pydantic request/response schemas
│   ├── models/
│   │   └── rice_leaf_backend_bundle.joblib
│   ├── tests/                        # Pytest unit & integration tests
│   ├── uploads/                      # Penyimpanan runtime gambar overlay (di-ignore git)
│   ├── API_DOCUMENTATION.md          # Dokumentasi REST API lengkap
│   ├── DATABASE_DOCUMENTATION.md     # Dokumentasi Database (ERD 3NF & Kamus Data)
│   ├── openapi.json                  # Skema OpenAPI 3.1
│   └── requirements.txt
└── flutter_app/                      # Aplikasi Frontend Flutter (Android & Web)
    ├── assets/images/                # Wallpaper onboarding & ikon RiceLeaf AI
    ├── lib/
    │   ├── main.dart                 # Theme, AppBar Header, NavigationBar & Server Settings
    │   ├── models/
    │   │   └── prediction_response.dart
    │   ├── services/
    │   │   └── api_service.dart
    │   └── screens/
    │       ├── welcome_screen.dart   # Halaman pembuka RiceLeaf AI
    │       ├── home_screen.dart      # Scanner, Animasi 4 Tahap, Proses Citra & Metrik
    │       └── history_screen.dart   # Riwayat Deteksi, Detail, Edit (PUT) & Hapus
    ├── test/
    │   └── widget_test.dart          # Unit & Widget Tests
    └── pubspec.yaml
```

---

## Cara Menjalankan Proyek

### 1. Backend (FastAPI)

```powershell
cd backend
python -m venv .venv
.\.venv\Scripts\Activate.ps1
pip install -r requirements.txt
uvicorn app.main:app --host 0.0.0.0 --port 8000 --reload
```

- Health Check: `http://127.0.0.1:8000/health`
- Swagger UI: `http://127.0.0.1:8000/docs`
- Dokumentasi API: [backend/API_DOCUMENTATION.md](backend/API_DOCUMENTATION.md)
- Dokumentasi Database: [backend/DATABASE_DOCUMENTATION.md](backend/DATABASE_DOCUMENTATION.md)

### 2. Frontend (Flutter)

```powershell
cd flutter_app
flutter pub get

# Jalankan di Android Emulator (terhubung otomatis ke http://10.0.2.2:8000)
flutter run

# Atau jalankan di Web Browser (terhubung otomatis ke http://127.0.0.1:8000)
flutter run -d edge
```

> Untuk HP Android fisik di jaringan Wi-Fi yang sama, ketuk ikon **Pengaturan Server** pada pojok kanan atas aplikasi dan masukkan IP LAN komputer backend (contoh: `http://192.168.1.10:8000`).

---

## Pengujian Otomatis

```powershell
# Backend (Pytest)
cd backend
pytest -v

# Frontend (Flutter)
cd flutter_app
flutter analyze
flutter test
```
