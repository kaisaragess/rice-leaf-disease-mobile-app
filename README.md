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
