import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:open_filex/open_filex.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

/// Pembaruan aplikasi dari GitHub Releases repo publik
/// masozin/myschool-mobile (keputusan pemilik 2026-12-13).
/// Tanpa token: API rilis publik. Tag rilis berbentuk vX.Y.Z
/// dan harus sama dengan version di pubspec.yaml (tanpa nomor
/// build), mis. version 1.1.0+2 dirilis sebagai tag v1.1.0.
class RilisTerbaru {
  const RilisTerbaru({
    required this.versi,
    required this.catatan,
    required this.urlHalaman,
    required this.urlApk,
    required this.namaApk,
    required this.ukuranApk,
    required this.wajib,
  });

  /// Versi rilis tanpa huruf v, mis. 1.2.0.
  final String versi;
  final String catatan;
  final String urlHalaman;

  /// Null bila rilis tidak membawa aset .apk.
  final String? urlApk;
  final String? namaApk;
  final int ukuranApk;

  /// True bila catatan rilis memuat penanda [WAJIB]: aplikasi
  /// dikunci modal pembaruan sampai diperbarui.
  final bool wajib;
}

/// Galat pembaruan yang pesannya siap ditampilkan ke guru.
class GalatPembaruan implements Exception {
  const GalatPembaruan(this.pesan);
  final String pesan;
  @override
  String toString() => pesan;
}

class Pembaruan {
  static const _urlRilisTerbaru =
      'https://api.github.com/repos/masozin/myschool-mobile/releases/latest';

  /// Pemeriksaan otomatis hanya sekali per sesi aplikasi.
  static bool _sudahPeriksaOtomatis = false;

  /// Rilis lebih baru hasil pemeriksaan terakhir, untuk kartu
  /// Pembaruan di Beranda. Null bila sudah terbaru, belum ada
  /// rilis, atau pemeriksaan gagal — kartu tidak ditampilkan.
  static RilisTerbaru? _rilisBaru;
  static String? _versiSekarang;

  static RilisTerbaru? get rilisBaru => _rilisBaru;

  /// Modal pembaruan wajib sedang tampil (hindari ganda).
  static bool _modalWajibTerbuka = false;

  /// Versi terpasang, mis. 1.1.0 (2).
  static Future<String> versiTerpasang() async {
    final info = await PackageInfo.fromPlatform();
    return info.buildNumber.isEmpty
        ? info.version
        : '${info.version} (${info.buildNumber})';
  }

  /// Bandingkan dua versi X.Y.Z secara numerik.
  /// Mengembalikan >0 bila [a] lebih baru dari [b].
  static int bandingVersi(String a, String b) {
    List<int> urai(String v) {
      final bersih = v.trim().replaceFirst(RegExp(r'^[vV]'), '');
      final inti = bersih.split('+').first.split('-').first;
      return inti
          .split('.')
          .map((bagian) => int.tryParse(bagian) ?? 0)
          .toList();
    }

    final va = urai(a);
    final vb = urai(b);
    final panjang = va.length > vb.length ? va.length : vb.length;
    for (var i = 0; i < panjang; i++) {
      final na = i < va.length ? va[i] : 0;
      final nb = i < vb.length ? vb[i] : 0;
      if (na != nb) return na.compareTo(nb);
    }
    return 0;
  }

  /// Ambil rilis terbaru dari GitHub. Melempar [GalatPembaruan]
  /// berpesan terbaca untuk offline, belum ada rilis, dan
  /// jawaban lain yang tidak bisa dipakai.
  static Future<RilisTerbaru> ambilRilisTerbaru() async {
    final http.Response respons;
    try {
      respons = await http.get(
        Uri.parse(_urlRilisTerbaru),
        headers: const {
          'Accept': 'application/vnd.github+json',
          'User-Agent': 'MySchool-Mobile',
        },
      ).timeout(const Duration(seconds: 15));
    } on SocketException {
      throw const GalatPembaruan(
        'Tidak ada koneksi internet. Periksa jaringan Anda, lalu coba lagi.',
      );
    } on TimeoutException {
      throw const GalatPembaruan(
        'GitHub tidak menjawab. Periksa jaringan Anda, lalu coba lagi.',
      );
    } on http.ClientException {
      throw const GalatPembaruan(
        'Tidak dapat terhubung ke GitHub. Periksa jaringan Anda, lalu coba lagi.',
      );
    }

    if (respons.statusCode == 404) {
      throw const GalatPembaruan(
        'Belum ada rilis aplikasi di GitHub. Pembaruan akan '
        'muncul di sini sesudah rilis pertama diterbitkan.',
      );
    }
    if (respons.statusCode == 403 || respons.statusCode == 429) {
      throw const GalatPembaruan(
        'GitHub membatasi permintaan dari jaringan ini untuk '
        'sementara. Coba lagi beberapa saat lagi.',
      );
    }
    if (respons.statusCode != 200) {
      throw GalatPembaruan(
        'GitHub menjawab ${respons.statusCode}. Coba lagi nanti.',
      );
    }

    final Object? terurai;
    try {
      terurai = jsonDecode(respons.body);
    } on FormatException {
      throw const GalatPembaruan(
        'Jawaban GitHub tidak terbaca. Coba lagi nanti.',
      );
    }
    if (terurai is! Map<String, dynamic>) {
      throw const GalatPembaruan(
        'Jawaban GitHub tidak terbaca. Coba lagi nanti.',
      );
    }

    final tag = (terurai['tag_name'] as String? ?? '').trim();
    if (tag.isEmpty) {
      throw const GalatPembaruan(
        'Rilis terbaru di GitHub tidak mempunyai tag versi.',
      );
    }

    String? urlApk;
    String? namaApk;
    var ukuranApk = 0;
    final aset = terurai['assets'];
    if (aset is List) {
      for (final item in aset) {
        if (item is! Map<String, dynamic>) continue;
        final nama = item['name'] as String? ?? '';
        if (!nama.toLowerCase().endsWith('.apk')) continue;
        urlApk = item['browser_download_url'] as String?;
        namaApk = nama;
        ukuranApk = (item['size'] as num?)?.toInt() ?? 0;
        break;
      }
    }

    final catatan = (terurai['body'] as String? ?? '').trim();
    return RilisTerbaru(
      versi: tag.replaceFirst(RegExp(r'^[vV]'), ''),
      catatan: catatan,
      urlHalaman: terurai['html_url'] as String? ??
          'https://github.com/masozin/myschool-mobile/releases',
      urlApk: urlApk,
      namaApk: namaApk,
      ukuranApk: ukuranApk,
      wajib: RegExp(r'\[wajib\]', caseSensitive: false).hasMatch(catatan),
    );
  }

  /// Pemeriksaan diam-diam dari Beranda, sekali per sesi:
  /// mengembalikan rilis yang lebih baru bila ada, null bila
  /// sudah terbaru / belum ada rilis / gagal (offline dsb.).
  /// Tidak menampilkan dialog — kartu di Beranda yang menjadi
  /// pemberitahuannya, dialog baru muncul saat kartu diketuk.
  static Future<RilisTerbaru?> periksaDiamDiam() async {
    if (_sudahPeriksaOtomatis) return _rilisBaru;
    _sudahPeriksaOtomatis = true;
    try {
      final info = await PackageInfo.fromPlatform();
      final rilis = await ambilRilisTerbaru();
      _versiSekarang = info.version;
      _rilisBaru =
          bandingVersi(rilis.versi, info.version) > 0 ? rilis : null;
    } catch (_) {
      // Diam-diam: kartu cukup tidak ditampilkan.
      _rilisBaru = null;
    }
    return _rilisBaru;
  }

  /// Dialog pembaruan dari hasil pemeriksaan tersimpan (ketukan
  /// kartu Beranda) tanpa memeriksa ulang ke GitHub.
  static Future<void> tampilkanPembaruanTersimpan(
    BuildContext context,
  ) async {
    final rilis = _rilisBaru;
    final versi = _versiSekarang;
    if (rilis == null || versi == null) {
      await periksa(context);
      return;
    }
    await _dialogPembaruan(context, rilis, versi);
  }

  /// Bila hasil pemeriksaan tersimpan adalah pembaruan wajib,
  /// tampilkan modal terkuncinya. Dipanggil Beranda sesudah
  /// pemeriksaan diam-diam; rilis biasa tidak menampilkan apa
  /// pun di sini (kartu Beranda saja).
  static Future<void> tampilkanWajibTersimpan(
    BuildContext context,
  ) async {
    final rilis = _rilisBaru;
    final versi = _versiSekarang;
    if (rilis == null || versi == null || !rilis.wajib) return;
    await _dialogWajib(context, rilis, versi);
  }

  /// Pemeriksaan manual (dari layar Keamanan): semua hasil
  /// dilaporkan — ada versi baru, sudah terbaru, maupun gagal.
  /// Hasilnya juga memperbarui kartu Beranda.
  static Future<void> periksa(BuildContext context) async {
    final RilisTerbaru rilis;
    final String versiSekarang;
    try {
      final info = await PackageInfo.fromPlatform();
      versiSekarang = info.version;
      rilis = await ambilRilisTerbaru();
    } on GalatPembaruan catch (e) {
      if (context.mounted) {
        await _dialogPesan(context, 'Periksa Pembaruan', e.pesan);
      }
      return;
    } catch (_) {
      if (context.mounted) {
        await _dialogPesan(
          context,
          'Periksa Pembaruan',
          'Pemeriksaan pembaruan gagal. Periksa jaringan Anda, lalu coba lagi.',
        );
      }
      return;
    }

    _versiSekarang = versiSekarang;
    _rilisBaru =
        bandingVersi(rilis.versi, versiSekarang) > 0 ? rilis : null;

    if (!context.mounted) return;
    if (_rilisBaru == null) {
      await _dialogPesan(
        context,
        'Sudah Versi Terbaru',
        'MySchool versi $versiSekarang yang terpasang adalah '
            'versi terbaru (rilis GitHub v${rilis.versi}).',
      );
      return;
    }

    await _dialogPembaruan(context, rilis, versiSekarang);
  }

  static Future<void> _dialogPesan(
    BuildContext context,
    String judul,
    String pesan,
  ) {
    return showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(judul),
        content: Text(pesan),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Mengerti'),
          ),
        ],
      ),
    );
  }

  static String _catatanRingkas(String catatan) {
    var teks = catatan
        .replaceAll(RegExp(r'\[wajib\]', caseSensitive: false), '')
        .replaceAll(RegExp(r'^#{1,6}\s*', multiLine: true), '')
        .replaceAll('**', '')
        .trim();
    if (teks.isEmpty) return 'Tidak ada catatan rilis.';
    if (teks.length > 600) teks = '${teks.substring(0, 600).trimRight()}…';
    return teks;
  }

  static String _ukuranTerbaca(int byte) {
    if (byte <= 0) return '';
    final mb = byte / (1024 * 1024);
    return ' (${mb.toStringAsFixed(1).replaceAll('.', ',')} MB)';
  }

  /// Modal pembaruan wajib (catatan rilis memuat [WAJIB]):
  /// tidak bisa ditutup — tanpa tombol Nanti, ketuk luar dan
  /// tombol kembali tidak menutupnya — dan aplikasi tidak
  /// bisa dipakai sebelum diperbarui. Unduhan/pemasangan yang
  /// gagal atau dibatalkan mengembalikan modal ini dengan
  /// pesan galat dan tombol coba lagi; halaman rilis di
  /// peramban disediakan sebagai jalan cadangan.
  static Future<void> _dialogWajib(
    BuildContext context,
    RilisTerbaru rilis,
    String versiSekarang,
  ) async {
    if (_modalWajibTerbuka) return;
    _modalWajibTerbuka = true;
    try {
      final ios = !kIsWeb && Platform.isIOS;
      final android = !kIsWeb && Platform.isAndroid;
      final bisaPasang = android && rilis.urlApk != null;
      String? pesan;
      while (context.mounted) {
        final pilihan = await showDialog<String>(
          context: context,
          barrierDismissible: false,
          builder: (ctx) => PopScope(
            canPop: false,
            child: AlertDialog(
              title: Text('Pembaruan Wajib v${rilis.versi}'),
              content: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      'Versi MySchool yang terpasang sudah tidak '
                      'dapat digunakan. Perbarui aplikasi untuk '
                      'melanjutkan.',
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Versi terpasang: $versiSekarang\n'
                      'Versi terbaru: ${rilis.versi}'
                      '${_ukuranTerbaca(rilis.ukuranApk)}',
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'Catatan rilis',
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 4),
                    Text(_catatanRingkas(rilis.catatan)),
                    if (ios) ...[
                      const SizedBox(height: 12),
                      const Text(
                        'Di iPhone/iPad pembaruan tidak dapat '
                        'dipasang dari berkas APK. Buka halaman '
                        'rilisnya untuk petunjuk pembaruan.',
                      ),
                    ] else if (android && rilis.urlApk == null) ...[
                      const SizedBox(height: 12),
                      const Text(
                        'Rilis ini belum membawa berkas APK, jadi '
                        'belum bisa dipasang dari aplikasi. Buka '
                        'halaman rilisnya atau hubungi operator '
                        'sekolah.',
                      ),
                    ],
                    if (pesan != null) ...[
                      const SizedBox(height: 12),
                      Text(
                        pesan,
                        style: TextStyle(
                          color: Theme.of(ctx).colorScheme.error,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, 'halaman'),
                  child: const Text('Buka Halaman Rilis'),
                ),
                if (bisaPasang)
                  FilledButton(
                    onPressed: () => Navigator.pop(ctx, 'unduh'),
                    child: Text(
                      pesan == null ? 'Unduh & Pasang' : 'Coba Lagi',
                    ),
                  ),
              ],
            ),
          ),
        );
        if (!context.mounted) return;
        if (pilihan == 'halaman') {
          final berhasil = await launchUrl(
            Uri.parse(rilis.urlHalaman),
            mode: LaunchMode.externalApplication,
          );
          pesan = berhasil
              ? 'Sesudah memasang versi terbaru dari halaman '
                  'rilis, buka kembali MySchool. Bila belum '
                  'terpasang, gunakan tombol Unduh & Pasang di '
                  'sini.'
              : 'Halaman rilis tidak dapat dibuka. Alamatnya: '
                  '${rilis.urlHalaman}';
          continue;
        }
        if (pilihan != 'unduh') {
          // Seharusnya tidak terjadi (modal tidak bisa
          // ditutup), tetapi bila terjadi tampilkan lagi.
          continue;
        }
        final galat = await _unduhDanPasang(context, rilis, wajib: true);
        pesan = galat ??
            'Pemasang Android sudah dibuka. Selesaikan '
                'pemasangan versi terbaru; bila pemasangan '
                'dibatalkan, tekan Coba Lagi di sini.';
      }
    } finally {
      _modalWajibTerbuka = false;
    }
  }

  static Future<void> _dialogPembaruan(
    BuildContext context,
    RilisTerbaru rilis,
    String versiSekarang,
  ) async {
    if (rilis.wajib) {
      await _dialogWajib(context, rilis, versiSekarang);
      return;
    }
    final ios = !kIsWeb && Platform.isIOS;
    final android = !kIsWeb && Platform.isAndroid;
    final bisaPasang = android && rilis.urlApk != null;

    final unduh = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Pembaruan v${rilis.versi} Tersedia'),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Versi terpasang: $versiSekarang\n'
                'Versi terbaru: ${rilis.versi}'
                '${_ukuranTerbaca(rilis.ukuranApk)}',
              ),
              const SizedBox(height: 12),
              const Text(
                'Catatan rilis',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 4),
              Text(_catatanRingkas(rilis.catatan)),
              if (ios) ...[
                const SizedBox(height: 12),
                const Text(
                  'Di iPhone/iPad pembaruan tidak dapat dipasang '
                  'dari berkas APK. Tombol di bawah membuka '
                  'halaman rilisnya.',
                ),
              ] else if (android && rilis.urlApk == null) ...[
                const SizedBox(height: 12),
                const Text(
                  'Rilis ini belum membawa berkas APK, jadi belum '
                  'bisa dipasang dari aplikasi. Hubungi operator '
                  'sekolah.',
                ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Nanti'),
          ),
          if (bisaPasang)
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Unduh & Pasang'),
            )
          else if (ios)
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Buka Halaman Rilis'),
            ),
        ],
      ),
    );
    if (unduh != true || !context.mounted) return;

    if (ios) {
      final berhasil = await launchUrl(
        Uri.parse(rilis.urlHalaman),
        mode: LaunchMode.externalApplication,
      );
      if (!berhasil && context.mounted) {
        await _dialogPesan(
          context,
          'Tidak Dapat Dibuka',
          'Halaman rilis tidak dapat dibuka. Alamatnya: '
              '${rilis.urlHalaman}',
        );
      }
      return;
    }

    await _unduhDanPasang(context, rilis);
  }

  /// Unduh APK dengan penanda kemajuan, lalu buka pemasang
  /// Android. Android meminta izin "pasang aplikasi dari
  /// sumber ini" sekali untuk MySchool.
  /// Mengembalikan pesan galat, atau null bila pemasang
  /// Android berhasil dibuka. Pada pembaruan wajib galat
  /// ditampilkan di modal wajib (bukan dialog terpisah).
  static Future<String?> _unduhDanPasang(
    BuildContext context,
    RilisTerbaru rilis, {
    bool wajib = false,
  }) async {
    final kemajuan = ValueNotifier<double?>(null);
    var dialogTerbuka = true;
    // Dialog kemajuan tidak menunggu di sini: unduhan berjalan
    // di bawah, dialog ditutup saat selesai/gagal.
    unawaited(
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => PopScope(
          canPop: false,
          child: AlertDialog(
          title: Text('Mengunduh v${rilis.versi}'),
          content: ValueListenableBuilder<double?>(
            valueListenable: kemajuan,
            builder: (_, nilai, _) => Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                LinearProgressIndicator(value: nilai),
                const SizedBox(height: 12),
                Text(
                  nilai == null
                      ? 'Menghubungi GitHub…'
                      : '${(nilai * 100).round()}% terunduh'
                          '${_ukuranTerbaca(rilis.ukuranApk)}',
                ),
              ],
            ),
          ),
          ),
        ),
      ).whenComplete(() => dialogTerbuka = false),
    );

    String? galat;
    File? berkas;
    try {
      berkas = await _unduhApk(rilis, (nilai) => kemajuan.value = nilai);
    } on GalatPembaruan catch (e) {
      galat = e.pesan;
    } catch (_) {
      galat = 'Unduhan gagal. Periksa jaringan dan ruang '
          'penyimpanan HP, lalu coba lagi.';
    }

    if (dialogTerbuka && context.mounted) {
      Navigator.of(context, rootNavigator: true).pop();
    }
    kemajuan.dispose();
    if (!context.mounted) return galat;

    if (galat != null || berkas == null) {
      final pesan = galat ?? 'Unduhan gagal. Coba lagi nanti.';
      if (!wajib) {
        await _dialogPesan(context, 'Unduhan Gagal', pesan);
      }
      return pesan;
    }

    final hasil = await OpenFilex.open(
      berkas.path,
      type: 'application/vnd.android.package-archive',
    );
    if (!context.mounted) return null;
    if (hasil.type != ResultType.done) {
      final pesan = 'APK sudah terunduh, tetapi pemasang Android '
          'tidak terbuka (${hasil.message}). Bila Android '
          'meminta izin memasang dari MySchool, izinkan dulu '
          'di Pengaturan, lalu coba lagi. Bila pemasang '
          'menolak karena tanda tangan berbeda, hubungi '
          'operator sekolah.';
      if (!wajib) {
        await _dialogPesan(context, 'Pemasang Tidak Terbuka', pesan);
      }
      return pesan;
    }
    return null;
  }

  static Future<File> _unduhApk(
    RilisTerbaru rilis,
    ValueChanged<double?> onKemajuan,
  ) async {
    final url = rilis.urlApk;
    if (url == null) {
      throw const GalatPembaruan(
        'Rilis ini tidak membawa berkas APK.',
      );
    }
    final klien = http.Client();
    try {
      final permintaan = http.Request('GET', Uri.parse(url))
        ..headers['User-Agent'] = 'MySchool-Mobile';
      final http.StreamedResponse respons;
      try {
        respons = await klien
            .send(permintaan)
            .timeout(const Duration(seconds: 30));
      } on SocketException {
        throw const GalatPembaruan(
          'Tidak ada koneksi internet. Periksa jaringan Anda, lalu coba lagi.',
        );
      } on TimeoutException {
        throw const GalatPembaruan(
          'GitHub tidak menjawab. Periksa jaringan Anda, lalu coba lagi.',
        );
      }
      if (respons.statusCode != 200) {
        throw GalatPembaruan(
          'Unduhan ditolak GitHub (${respons.statusCode}). Coba lagi nanti.',
        );
      }

      final folder = await getTemporaryDirectory();
      final nama = (rilis.namaApk ?? 'myschool-${rilis.versi}.apk')
          .replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
      final berkas = File('${folder.path}/$nama');
      final penampung = berkas.openWrite();
      var terunduh = 0;
      final total = respons.contentLength ?? rilis.ukuranApk;
      try {
        await for (final potongan in respons.stream) {
          penampung.add(potongan);
          terunduh += potongan.length;
          onKemajuan(total > 0 ? terunduh / total : null);
        }
        await penampung.flush();
      } finally {
        await penampung.close();
      }
      if (terunduh == 0) {
        throw const GalatPembaruan(
          'Berkas yang terunduh kosong. Coba lagi nanti.',
        );
      }
      return berkas;
    } finally {
      klien.close();
    }
  }
}
