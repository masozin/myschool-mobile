import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import 'api_client.dart';

/// Saklar pengingat per jenis, tersimpan di perangkat.
/// Bawaan semuanya aktif.
class PengaturanNotifikasi {
  const PengaturanNotifikasi({
    this.jadwal = true,
    this.ulangTahun = true,
    this.kegiatan = true,
  });

  final bool jadwal;
  final bool ulangTahun;
  final bool kegiatan;

  bool get adaYangAktif => jadwal || ulangTahun || kegiatan;

  PengaturanNotifikasi salin({
    bool? jadwal,
    bool? ulangTahun,
    bool? kegiatan,
  }) => PengaturanNotifikasi(
    jadwal: jadwal ?? this.jadwal,
    ulangTahun: ulangTahun ?? this.ulangTahun,
    kegiatan: kegiatan ?? this.kegiatan,
  );
}

/// Notifikasi lokal (bukan push): aplikasi menjadwalkan
/// pengingat di HP guru sendiri dari data GET /api/pengingat
/// (14 hari ke depan). Tiga jenis:
/// - jadwal pelajaran: 15 menit sebelum jam mulai;
/// - ulang tahun: pagi hari (06.30), ucapan untuk diri
///   sendiri dan kabar rekan yang berulang tahun;
/// - kegiatan kalender pendidikan: sehari sebelumnya sore
///   (16.00) dan pagi harinya (06.00).
///
/// Penjadwalan ulang dilakukan tiap Beranda dimuat: ambil
/// data terbaru dulu, baru batalkan pengingat lama dan pasang
/// yang baru — gagal ambil (offline) tidak menghapus
/// pengingat yang sudah terpasang. Tanpa izin alarm tepat,
/// pengingat tetap dipasang dengan mode tidak tepat
/// (inexactAllowWhileIdle), tidak gagal total.
/// Pemasang satu pengingat terjadwal.
typedef PasangPengingat =
    Future<void> Function(
      String kunci,
      String saluran,
      String judul,
      String isi,
      DateTime waktu,
      String tujuan,
    );

class Notifikasi {
  Notifikasi._();

  static final _plugin = FlutterLocalNotificationsPlugin();
  static const _penyimpanan = FlutterSecureStorage();

  static const _kunciJadwal = 'notif_jadwal';
  static const _kunciUltah = 'notif_ulang_tahun';
  static const _kunciKegiatan = 'notif_kegiatan';
  static const _kunciIzinDitanya = 'notif_izin_ditanya';

  static bool _siap = false;
  static bool _sedangMenjadwalkan = false;

  /// Tujuan ketukan notifikasi: 'jadwal' atau 'beranda'.
  /// Rangka utama memasang penangan ini; ketukan sebelum
  /// rangka siap disimpan di [tujuanTertunda].
  static void Function(String tujuan)? onKetuk;
  static String? tujuanTertunda;

  static void _tanganiKetuk(NotificationResponse respons) {
    final tujuan = respons.payload ?? 'beranda';
    final penangan = onKetuk;
    if (penangan != null) {
      penangan(tujuan);
    } else {
      tujuanTertunda = tujuan;
    }
  }

  /// Inisialisasi plugin + zona waktu. Aman dipanggil
  /// berulang; kegagalan (mis. plugin belum terdaftar karena
  /// hot restart) tidak boleh menjatuhkan aplikasi.
  static Future<void> siapkan() async {
    if (_siap) return;
    try {
      tzdata.initializeTimeZones();
      // Zona Indonesia dari selisih UTC perangkat; di luar itu
      // TZDateTime.from tetap menjaga instannya benar.
      final selisih = DateTime.now().timeZoneOffset.inHours;
      final namaZona = switch (selisih) {
        7 => 'Asia/Jakarta',
        8 => 'Asia/Makassar',
        9 => 'Asia/Jayapura',
        _ => null,
      };
      if (namaZona != null) {
        tz.setLocalLocation(tz.getLocation(namaZona));
      }
      await _plugin.initialize(
        const InitializationSettings(
          android: AndroidInitializationSettings('@mipmap/ic_launcher'),
          iOS: DarwinInitializationSettings(
            requestAlertPermission: false,
            requestBadgePermission: false,
            requestSoundPermission: false,
          ),
        ),
        onDidReceiveNotificationResponse: _tanganiKetuk,
      );
      _siap = true;
    } catch (e) {
      debugPrint('Notifikasi lokal tidak siap: $e');
    }
  }

  /// Tujuan bila aplikasi dibuka dari ketukan notifikasi.
  static Future<String?> tujuanDariPeluncuran() async {
    await siapkan();
    try {
      final rincian = await _plugin.getNotificationAppLaunchDetails();
      if (rincian?.didNotificationLaunchApp ?? false) {
        return rincian!.notificationResponse?.payload ?? 'beranda';
      }
    } catch (_) {
      // Abaikan — aplikasi tetap terbuka di Beranda.
    }
    return null;
  }

  // ── Pengaturan ────────────────────────────────────────────

  static Future<PengaturanNotifikasi> pengaturan() async {
    Future<bool> baca(String kunci) async =>
        await _penyimpanan.read(key: kunci) != '0';
    return PengaturanNotifikasi(
      jadwal: await baca(_kunciJadwal),
      ulangTahun: await baca(_kunciUltah),
      kegiatan: await baca(_kunciKegiatan),
    );
  }

  static Future<void> simpanPengaturan(PengaturanNotifikasi p) async {
    await _penyimpanan.write(key: _kunciJadwal, value: p.jadwal ? '1' : '0');
    await _penyimpanan.write(
      key: _kunciUltah,
      value: p.ulangTahun ? '1' : '0',
    );
    await _penyimpanan.write(
      key: _kunciKegiatan,
      value: p.kegiatan ? '1' : '0',
    );
  }

  static Future<bool> izinSudahDitanya() async =>
      await _penyimpanan.read(key: _kunciIzinDitanya) == '1';

  static Future<void> tandaiIzinDitanya() =>
      _penyimpanan.write(key: _kunciIzinDitanya, value: '1');

  // ── Izin ──────────────────────────────────────────────────

  static AndroidFlutterLocalNotificationsPlugin? get _android => _plugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();

  /// True bila notifikasi boleh tampil (Android 13+ butuh
  /// izin; Android lama/iOS mengikuti pengaturan sistem).
  static Future<bool> izinDiberikan() async {
    await siapkan();
    try {
      return await _android?.areNotificationsEnabled() ?? true;
    } catch (_) {
      return false;
    }
  }

  /// Minta izin notifikasi (Android 13+ / iOS). Penjelasan
  /// ke guru ditampilkan pemanggil sebelum ini.
  static Future<bool> mintaIzin() async {
    await siapkan();
    try {
      final android = await _android?.requestNotificationsPermission();
      final ios = await _plugin
          .resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin
          >()
          ?.requestPermissions(alert: true, badge: true, sound: true);
      return android ?? ios ?? true;
    } catch (_) {
      return false;
    }
  }

  /// True bila alarm tepat boleh dijadwalkan. False bukan
  /// kegagalan: pengingat dipasang mode tidak tepat.
  static Future<bool> alarmTepatBisa() async {
    await siapkan();
    try {
      return await _android?.canScheduleExactNotifications() ?? true;
    } catch (_) {
      return false;
    }
  }

  /// Buka halaman pengaturan alarm tepat Android.
  static Future<void> mintaAlarmTepat() async {
    await siapkan();
    try {
      await _android?.requestExactAlarmsPermission();
    } catch (_) {
      // Abaikan — mode tidak tepat tetap jalan.
    }
  }

  // ── Penjadwalan ───────────────────────────────────────────

  static int _idDari(String kunci) {
    final id = kunci.hashCode & 0x7fffffff;
    return id == 0 ? 1 : id;
  }

  static NotificationDetails _rincian(String saluran) {
    final (nama, keterangan, penting) = switch (saluran) {
      'jadwal' => (
        'Pengingat Jadwal Pelajaran',
        'Pengingat 15 menit sebelum jam pelajaran Anda',
        Importance.high,
      ),
      'ulang_tahun' => (
        'Ulang Tahun',
        'Ucapan dan kabar ulang tahun di sekolah',
        Importance.defaultImportance,
      ),
      _ => (
        'Kegiatan Sekolah',
        'Pengingat kegiatan kalender pendidikan',
        Importance.defaultImportance,
      ),
    };
    return NotificationDetails(
      android: AndroidNotificationDetails(
        'myschool_$saluran',
        nama,
        channelDescription: keterangan,
        importance: penting,
        priority: penting == Importance.high
            ? Priority.high
            : Priority.defaultPriority,
      ),
      iOS: const DarwinNotificationDetails(),
    );
  }

  /// Batalkan semua pengingat terjadwal (mis. saat keluar).
  static Future<void> batalkanSemua() async {
    await siapkan();
    try {
      await _plugin.cancelAll();
    } catch (_) {
      // Abaikan.
    }
  }

  /// Ambil data pengingat terbaru lalu pasang ulang seluruh
  /// pengingat. Kegagalan apa pun ditelan: pengingat lama
  /// tetap terpasang dan aplikasi tidak terganggu.
  static Future<void> jadwalkanUlang(ApiClient api) async {
    if (_sedangMenjadwalkan) return;
    _sedangMenjadwalkan = true;
    try {
      await siapkan();
      if (!_siap) return;
      final atur = await pengaturan();
      final data = await api.getJson('/pengingat');
      final daftarHari = (data['hari'] as List<dynamic>? ?? [])
          .whereType<Map<String, dynamic>>()
          .toList();

      final tepat = await alarmTepatBisa();
      final mode = tepat
          ? AndroidScheduleMode.exactAllowWhileIdle
          : AndroidScheduleMode.inexactAllowWhileIdle;
      final sekarang = DateTime.now();

      // Data baru sudah di tangan: pengingat lama boleh
      // dibatalkan dan diganti, tanpa duplikat.
      await _plugin.cancelAll();
      if (!atur.adaYangAktif) return;

      Future<void> pasang(
        String kunci,
        String saluran,
        String judul,
        String isi,
        DateTime waktu,
        String tujuan,
      ) async {
        if (!waktu.isAfter(sekarang)) return;
        await _plugin.zonedSchedule(
          _idDari(kunci),
          judul,
          isi,
          tz.TZDateTime.from(waktu, tz.local),
          _rincian(saluran),
          androidScheduleMode: mode,
          payload: tujuan,
        );
      }

      for (final hari in daftarHari) {
        final tanggal = DateTime.tryParse(hari['tanggal'] as String? ?? '');
        if (tanggal == null) continue;
        final tgl = hari['tanggal'] as String;

        if (atur.jadwal) {
          await _jadwalkanJadwal(hari, tanggal, tgl, pasang);
        }
        if (atur.ulangTahun) {
          await _jadwalkanUltah(hari, tanggal, tgl, sekarang, pasang);
        }
        if (atur.kegiatan) {
          await _jadwalkanKegiatan(hari, tanggal, tgl, sekarang, pasang);
        }
      }
    } catch (e) {
      debugPrint('Penjadwalan pengingat gagal: $e');
    } finally {
      _sedangMenjadwalkan = false;
    }
  }

  /// Pengingat 15 menit sebelum tiap rentang mengajar.
  /// Blok berurutan di rombel + mapel yang sama digabung
  /// jadi satu rentang agar tidak berbunyi tiap jam.
  static Future<void> _jadwalkanJadwal(
    Map<String, dynamic> hari,
    DateTime tanggal,
    String tgl,
    PasangPengingat pasang,
  ) async {
    final blok = (hari['jadwal'] as List<dynamic>? ?? [])
        .whereType<Map<String, dynamic>>()
        .where((b) => b['jenis'] == 'pelajaran')
        .toList();

    final rentang = <Map<String, dynamic>>[];
    for (final b in blok) {
      final akhir = rentang.isEmpty ? null : rentang.last;
      if (akhir != null &&
          akhir['label'] == b['label'] &&
          akhir['sub'] == b['sub'] &&
          akhir['selesai'] == b['mulai']) {
        akhir['selesai'] = b['selesai'];
      } else {
        rentang.add(Map<String, dynamic>.from(b));
      }
    }

    for (final b in rentang) {
      final mulai = _jamPada(tanggal, b['mulai'] as String? ?? '');
      if (mulai == null) continue;
      final label = (b['label'] as String? ?? '').trim();
      final sub = (b['sub'] as String? ?? '').trim();
      await pasang(
        'jadwal|$tgl|${b['mulai']}|$label|$sub',
        'jadwal',
        sub.isEmpty
            ? 'Jadwal Anda 15 menit lagi'
            : '15 menit lagi: $sub',
        '${b['mulai']}–${b['selesai']}'
            '${label.isEmpty ? '' : ' di $label'}',
        mulai.subtract(const Duration(minutes: 15)),
        'jadwal',
      );
    }
  }

  /// Ucapan pagi hari: untuk diri sendiri memakai judul
  /// ucapan resmi server; rekan digabung satu notifikasi.
  static Future<void> _jadwalkanUltah(
    Map<String, dynamic> hari,
    DateTime tanggal,
    String tgl,
    DateTime sekarang,
    PasangPengingat pasang,
  ) async {
    final daftar = (hari['ulang_tahun'] as List<dynamic>? ?? [])
        .whereType<Map<String, dynamic>>()
        .toList();
    if (daftar.isEmpty) return;

    final waktu = await _waktuPagi(tanggal, 6, 30, sekarang, 'ultah|$tgl');
    if (waktu == null) return;

    for (final u in daftar.where((u) => u['saya'] == true)) {
      await pasang(
        'ultah-saya|$tgl',
        'ulang_tahun',
        u['ucapan_judul'] as String? ?? 'Selamat Ulang Tahun!',
        'Semoga panjang umur, sehat, dan berkah selalu. '
            'Ketuk untuk membuka Beranda.',
        waktu,
        'beranda',
      );
    }
    final rekan = daftar
        .where((u) => u['saya'] != true)
        .map((u) => (u['nama'] as String? ?? '').trim())
        .where((n) => n.isNotEmpty)
        .toList();
    if (rekan.isNotEmpty) {
      await pasang(
        'ultah-rekan|$tgl',
        'ulang_tahun',
        'Ulang tahun hari ini',
        '${rekan.join(', ')} berulang tahun hari ini. '
            'Jangan lupa mengucapkan selamat!',
        waktu,
        'beranda',
      );
    }
  }

  /// Kegiatan kalender pendidikan: pengingat sore sehari
  /// sebelumnya (16.00) dan pagi harinya (06.00).
  static Future<void> _jadwalkanKegiatan(
    Map<String, dynamic> hari,
    DateTime tanggal,
    String tgl,
    DateTime sekarang,
    PasangPengingat pasang,
  ) async {
    final daftar = (hari['kegiatan'] as List<dynamic>? ?? [])
        .whereType<Map<String, dynamic>>()
        .toList();
    for (final k in daftar) {
      final nama = (k['kegiatan'] as String? ?? '').trim();
      if (nama.isEmpty) continue;
      final libur = k['is_libur'] == true;
      final selesai = k['tanggal_selesai'] as String?;
      final rentang = (selesai != null && selesai != tgl)
          ? ' ($tgl s.d. $selesai)'
          : '';

      await pasang(
        'kegiatan-h1|$tgl|$nama',
        'kegiatan',
        libur ? 'Besok libur' : 'Kegiatan besok',
        '$nama$rentang',
        DateTime(tanggal.year, tanggal.month, tanggal.day - 1, 16),
        'beranda',
      );

      final pagi = await _waktuPagi(
        tanggal,
        6,
        0,
        sekarang,
        'kegiatan-pagi|$tgl|$nama',
      );
      if (pagi != null) {
        await pasang(
          'kegiatan-pagi|$tgl|$nama',
          'kegiatan',
          libur ? 'Hari ini libur' : 'Kegiatan hari ini',
          '$nama$rentang',
          pagi,
          'beranda',
        );
      }
    }
  }

  /// Waktu pagi pada [tanggal]. Bila hari ini dan jamnya
  /// baru saja lewat (sebelum 10.00) serta belum pernah
  /// diingatkan hari ini, jadwalkan sebentar lagi agar
  /// pemasangan pertama tetap terasa; penanda di penyimpanan
  /// mencegah pengulangan tiap aplikasi dibuka.
  static Future<DateTime?> _waktuPagi(
    DateTime tanggal,
    int jam,
    int menit,
    DateTime sekarang,
    String kunciPenanda,
  ) async {
    final waktu = DateTime(tanggal.year, tanggal.month, tanggal.day, jam, menit);
    if (waktu.isAfter(sekarang)) return waktu;
    final hariIni =
        tanggal.year == sekarang.year &&
        tanggal.month == sekarang.month &&
        tanggal.day == sekarang.day;
    if (!hariIni || sekarang.hour >= 10) return null;
    final penanda = 'notif_sudah_$kunciPenanda';
    if (await _penyimpanan.read(key: penanda) == '1') return null;
    await _penyimpanan.write(key: penanda, value: '1');
    return sekarang.add(const Duration(seconds: 20));
  }

  /// "07.00" / "07:00" pada [tanggal] menjadi DateTime.
  static DateTime? _jamPada(DateTime tanggal, String jam) {
    final bagian = jam.replaceAll(':', '.').split('.');
    if (bagian.length != 2) return null;
    final j = int.tryParse(bagian[0]);
    final m = int.tryParse(bagian[1]);
    if (j == null || m == null) return null;
    return DateTime(tanggal.year, tanggal.month, tanggal.day, j, m);
  }
}
