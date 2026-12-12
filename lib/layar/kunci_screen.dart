import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../layanan/sesi.dart';

/// Layar kunci aplikasi: menutupi seluruh isi aplikasi sampai
/// pengguna membuka dengan sidik jari/wajah atau PIN/pola
/// perangkat. Prompt sistem diminta sekali saat layar tampil;
/// gagal/batal tetap terkunci, bisa dicoba lagi atau keluar
/// (logout penuh, kunci ikut dimatikan).
class KunciScreen extends StatefulWidget {
  const KunciScreen({super.key});

  @override
  State<KunciScreen> createState() => _KunciScreenState();
}

class _KunciScreenState extends State<KunciScreen> {
  bool _memproses = false;
  String? _galat;

  @override
  void initState() {
    super.initState();
    // Langsung minta sidik jari/PIN saat layar kunci tampil.
    WidgetsBinding.instance.addPostFrameCallback((_) => _buka());
  }

  Future<void> _buka() async {
    if (_memproses) return;
    setState(() {
      _memproses = true;
      _galat = null;
    });
    final galat = await context.read<Sesi>().bukaKunci();
    if (!mounted) return;
    setState(() {
      _memproses = false;
      _galat = galat;
    });
  }

  Future<void> _keluar() async {
    final yakin = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Keluar dari aplikasi?'),
        content: const Text(
          'Sesi dan kunci aplikasi akan dimatikan. Anda perlu masuk '
          'lagi dengan email/NIP dan kata sandi.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Keluar'),
          ),
        ],
      ),
    );
    if (yakin == true && mounted) {
      await context.read<Sesi>().keluar();
    }
  }

  @override
  Widget build(BuildContext context) {
    final sesi = context.watch<Sesi>();
    final tema = Theme.of(context);
    final nama = sesi.pengguna?.nama;

    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 28),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  padding: const EdgeInsets.all(22),
                  decoration: BoxDecoration(
                    color: tema.colorScheme.primaryContainer,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.fingerprint,
                    size: 52,
                    color: tema.colorScheme.onPrimaryContainer,
                  ),
                ),
              ),
              const SizedBox(height: 22),
              Text(
                'MySchool Terkunci',
                textAlign: TextAlign.center,
                style: tema.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                nama == null
                    ? 'Buka kunci dengan sidik jari, wajah, atau '
                          'PIN/pola perangkat Anda.'
                    : 'Halo, $nama. Buka kunci dengan sidik jari, '
                          'wajah, atau PIN/pola perangkat Anda.',
                textAlign: TextAlign.center,
                style: tema.textTheme.bodyMedium?.copyWith(
                  color: tema.colorScheme.onSurfaceVariant,
                ),
              ),
              if (_galat != null) ...[
                const SizedBox(height: 16),
                Text(
                  _galat!,
                  textAlign: TextAlign.center,
                  style: tema.textTheme.bodyMedium?.copyWith(
                    color: tema.colorScheme.error,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
              const SizedBox(height: 28),
              FilledButton.icon(
                onPressed: _memproses ? null : _buka,
                icon: _memproses
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2.4),
                      )
                    : const Icon(Icons.lock_open),
                label: Text(_memproses ? 'Menunggu…' : 'Buka Kunci'),
              ),
              const SizedBox(height: 10),
              TextButton.icon(
                onPressed: _memproses ? null : _keluar,
                icon: const Icon(Icons.logout),
                label: const Text('Keluar'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
