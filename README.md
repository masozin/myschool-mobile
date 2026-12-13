# myschool_mobile

A new Flutter project.

## Getting Started

This project is a starting point for a Flutter application.

A few resources to get you started if this is your first Flutter project:

- [Learn Flutter](https://docs.flutter.dev/get-started/learn-flutter)
- [Write your first Flutter app](https://docs.flutter.dev/get-started/codelab)
- [Flutter learning resources](https://docs.flutter.dev/reference/learning-resources)

For help getting started with Flutter development, view the
[online documentation](https://docs.flutter.dev/), which offers tutorials,
samples, guidance on mobile development, and a full API reference.

## Absen Guru (geofence)

Guru absen masuk/pulang dari aplikasi berdasarkan lokasi GPS:
server memeriksa jarak posisi guru ke titik sekolah dan hanya
menerima absen bila berada di dalam radius yang diatur sekolah.
Buka lewat kartu **Absen Guru** di Beranda. Layar menampilkan
status hari ini (belum masuk / sudah masuk / sudah pulang,
tepat waktu atau terlambat), nama sekolah + radiusnya, dan
jarak saya ke sekolah yang diperbarui mengikuti posisi.

Syarat di sisi server: operator/admin mengatur titik lokasi
(lintang/bujur), radius, dan jam masuk/pulang sekolah, lalu
mengaktifkan absensi. Bila belum diatur, layar menampilkan
"Absensi belum diaktifkan" dan izin lokasi tidak diminta.

Catatan perilaku:

- Tombol Absen Masuk aktif bila belum masuk; Absen Pulang aktif
  bila sudah masuk dan belum pulang; keduanya nonaktif bila
  absen hari ini selesai.
- Di luar radius tombol **tetap dapat ditekan** — server yang
  menolak dan pesan penolakannya (termasuk jarak Anda)
  ditampilkan apa adanya.
- **Fake GPS ditolak server.** Aplikasi mengirim penanda lokasi
  palsu (`lokasi_palsu` dari `Position.isMocked`); absen dari
  aplikasi fake GPS akan ditolak dan layar memberi peringatan.
- Izin lokasi hanya dipakai saat aplikasi dibuka
  (`ACCESS_FINE_LOCATION`/`ACCESS_COARSE_LOCATION` di Android,
  `NSLocationWhenInUseUsageDescription` di iOS). Tidak ada
  pelacakan latar belakang dan tidak ada pemindaian wajah.

### Cara uji di HP asli

Emulator tidak cukup untuk fitur ini (GPS-nya simulasi) — uji
di HP asli:

1. Pastikan server sudah mengatur titik sekolah, radius
   (mis. 100 m), jam masuk/pulang, dan absensi aktif; masuk ke
   aplikasi dengan akun guru sekolah itu.
2. Buka kartu **Absen Guru** di Beranda. Saat diminta izin
   lokasi, pilih **Izinkan** (saat aplikasi digunakan).
   Jarak ke sekolah dan lencana DI DALAM/DI LUAR RADIUS harus
   tampil; berjalan mendekat/menjauh memperbarui jaraknya.
3. **Uji di dalam radius:** berdiri di sekolah (di dalam radius),
   tekan **Absen Masuk** — harus sukses, jam masuk + status
   tepat/terlambat tampil. Tekan lagi tidak bisa (tombol
   nonaktif); **Absen Pulang** menjadi aktif, tekan untuk
   menyelesaikan hari itu.
4. **Uji di luar radius:** keesokan harinya (atau akun guru lain
   yang belum absen), dari tempat yang jelas di luar radius
   tekan **Absen Masuk** — server harus menolak dengan pesan
   jarak, dan status tetap belum masuk.
5. **Uji izin ditolak:** cabut izin lokasi aplikasi di
   Pengaturan HP, buka layar Absen — harus tampil penjelasan
   izin + tombol membuka Pengaturan aplikasi; izinkan kembali,
   layar harus pulih sendiri saat kembali.
6. **Uji GPS mati:** matikan layanan lokasi HP, buka layar
   Absen — harus tampil penjelasan GPS mati + tombol membuka
   Pengaturan lokasi; nyalakan kembali, jarak harus tampil lagi.
7. **Uji fake GPS (bila perlu):** aktifkan aplikasi fake GPS
   yang menunjuk titik sekolah dari tempat lain — layar memberi
   peringatan lokasi palsu dan server menolak absennya.

## Kunci Aplikasi (sidik jari / wajah / PIN)

Login pertama tetap email/NIP + kata sandi. Sesudah masuk,
aplikasi dapat dikunci dan dibuka dengan sidik jari, wajah,
atau PIN/pola kunci layar perangkat (`local_auth`,
`biometricOnly: false` sehingga PIN/pola jadi cadangan).
Pemeriksaan sepenuhnya di perangkat — data biometrik tidak
pernah dikirim ke server.

- Sesudah login baru, aplikasi menawarkan mengaktifkan kunci
  sekali (tidak memaksa) bila perangkat mendukung.
- Pengaturan ada di kartu **Keamanan** di Beranda: saklar
  **Kunci aplikasi dengan sidik jari/PIN** dan jeda kunci
  **Setiap aplikasi dibuka** atau **Sesudah 5 menit di latar
  belakang** (bawaan 5 menit). Mengubah saklar wajib
  autentikasi perangkat.
- Bila perangkat belum punya sidik jari/wajah terdaftar
  maupun PIN/pola kunci layar, saklar tidak bisa diaktifkan
  dan penjelasannya ditampilkan; atur dulu di Pengaturan HP.
- Layar kunci menutupi seluruh isi aplikasi; gagal/batal
  tetap terkunci, ada tombol **Buka Kunci** untuk mencoba
  lagi dan **Keluar** (logout penuh, kunci ikut dimatikan).

### Cara uji di HP asli

Emulator umumnya tidak punya biometrik nyata — uji di HP
asli yang sudah ada sidik jari/wajah dan PIN/pola:

1. `flutter pub get`, lalu jalankan/pasang ulang aplikasi
   (izin `USE_BIOMETRIC` dan `FlutterFragmentActivity` baru
   perlu pemasangan ulang, bukan sekadar hot reload).
2. Keluar lalu masuk lagi dengan email/NIP + kata sandi —
   tawaran mengaktifkan kunci muncul sekali; pilih
   **Aktifkan** dan selesaikan prompt sidik jari/PIN.
3. Tutup aplikasi sepenuhnya lalu buka lagi — layar kunci
   tampil menutupi isi, prompt muncul; batalkan prompt,
   aplikasi tetap terkunci; tekan **Buka Kunci** dan
   autentikasi dengan sidik jari, lalu ulangi dan pakai
   PIN/pola sebagai cadangan.
4. Jeda bawaan 5 menit: pindah ke aplikasi lain sebentar
   lalu kembali — tidak terkunci; tinggalkan lebih dari
   5 menit — terkunci. Ubah jeda ke **Setiap aplikasi
   dibuka** di kartu Keamanan: pindah aplikasi lalu kembali
   langsung terkunci.
5. Di layar kunci pilih **Keluar** — kembali ke Login dan
   kunci mati; masuk lagi, tawaran kunci muncul sekali lagi.
6. Bila ada HP tanpa PIN/pola/biometrik: kartu Keamanan
   menampilkan penjelasan dan saklar tidak bisa diaktifkan.

## Pembaruan Aplikasi (GitHub Releases)

Aplikasi memeriksa rilis terbaru repo publik
`masozin/myschool-mobile` di GitHub: otomatis diam-diam sekali
per sesi saat Beranda dibuka, dan manual lewat bagian
**Pembaruan Aplikasi** di layar Keamanan. Bila tag rilis lebih
baru dari versi terpasang, kartu pembaruan muncul di Beranda;
ketuk kartu untuk dialog versi + catatan rilis, lalu
**Unduh & Pasang** mengunduh aset `.apk` rilis itu dengan
penanda kemajuan dan membuka pemasang Android. Android
meminta izin "pasang aplikasi dari sumber ini" sekali untuk
MySchool. Di iOS tombolnya membuka halaman rilis (APK tidak
bisa dipasang di iOS).

### Pembaruan wajib

Untuk memaksa semua guru memperbarui, tulis penanda
**[WAJIB]** di mana saja dalam catatan rilis GitHub (huruf
besar/kecil tidak masalah). Aplikasi versi lama yang
menemukan rilis itu menampilkan modal pembaruan yang tidak
bisa ditutup — tanpa tombol Nanti — dan aplikasi tidak bisa
digunakan sebelum diperbarui. Unduhan/pemasangan yang gagal
atau dibatalkan mengembalikan modal itu dengan tombol
**Coba Lagi**, dan ada tombol **Buka Halaman Rilis** sebagai
jalan cadangan. Penanda [WAJIB] sendiri tidak ditampilkan ke
guru. Rilis tanpa penanda berperilaku biasa (kartu di
Beranda saja), dan saat offline aplikasi tetap bisa dipakai.

### Penomoran versi

- `version` di `pubspec.yaml` berbentuk `X.Y.Z+build`,
  mis. `1.1.0+2`. Tag GitHub Release-nya `vX.Y.Z` (`v1.1.0`),
  tanpa nomor build.
- Setiap rilis: naikkan `X.Y.Z` (perbaikan kecil = Z,
  fitur baru = Y, perubahan besar = X) **dan** nomor build
  selalu naik. Aplikasi membandingkan `X.Y.Z` tag dengan
  versi terpasang; nomor build menentukan Android menerima
  APK sebagai pembaruan (build lebih kecil/sama ditolak).

### Cara menerbitkan rilis (PowerShell, satu perintah per baris)

1. Naikkan `version` di `pubspec.yaml`, commit, push.
2. Bangun APK release:

flutter pub get
flutter build apk --release

3. APK hasilnya di
   `build\app\outputs\flutter-apk\app-release.apk`.
   Ganti namanya menjadi mis. `myschool-1.1.0.apk` agar jelas.
4. Di GitHub repo `myschool-mobile`: **Releases → Draft a new
   release**, tag `v1.1.0` (sesuai pubspec), judul mis.
   "MySchool 1.1.0", isi catatan rilis singkat untuk guru,
   unggah berkas APK sebagai aset, lalu **Publish release**.
   Satu rilis cukup satu berkas `.apk` (aplikasi mengambil
   aset `.apk` pertama).
5. Uji: pasang versi lama di HP, buka Beranda — kartu
   pembaruan harus muncul; ketuk kartu untuk dialognya.
   Untuk menguji pembaruan wajib, tambahkan [WAJIB] ke
   catatan rilis lalu buka aplikasi versi lama — modal
   terkunci harus tampil.

### Tanda tangan APK (penting)

Android hanya menerima pembaruan yang **ditandatangani kunci
yang sama** dengan aplikasi terpasang. Saat ini build release
masih memakai kunci debug bawaan Flutter (lihat
`android/app/build.gradle.kts`): APK debug dan APK release
berkunci debug bisa saling menimpa di HP yang sama, tetapi
kunci debug tiap komputer berbeda — APK rilis dari komputer
lain akan ditolak menimpa yang terpasang.

Sebelum rilis pertama disebar ke guru, buat keystore rilis
sendiri **sekali**, simpan berkas + kata sandinya di tempat
aman di luar repo (hilang = tidak bisa lagi menerbitkan
pembaruan yang menimpa aplikasi guru; mereka harus pasang
ulang dari nol):

keytool -genkey -v -keystore myschool-release.jks -keyalg RSA -keysize 2048 -validity 10000 -alias myschool

Lalu buat `android/key.properties` (sudah masuk `.gitignore`,
jangan pernah di-commit):

storePassword=<kata sandi keystore>
keyPassword=<kata sandi kunci>
keyAlias=myschool
storeFile=<jalur penuh ke myschool-release.jks>

Build release otomatis memakai keystore itu bila
`key.properties` ada, dan jatuh ke kunci debug bila tidak.
Konsekuensinya: APK pertama berkunci rilis **tidak bisa
menimpa** aplikasi berkunci debug yang sudah terpasang di HP
guru — mereka memasang ulang sekali (data login perlu masuk
lagi), sesudah itu semua pembaruan berikutnya mulus.

## Ikon aplikasi

Ikon launcher Android 8 (API 26) ke atas memakai vektor teks
`android/app/src/main/res/drawable/ic_launcher_foreground.xml`
(9 path logo biru-emas, gradasi dipertahankan) dengan latar putih,
ditunjuk oleh `res/mipmap-anydpi-v26/ic_launcher.xml`. Berkas teks
ini yang ikut ter-push ke GitHub.

PNG di `res/mipmap-*/ic_launcher*.png` hanya cadangan untuk
Android di bawah API 26 dan berkas binernya tidak ikut ter-push.
Bila perlu dibuat ulang, render
`assets/icon/logo-myschool-1024.png` ke ukuran mipmap
(mdpi 48, hdpi 72, xhdpi 96, xxhdpi 144, xxxhdpi 192 piksel;
foreground adaptif 108dp per kepadatan dengan logo di zona aman
tengah), misalnya dengan Python PIL atau Android Studio
(Image Asset). Android di bawah API 26 tanpa PNG hasil generate
ulang akan memakai ikon lama/bawaan.

## Notifikasi Lokal (pengingat)

Pengingat dijadwalkan di HP guru sendiri (bukan push dari
server) dari data `GET /api/pengingat` (14 hari ke depan),
dipasang ulang tiap Beranda dimuat:

- Jadwal pelajaran: 15 menit sebelum jam mengajar (blok
  berurutan di rombel + mapel yang sama digabung satu
  rentang; hari libur mingguan + libur kalender pendidikan
  tidak diingatkan).
- Ulang tahun: pagi hari 06.30 — ucapan untuk diri sendiri,
  kabar rekan yang berulang tahun.
- Kegiatan kalender pendidikan: sehari sebelumnya 16.00
  dan pagi harinya 06.00.

Saklar per jenis + status izin ada di layar Keamanan.
Izin notifikasi (Android 13+) diminta dengan penjelasan
sekali di Beranda; izin alarm tepat opsional — ditolak pun
pengingat tetap dipasang mode tidak tepat (waktu bisa
bergeser beberapa menit). Ketuk notifikasi membuka tab
Jadwal (pengingat jadwal) atau Beranda (lainnya). Keluar
dari aplikasi membatalkan semua pengingat. Plugin native
baru: pasang ulang penuh, hot restart tidak cukup.
