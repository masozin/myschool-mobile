import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';

import '../konfigurasi.dart';
import '../model/pengguna.dart';
import 'api_client.dart';
import 'notifikasi.dart';

/// Keadaan sesi aplikasi: token Sanctum, alamat server, dan
/// profil pengguna. Disimpan aman di perangkat agar guru tidak
/// perlu masuk berulang kali.
class Sesi extends ChangeNotifier {
  static const _kunciToken = 'token_api';
  static const _kunciServer = 'alamat_server';
  static const _kunciKunciAktif = 'kunci_aplikasi_aktif';
  static const _kunciJeda = 'kunci_aplikasi_jeda_menit';

  final _penyimpanan = const FlutterSecureStorage();
  final _autentikasiLokal = LocalAuthentication();

  Pengguna? pengguna;
  String? _token;
  String alamatServer = kAlamatServerBawaan;

  /// True selama pemulihan sesi awal berjalan (layar pemuat).
  bool memeriksa = true;

  bool get sudahMasuk => pengguna != null;

  // ── Kunci aplikasi (sidik jari/wajah/PIN perangkat) ───────
  // Pemeriksaan sepenuhnya di perangkat (local_auth); data
  // biometrik tidak pernah dikirim ke server. Login pertama
  // tetap email/NIP + kata sandi; kunci hanya menjaga sesi
  // yang sudah masuk.

  /// Saklar kunci aplikasi aktif (tersimpan di perangkat).
  bool kunciAktif = false;

  /// Jeda kunci: 0 = setiap aplikasi dibuka/dilanjutkan,
  /// 5 = sesudah 5 menit di latar belakang (bawaan).
  int jedaKunciMenit = 5;

  /// True bila aplikasi sedang terkunci (isi tidak ditampilkan).
  bool terkunci = false;

  /// True sesudah login baru bila kunci belum aktif — Beranda
  /// menawarkan mengaktifkannya sekali, tidak memaksa.
  bool tawaranKunci = false;

  DateTime? _keLatarPada;
  DateTime? _terakhirDibukaPada;
  bool _sedangAutentikasi = false;

  /// Hasil tiga pemeriksaan local_auth, masing-masing dijaga
  /// sendiri agar satu yang gagal tidak menelan yang lain:
  /// isDeviceSupported (ada autentikasi perangkat apa pun),
  /// canCheckBiometrics (perangkat keras biometrik ada), dan
  /// getAvailableBiometrics (biometrik yang terdaftar).
  /// Nilai null = pemeriksaan itu sendiri galat/tidak menjawab.
  Future<({bool? perangkat, bool? perangkatKeras, bool? terdaftar})>
      _periksaDukunganKunci() async {
    bool? perangkat;
    bool? perangkatKeras;
    bool? terdaftar;
    try {
      perangkat = await _autentikasiLokal.isDeviceSupported();
    } catch (_) {}
    try {
      perangkatKeras = await _autentikasiLokal.canCheckBiometrics;
    } catch (_) {}
    try {
      terdaftar =
          (await _autentikasiLokal.getAvailableBiometrics()).isNotEmpty;
    } catch (_) {}
    return (
      perangkat: perangkat,
      perangkatKeras: perangkatKeras,
      terdaftar: terdaftar,
    );
  }

  /// Perangkat mungkin bisa memakai kunci aplikasi. Cukup satu
  /// pemeriksaan berkata ya — kejadian 2026-12-13 HP berpola +
  /// sidik jari dinyatakan tidak mendukung karena hanya
  /// isDeviceSupported yang dipercaya. Bukti sebenarnya adalah
  /// autentikasi saat mengaktifkan, bukan pemeriksaan ini.
  Future<bool> perangkatMendukungKunci() async {
    final hasil = await _periksaDukunganKunci();
    return hasil.perangkat == true ||
        hasil.perangkatKeras == true ||
        hasil.terdaftar == true;
  }

  /// True hanya bila ketiga pemeriksaan menjawab dan semuanya
  /// berkata tidak ada kredensial/biometrik. Satu boolean yang
  /// meragukan (atau pemeriksaan yang galat) tidak cukup untuk
  /// menyatakan perangkat tidak bisa memakai kunci.
  Future<bool> kunciTerbuktiTidakTersedia() async {
    final hasil = await _periksaDukunganKunci();
    return hasil.perangkat == false &&
        hasil.perangkatKeras == false &&
        hasil.terdaftar == false;
  }

  /// Minta autentikasi perangkat. Mengembalikan null bila
  /// berhasil, atau pesan galat yang terbaca bila gagal/batal.
  /// biometricOnly false: PIN/pola kunci layar jadi cadangan.
  Future<String?> _autentikasi(String alasan) async {
    if (_sedangAutentikasi) return 'Autentikasi sedang berjalan.';
    _sedangAutentikasi = true;
    try {
      final berhasil = await _autentikasiLokal.authenticate(
        localizedReason: alasan,
        biometricOnly: false,
        persistAcrossBackgrounding: true,
      );
      return berhasil ? null : 'Autentikasi dibatalkan.';
    } on LocalAuthException catch (e) {
      // Semua kode local_auth 3.x dipetakan (daftar terverifikasi
      // dokumentasi pub.dev local_auth_platform_interface 1.1.0);
      // kode + keterangan asli selalu ikut agar kegagalan bisa
      // dilaporkan apa adanya, bukan tertelan pesan umum.
      final String pesan = switch (e.code) {
        LocalAuthExceptionCode.authInProgress =>
          'Autentikasi lain masih berjalan. Tunggu sebentar, lalu coba lagi.',
        LocalAuthExceptionCode.uiUnavailable =>
          'Prompt sidik jari/PIN tidak dapat ditampilkan. Pastikan '
              'aplikasi terpasang ulang penuh (bukan hot restart), '
              'lalu coba lagi.',
        LocalAuthExceptionCode.userCanceled =>
          'Autentikasi dibatalkan.',
        LocalAuthExceptionCode.timeout =>
          'Autentikasi kehabisan waktu. Coba lagi.',
        LocalAuthExceptionCode.systemCanceled =>
          'Autentikasi dibatalkan sistem (aplikasi berpindah latar). '
              'Coba lagi.',
        LocalAuthExceptionCode.noCredentialsSet =>
          'Perangkat belum punya PIN/pola kunci layar maupun '
              'sidik jari/wajah terdaftar. Atur dulu di Pengaturan HP.',
        LocalAuthExceptionCode.noBiometricsEnrolled =>
          'Sidik jari/wajah belum terdaftar di HP ini. Daftarkan '
              'dulu di Pengaturan HP, atau pastikan PIN/pola aktif.',
        LocalAuthExceptionCode.noBiometricHardware =>
          'Perangkat tidak punya perangkat keras sidik jari/wajah; '
              'PIN/pola kunci layar tetap bisa dipakai bila terpasang.',
        LocalAuthExceptionCode.biometricHardwareTemporarilyUnavailable =>
          'Sidik jari/wajah sedang tidak tersedia (mungkin dipakai '
              'aplikasi lain). Tunggu sebentar, lalu coba lagi.',
        LocalAuthExceptionCode.temporaryLockout =>
          'Terlalu banyak percobaan gagal. Tunggu sebentar, '
              'lalu coba lagi dengan PIN/pola perangkat.',
        LocalAuthExceptionCode.biometricLockout =>
          'Sidik jari/wajah terkunci sampai PIN/pola perangkat '
              'berhasil dipakai. Coba lagi dan pilih PIN/pola.',
        LocalAuthExceptionCode.userRequestedFallback =>
          'Anda memilih cara cadangan. Coba lagi dan gunakan '
              'PIN/pola perangkat.',
        LocalAuthExceptionCode.deviceError =>
          'Autentikasi gagal karena galat perangkat.',
        LocalAuthExceptionCode.unknownError =>
          'Autentikasi gagal karena sebab yang tidak dikenal.',
        // Enum ini tidak tertutup: kode masa depan jatuh ke sini.
        _ => 'Autentikasi gagal.',
      };
      final rincian = <String>[
        e.code.name,
        if (e.description != null && e.description!.isNotEmpty)
          e.description!,
        if (e.details != null) '${e.details}',
      ].join(': ');
      return '$pesan\n\nRincian untuk dilaporkan: $rincian';
    } on MissingPluginException catch (e) {
      // Plugin native local_auth baru ditambahkan: hot restart
      // tidak mendaftarkannya, aplikasi wajib dipasang ulang.
      return 'Komponen sidik jari belum terdaftar di aplikasi yang '
          'terpasang. Pasang ulang aplikasi secara penuh (bukan '
          'hot restart), lalu coba lagi.\n\n'
          'Rincian untuk dilaporkan: MissingPluginException: ${e.message}';
    } on PlatformException catch (e) {
      return 'Autentikasi gagal di perangkat ini.\n\n'
          'Rincian untuk dilaporkan: ${e.code}: ${e.message}';
    } catch (e) {
      return 'Autentikasi gagal di perangkat ini.\n\n'
          'Rincian untuk dilaporkan: ${e.runtimeType}: $e';
    } finally {
      _sedangAutentikasi = false;
    }
  }

  /// Buka kunci aplikasi. Null = terbuka, selain itu pesan galat.
  Future<String?> bukaKunci() async {
    final galat = await _autentikasi(
      'Buka kunci MySchool dengan sidik jari, wajah, atau PIN/pola perangkat',
    );
    if (galat == null) {
      terkunci = false;
      _keLatarPada = null;
      _terakhirDibukaPada = DateTime.now();
      notifyListeners();
    }
    return galat;
  }

  /// Aktifkan/nonaktifkan kunci. Mengubahnya wajib autentikasi
  /// perangkat dulu agar orang lain tidak mengubah pengaturan.
  /// Null = tersimpan, selain itu pesan galat.
  Future<String?> aturKunciAktif(bool aktif) async {
    // Tanpa gerbang pemeriksaan dukungan: autentikasi perangkat
    // di bawah ini bukti sebenarnya. Prompt berhasil = kunci
    // aktif; perangkat sungguh tanpa kredensial menjawab galat
    // noCredentialsSet/noBiometricsEnrolled yang pesannya jelas.
    final galat = await _autentikasi(
      aktif
          ? 'Konfirmasi untuk mengaktifkan kunci aplikasi MySchool'
          : 'Konfirmasi untuk menonaktifkan kunci aplikasi MySchool',
    );
    if (galat != null) return galat;
    kunciAktif = aktif;
    terkunci = false;
    tawaranKunci = false;
    _terakhirDibukaPada = DateTime.now();
    await _penyimpanan.write(
      key: _kunciKunciAktif,
      value: aktif ? '1' : '0',
    );
    notifyListeners();
    return null;
  }

  /// Ubah jeda kunci (0 atau 5 menit), tersimpan di perangkat.
  Future<void> aturJedaKunci(int menit) async {
    jedaKunciMenit = menit;
    await _penyimpanan.write(key: _kunciJeda, value: '$menit');
    notifyListeners();
  }

  /// Aplikasi masuk latar belakang: catat waktunya.
  void aplikasiKeLatar() {
    if (_sedangAutentikasi) return;
    _keLatarPada = DateTime.now();
  }

  /// Aplikasi kembali ke depan: kunci bila jeda terlampaui.
  void aplikasiKembali() {
    if (!kunciAktif || !sudahMasuk || terkunci || _sedangAutentikasi) {
      return;
    }
    // Prompt biometrik sendiri bisa memicu latar sesaat; jangan
    // langsung mengunci lagi sesudah baru dibuka.
    final dibuka = _terakhirDibukaPada;
    if (dibuka != null &&
        DateTime.now().difference(dibuka) < const Duration(seconds: 10)) {
      _keLatarPada = null;
      return;
    }
    final sejak = _keLatarPada;
    _keLatarPada = null;
    if (sejak == null) return;
    final berlalu = DateTime.now().difference(sejak);
    if (berlalu >= Duration(minutes: jedaKunciMenit)) {
      terkunci = true;
      notifyListeners();
    }
  }

  /// Tandai tawaran kunci sesudah login sudah ditampilkan.
  void tawaranKunciSelesai() {
    tawaranKunci = false;
  }

  ApiClient get api => ApiClient(
        alamatServer: alamatServer,
        token: _token,
        onTidakSah: _tokenDitolak,
      );

  /// Pulihkan sesi tersimpan saat aplikasi dibuka.
  Future<void> pulihkan() async {
    try {
      alamatServer =
          await _penyimpanan.read(key: _kunciServer) ?? kAlamatServerBawaan;
      kunciAktif = await _penyimpanan.read(key: _kunciKunciAktif) == '1';
      jedaKunciMenit =
          int.tryParse(await _penyimpanan.read(key: _kunciJeda) ?? '') ?? 5;
      _token = await _penyimpanan.read(key: _kunciToken);

      if (_token != null) {
        final data = await api.getJson('/saya');
        pengguna = Pengguna.fromJson(data['pengguna'] as Map<String, dynamic>);
        // Sesi pulih + kunci aktif: aplikasi mulai terkunci.
        terkunci = kunciAktif;
      }
    } catch (_) {
      _token = null;
      pengguna = null;
    } finally {
      memeriksa = false;
      notifyListeners();
    }
  }

  /// Masuk dengan email + kata sandi akun web.
  Future<void> masuk({
    required String email,
    required String kataSandi,
    required String alamat,
  }) async {
    alamatServer = alamat.trim().replaceAll(RegExp(r'/+$'), '');
    final klien = ApiClient(alamatServer: alamatServer);
    final data = await klien.postJson('/login', {
      'email': email.trim(),
      'password': kataSandi,
      'nama_perangkat': 'Aplikasi MySchool (Android)',
    });

    _token = data['token'] as String;
    pengguna = Pengguna.fromJson(data['pengguna'] as Map<String, dynamic>);

    await _penyimpanan.write(key: _kunciToken, value: _token);
    await _penyimpanan.write(key: _kunciServer, value: alamatServer);
    terkunci = false;
    _terakhirDibukaPada = DateTime.now();
    // Tawarkan kunci sekali sesudah login bila belum aktif.
    tawaranKunci = !kunciAktif;
    notifyListeners();
  }

  /// Keluar: cabut token di server (bila sempat) lalu bersihkan perangkat.
  Future<void> keluar() async {
    try {
      if (_token != null) await api.postJson('/logout', {});
    } catch (_) {
      // Abaikan — token tetap dibersihkan dari perangkat.
    }
    await _bersihkan();
  }

  void _tokenDitolak() {
    if (pengguna == null && _token == null) return;
    _bersihkan();
  }

  Future<void> _bersihkan() async {
    // Keluar = logout penuh: kunci aplikasi ikut dimatikan agar
    // pengguna berikutnya tidak terkunci sesi orang lain.
    kunciAktif = false;
    terkunci = false;
    tawaranKunci = false;
    // Pengingat milik pengguna yang keluar tidak boleh
    // berbunyi untuk pengguna berikutnya di HP yang sama.
    Notifikasi.batalkanSemua();
    _keLatarPada = null;
    await _penyimpanan.delete(key: _kunciKunciAktif);
    _token = null;
    pengguna = null;
    await _penyimpanan.delete(key: _kunciToken);
    notifyListeners();
  }
}
