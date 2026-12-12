/// Model absen guru (geofence) dari endpoint /api/absen/*.
///
/// Kontrak server:
/// - GET /api/absen/status →
///   {aktif, sekolah: {nama, lintang, bujur, radius_meter,
///    jam_masuk, jam_pulang} | null,
///    hari_ini: {tanggal, jam_masuk, jam_pulang, status,
///    jarak_masuk_meter, jarak_pulang_meter} | null}
/// - POST /api/absen/masuk & /api/absen/pulang →
///   {message, hari_ini: {...}}
///
/// Jam berbentuk "HH:mm" atau null; status "tepat" | "terlambat"
/// atau null. Angka koordinat/jarak dapat datang sebagai number
/// maupun string (kolom desimal Laravel), jadi diurai toleran.

double? _keDouble(Object? nilai) {
  if (nilai is num) return nilai.toDouble();
  if (nilai is String) return double.tryParse(nilai);
  return null;
}

int? _keInt(Object? nilai) {
  if (nilai is num) return nilai.round();
  if (nilai is String) return int.tryParse(nilai);
  return null;
}

/// Titik & aturan absensi sekolah.
class AbsenSekolah {
  const AbsenSekolah({
    required this.nama,
    this.lintang,
    this.bujur,
    this.radiusMeter,
    this.jamMasuk,
    this.jamPulang,
  });

  factory AbsenSekolah.fromJson(Map<String, dynamic> json) => AbsenSekolah(
        nama: json['nama'] as String? ?? '-',
        lintang: _keDouble(json['lintang']),
        bujur: _keDouble(json['bujur']),
        radiusMeter: _keInt(json['radius_meter']),
        jamMasuk: json['jam_masuk'] as String?,
        jamPulang: json['jam_pulang'] as String?,
      );

  final String nama;
  final double? lintang;
  final double? bujur;
  final int? radiusMeter;

  /// Jam aturan masuk/pulang "HH:mm", bila diatur sekolah.
  final String? jamMasuk;
  final String? jamPulang;

  bool get adaTitik => lintang != null && bujur != null;
}

/// Catatan absen pengguna pada hari ini.
class AbsenHariIni {
  const AbsenHariIni({
    this.tanggal,
    this.jamMasuk,
    this.jamPulang,
    this.status,
    this.jarakMasukMeter,
    this.jarakPulangMeter,
  });

  factory AbsenHariIni.fromJson(Map<String, dynamic> json) => AbsenHariIni(
        tanggal: json['tanggal'] as String?,
        jamMasuk: json['jam_masuk'] as String?,
        jamPulang: json['jam_pulang'] as String?,
        status: json['status'] as String?,
        jarakMasukMeter: _keDouble(json['jarak_masuk_meter']),
        jarakPulangMeter: _keDouble(json['jarak_pulang_meter']),
      );

  final String? tanggal;

  /// "HH:mm" saat absen masuk/pulang tercatat, null bila belum.
  final String? jamMasuk;
  final String? jamPulang;

  /// "tepat" | "terlambat" | null.
  final String? status;

  /// Jarak ke sekolah yang dicatat server saat absen, dalam meter.
  final double? jarakMasukMeter;
  final double? jarakPulangMeter;

  bool get sudahMasuk => jamMasuk != null;
  bool get sudahPulang => jamPulang != null;
  bool get selesai => sudahMasuk && sudahPulang;

  String? get labelStatus => switch (status) {
        'tepat' => 'Tepat waktu',
        'terlambat' => 'Terlambat',
        _ => null,
      };
}

/// Jawaban GET /api/absen/status.
class StatusAbsen {
  const StatusAbsen({required this.aktif, this.sekolah, this.hariIni});

  factory StatusAbsen.fromJson(Map<String, dynamic> json) => StatusAbsen(
        aktif: json['aktif'] as bool? ?? false,
        sekolah: json['sekolah'] is Map<String, dynamic>
            ? AbsenSekolah.fromJson(json['sekolah'] as Map<String, dynamic>)
            : null,
        hariIni: json['hari_ini'] is Map<String, dynamic>
            ? AbsenHariIni.fromJson(json['hari_ini'] as Map<String, dynamic>)
            : null,
      );

  /// False bila sekolah belum mengatur/mengaktifkan absensi.
  final bool aktif;
  final AbsenSekolah? sekolah;
  final AbsenHariIni? hariIni;

  /// Salinan dengan catatan hari ini diganti (dari jawaban POST).
  StatusAbsen denganHariIni(AbsenHariIni? baru) =>
      StatusAbsen(aktif: aktif, sekolah: sekolah, hariIni: baru);
}

/// "123 m" di bawah 1 km, "1,2 km" di atasnya.
String formatJarakMeter(double meter) {
  if (meter < 1000) return '${meter.round()} m';
  final km = (meter / 1000).toStringAsFixed(1).replaceAll('.', ',');
  return '$km km';
}
