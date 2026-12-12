# UI & Asset Bug Fix Report — TemanSudut
**Date:** 2026-12-12  
**Audited by:** Automated workflow step  

---

## Akar Masalah yang Ditemukan

### 1. HTTPS Tidak Ter-force di Vercel Production (`AppServiceProvider.php`)
**Masalah:** `URL::forceScheme('https')` hanya aktif jika header `HTTP_X_FORWARDED_PROTO` ada atau host mengandung kata kunci tunnel (ngrok, trycloudflare, loca.lt). Vercel tidak selalu meneruskan header tersebut, sehingga URL yang di-generate Laravel bisa `http://` → menyebabkan Mixed Content di browser.

**Perbaikan:** Tambahkan kondisi `app()->environment('production')` sebagai trigger utama. Di Vercel, `APP_ENV=production` sudah di-set di environment variables, sehingga ini adalah deteksi yang reliabel.

---

### 2. Gambar Produk/Kategori/Bahan Baku Tidak Persisten di Vercel (Filament FileUpload)
**Masalah:** Semua form upload gambar di Filament admin menggunakan `->disk('public')`, yang di Vercel diarahkan ke `/tmp/storage/app/public/`. Direktori `/tmp` bersifat ephemeral (hilang saat cold start). Akibatnya gambar yang diupload lewat panel admin tidak muncul kembali setelah serverless function restart.

**File terdampak:**
- `app/Filament/Resources/Products/Schemas/ProductForm.php`
- `app/Filament/Resources/Products/Tables/ProductsTable.php`
- `app/Filament/Resources/Categories/Schemas/CategoryForm.php`
- `app/Filament/Resources/Categories/Tables/CategoriesTable.php`
- `app/Filament/Resources/RawMaterialResource.php` (form + table)

**Perbaikan:** Ubah semua `->disk('public')` menjadi `->disk('s3')` agar upload langsung ke Supabase Storage via S3-compatible API.

**⚠️ Catatan penting:** Perubahan ini baru efektif setelah variabel environment Supabase S3 dikonfigurasi di Vercel:
```
AWS_ACCESS_KEY_ID=<supabase_s3_access_key>
AWS_SECRET_ACCESS_KEY=<supabase_s3_secret_key>
AWS_DEFAULT_REGION=us-east-1
AWS_BUCKET=<bucket_name>
AWS_ENDPOINT=https://<project-ref>.supabase.co/storage/v1/s3
AWS_USE_PATH_STYLE_ENDPOINT=true
AWS_URL=https://<project-ref>.supabase.co/storage/v1/object/public/<bucket_name>
```
Template sudah ditambahkan ke `.env.production`.

---

### 3. Flutter SPA Routing — `/app/*` Deep Links Tidak Ter-serve
**Masalah:** Route di `vercel.json` untuk `/app/?$` hanya mencocokkan `/app` dan `/app/` persis. Jika Flutter web menggunakan path routing yang lebih dalam (misalnya `/app/orders`), Vercel akan meneruskannya ke PHP dan mengembalikan 404.

**Perbaikan:** Ubah pattern `/app/?$` menjadi `/app(.*)` agar semua sub-path di bawah `/app` di-serve dari `index.html`.

---

### 4. CORS Header `Vary: Origin` Belum Ada
**Masalah:** Respons API tidak menyertakan header `Vary: Origin`. Tanpa ini, CDN atau proxy cache bisa meng-cache respons CORS untuk satu origin dan mengembalikannya ke origin lain tanpa header CORS yang benar.

**Perbaikan:** Tambahkan `Vary: Origin` pada semua respons CORS di `AddCorsHeaders.php`.

---

### 5. `welcome.blade.php` Menampilkan Konten Laravel Boilerplate
**Masalah:** Halaman `/` sudah redirect ke `/admin` via `routes/web.php`, tetapi `welcome.blade.php` masih berisi konten boilerplate Laravel (links ke laravel.com docs, Laracasts, tombol "Deploy now" ke Laravel Cloud). Jika redirect gagal atau pengguna mengakses halaman ini secara langsung, akan terlihat UI yang tidak relevan.

**Perbaikan:** Ganti welcome.blade.php dengan halaman redirect minimal yang merefleksikan produk (TemanSudut) dan langsung mengarahkan ke `/admin`.

---

### 6. URL Gambar di Flutter (`getImageUrl`) — Sudah Benar
Tidak ada bug double-prefix atau localhost URL. Fungsi `getImageUrl` di `lib/services/api_service.dart` sudah:
- Mengembalikan URL Supabase langsung (via deteksi `/storage/v1/object/` atau `supabase.co`)
- Menghindari double-prefix

---

### 7. `completion_photo` di TransactionController — Sudah Benar
Controller sudah menggunakan Supabase S3-compatible upload dan menyimpan full URL ke database. Tidak ada double-prefix.

---

### 8. Widget Gambar Flutter — Sudah Ada errorBuilder
Semua widget `Image.network()` dan `CachedNetworkImage` di Flutter sudah memiliki `errorBuilder`/`errorWidget` yang menampilkan fallback icon yang rapi:
- `lib/screens/active_orders_tab.dart` ✓
- `lib/screens/history_tab.dart` ✓
- `lib/screens/home_tab.dart` ✓
- `lib/screens/management_tab.dart` ✓
- `lib/screens/orders_tab.dart` ✓

---

## Daftar File yang Diubah

| File | Perubahan |
|------|-----------|
| `backend/app/Providers/AppServiceProvider.php` | Tambah deteksi `app()->environment('production')` untuk force HTTPS |
| `backend/vercel.json` | Ubah `/app/?$` → `/app(.*)` untuk Flutter SPA deep links |
| `backend/app/Http/Middleware/AddCorsHeaders.php` | Tambah `Vary: Origin` header |
| `backend/app/Filament/Resources/Products/Schemas/ProductForm.php` | Ubah `disk('public')` → `disk('s3')` |
| `backend/app/Filament/Resources/Products/Tables/ProductsTable.php` | Ubah `disk('public')` → `disk('s3')` |
| `backend/app/Filament/Resources/Categories/Schemas/CategoryForm.php` | Ubah `disk('public')` → `disk('s3')` |
| `backend/app/Filament/Resources/Categories/Tables/CategoriesTable.php` | Ubah `disk('public')` → `disk('s3')` |
| `backend/app/Filament/Resources/RawMaterialResource.php` | Ubah `disk('public')` → `disk('s3')` (form + table) |
| `backend/resources/views/welcome.blade.php` | Ganti boilerplate Laravel → halaman redirect minimal |
| `backend/.env.production` | Tambah template variabel S3/Supabase; fix `APP_URL` placeholder |

---

## Perlu Rebuild Flutter Web?

**TIDAK.** Semua perubahan kode ada di backend Laravel/PHP dan konfigurasi Vercel. Tidak ada perubahan di `lib/` Flutter. Rebuild tidak diperlukan.

---

## Langkah Verifikasi Setelah Deploy ke Vercel

### 1. Konfigurasi Environment Variables di Vercel Dashboard
Sebelum deploy, pastikan variabel berikut sudah di-set di Vercel project settings:
```
APP_ENV=production
APP_URL=https://temansudut.vercel.app
AWS_ACCESS_KEY_ID=...
AWS_SECRET_ACCESS_KEY=...
AWS_DEFAULT_REGION=us-east-1
AWS_BUCKET=...
AWS_ENDPOINT=https://<ref>.supabase.co/storage/v1/s3
AWS_USE_PATH_STYLE_ENDPOINT=true
AWS_URL=https://<ref>.supabase.co/storage/v1/object/public/<bucket>
```

### 2. Verifikasi HTTPS
- Buka DevTools → Network tab
- Pastikan tidak ada request dengan URL `http://` (Mixed Content warning)
- Periksa di Console tidak ada "Mixed Content" error

### 3. Verifikasi Gambar di Filament Admin
- Login ke `/admin`
- Upload gambar produk baru → simpan → refresh halaman → gambar harus tetap tampil
- URL gambar harus berformat `https://<ref>.supabase.co/storage/v1/object/public/<bucket>/products/<filename>`

### 4. Verifikasi Flutter App (`/app`)
- Buka `https://temansudut.vercel.app/app`
- Produk dengan gambar harus tampil
- Jika gambar tidak muncul, periksa URL gambar di Network tab — harus berupa URL Supabase, bukan `http://` atau `localhost`

### 5. Verifikasi CORS
- Buka DevTools → Network tab di halaman Flutter web
- Semua request ke `/api/*` harus mendapat respons dengan header `Access-Control-Allow-Origin: https://temansudut.vercel.app`
- Tidak boleh ada CORS error di Console

### 6. Verifikasi Routing Flutter SPA
- Buka `https://temansudut.vercel.app/app/anything`
- Harus menampilkan Flutter app (bukan 404 PHP)
