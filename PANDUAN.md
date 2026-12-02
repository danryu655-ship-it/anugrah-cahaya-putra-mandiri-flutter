# Panduan Aplikasi ACPM v1.0.0+4

**Anugrah Cahaya Putra Mandiri — Spesialis Depot Air Minum**

Aplikasi katalog offline: 28 produk (2 Paket Depot, 2 Mesin RO, 19 Sparepart,
5 Pasir & Media) + 6 jasa pemasangan. Pesanan dikirim lewat WhatsApp.
Tidak perlu internet untuk membuka katalog — internet hanya dipakai saat
mengirim pesan WhatsApp.

> **Catatan penting sebelum dibagikan ke pelanggan:** nomor WhatsApp di dalam
> aplikasi masih nomor contoh dari website (`6281234567890`). Ganti dulu
> dengan nomor WhatsApp toko yang asli lewat menu Pengaturan (Mode Admin,
> lihat bagian 6) sebelum APK disebar.

---

## 1. Instal APK

1. Unduh file APK (84,8 MB) dari link unduhan yang diberikan.
2. Buka file APK yang sudah terunduh, lalu ketuk **Instal**.
3. Kalau muncul peringatan "Diblokir" / "Instal aplikasi tidak dikenal",
   izinkan dulu:
   - Ketuk **Setelan** pada peringatan itu, lalu aktifkan
     **Izinkan dari sumber ini** untuk aplikasi yang membuka file APK
     (biasanya Chrome atau aplikasi chat).
   - Atau buka manual: **Pengaturan HP → Aplikasi → akses khusus →
     Instal aplikasi tidak dikenal → pilih aplikasi yang membuka APK →
     Izinkan**.
4. Setelah terinstal, ikon **ACPM** muncul di layar HP.

### Kalau tidak bisa terinstal

Jangan langsung instal ulang berkali-kali. Baca dulu pesan persis yang
muncul di layar, lalu coba satu perbaikan dalam satu waktu:

| Yang muncul / terjadi | Kemungkinan penyebab & perbaikan |
|---|---|
| "Aplikasi tidak terpasang" | Unduhan belum selesai (file 84,8 MB) — unduh ulang sampai penuh, lalu instal lagi. |
| "Diblokir" / "tidak dikenal" | Izin instal dari sumber tidak dikenal belum diizinkan (lihat langkah 3 di atas). |
| "Tidak cukup ruang" | Hapus dulu file/aplikasi yang tidak dipakai; APK butuh ruang kosong lebih dari 84,8 MB. |
| "Terjadi kesalahan saat mengurai paket" / parse error | File APK rusak saat unduh — hapus file lama, unduh ulang dari link yang sama. |
| Sudah ada versi lama terinstal | Hapus (uninstall) versi lama dulu, baru instal yang baru. |
| Tidak ada pesan, instal diam-diam gagal | Restart HP, lalu coba instal sekali lagi. |

Kalau dua kali perbaikan masih gagal, catat pesan persisnya dan kirim ke
Rias — jangan rebuild dulu sebelum penyebabnya jelas.

---

## 2. Buka pertama kali — langsung masuk katalog

Setiap kali aplikasi dibuka, tampil splash screen (logo ACPM) sebentar,
lalu langsung masuk ke katalog sebagai tamu — **tidak ada lagi layar
login di awal**. Tamu hanya bisa melihat katalog dan memesan; tidak ada
tombol edit sama sekali.

Masuk Mode Admin (hanya pemilik):

- Buka **Pengaturan** (ikon gerigi) → **Masuk sebagai Admin** → isi PIN
  Admin 4 digit. Kalau salah, muncul "PIN salah".
- Yang bisa dilakukan admin: ubah harga, ubah gambar produk, ubah nomor WA
  (lihat bagian 6).

Aturan Mode Admin:

- Mode Admin hanya berlaku **sampai aplikasi ditutup**. Buka lagi = masuk
  katalog sebagai tamu lagi; admin lewat Pengaturan.
- PIN Admin jangan dibagikan ke pelanggan.

---

## 3. Katalog — 28 produk

Tab **Katalog** di bawah. Saring dengan chip kategori di atas daftar:

- **Semua** · **Paket Depot** · **Mesin RO** · **Sparepart** · **Pasir & Media**

Ketuk satu produk untuk membuka halaman detailnya:

- Gambar produk di atas, dengan catatan di bawahnya:
  > "Gambar ini hanya display, untuk lebih detailnya bisa hub nomor yang tertera."
- Nama, kategori, harga (atau **Hubungi Kami** untuk Paket Depot dan
  Mesin RO yang harganya memang tidak dicantumkan).
- Deskripsi, Spesifikasi Lengkap, dan kartu **Jaminan Garansi** kalau ada.
- Harga dapat berubah sewaktu-waktu — konfirmasi via WhatsApp sebelum memesan.

Dua tombol di bawah halaman detail:

- **Tambah ke Keranjang** — masukkan produk ke keranjang.
- **Pesan via WhatsApp** — langsung tanya produk itu ke nomor toko.

---

## 4. Jasa — 6 jasa pemasangan

Tab **Jasa** berisi 6 layanan, semuanya **Hubungi Kami** (harga menyesuaikan
pekerjaan):

1. Pemasangan Paket Depot Air Mineral
2. Pemasangan Paket Depot Air RO
3. Pemasangan Mesin RO 400/1000 GPD
4. Ganti Media / Pasir Filter
5. Service & Perawatan Depot Air Minum
6. Pemasangan / Ganti Lampu UV & Pompa

Gambar di atas tab Jasa juga hanya display (catatan yang sama seperti produk).
Ketuk **Keranjang** pada jasa untuk menambahkannya, lalu pesan via WhatsApp.

---

## 5. Keranjang & pesan via WhatsApp

Tab **Keranjang** di bawah (ada angka jumlah isinya).

- Keranjang **tersimpan offline di HP** — menutup aplikasi tidak
  menghapusnya.
- Atur jumlah / hapus item dari daftar keranjang.
- **Sebelum pesan, wajib isi Nama dan Nomor HP** di kartu Data Pemesan —
  nama + nomor HP dikirim ke penjual bersama pesanan (di pesan WhatsApp
  dan tercatat di Supabase). Nama + nomor HP tersimpan di HP, jadi pesanan
  berikutnya tinggal tekan tombol.
- Ketuk **Pesan via WhatsApp** — aplikasi membuka WhatsApp dengan pesan
  pesanan yang sudah terisi otomatis (nama + nomor HP pemesan, nama produk
  + harga).
- Kalau WhatsApp belum terpasang di HP, muncul pilihan untuk menyalin pesan
  dan mengirimnya manual.
- **Kosongkan Keranjang** menghapus semua isi keranjang.

---

## 5b. Pesanan tamu (Mode Admin — Keranjang diganti Pesanan)

Navbar bawah selalu 3 tab, isinya beda per mode:

- **Mode Tamu:** Katalog, Jasa, **Keranjang** (untuk memesan).
- **Mode Admin:** Katalog, Jasa, **Pesanan** (Keranjang hilang — admin tidak
  memesan, dia yang melayani pesanan). Isi keranjang tidak terhapus, hanya
  tersembunyi; keluar dari Mode Admin, Keranjang muncul lagi.

- Buka tab Pesanan, login sebagai pemilik Supabase bila diminta (pakai
  email akun pemilik, bukan username) — pesanan hanya bisa dilihat setelah
  login, karena berisi nomor HP pelanggan.
- Setiap pesanan menampilkan: nama + nomor HP pemesan (ketuk nomornya untuk
  membuka WhatsApp ke pelanggan), isi pesanan, total, dan tanggal.
- **Tandai Selesai** untuk pesanan yang sudah dilayani; **Hapus** untuk
  pesanan yang tidak jadi / spam.
- Pesanan juga tetap masuk sebagai chat WhatsApp ke nomor penjual — jadi
  kalau tab Pesanan belum dibuka pun, pesanan tidak hilang.

---

## 6. Untuk pemilik (Mode Admin)

Masuk dulu sebagai Admin (bagian 2). Semua perubahan di bawah ini
**tersimpan di HP itu saja** (offline), bukan di server — jadi harga/gambar/
nomor WA yang diubah di HP admin tidak otomatis berubah di HP pelanggan
yang sudah menginstal APK. Supaya harga di semua HP pelanggan ikut berubah,
aktifkan Supabase (bagian 7).

### Ubah harga

1. Buka detail produk, ketuk ikon pensil di kanan atas (atau tombol
   **Edit Harga**).
2. Isi harga baru (Rp). Kosongkan = kembali ke **Hubungi Kami**.
3. Ketuk **Simpan**. Harga di HP ini langsung berubah; ada chip
   "Harga diubah" di detail produk.
4. **Reset ke Harga Web** mengembalikan harga produk itu ke harga awal.
   Di **Pengaturan → Harga Produk** ada **Reset Semua Harga ke Harga Web**
   untuk mengembalikan semuanya sekaligus.

### Ubah gambar produk

1. Buka detail produk (Mode Admin), ketuk **Ubah Gambar**.
2. **Pilih Foto dari Galeri HP** — pilih foto produk dari galeri; foto
   disalin ke HP ini saja (tidak diunggah ke mana pun) dan langsung tampil
   di halaman detail dan daftar katalog.
3. Atau pilih salah satu gambar kategori, atau tempel URL gambar
   (`https://...`), lalu ketuk **Pakai URL Ini**.
4. **Hapus Perubahan Gambar** mengembalikan gambar bawaan.
5. Foto produk asli lebih baik daripada gambar ilustrasi — kalau sudah ada
   foto asli di galeri, pakai tombol galeri di atas.

### Upload foto supaya dilihat semua pelanggan (Supabase Storage)

Foto galeri di atas hanya tampil di HP ini. Supaya foto tampil di semua
HP pelanggan, unggah ke Supabase Storage:

1. Siapkan dulu di dashboard Supabase (sekali saja): jalankan
   `supabase/acpm_storage.sql` di SQL Editor (membuat bucket publik
   `acpm-images`), lalu buat akun pemilik di **Authentication → Users →
   Add user** (email `danryu655@gmail.com`, password pilihanmu, centang
   **Auto Confirm User**).
2. Di aplikasi (Mode Admin), buka detail produk → **Ubah Gambar** →
   bagian **Untuk semua pelanggan (Supabase)** → **Login Pemilik
   Supabase** (isi email + password pemilik; login sekali saja, sesi
   tersimpan aman di HP ini).
3. Ketuk **Upload Foto ke Supabase**, pilih foto dari galeri. Foto
   diunggah ke bucket dan tautannya disimpan ke produk — semua pelanggan
   melihat foto baru itu saat katalog dimuat dari Supabase.
4. **Keluar dari Login Pemilik** ada di dialog yang sama bila perlu.
5. Bila upload gagal dengan pesan "Bucket acpm-images belum ada", jalankan
   dulu SQL langkah 1. Bila "Email atau password pemilik salah", periksa
   akun pemilik di dashboard (langkah 1).

### Ubah nomor WhatsApp toko

1. Ketuk ikon gerigi **Pengaturan** di kanan atas halaman utama.
2. Isi **Nomor WA** dengan format `628xxx` (tanpa `+`, tanpa spasi).
3. Ketuk **Simpan Nomor WA**.
4. Nomor ini yang dipakai semua tombol "Pesan via WhatsApp".

### Keluar dari Mode Admin

**Pengaturan → Mode Admin → Keluar dari Mode Admin**. Tamu yang memakai HP
itu sesudahnya tidak akan melihat tombol edit apa pun.

---

## 7. Supabase (harga + foto online)

Aplikasi memakai data lokal di dalam APK (offline-first) dan memuat katalog
dari Supabase bila ada koneksi (proyek `ipktwifbornanhrntvlb`, tabel
`acpm_products` + `acpm_services`). Harga dan foto yang diubah lewat
dashboard Supabase terlihat di semua HP pelanggan.

### Web dashboard admin (sinkron dengan APK)

Selain aplikasi, ada **web dashboard admin ACPM** (halaman web terpisah)
yang memakai Supabase yang sama. Buka di browser biasa (Chrome di HP
atau laptop) lewat https://danryu655-ship-it.github.io/anugrah-cahaya-putra-mandiri-flutter/dashboard.html
— JANGAN dibuka dari panel Muse, karena panel itu memblokir koneksi ke
Supabase. Login pemilik di dashboard itu
(email `danryu655@gmail.com` + password pemilik), lalu:

- Ubah harga atau gambar produk dari dashboard → tersimpan ke Supabase →
  APK pelanggan melihat perubahan itu saat aplikasi dibuka kembali (atau
  saat aplikasi kembali dari latar).
- Import/Export CSV tersedia di dashboard, beserta contoh CSV yang bisa
  diunduh dan diisi ulang.
- Upload foto dari dashboard masuk ke bucket `acpm-images` yang sama
  dengan upload dari aplikasi.

### Sinkron dua arah

- **Web → APK:** perubahan dari dashboard tampil di APK saat dibuka
  kembali / kembali dari latar (aplikasi memuat ulang katalog).
  **Tombol Sinkron manual (mulai v1.0.0+11):** Pengaturan →
  Sinkronisasi → "Sinkronkan Sekarang" — memaksa muat ulang katalog
  dari Supabase sekarang juga dan melaporkan hasilnya. Bila berhasil,
  tampil jumlah produk/jasa yang diperbarui + waktu sinkron terakhir.
  Sejak v1.0.0+12 tiap pengambilan menunggu 30 detik (bukan 10) dan
  pesan gagalnya membedakan penyebabnya: koneksi terlalu lambat,
  server tidak ditemukan (kemungkinan diblokir jaringan — coba WiFi
  lain/hotspot atau ubah DNS HP ke 1.1.1.1), atau data tidak bisa
  dibaca. Sejak v1.0.0+13 aplikasi memanggil Supabase lewat relay
  Cloudflare Worker gratis (acpm-supabase-relay.danryu655.workers.dev,
  kode di cloudflare/acpm-relay.js) karena jaringan Indonesia sering
  memblokir *.supabase.co di DNS; bila relay tidak terjangkau, aplikasi
  otomatis coba langsung ke Supabase. Bila gagal, katalog lama tetap dipakai.
  Catatan: bila di HP ini ada harga lokal yang diubah (override) dan
  pemilik belum login di HP itu, harga lokal itu tetap menang atas
  harga web — sinkron akan menyebutkannya di pesan hasil.
- **APK → Web:** bila di aplikasi sudah login sebagai pemilik, perubahan
  harga dan URL gambar dari aplikasi ikut tersimpan ke Supabase, jadi
  tampil juga di dashboard dan di semua HP pelanggan. Bila belum login
  pemilik, perubahan di aplikasi hanya berlaku di HP itu.
- **Bila bentrok** (harga/gambar diubah di web padahal di HP ini ada
  perubahan lokal yang beda), nilai dari Supabase (web) yang menang —
  kecuali foto galeri lokal (`file:...`) yang hanya ada di HP itu dan
  selalu dipertahankan.
- **Tampilan pelanggan = display dari web.** APK menyimpan salinan
  katalog web terakhir yang berhasil dimuat. Jadi pelanggan yang
  membuka APK tanpa internet pun tetap melihat harga, foto, dan daftar
  produk sesuai web terakhir — bukan data lama bawaan APK. Begitu
  internet kembali, katalog diperbarui otomatis saat aplikasi dibuka
  atau kembali dari latar.

Untuk upload foto dari aplikasi, siapkan bucket + akun pemilik seperti di
bagian "Upload foto" di atas. Upload memakai login pemilik (role
`authenticated`); tamu/pelanggan hanya bisa membaca, tidak bisa mengunggah.

Selama Supabase tidak terjangkau (mis. DNS gagal di HP), aplikasi tetap
jalan penuh dengan data lokal.

---

## 8. Ringkasan cepat

| Saya mau... | Caranya |
|---|---|
| Lihat produk | Tab Katalog, saring pakai chip kategori |
| Tanya / pesan produk | Detail produk → Pesan via WhatsApp |
| Pesan banyak item sekaligus | Tambah ke Keranjang → tab Keranjang → Pesan via WhatsApp |
| Ubah harga | Mode Admin → detail produk → ikon pensil |
| Ubah gambar | Mode Admin → detail produk → Ubah Gambar |
| Ganti nomor WA toko | Mode Admin → Pengaturan → Nomor WhatsApp Toko |
| Keluar dari admin | Pengaturan → Keluar dari Mode Admin |
| Kembalikan semua harga | Mode Admin → Pengaturan → Reset Semua Harga ke Harga Web |
| Sinkron katalog dari web sekarang | Pengaturan → Sinkronisasi → Sinkronkan Sekarang |

**Versi panduan ini:** ACPM v1.0.0+19 (3 Des 2026) — **PENYEBAB UTAMA sinkron/login selalu gagal akhirnya ketemu: izin INTERNET tidak ada di `android/app/src/main/AndroidManifest.xml`** (hanya ada di manifest debug). Tanpa izin itu sistem menolak resolve DNS aplikasi (errno 7) untuk SEMUA domain — relay maupun Supabase langsung. Sudah ditambahkan, jadi semua jaringan aplikasi harusnya jalan sekarang.
Repo: https://github.com/danryu655-ship-it/anugrah-cahaya-putra-mandiri-flutter

**Penting — update tanpa uninstall (mulai v1.0.0+9 rebuild 2 Des):** APK
kini ditandatangani kunci release tetap (`android/acpm-release.keystore`,
berlaku s.d. 2054), jadi update berikutnya bisa langsung menimpa versi
lama tanpa uninstall. **Sekali ini saja:** HP yang masih memakai ACPM
versi lama (ditandatangani debug key yang sudah hilang) wajib uninstall
dulu, baru instal v1.0.0+9 ini. Setelah instal ulang: login admin + login
pemilik dilakukan lagi; katalog, harga, dan foto dari web kembali sendiri.
