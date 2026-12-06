# Dokumentasi Database — RiceLeaf AI (SQLite + SQLAlchemy)

Dokumen ini menjelaskan rancangan basis data relasional **3 tabel ternormalisasi (3NF)** yang digunakan oleh backend FastAPI (`backend/rice_leaf_history.db`) untuk aplikasi klasifikasi penyakit daun padi **RiceLeaf AI**.

---

## 1. Gambaran Umum

| Aspek | Spesifikasi |
| :--- | :--- |
| **DBMS** | SQLite 3 (`backend/rice_leaf_history.db`) |
| **ORM** | SQLAlchemy 2.x (`app/models.py`, `app/database.py`) |
| **Jumlah Tabel** | **3 Tabel Relasional** (`diseases`, `predictions`, `field_verifications`) |
| **Normalisasi** | Third Normal Form (**3NF**) |
| **Integritas Referensial** | `PRAGMA foreign_keys = ON` aktif pada setiap koneksi SQLite |
| **Seeding Otomatis** | 3 data master penyakit pada tabel `diseases` otomatis dibuat saat server startup |

---

## 2. Entity Relationship Diagram (ERD)

```mermaid
erDiagram
    DISEASES ||--o{ PREDICTIONS : "classified_as (disease_id)"
    PREDICTIONS ||--o| FIELD_VERIFICATIONS : "verified_by (prediction_id)"
    DISEASES ||--o{ FIELD_VERIFICATIONS : "verified_as (verified_disease_id)"

    DISEASES {
        INTEGER id PK "Auto-increment"
        VARCHAR name UK "Nama penyakit (UNIQUE, NOT NULL)"
        VARCHAR pathogen "Nama patogen ilmiah"
        TEXT description "Deskripsi gejala"
        TEXT recommendation "Saran penanganan lapangan"
    }

    PREDICTIONS {
        INTEGER id PK "Auto-increment"
        INTEGER disease_id FK "Ref -> diseases.id (RESTRICT)"
        DATETIME created_at "Waktu deteksi (UTC)"
        VARCHAR pipeline "Pipeline aktif (default: P1)"
        VARCHAR classifier "Classifier aktif (default: Ensemble_Voting)"
        FLOAT confidence "Skor keyakinan (0.0 - 1.0)"
        JSON probabilities "Probabilitas 3 kelas"
        FLOAT leaf_area_ratio "Rasio luas daun (ROI)"
        FLOAT lesion_ratio "Rasio luas bercak penyakit"
        FLOAT preprocessing_ms "Waktu preprocessing (ms)"
        FLOAT prediction_ms "Waktu inferensi model (ms)"
        VARCHAR image_path "Path file gambar overlay di uploads/"
    }

    FIELD_VERIFICATIONS {
        INTEGER id PK "Auto-increment"
        INTEGER prediction_id FK "Ref -> predictions.id (UNIQUE, CASCADE)"
        INTEGER verified_disease_id FK "Ref -> diseases.id (SET NULL)"
        VARCHAR location_label "Lokasi / nama petak sawah"
        TEXT notes "Catatan lapangan / penanganan"
        DATETIME updated_at "Waktu terakhir diperbarui (UTC)"
    }
```

---

## 3. Alasan Normalisasi 3 Tabel (3NF)

1. **Pemisahan Master Penyakit (`diseases`)**:
   - Menghindari pengulangan string nama penyakit (`Bacterial leaf blight`, `Brown spot`, `Leaf smut`) dan anomali penulisan (*update anomaly*) di seluruh baris riwayat.
   - Menyimpan informasi ilmiah patogen, deskripsi gejala, dan saran penanganan terpusat di satu tabel referensi (`GET /diseases`).
2. **Integritas Data Inferensi ML (`predictions`)**:
   - Menyimpan hasil mentah model **Pipeline P1 + Ensemble_Voting** secara murni dan tidak dimodifikasi oleh operasi edit pengguna.
   - Terhubung ke `diseases` melalui Foreign Key `disease_id` (`ON DELETE RESTRICT`).
3. **Pemisahan Metadata Lapangan & Verifikasi Pakar (`field_verifications`)**:
   - Data yang bersifat opsional dan dapat diubah pengguna/pakar melalui `PUT /history/{history_id}` (*lokasi petak*, *catatan lapangan*, dan *verifikasi label pakar*) dipisahkan ke tabel tersendiri dengan relasi **1 : 0..1** terhadap `predictions`.
   - Menghindari banyak nilai `NULL` pada baris prediksi yang belum diberi catatan atau belum diverifikasi ahli.
   - Menggunakan **`ON DELETE CASCADE`** pada `prediction_id` sehingga penghapusan riwayat (`DELETE /history/{id}`) otomatis membersihkan baris verifikasi terkait.

---

## 4. Kamus Data (Data Dictionary)

### 4.1. Tabel `diseases` (Master Penyakit)

| Kolom | Tipe SQL | Constraint | Keterangan |
| :--- | :--- | :--- | :--- |
| `id` | `INTEGER` | `PRIMARY KEY`, `AUTOINCREMENT` | ID unik penyakit |
| `name` | `VARCHAR(128)` | `UNIQUE`, `NOT NULL`, `INDEX` | Nama resmi kelas penyakit (bahasa Inggris) |
| `pathogen` | `VARCHAR(128)` | `NOT NULL` | Nama ilmiah patogen penyebab |
| `description` | `TEXT` | `NOT NULL` | Deskripsi gejala visual pada daun padi |
| `recommendation` | `TEXT` | `NOT NULL` | Saran penanganan awal di lapangan |

#### Data Awal (*Seed Data* Otomatis)

| `id` | `name` | `pathogen` |
| :---: | :--- | :--- |
| `1` | `Bacterial leaf blight` | *Xanthomonas oryzae* |
| `2` | `Brown spot` | *Bipolaris oryzae* |
| `3` | `Leaf smut` | *Entyloma oryzae* |

---

### 4.2. Tabel `predictions` (Riwayat Hasil Klasifikasi)

| Kolom | Tipe SQL | Constraint | Keterangan |
| :--- | :--- | :--- | :--- |
| `id` | `INTEGER` | `PRIMARY KEY`, `AUTOINCREMENT` | ID unik hasil prediksi |
| `disease_id` | `INTEGER` | `FOREIGN KEY -> diseases(id)` (`ON DELETE RESTRICT`), `NOT NULL`, `INDEX` | Referensi ke kelas penyakit hasil prediksi model |
| `created_at` | `DATETIME` | `NOT NULL` | Waktu deteksi dilakukan (UTC) |
| `pipeline` | `VARCHAR(64)` | `NOT NULL`, default `'P1'` | Nama pipeline pengolahan citra |
| `classifier` | `VARCHAR(64)` | `NOT NULL`, default `'Ensemble_Voting'` | Nama model klasifikasi |
| `confidence` | `FLOAT` | `NOT NULL` | Skor probabilitas tertinggi (`0.0 – 1.0`) |
| `probabilities` | `JSON` | `NOT NULL` | Distribusi probabilitas untuk ketiga kelas |
| `leaf_area_ratio` | `FLOAT` | `NOT NULL` | Rasio luas area daun (ROI) terhadap citra `384x128` |
| `lesion_ratio` | `FLOAT` | `NOT NULL` | Rasio luas bercak penyakit terhadap area daun |
| `preprocessing_ms` | `FLOAT` | `NOT NULL` | Durasi preprocessing + ekstraksi 140 fitur + Base64 (ms) |
| `prediction_ms` | `FLOAT` | `NOT NULL` | Durasi inferensi model scikit-learn (ms) |
| `image_path` | `VARCHAR(255)` | `NULL` | Path relatif gambar overlay di folder `uploads/` |

---

### 4.3. Tabel `field_verifications` (Catatan Lapangan & Verifikasi Ahli)

| Kolom | Tipe SQL | Constraint | Keterangan |
| :--- | :--- | :--- | :--- |
| `id` | `INTEGER` | `PRIMARY KEY`, `AUTOINCREMENT` | ID unik catatan verifikasi |
| `prediction_id` | `INTEGER` | `FOREIGN KEY -> predictions(id)` (`ON DELETE CASCADE`), `UNIQUE`, `NOT NULL`, `INDEX` | Relasi 1-ke-1 ke baris pada tabel `predictions` |
| `verified_disease_id` | `INTEGER` | `FOREIGN KEY -> diseases(id)` (`ON DELETE SET NULL`), `NULL`, `INDEX` | Referensi kelas penyakit hasil verifikasi manual ahli |
| `location_label` | `VARCHAR(120)` | `NULL` | Nama petak atau lokasi lahan sawah |
| `notes` | `TEXT` | `NULL` | Catatan lapangan atau tindakan penanganan |
| `updated_at` | `DATETIME` | `NOT NULL` | Waktu terakhir catatan/verifikasi diperbarui (UTC) |

---

## 5. Pemetaan Operasi CRUD API ke Tabel Database

| Operasi CRUD | Endpoint API | Tabel yang Terlibat |
| :---: | :--- | :--- |
| **Create** | `POST /predict` | `SELECT` pada `diseases` → `INSERT` ke `predictions` |
| **Read (Master)** | `GET /diseases` | `SELECT` pada `diseases` |
| **Read (Riwayat)** | `GET /history`, `GET /history/{id}` | `SELECT` pada `predictions` `JOIN diseases` `LEFT JOIN field_verifications` `LEFT JOIN diseases` |
| **Update** | `PUT /history/{id}` | `SELECT` pada `diseases` (validasi) → `INSERT` / `UPDATE` (upsert) pada `field_verifications` |
| **Delete** | `DELETE /history/{id}` | `DELETE` pada `predictions` (otomatis `CASCADE` ke `field_verifications`) |

---

## 6. Contoh Query SQL

### A. Menampilkan Riwayat Lengkap (JOIN 3 Tabel)

```sql
SELECT
    p.id,
    p.created_at,
    d_pred.name AS predicted_class,
    ROUND(p.confidence * 100, 2) AS confidence_pct,
    fv.location_label,
    d_ver.name AS verified_class,
    fv.notes,
    fv.updated_at
FROM predictions p
JOIN diseases d_pred ON p.disease_id = d_pred.id
LEFT JOIN field_verifications fv ON fv.prediction_id = p.id
LEFT JOIN diseases d_ver ON fv.verified_disease_id = d_ver.id
ORDER BY p.created_at DESC, p.id DESC;
```

### B. Rekap Jumlah Deteksi per Penyakit

```sql
SELECT
    d.name AS disease_name,
    d.pathogen,
    COUNT(p.id) AS total_detections,
    ROUND(AVG(p.confidence) * 100, 2) AS avg_confidence_pct
FROM diseases d
LEFT JOIN predictions p ON p.disease_id = d.id
GROUP BY d.id, d.name, d.pathogen
ORDER BY total_detections DESC;
```

### C. Evaluasi Kesesuaian Model vs Verifikasi Ahli

```sql
SELECT
    COUNT(*) AS total_verified,
    SUM(CASE WHEN p.disease_id = fv.verified_disease_id THEN 1 ELSE 0 END) AS matched_predictions
FROM predictions p
JOIN field_verifications fv ON fv.prediction_id = p.id
WHERE fv.verified_disease_id IS NOT NULL;
```

---

## 7. Mekanisme Inisialisasi & Migrasi Otomatis

Fungsi `init_db()` di `app/database.py` berjalan otomatis setiap kali server FastAPI dinyalakan:

1. Mengaktifkan `PRAGMA foreign_keys = ON` pada SQLite.
2. Membuat tabel `diseases`, `predictions`, dan `field_verifications` jika belum ada.
3. Melakukan *seeding* otomatis 3 kelas penyakit pada tabel `diseases`.
4. Jika mendeteksi tabel lama (`prediction_history`), seluruh baris data historis berikut catatan/verifikasinya akan dimigrasikan secara otomatis ke `predictions` dan `field_verifications`, lalu tabel lama dihapus agar database tetap bersih tepat **3 tabel**.
