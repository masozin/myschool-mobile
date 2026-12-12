import 'dart:async';

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';

import '../konfigurasi.dart';
import '../layanan/api_client.dart';
import '../layanan/sesi.dart';
import '../model/absen.dart';
import 'komponen.dart';

/// Keadaan akses lokasi perangkat.
enum _KeadaanLokasi {
  memeriksa,
  siap,
  layananMati,
  izinDitolak,
  izinDitolakSelamanya,
  galat,
}

/// Posisi GPS tidak berhasil didapat sesudah semua tahap dicoba.
/// Bukan galat jaringan/server — pesannya harus soal lokasi.
class _LokasiBelumDidapat implements Exception {}

/// Layar Absen Guru (geofence): status hari ini, jarak saya ke
/// sekolah yang diperbarui mengikuti posisi, dan tombol Absen
/// Masuk/Pulang. Pemeriksaan akhir (radius, fake GPS, jam) selalu
/// di server — pesan penolakan server ditampilkan apa adanya.
class AbsenScreen extends StatefulWidget {
  const AbsenScreen({super.key});

  @override
  State<AbsenScreen> createState() => _AbsenScreenState();
}

class _AbsenScreenState extends State<AbsenScreen>
    with WidgetsBindingObserver {
  StatusAbsen? _status;
  bool _memuatStatus = true;
  String? _galatStatus;

  _KeadaanLokasi _keadaanLokasi = _KeadaanLokasi.memeriksa;
  Position? _posisi;

  /// True bila _posisi berasal dari posisi terakhir yang diketahui
  /// (tahap cadangan), bukan bacaan GPS segar.
  bool _posisiDariTerakhir = false;
  bool _memperbaruiLokasi = false;
  StreamSubscription<Position>? _langgananPosisi;

  /// True selama absen dikirim (mengambil posisi + POST).
  bool _mengirim = false;

  /// Jenis yang sedang dikirim: true = pulang, false = masuk.
  bool _mengirimPulang = false;

  static const _pengaturanLokasi = LocationSettings(
    accuracy: LocationAccuracy.high,
    distanceFilter: 5,
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _mulai();
  }

  /// Status dulu; izin lokasi hanya diminta bila absensi aktif,
  /// agar tidak mengganggu bila sekolah belum mengaktifkannya.
  Future<void> _mulai() async {
    await _muatStatus();
    if (mounted && _status?.aktif == true && _status?.libur == null) {
      await _siapkanLokasi();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _langgananPosisi?.cancel();
    super.dispose();
  }

  /// Kembali dari Pengaturan (izin/GPS baru diubah) → periksa lagi.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        !_mengirim &&
        _status?.aktif == true &&
        _status?.libur == null) {
      _siapkanLokasi();
    }
  }

  // ── Status dari server ─────────────────────────────────────

  Future<void> _muatStatus({bool diam = false}) async {
    if (!diam) {
      setState(() {
        _memuatStatus = true;
        _galatStatus = null;
      });
    }
    try {
      final data = await context.read<Sesi>().api.getJson('/absen/status');
      if (!mounted) return;
      setState(() {
        _status = StatusAbsen.fromJson(data);
        _galatStatus = null;
      });
    } on ApiGagal catch (e) {
      if (!mounted || diam) return;
      setState(() => _galatStatus = e.pesan);
    } catch (_) {
      if (!mounted || diam) return;
      setState(() => _galatStatus = 'Tidak dapat terhubung ke server.');
    } finally {
      if (mounted && !diam) setState(() => _memuatStatus = false);
    }
  }

  // ── Lokasi perangkat ───────────────────────────────────────

  /// Periksa layanan + izin; bila siap, ikuti posisi lewat stream
  /// dan ambil satu posisi segera agar jarak langsung tampil.
  Future<void> _hentikanStream() async {
    await _langgananPosisi?.cancel();
    _langgananPosisi = null;
  }

  Future<void> _siapkanLokasi() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        await _hentikanStream();
        if (!mounted) return;
        setState(() => _keadaanLokasi = _KeadaanLokasi.layananMati);
        return;
      }

      var izin = await Geolocator.checkPermission();
      if (izin == LocationPermission.denied) {
        izin = await Geolocator.requestPermission();
      }
      if (!mounted) return;

      if (izin == LocationPermission.deniedForever) {
        await _hentikanStream();
        if (!mounted) return;
        setState(
          () => _keadaanLokasi = _KeadaanLokasi.izinDitolakSelamanya,
        );
        return;
      }
      if (izin == LocationPermission.denied) {
        await _hentikanStream();
        if (!mounted) return;
        setState(() => _keadaanLokasi = _KeadaanLokasi.izinDitolak);
        return;
      }

      setState(() => _keadaanLokasi = _KeadaanLokasi.siap);
      _langgananPosisi ??=
          Geolocator.getPositionStream(
            locationSettings: _pengaturanLokasi,
          ).listen(
            (posisi) {
              if (mounted) {
                setState(() {
                  _posisi = posisi;
                  _posisiDariTerakhir = false;
                  _keadaanLokasi = _KeadaanLokasi.siap;
                });
              }
            },
            onError: (Object galat) async {
              // Stream gagal (mis. GPS dimatikan di tengah jalan).
              // Jangan memanggil _siapkanLokasi berulang tanpa henti;
              // tetapkan keadaan dari jenis galatnya, jarak terakhir
              // tetap tampil, tombol Coba Lagi yang mengulang.
              await _hentikanStream();
              if (!mounted) return;
              if (galat is LocationServiceDisabledException ||
                  !await Geolocator.isLocationServiceEnabled()) {
                if (mounted) {
                  setState(
                    () => _keadaanLokasi = _KeadaanLokasi.layananMati,
                  );
                }
              } else if (_posisi == null) {
                setState(() => _keadaanLokasi = _KeadaanLokasi.galat);
              }
            },
          );
      await _perbaruiPosisi();
    } on LocationServiceDisabledException {
      if (!mounted) return;
      setState(() => _keadaanLokasi = _KeadaanLokasi.layananMati);
    } on PermissionDeniedException {
      if (!mounted) return;
      setState(() => _keadaanLokasi = _KeadaanLokasi.izinDitolak);
    } catch (_) {
      if (!mounted) return;
      setState(() => _keadaanLokasi = _KeadaanLokasi.galat);
    }
  }

  /// Ambil posisi bertahap (kejadian 2026-12-13: di dalam ruangan
  /// akurasi high gagal sampai batas waktu):
  /// 1. akurasi high, 2. akurasi medium, 3. posisi terakhir yang
  /// diketahui bila umurnya < 5 menit. Server tetap penentu
  /// radius dari koordinat+akurasi+isMocked yang dikirim.
  /// Melempar _LokasiBelumDidapat bila semua tahap gagal.
  Future<({Position posisi, bool dariTerakhir})> _ambilPosisiBertahap({
    required bool untukKirim,
  }) async {
    final tahap = <(LocationAccuracy, Duration)>[
      (LocationAccuracy.high, Duration(seconds: untukKirim ? 12 : 10)),
      (LocationAccuracy.medium, const Duration(seconds: 10)),
    ];
    for (final (akurasi, batas) in tahap) {
      try {
        final posisi = await Geolocator.getCurrentPosition(
          locationSettings: LocationSettings(
            accuracy: akurasi,
            timeLimit: batas,
          ),
        );
        return (posisi: posisi, dariTerakhir: false);
      } on LocationServiceDisabledException {
        rethrow;
      } on PermissionDeniedException {
        rethrow;
      } catch (_) {
        // Timeout / belum ada data lokasi — lanjut tahap berikutnya.
      }
    }
    try {
      final terakhir = await Geolocator.getLastKnownPosition();
      if (terakhir != null &&
          DateTime.now().difference(terakhir.timestamp) <
              const Duration(minutes: 5)) {
        return (posisi: terakhir, dariTerakhir: true);
      }
    } catch (_) {
      // Posisi terakhir tidak tersedia di perangkat ini.
    }
    throw _LokasiBelumDidapat();
  }

  /// Ambil satu posisi segar sekarang (tombol perbarui / awal).
  Future<void> _perbaruiPosisi() async {
    if (_memperbaruiLokasi || !mounted) return;
    setState(() => _memperbaruiLokasi = true);
    try {
      final hasil = await _ambilPosisiBertahap(untukKirim: false);
      if (!mounted) return;
      setState(() {
        _posisi = hasil.posisi;
        _posisiDariTerakhir = hasil.dariTerakhir;
        _keadaanLokasi = _KeadaanLokasi.siap;
      });
    } on LocationServiceDisabledException {
      if (mounted) {
        setState(() => _keadaanLokasi = _KeadaanLokasi.layananMati);
      }
    } on PermissionDeniedException {
      if (mounted) {
        setState(() => _keadaanLokasi = _KeadaanLokasi.izinDitolak);
      }
    } catch (_) {
      // Semua tahap gagal. Bila belum pernah ada posisi, tampilkan
      // keadaan galat + petunjuk + Coba Lagi (bukan "Mencari posisi
      // GPS…" tanpa akhir); jarak lama tetap tampil bila ada.
      if (mounted && _posisi == null) {
        setState(() => _keadaanLokasi = _KeadaanLokasi.galat);
      }
    } finally {
      if (mounted) setState(() => _memperbaruiLokasi = false);
    }
  }

  /// Jarak posisi terakhir ke titik sekolah, null bila belum tahu.
  double? get _jarakMeter {
    final posisi = _posisi;
    final sekolah = _status?.sekolah;
    if (posisi == null || sekolah == null || !sekolah.adaTitik) return null;
    return Geolocator.distanceBetween(
      posisi.latitude,
      posisi.longitude,
      sekolah.lintang!,
      sekolah.bujur!,
    );
  }

  bool? get _dalamRadius {
    final jarak = _jarakMeter;
    final radius = _status?.sekolah?.radiusMeter;
    if (jarak == null || radius == null) return null;
    return jarak <= radius;
  }

  // ── Kirim absen ────────────────────────────────────────────

  Future<void> _kirim({required bool pulang}) async {
    if (_mengirim) return;
    setState(() {
      _mengirim = true;
      _mengirimPulang = pulang;
    });
    try {
      // Periksa ulang layanan + izin tepat sebelum mengirim —
      // keadaan bisa berubah sejak layar dibuka.
      if (!await Geolocator.isLocationServiceEnabled()) {
        if (!mounted) return;
        setState(() => _keadaanLokasi = _KeadaanLokasi.layananMati);
        _tampilPesan(
          'Layanan lokasi (GPS) mati. Aktifkan GPS lalu coba lagi.',
        );
        return;
      }
      var izin = await Geolocator.checkPermission();
      if (izin == LocationPermission.denied) {
        izin = await Geolocator.requestPermission();
      }
      if (!mounted) return;
      if (izin == LocationPermission.deniedForever) {
        setState(
          () => _keadaanLokasi = _KeadaanLokasi.izinDitolakSelamanya,
        );
        _tampilPesan(
          'Izin lokasi ditolak permanen. Izinkan lewat Pengaturan aplikasi.',
        );
        return;
      }
      if (izin == LocationPermission.denied) {
        setState(() => _keadaanLokasi = _KeadaanLokasi.izinDitolak);
        _tampilPesan('Izin lokasi diperlukan untuk absen.');
        return;
      }
      setState(() => _keadaanLokasi = _KeadaanLokasi.siap);

      // Posisi saat tombol ditekan, bertahap high → medium →
      // posisi terakhir < 5 menit (server tetap penentu radius).
      final hasil = await _ambilPosisiBertahap(untukKirim: true);
      final posisi = hasil.posisi;
      if (!mounted) return;
      setState(() {
        _posisi = posisi;
        _posisiDariTerakhir = hasil.dariTerakhir;
      });

      final data = await context.read<Sesi>().api.postJson(
        pulang ? '/absen/pulang' : '/absen/masuk',
        {
          'lintang': posisi.latitude,
          'bujur': posisi.longitude,
          'akurasi_meter': posisi.accuracy,
          'lokasi_palsu': posisi.isMocked,
        },
      );
      if (!mounted) return;
      setState(() {
        final hariIni = data['hari_ini'];
        if (_status != null && hariIni is Map<String, dynamic>) {
          _status = _status!.denganHariIni(AbsenHariIni.fromJson(hariIni));
        }
      });
      _tampilPesan(
        data['message'] as String? ??
            (pulang ? 'Absen pulang tercatat.' : 'Absen masuk tercatat.'),
      );
    } on ApiGagal catch (e) {
      if (!mounted) return;
      // Pesan server apa adanya (mis. di luar radius + jaraknya,
      // fake GPS, sudah absen). Status dimuat ulang diam-diam agar
      // tombol mengikuti keadaan server terbaru.
      _tampilPesan(e.pesan);
      _muatStatus(diam: true);
    } on _LokasiBelumDidapat {
      // Galat posisi TIDAK PERNAH disebut galat server.
      if (!mounted) return;
      if (_posisi == null) {
        setState(() => _keadaanLokasi = _KeadaanLokasi.galat);
      }
      _tampilPesan(
        'Lokasi belum didapat. Aktifkan GPS, pindah ke tempat '
        'terbuka atau dekat jendela, tunggu beberapa detik, '
        'lalu tekan Absen lagi.',
      );
    } on LocationServiceDisabledException {
      if (!mounted) return;
      setState(() => _keadaanLokasi = _KeadaanLokasi.layananMati);
      _tampilPesan('Layanan lokasi (GPS) mati. Aktifkan GPS lalu coba lagi.');
    } on PermissionDeniedException {
      if (!mounted) return;
      setState(() => _keadaanLokasi = _KeadaanLokasi.izinDitolak);
      _tampilPesan('Izin lokasi diperlukan untuk absen.');
    } on TimeoutException {
      // Timeout di sini dari HTTP (posisi sudah bertahap di atas).
      if (!mounted) return;
      _tampilPesan('Server tidak menjawab. Periksa koneksi lalu coba lagi.');
    } on http.ClientException {
      if (!mounted) return;
      _tampilPesan('Tidak dapat terhubung ke server. Periksa koneksi Anda.');
    } catch (_) {
      if (!mounted) return;
      _tampilPesan('Terjadi kesalahan. Coba lagi sebentar.');
    } finally {
      if (mounted) setState(() => _mengirim = false);
    }
  }

  void _tampilPesan(String pesan) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(pesan), duration: const Duration(seconds: 5)),
    );
  }

  // ── Tampilan ───────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Absen Guru')),
      body: _memuatStatus && _status == null
          ? const Center(child: CircularProgressIndicator())
          : _galatStatus != null && _status == null
          ? TampilGalat(pesan: _galatStatus!, onUlang: _mulai)
          : RefreshIndicator(
              onRefresh: () async {
                await _muatStatus();
                if (_status?.aktif == true && _status?.libur == null) {
                  await _siapkanLokasi();
                }
              },
              child: ListView(
                padding: const EdgeInsets.fromLTRB(18, 16, 18, 24),
                children: [
                  _kartuStatus(tema),
                  const SizedBox(height: 14),
                  if (_status?.aktif == true) ...[
                    if (_status?.libur == null) ...[
                      _kartuLokasi(tema),
                      const SizedBox(height: 18),
                    ],
                    _tombolAbsen(tema),
                    const SizedBox(height: 12),
                    Text(
                      _status?.libur != null
                          ? 'Hari ini hari libur, sehingga absen tidak '
                              'dilakukan. Tombol aktif lagi pada hari '
                              'kerja berikutnya.'
                          : 'Absen hanya diterima bila Anda berada dalam '
                      'radius sekolah. Pemeriksaan akhir dilakukan '
                      'server — bila di luar radius, tombol tetap dapat '
                      'ditekan dan server akan menolak dengan keterangan '
                      'jarak Anda.',
                      style: tema.textTheme.bodySmall?.copyWith(
                        color: tema.colorScheme.onSurfaceVariant,
                        height: 1.45,
                      ),
                    ),
                  ],
                ],
              ),
            ),
    );
  }

  Widget _lencana(String teks, Color latar, Color warnaTeks) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(
        color: latar,
        borderRadius: BorderRadius.circular(99),
      ),
      child: Text(
        teks,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w800,
          color: warnaTeks,
        ),
      ),
    );
  }

  Widget _kartuStatus(ThemeData tema) {
    final status = _status;
    final hariIni = status?.hariIni;
    final tanggal = hariIni?.tanggal != null
        ? formatTanggalDariApi(hariIni!.tanggal)
        : formatTanggalPanjang(DateTime.now());

    final IconData ikon;
    final String judul;
    final String keterangan;
    if (status == null || !status.aktif) {
      ikon = Icons.event_busy_outlined;
      judul = 'Absensi belum diaktifkan';
      keterangan =
          'Sekolah belum mengatur titik lokasi dan radius absensi, '
          'atau absensi guru sedang dinonaktifkan. Hubungi operator '
          'sekolah bila seharusnya sudah aktif.';
    } else if (status.libur != null) {
      ikon = Icons.event_busy_outlined;
      judul = 'Hari ini libur';
      keterangan = status.libur!.pesan ??
          'Hari ini hari libur (${status.libur!.nama ?? 'libur sekolah'}), '
              'sehingga absen guru tidak dilakukan.';
      if (hariIni?.sudahMasuk == true) {
        keterangan +=
            ' Catatan absen masuk pukul ${hariIni!.jamMasuk} tetap tersimpan.';
      }
    } else if (hariIni?.sudahPulang == true) {
      ikon = Icons.task_alt;
      judul = 'Sudah absen pulang pukul ${hariIni!.jamPulang}';
      keterangan = 'Absen hari ini selesai. Terima kasih.';
    } else if (hariIni?.sudahMasuk == true) {
      ikon = Icons.login;
      judul = 'Sudah absen masuk pukul ${hariIni!.jamMasuk}';
      keterangan = 'Jangan lupa absen pulang sebelum meninggalkan sekolah.';
    } else {
      ikon = Icons.how_to_reg_outlined;
      judul = 'Belum absen masuk hari ini';
      keterangan = 'Tekan Absen Masuk saat Anda sudah berada di sekolah.';
    }

    return KartuModern(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: tema.colorScheme.primaryContainer,
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(
                  ikon,
                  size: 24,
                  color: tema.colorScheme.onPrimaryContainer,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tanggal,
                      style: tema.textTheme.bodySmall?.copyWith(
                        color: tema.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    Text(
                      judul,
                      style: tema.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                        height: 1.3,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      keterangan,
                      style: tema.textTheme.bodySmall?.copyWith(
                        color: tema.colorScheme.onSurfaceVariant,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
              if (hariIni?.labelStatus != null)
                _lencana(
                  hariIni!.labelStatus!.toUpperCase(),
                  hariIni.status == 'terlambat'
                      ? tema.colorScheme.errorContainer
                      : Colors.green.shade50,
                  hariIni.status == 'terlambat'
                      ? tema.colorScheme.onErrorContainer
                      : Colors.green.shade800,
                ),
            ],
          ),
          if (status?.aktif == true && hariIni != null) ...[
            const SizedBox(height: 14),
            const Divider(height: 1),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _kolomJam(
                    tema,
                    label: 'Masuk',
                    jam: hariIni.jamMasuk,
                    jarak: hariIni.jarakMasukMeter,
                  ),
                ),
                Expanded(
                  child: _kolomJam(
                    tema,
                    label: 'Pulang',
                    jam: hariIni.jamPulang,
                    jarak: hariIni.jarakPulangMeter,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _kolomJam(
    ThemeData tema, {
    required String label,
    required String? jam,
    required double? jarak,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: tema.textTheme.bodySmall?.copyWith(
            color: tema.colorScheme.onSurfaceVariant,
          ),
        ),
        Text(
          jam ?? '—',
          style: tema.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w800,
          ),
        ),
        if (jarak != null)
          Text(
            'tercatat ${formatJarakMeter(jarak)} dari sekolah',
            style: tema.textTheme.bodySmall?.copyWith(
              color: tema.colorScheme.onSurfaceVariant,
            ),
          ),
      ],
    );
  }

  Widget _kartuLokasi(ThemeData tema) {
    final sekolah = _status?.sekolah;
    return KartuModern(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(9),
                decoration: BoxDecoration(
                  color: Colors.teal.shade50,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  Icons.school_outlined,
                  size: 21,
                  color: Colors.teal.shade700,
                ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      sekolah?.nama ?? 'Sekolah',
                      style: tema.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      [
                        if (sekolah?.radiusMeter != null)
                          'Radius absen ${sekolah!.radiusMeter} m',
                        if (sekolah?.jamMasuk != null)
                          'Masuk ${sekolah!.jamMasuk}',
                        if (sekolah?.jamPulang != null)
                          'Pulang ${sekolah!.jamPulang}',
                      ].join(' • '),
                      style: tema.textTheme.bodySmall?.copyWith(
                        color: tema.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                icon: _memperbaruiLokasi
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2.2),
                      )
                    : const Icon(Icons.refresh),
                tooltip: 'Perbarui lokasi',
                onPressed: _memperbaruiLokasi
                    ? null
                    : () async {
                        await _siapkanLokasi();
                      },
              ),
            ],
          ),
          const SizedBox(height: 12),
          _isiLokasi(tema),
        ],
      ),
    );
  }

  Widget _isiLokasi(ThemeData tema) {
    switch (_keadaanLokasi) {
      case _KeadaanLokasi.memeriksa:
        return const Row(
          children: [
            SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2.2),
            ),
            SizedBox(width: 10),
            Text('Memeriksa lokasi…'),
          ],
        );
      case _KeadaanLokasi.layananMati:
        return _pesanLokasi(
          tema,
          ikon: Icons.location_off_outlined,
          teks:
              'Layanan lokasi (GPS) perangkat mati. Aktifkan GPS '
              'agar jarak Anda ke sekolah dapat diperiksa.',
          labelTombol: 'Buka Pengaturan Lokasi',
          onTombol: () => Geolocator.openLocationSettings(),
        );
      case _KeadaanLokasi.izinDitolak:
        return _pesanLokasi(
          tema,
          ikon: Icons.location_disabled_outlined,
          teks:
              'Izin lokasi belum diberikan. Aplikasi memerlukan '
              'lokasi Anda saat absen untuk memeriksa jarak ke sekolah.',
          labelTombol: 'Izinkan Lokasi',
          onTombol: _siapkanLokasi,
        );
      case _KeadaanLokasi.izinDitolakSelamanya:
        return _pesanLokasi(
          tema,
          ikon: Icons.location_disabled_outlined,
          teks:
              'Izin lokasi ditolak permanen untuk aplikasi ini. '
              'Izinkan lokasi lewat Pengaturan aplikasi, lalu kembali '
              'ke layar ini.',
          labelTombol: 'Buka Pengaturan Aplikasi',
          onTombol: () => Geolocator.openAppSettings(),
        );
      case _KeadaanLokasi.galat:
        return _pesanLokasi(
          tema,
          ikon: Icons.gps_off_outlined,
          teks:
              'Lokasi belum didapat. Pastikan GPS aktif, pindah ke '
              'tempat terbuka atau dekat jendela, tunggu beberapa '
              'detik agar GPS mengunci posisi, lalu tekan Coba Lagi.',
          labelTombol: _memperbaruiLokasi ? 'Mencari Posisi…' : 'Coba Lagi',
          onTombol: () {
            if (_memperbaruiLokasi) return;
            setState(() => _keadaanLokasi = _KeadaanLokasi.memeriksa);
            _siapkanLokasi();
          },
        );
      case _KeadaanLokasi.siap:
        break;
    }

    final posisi = _posisi;
    if (posisi == null) {
      return const Row(
        children: [
          SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2.2),
          ),
          SizedBox(width: 10),
          Expanded(child: Text('Mencari posisi GPS…')),
        ],
      );
    }

    final jarak = _jarakMeter;
    final dalam = _dalamRadius;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Jarak saya ke sekolah',
                    style: tema.textTheme.bodySmall?.copyWith(
                      color: tema.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  Text(
                    jarak == null ? '—' : formatJarakMeter(jarak),
                    style: tema.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    'Ketelitian GPS ±${posisi.accuracy.round()} m',
                    style: tema.textTheme.bodySmall?.copyWith(
                      color: tema.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  if (_posisiDariTerakhir)
                    Text(
                      'Dari posisi terakhir '
                      '${DateTime.now().difference(posisi.timestamp).inMinutes} '
                      'menit lalu — ketuk perbarui untuk bacaan segar.',
                      style: tema.textTheme.bodySmall?.copyWith(
                        color: tema.colorScheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
            if (dalam != null)
              _lencana(
                dalam ? 'DI DALAM RADIUS' : 'DI LUAR RADIUS',
                dalam ? Colors.green.shade50 : tema.colorScheme.errorContainer,
                dalam
                    ? Colors.green.shade800
                    : tema.colorScheme.onErrorContainer,
              ),
          ],
        ),
        if (posisi.isMocked) ...[
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.warning_amber_outlined,
                size: 19,
                color: tema.colorScheme.error,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Lokasi terdeteksi palsu (fake GPS). Server akan '
                  'menolak absen dari lokasi palsu — matikan aplikasi '
                  'fake GPS dan gunakan GPS asli.',
                  style: tema.textTheme.bodySmall?.copyWith(
                    color: tema.colorScheme.error,
                    height: 1.4,
                  ),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _pesanLokasi(
    ThemeData tema, {
    required IconData ikon,
    required String teks,
    required String labelTombol,
    required VoidCallback onTombol,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(ikon, size: 21, color: tema.colorScheme.error),
            const SizedBox(width: 9),
            Expanded(
              child: Text(
                teks,
                style: tema.textTheme.bodyMedium?.copyWith(height: 1.45),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        FilledButton.tonal(onPressed: onTombol, child: Text(labelTombol)),
      ],
    );
  }

  Widget _tombolAbsen(ThemeData tema) {
    final hariIni = _status?.hariIni;
    final sudahMasuk = hariIni?.sudahMasuk ?? false;
    final sudahPulang = hariIni?.sudahPulang ?? false;
    // Di luar radius / lokasi belum siap tombol tetap aktif:
    // _kirim memeriksa ulang lokasi dan server yang menolak
    // dengan pesan jaraknya.
    final libur = _status?.libur != null;
    final bolehMasuk = !libur && !sudahMasuk && !_mengirim;
    final bolehPulang = !libur && sudahMasuk && !sudahPulang && !_mengirim;

    Widget isiTombol(String label, IconData ikon, bool berputar) {
      if (berputar) {
        return const SizedBox(
          width: 20,
          height: 20,
          child: CircularProgressIndicator(strokeWidth: 2.4),
        );
      }
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [Icon(ikon, size: 20), const SizedBox(width: 8), Text(label)],
      );
    }

    return Row(
      children: [
        Expanded(
          child: FilledButton(
            onPressed: bolehMasuk ? () => _kirim(pulang: false) : null,
            child: isiTombol(
              'Absen Masuk',
              Icons.login,
              _mengirim && !_mengirimPulang,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: FilledButton.tonal(
            onPressed: bolehPulang ? () => _kirim(pulang: true) : null,
            child: isiTombol(
              'Absen Pulang',
              Icons.logout,
              _mengirim && _mengirimPulang,
            ),
          ),
        ),
      ],
    );
  }
}
