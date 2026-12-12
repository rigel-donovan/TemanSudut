# Ringkasan Perbaikan Keamanan — Kasir Android (TemanSudut)

**Tanggal perbaikan:** 2026-12-12  
**Referensi audit:** `.agents/tasks/security-audit-2026-12-12.md`

---

## File yang Diubah

### Backend PHP

| File | Perubahan |
|------|-----------|
| `backend/routes/api.php` | Tambah `throttle:10,1` pada route login; pindahkan export/receipt ke POST di bawah `auth:sanctum` |
| `backend/app/Http/Middleware/AddCorsHeaders.php` | Ganti wildcard `*` dengan whitelist dari env `CORS_ALLOWED_ORIGINS` |
| `backend/app/Http/Controllers/Api/TransactionController.php` | Hapus token fallback dari `resolveUser()`; tambah filter `branch_id` pada `updateStatus`, `destroy`, `exportReceiptPdf`; perbaiki semua catch block; tambah validasi whitelist + size + `getimagesizefromstring` untuk base64 image; tambah `max:7000000` pada validation rules |
| `backend/app/Http/Controllers/Api/BranchController.php` | Perbaiki semua catch block agar tidak bocorkan `$e->getMessage()` di production |
| `backend/app/Http/Controllers/Api/FinanceController.php` | Tambah filter `branch_id` pada `update` dan `destroy`; tambah import `Log` |
| `backend/app/Models/Branch.php` | Tambah verifikasi kepemilikan branch di `currentId()` — owner bypass, non-owner divalidasi via `branches()` relation |
| `backend/config/sanctum.php` | Set `expiration` dari `null` ke `10080` (7 hari) |
| `backend/.env.production` | Ganti APP_KEY dengan placeholder; tambah `SESSION_ENCRYPT=true`; tambah `CORS_ALLOWED_ORIGINS` |
| `backend/.env.example` | Ganti APP_KEY dengan placeholder; set `SESSION_ENCRYPT=true`; tambah `CORS_ALLOWED_ORIGINS` |
| `backend/composer.json` | Pin `turso/libsql-laravel` dari `*` ke `^0.2.0` |

### Flutter Dart

| File | Perubahan |
|------|-----------|
| `pubspec.yaml` | Tambah `flutter_secure_storage: ^9.0.0` |
| `lib/providers/auth_provider.dart` | Ganti SharedPreferences untuk token ke `FlutterSecureStorage` (read/write/delete) |
| `lib/services/api_service.dart` | Ganti SharedPreferences untuk token ke `FlutterSecureStorage`; tambah `flutter/foundation.dart hide Category`; wrap log login response dengan `kDebugMode` |
| `lib/services/printer_service_mobile.dart` | Ganti GET `?token=` dengan POST + `Authorization: Bearer` header; simpan bytes ke temp file dan buka via `Uri.file` |
| `lib/services/printer_service_stub.dart` | Sama seperti `printer_service_mobile.dart` untuk mock |
| `lib/screens/history_tab.dart` | Ganti GET `?token=` dengan POST + `Authorization: Bearer` header untuk export; simpan bytes ke temp file |

### Vercel

| File | Perubahan |
|------|-----------|
| `vercel.json` | Dibuat baru; tambah security headers: `X-Content-Type-Options`, `X-Frame-Options`, `X-XSS-Protection`, `Referrer-Policy` |

---

## Temuan yang Diperbaiki per Kategori

### P0 — CRITICAL
- **CRITICAL-1:** Token tidak lagi dikirim via URL query parameter. Export dan receipt menggunakan POST dengan token di `Authorization: Bearer` header. Fallback `resolveUser()` token dari query string dihapus. Route export/receipt dipindahkan ke dalam `auth:sanctum` middleware.
- **CRITICAL-2:** Rate limiting `throttle:10,1` ditambahkan pada `POST /api/login`.

### P1 — HIGH
- **HIGH-1:** Semua endpoint mutasi (`updateStatus`, `destroy`, `FinanceController.update`, `FinanceController.destroy`, `exportReceiptPdf`) kini memfilter berdasarkan `branch_id` milik user yang terautentikasi.
- **HIGH-2:** Semua catch block di `TransactionController` dan `BranchController` kini log ke `Log::error()` dan mengembalikan pesan generik di production via `app()->environment('production')` guard.
- **HIGH-3:** CORS middleware tidak lagi menggunakan wildcard `*`. Origin divalidasi terhadap whitelist dari env `CORS_ALLOWED_ORIGINS`.

### P2 — MEDIUM
- **MEDIUM-1:** `APP_KEY` di `.env.production` dan `.env.example` diganti dengan placeholder. Instruksi penggunaan Vercel Environment Variables ditambahkan sebagai komentar.
- **MEDIUM-2:** Token Sanctum dipindahkan ke `FlutterSecureStorage` (Android Keystore / iOS Keychain) di semua file Flutter yang relevan.
- **MEDIUM-3:** Validasi base64 image ditambah whitelist ekstensi (`jpg`, `jpeg`, `png`, `webp`), validasi konten binary via `getimagesizefromstring`, batasan ukuran 5MB, dan rule `max:7000000` pada request validation.
- **MEDIUM-5:** `Branch::currentId()` kini memverifikasi bahwa user memiliki akses ke branch yang diminta sebelum mengembalikannya. Owner memiliki akses ke semua branch; non-owner divalidasi via relasi `branches()`.

### P3 — LOW
- **LOW-1:** `SESSION_ENCRYPT=true` ditambahkan ke `.env.production` dan `.env.example`.
- **LOW-2:** Sanctum token expiry diset ke `10080` menit (7 hari) di `config/sanctum.php`.
- **LOW-3:** Dependency `turso/libsql-laravel` di-pin dari `*` ke `^0.2.0` sesuai versi yang terinstall di `composer.lock`.

### Tambahan
- **Security headers Vercel:** `vercel.json` dibuat dengan `X-Content-Type-Options: nosniff`, `X-Frame-Options: DENY`, `X-XSS-Protection: 1; mode=block`, `Referrer-Policy: strict-origin-when-cross-origin`.
- **Flutter debug logging:** Log response login di-wrap dengan `kDebugMode` guard.

---

## Catatan

- **MEDIUM-4** (endpoint publik mengekspos data) tidak diperbaiki dalam iterasi ini karena memindahkan `/api/categories`, `/api/products`, `/api/tables` ke dalam `auth:sanctum` adalah keputusan produk (dapat memengaruhi alur login screen yang membutuhkan daftar branch sebelum autentikasi). Ini perlu diskusi dengan tim produk.
- File `.env` lokal tidak diubah (hanya `.env.example` dan `.env.production`) sesuai instruksi.
- `shared_preferences` dipertahankan di `pubspec.yaml` karena masih digunakan untuk data non-sensitif (`active_branch_id`, `active_branch_name`).

---

## Verifikasi Post-Fix

| Check | Hasil |
|-------|-------|
| Tidak ada `?token=` di URL Flutter | ✅ Bersih |
| Route login punya `throttle:10,1` | ✅ |
| Semua findOrFail di update/delete filter branch_id | ✅ |
| Tidak ada raw `$e->getMessage()` di response (tanpa env guard) | ✅ Bersih |
| CORS tidak menggunakan wildcard `*` | ✅ Bersih |
| Token disimpan via flutter_secure_storage | ✅ |
| PHP syntax check semua file yang diubah | ✅ No errors |
| Flutter analyze (error-level) | ✅ No errors (hanya info/warning pre-existing) |
