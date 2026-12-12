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
