import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../layanan/notifikasi.dart';
import '../layanan/pembaruan.dart';
import '../layanan/sesi.dart';
import 'komponen.dart';

/// Pengaturan kunci aplikasi: saklar sidik jari/wajah/PIN
/// perangkat dan jeda penguncian. Mengubah saklar wajib
/// autentikasi perangkat — itulah bukti dukungannya, saklar
/// tidak pernah terkunci oleh pemeriksaan pendahuluan. Pesan
/// perangkat tidak bisa hanya tampil bila terbukti tidak ada
/// kredensial/biometrik.
class PengaturanKunciScreen extends StatefulWidget {
  const PengaturanKunciScreen({super.key});

  @override
  State<PengaturanKunciScreen> createState() =>
      _PengaturanKunciScreenState();
}

class _PengaturanKunciScreenState extends State<PengaturanKunciScreen> {
  bool _memproses = false;
  bool _terbuktiTidakTersedia = false;
  PengaturanNotifikasi _notif = const PengaturanNotifikasi();
  bool? _izinNotif;
  bool? _alarmTepat;

  @override
  void initState() {
    super.initState();
    _periksaDukungan();
    _muatNotifikasi();
  }

  Future<void> _muatNotifikasi() async {
    final atur = await Notifikasi.pengaturan();
    final izin = await Notifikasi.izinDiberikan();
    final tepat = await Notifikasi.alarmTepatBisa();
    if (!mounted) return;
    setState(() {
      _notif = atur;
      _izinNotif = izin;
      _alarmTepat = tepat;
    });
  }

  /// Ubah saklar pengingat: simpan, minta izin bila baru
  /// diaktifkan, lalu pasang ulang jadwal pengingatnya.
  Future<void> _ubahNotif(PengaturanNotifikasi baru) async {
    setState(() => _notif = baru);
    await Notifikasi.simpanPengaturan(baru);
    if (baru.adaYangAktif && !await Notifikasi.izinDiberikan()) {
      await Notifikasi.mintaIzin();
      await Notifikasi.tandaiIzinDitanya();
    }
    if (!mounted) return;
    await Notifikasi.jadwalkanUlang(context.read<Sesi>().api);
    await _muatNotifikasi();
  }


  Future<void> _periksaDukungan() async {
    final tidakTersedia =
        await context.read<Sesi>().kunciTerbuktiTidakTersedia();
    if (!mounted) return;
    setState(() => _terbuktiTidakTersedia = tidakTersedia);
  }

  Future<void> _ubahSaklar(bool aktif) async {
    if (_memproses) return;
    setState(() => _memproses = true);
    final galat = await context.read<Sesi>().aturKunciAktif(aktif);
    if (!mounted) return;
    setState(() => _memproses = false);
    if (galat != null) {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Kunci Aplikasi'),
          content: Text(galat),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Mengerti'),
            ),
          ],
        ),
      );
      await _periksaDukungan();
    }
  }

  @override
  Widget build(BuildContext context) {
    final sesi = context.watch<Sesi>();
    final tema = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('Keamanan')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 10, 18, 24),
        children: [
          KartuModern(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(11),
                      decoration: BoxDecoration(
                        color: tema.colorScheme.primaryContainer,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Icon(
                        Icons.fingerprint,
                        size: 24,
                        color: tema.colorScheme.onPrimaryContainer,
                      ),
                    ),
                    const SizedBox(width: 13),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Kunci aplikasi dengan sidik jari/PIN',
                            style: tema.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            'Buka aplikasi dengan sidik jari, wajah, atau '
                            'PIN/pola kunci layar perangkat. Pemeriksaan '
                            'di HP Anda; biometrik tidak dikirim ke server.',
                            style: tema.textTheme.bodySmall?.copyWith(
                              color: tema.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Switch(
                      value: sesi.kunciAktif,
                      onChanged: _memproses ? null : _ubahSaklar,
                    ),
                  ],
                ),
                if (_terbuktiTidakTersedia) ...[
                  const SizedBox(height: 14),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: tema.colorScheme.errorContainer,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      'Perangkat ini belum bisa memakai kunci aplikasi: '
                      'belum ada sidik jari/wajah terdaftar maupun '
                      'PIN/pola kunci layar. Atur dulu di Pengaturan HP '
                      '(Keamanan / Kunci layar), lalu kembali ke sini.',
                      style: tema.textTheme.bodySmall?.copyWith(
                        color: tema.colorScheme.onErrorContainer,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),
          const JudulBagian(teks: 'Kunci Otomatis', ikon: Icons.timer_outlined),
          const SizedBox(height: 10),
          KartuModern(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: RadioGroup<int>(
              groupValue: sesi.jedaKunciMenit,
              onChanged: (v) {
                if (v != null) context.read<Sesi>().aturJedaKunci(v);
              },
              child: Column(
                children: [
                  RadioListTile<int>(
                    value: 0,
                    enabled: sesi.kunciAktif,
                    title: const Text('Setiap aplikasi dibuka'),
                    subtitle: const Text(
                      'Diminta sidik jari/PIN setiap kembali ke aplikasi.',
                    ),
                  ),
                  RadioListTile<int>(
                    value: 5,
                    enabled: sesi.kunciAktif,
                    title: const Text('Sesudah 5 menit di latar belakang'),
                    subtitle: const Text(
                      'Pindah aplikasi sebentar tidak mengunci.',
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          Text(
            'Login pertama tetap memakai email/NIP dan kata sandi. '
            'Keluar dari aplikasi mematikan kunci ini.',
            style: tema.textTheme.bodySmall?.copyWith(
              color: tema.colorScheme.onSurfaceVariant,
            ),
          ),

          const SizedBox(height: 22),
          const JudulBagian(
            teks: 'Pengingat Notifikasi',
            ikon: Icons.notifications_outlined,
          ),
          const SizedBox(height: 10),
          KartuModern(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: Column(
              children: [
                SwitchListTile(
                  value: _notif.jadwal,
                  onChanged: (v) => _ubahNotif(_notif.salin(jadwal: v)),
                  title: const Text('Jadwal pelajaran'),
                  subtitle: const Text(
                    'Pengingat 15 menit sebelum jam mengajar Anda.',
                  ),
                ),
                SwitchListTile(
                  value: _notif.ulangTahun,
                  onChanged: (v) =>
                      _ubahNotif(_notif.salin(ulangTahun: v)),
                  title: const Text('Ulang tahun'),
                  subtitle: const Text(
                    'Ucapan pagi hari untuk Anda dan kabar rekan '
                    'yang berulang tahun.',
                  ),
                ),
                SwitchListTile(
                  value: _notif.kegiatan,
                  onChanged: (v) => _ubahNotif(_notif.salin(kegiatan: v)),
                  title: const Text('Kegiatan sekolah'),
                  subtitle: const Text(
                    'Pengingat kegiatan kalender pendidikan sehari '
                    'sebelumnya dan pagi harinya.',
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          KartuModern(
            onTap: () async {
              if (_izinNotif != true) {
                await Notifikasi.mintaIzin();
                await Notifikasi.tandaiIzinDitanya();
              } else if (_alarmTepat != true) {
                await Notifikasi.mintaAlarmTepat();
              }
              await _muatNotifikasi();
              if (mounted) {
                await Notifikasi.jadwalkanUlang(
                  context.read<Sesi>().api,
                );
              }
            },
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(11),
                  decoration: BoxDecoration(
                    color: tema.colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(
                    Icons.notifications_active_outlined,
                    size: 24,
                    color: tema.colorScheme.onPrimaryContainer,
                  ),
                ),
                const SizedBox(width: 13),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Izin notifikasi',
                        style: tema.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        _izinNotif == null
                            ? 'Memeriksa izin…'
                            : _izinNotif != true
                            ? 'Belum diizinkan — ketuk untuk meminta izin.'
                            : _alarmTepat == true
                            ? 'Diizinkan, alarm tepat aktif: pengingat '
                                  'bunyi persis waktunya.'
                            : 'Diizinkan. Alarm tepat belum aktif: '
                                  'pengingat tetap bunyi, waktunya bisa '
                                  'bergeser beberapa menit. Ketuk '
                                  'untuk mengatur.',
                        style: tema.textTheme.bodySmall?.copyWith(
                          color: tema.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(
                  Icons.chevron_right,
                  color: tema.colorScheme.onSurfaceVariant,
                ),
              ],
            ),
          ),
          const SizedBox(height: 22),
          const JudulBagian(
            teks: 'Pembaruan Aplikasi',
            ikon: Icons.system_update,
          ),
          const SizedBox(height: 10),
          KartuModern(
            onTap: () => Pembaruan.periksa(context),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(11),
                  decoration: BoxDecoration(
                    color: Colors.blue.shade50,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(
                    Icons.system_update,
                    size: 24,
                    color: Colors.blue.shade700,
                  ),
                ),
                const SizedBox(width: 13),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Periksa Pembaruan',
                        style: tema.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      FutureBuilder<String>(
                        future: Pembaruan.versiTerpasang(),
                        builder: (_, cuplikan) => Text(
                          cuplikan.hasData
                              ? 'Versi ${cuplikan.data} — ketuk untuk '
                                  'memeriksa pembaruan'
                              : 'Ketuk untuk memeriksa pembaruan',
                          style: tema.textTheme.bodySmall?.copyWith(
                            color: tema.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(
                  Icons.chevron_right,
                  color: tema.colorScheme.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
