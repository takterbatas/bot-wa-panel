import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

void main() {
  runApp(const BotWaPanelApp());
}

/// Klien Bot Manager yang berjalan di Termux HP yang sama.
class BotApi {
  static const String baseUrl = 'http://127.0.0.1:3030';
  static const Duration timeout = Duration(seconds: 5);

  static Future<Map<String, dynamic>> getJson(String path) async {
    final response = await http.get(Uri.parse('$baseUrl$path')).timeout(timeout);
    return _decode(response);
  }

  static Future<Map<String, dynamic>> postJson(String path) async {
    final response = await http
        .post(Uri.parse('$baseUrl$path'),
            headers: {'Content-Type': 'application/json'}, body: '{}')
        .timeout(timeout);
    return _decode(response);
  }

  static Future<Map<String, dynamic>> putJson(
      String path, Map<String, dynamic> body) async {
    final response = await http
        .put(Uri.parse('$baseUrl$path'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(body))
        .timeout(timeout);
    return _decode(response);
  }

  static Map<String, dynamic> _decode(http.Response response) {
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('Bot Manager menjawab HTTP ${response.statusCode}');
    }
    if (response.body.trim().isEmpty) return <String, dynamic>{};
    final decoded = jsonDecode(response.body);
    if (decoded is Map<String, dynamic>) return decoded;
    return <String, dynamic>{};
  }
}

const String pesanManagerMati =
    'Bot Manager belum berjalan. Buka Termux dan jalankan:\n'
    'cd ~/bot-baileys && node manager.js';

void tampilkanPesan(BuildContext context, String pesan) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(pesan)));
}

class BotWaPanelApp extends StatelessWidget {
  const BotWaPanelApp({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF128C7E),
      brightness: Brightness.light,
    );
    final darkScheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF128C7E),
      brightness: Brightness.dark,
    );
    ThemeData tema(ColorScheme colors) {
      return ThemeData(
        useMaterial3: true,
        colorScheme: colors,
        cardTheme: CardThemeData(
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: colors.outlineVariant),
          ),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            minimumSize: const Size(64, 48),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(64, 48),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
        ),
        inputDecorationTheme: InputDecorationTheme(
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      );
    }

    return MaterialApp(
      title: 'Bot WA Panel',
      debugShowCheckedModeBanner: false,
      theme: tema(scheme),
      darkTheme: tema(darkScheme),
      home: const HalamanUtama(),
    );
  }
}

class HalamanUtama extends StatefulWidget {
  const HalamanUtama({super.key});

  @override
  State<HalamanUtama> createState() => _HalamanUtamaState();
}

class _HalamanUtamaState extends State<HalamanUtama> {
  int _indeks = 0;

  static const List<String> _judul = [
    'Bot',
    'Prompt',
    'Knowledge Base',
    'Log',
    'Pengaturan',
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(_judul[_indeks])),
      body: IndexedStack(
        index: _indeks,
        children: const [
          HalamanBot(),
          HalamanEditor(
            endpoint: '/prompt',
            petunjuk:
                'Tulis instruksi untuk AI di sini: bot berperan sebagai apa, '
                'gaya bahasanya bagaimana, dan aturan menjawabnya.',
          ),
          HalamanEditor(
            endpoint: '/knowledge',
            petunjuk:
                'Tulis semua data dan fakta yang boleh dipakai AI untuk '
                'menjawab. Ganti isinya untuk mengubah bot jadi apa pun.',
          ),
          HalamanLog(),
          HalamanPengaturan(),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        height: 80,
        selectedIndex: _indeks,
        onDestinationSelected: (i) => setState(() => _indeks = i),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.smart_toy_outlined),
            selectedIcon: Icon(Icons.smart_toy),
            label: 'Bot',
          ),
          NavigationDestination(
            icon: Icon(Icons.psychology_outlined),
            selectedIcon: Icon(Icons.psychology),
            label: 'Prompt',
          ),
          NavigationDestination(
            icon: Icon(Icons.menu_book_outlined),
            selectedIcon: Icon(Icons.menu_book),
            label: 'Knowledge',
          ),
          NavigationDestination(
            icon: Icon(Icons.terminal_outlined),
            selectedIcon: Icon(Icons.terminal),
            label: 'Log',
          ),
          NavigationDestination(
            icon: Icon(Icons.settings_outlined),
            selectedIcon: Icon(Icons.settings),
            label: 'Pengaturan',
          ),
        ],
      ),
    );
  }
}

/// Tampilan error bersama: pesan jelas + tombol Coba Lagi.
class TampilanError extends StatelessWidget {
  const TampilanError({super.key, required this.pesan, required this.onRetry});

  final String pesan;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.cloud_off_outlined,
              size: 56,
              color: Theme.of(context).colorScheme.error,
            ),
            const SizedBox(height: 16),
            SelectableText(
              pesan,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyLarge,
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh),
              label: const Text('Coba Lagi'),
            ),
          ],
        ),
      ),
    );
  }
}

class HalamanBot extends StatefulWidget {
  const HalamanBot({super.key});

  @override
  State<HalamanBot> createState() => _HalamanBotState();
}

class _HalamanBotState extends State<HalamanBot> {
  Timer? _timer;
  bool _memuat = true;
  bool _sibuk = false;
  String? _error;
  bool _botRunning = false;
  bool _waConnected = false;
  String? _pairingCode;

  @override
  void initState() {
    super.initState();
    _muatStatus();
    _timer = Timer.periodic(
        const Duration(seconds: 3), (_) => _muatStatus(diam: true));
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _muatStatus({bool diam = false}) async {
    try {
      final data = await BotApi.getJson('/status');
      if (!mounted) return;
      setState(() {
        _botRunning = data['botRunning'] == true;
        _waConnected = data['waConnected'] == true;
        final kode = data['pairingCode'];
        _pairingCode = (kode is String && kode.isNotEmpty) ? kode : null;
        _error = null;
        _memuat = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = pesanManagerMati;
        _memuat = false;
      });
    }
  }

  Future<void> _aksi(String path, String pesanSukses) async {
    setState(() => _sibuk = true);
    try {
      await BotApi.postJson(path);
      if (!mounted) return;
      tampilkanPesan(context, pesanSukses);
      await _muatStatus(diam: true);
    } catch (_) {
      if (!mounted) return;
      tampilkanPesan(context, 'Gagal. Periksa Bot Manager di Termux.');
    } finally {
      if (mounted) setState(() => _sibuk = false);
    }
  }

  Future<void> _konfirmasiBerhenti() async {
    final ya = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Berhentikan bot?'),
        content: const Text(
            'Bot tidak akan membalas pesan sampai dijalankan lagi.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Berhentikan'),
          ),
        ],
      ),
    );
    if (ya == true) {
      await _aksi('/stop', 'Bot dihentikan.');
    }
  }

  Widget _kartuStatus({
    required IconData ikon,
    required String judul,
    required String nilai,
    required bool aktif,
  }) {
    final colors = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            CircleAvatar(
              radius: 24,
              backgroundColor:
                  aktif ? colors.primaryContainer : colors.surfaceContainerHighest,
              child: Icon(ikon,
                  color: aktif ? colors.primary : colors.onSurfaceVariant),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(judul, style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 2),
                  Text(nilai, style: Theme.of(context).textTheme.bodyMedium),
                ],
              ),
            ),
            Icon(
              aktif ? Icons.check_circle : Icons.cancel_outlined,
              color: aktif ? colors.primary : colors.outline,
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_memuat) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return TampilanError(pesan: _error!, onRetry: _muatStatus);
    }

    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        children: [
          _kartuStatus(
            ikon: Icons.smart_toy_outlined,
            judul: 'Mesin Bot',
            nilai: _botRunning ? 'Berjalan' : 'Berhenti',
            aktif: _botRunning,
          ),
          const SizedBox(height: 12),
          _kartuStatus(
            ikon: Icons.chat_outlined,
            judul: 'WhatsApp',
            nilai: _waConnected ? 'Terhubung' : 'Belum terhubung',
            aktif: _waConnected,
          ),
          if (_pairingCode != null) ...[
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    Text('Kode Pairing WhatsApp',
                        style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height: 8),
                    SelectableText(
                      _pairingCode!,
                      style: Theme.of(context)
                          .textTheme
                          .headlineLarge
                          ?.copyWith(
                            fontWeight: FontWeight.bold,
                            letterSpacing: 4,
                          ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Masukkan kode ini di WhatsApp: Pengaturan > '
                      'Perangkat tertaut > Tautkan perangkat > '
                      'Tautkan dengan nomor telepon.',
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: 24),
          FilledButton.icon(
            onPressed: _sibuk || _waConnected
                ? null
                : () => _aksi('/pairing',
                    'Kode pairing dibuat. Lihat kode di atas, lalu masukkan di WhatsApp.'),
            icon: const Icon(Icons.link),
            label: const Text('Hubungkan WhatsApp'),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: FilledButton.tonalIcon(
                  onPressed: _sibuk || _botRunning
                      ? null
                      : () => _aksi('/start', 'Bot dijalankan.'),
                  icon: const Icon(Icons.play_arrow),
                  label: const Text('Jalankan'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _sibuk || !_botRunning ? null : _konfirmasiBerhenti,
                  icon: const Icon(Icons.stop),
                  label: const Text('Berhentikan'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: _sibuk
                ? null
                : () => _aksi('/restart', 'Bot dimulai ulang.'),
            icon: const Icon(Icons.restart_alt),
            label: const Text('Restart'),
          ),
          if (_sibuk) ...[
            const SizedBox(height: 16),
            const Center(child: CircularProgressIndicator()),
          ],
        ],
      ),
    );
  }
}

/// Editor teks bebas satu halaman penuh, dipakai Prompt dan Knowledge Base.
class HalamanEditor extends StatefulWidget {
  const HalamanEditor({
    super.key,
    required this.endpoint,
    required this.petunjuk,
  });

  final String endpoint;
  final String petunjuk;

  @override
  State<HalamanEditor> createState() => _HalamanEditorState();
}

class _HalamanEditorState extends State<HalamanEditor> {
  final TextEditingController _controller = TextEditingController();
  bool _memuat = true;
  bool _menyimpan = false;
  String? _error;
  String _teksAwal = '';

  bool get _berubah => _controller.text != _teksAwal;

  @override
  void initState() {
    super.initState();
    _controller.addListener(() {
      if (mounted) setState(() {});
    });
    _muat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _muat() async {
    setState(() {
      _memuat = true;
      _error = null;
    });
    try {
      final data = await BotApi.getJson(widget.endpoint);
      if (!mounted) return;
      final teks = data['text'] is String ? data['text'] as String : '';
      setState(() {
        _controller.text = teks;
        _teksAwal = teks;
        _memuat = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = pesanManagerMati;
        _memuat = false;
      });
    }
  }

  Future<void> _muatUlang() async {
    if (_berubah) {
      final ya = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Buang perubahan?'),
          content: const Text(
              'Perubahan yang belum disimpan akan hilang bila dimuat ulang.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Batal'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Muat Ulang'),
            ),
          ],
        ),
      );
      if (ya != true) return;
    }
    await _muat();
  }

  Future<void> _simpan() async {
    setState(() => _menyimpan = true);
    try {
      await BotApi.putJson(widget.endpoint, {'text': _controller.text});
      if (!mounted) return;
      setState(() => _teksAwal = _controller.text);
      tampilkanPesan(context, 'Tersimpan. Bot langsung memakai yang baru.');
    } catch (_) {
      if (!mounted) return;
      tampilkanPesan(context, 'Gagal menyimpan. Periksa Bot Manager di Termux.');
    } finally {
      if (mounted) setState(() => _menyimpan = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_memuat) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return TampilanError(pesan: _error!, onRetry: _muat);
    }

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.petunjuk,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
            ),
            const SizedBox(height: 12),
            Expanded(
              child: TextField(
                controller: _controller,
                expands: true,
                maxLines: null,
                minLines: null,
                textAlignVertical: TextAlignVertical.top,
                keyboardType: TextInputType.multiline,
                textInputAction: TextInputAction.newline,
                decoration: const InputDecoration(
                  hintText: 'Tulis di sini…',
                  alignLabelWithHint: true,
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                OutlinedButton.icon(
                  onPressed: _menyimpan ? null : _muatUlang,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Muat Ulang'),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _menyimpan ? null : _simpan,
                    icon: _menyimpan
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.save_outlined),
                    label: Text(_berubah ? 'Simpan *' : 'Simpan'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class HalamanLog extends StatefulWidget {
  const HalamanLog({super.key});

  @override
  State<HalamanLog> createState() => _HalamanLogState();
}

class _HalamanLogState extends State<HalamanLog> {
  final ScrollController _scroll = ScrollController();
  Timer? _timer;
  bool _memuat = true;
  String? _error;
  String _log = '';

  @override
  void initState() {
    super.initState();
    _muat();
    _timer =
        Timer.periodic(const Duration(seconds: 3), (_) => _muat(diam: true));
  }

  @override
  void dispose() {
    _timer?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _muat({bool diam = false}) async {
    try {
      final data = await BotApi.getJson('/log');
      if (!mounted) return;
      final logBaru = data['log'] is String ? data['log'] as String : '';
      final berubah = logBaru != _log;
      setState(() {
        _log = logBaru;
        _error = null;
        _memuat = false;
      });
      if (berubah) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_scroll.hasClients) {
            _scroll.jumpTo(_scroll.position.maxScrollExtent);
          }
        });
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = pesanManagerMati;
        _memuat = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_memuat) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return TampilanError(pesan: _error!, onRetry: _muat);
    }
    if (_log.trim().isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Log masih kosong. Jalankan bot di halaman Bot, '
            'catatannya akan muncul di sini.',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: SingleChildScrollView(
              controller: _scroll,
              child: SelectableText(
                _log,
                style: const TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 12.5,
                  height: 1.45,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class HalamanPengaturan extends StatefulWidget {
  const HalamanPengaturan({super.key});

  @override
  State<HalamanPengaturan> createState() => _HalamanPengaturanState();
}

class _HalamanPengaturanState extends State<HalamanPengaturan> {
  static const List<String> _daftarModel = [
    'google/gemini-2.5-flash-lite',
    'google/gemini-2.5-flash',
    'deepseek/deepseek-v3.1',
    'deepseek/deepseek-v3.2-thinking',
  ];

  final TextEditingController _apiKey = TextEditingController();
  final TextEditingController _waNumber = TextEditingController();
  bool _memuat = true;
  bool _menyimpan = false;
  bool _lihatKunci = false;
  bool _hasApiKey = false;
  String? _error;
  String _model = _daftarModel.first;

  @override
  void initState() {
    super.initState();
    _muat();
  }

  @override
  void dispose() {
    _apiKey.dispose();
    _waNumber.dispose();
    super.dispose();
  }

  Future<void> _muat() async {
    setState(() {
      _memuat = true;
      _error = null;
    });
    try {
      final data = await BotApi.getJson('/settings');
      if (!mounted) return;
      setState(() {
        final model = data['model'];
        _model = (model is String && _daftarModel.contains(model))
            ? model
            : _daftarModel.first;
        _waNumber.text =
            data['waNumber'] is String ? data['waNumber'] as String : '';
        _hasApiKey = data['hasApiKey'] == true;
        _memuat = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = pesanManagerMati;
        _memuat = false;
      });
    }
  }

  Future<void> _simpan() async {
    final nomor = _waNumber.text.replaceAll(RegExp(r'[^0-9]'), '');
    if (nomor.isNotEmpty &&
        (!nomor.startsWith('62') || nomor.length < 10 || nomor.length > 15)) {
      tampilkanPesan(context,
          'Nomor WhatsApp harus format 62 diikuti nomor, contoh 6281234567890.');
      return;
    }

    setState(() => _menyimpan = true);
    try {
      final body = <String, dynamic>{
        'model': _model,
        'waNumber': nomor,
      };
      if (_apiKey.text.trim().isNotEmpty) {
        body['apiKey'] = _apiKey.text.trim();
      }
      await BotApi.putJson('/settings', body);
      if (!mounted) return;
      setState(() {
        if (_apiKey.text.trim().isNotEmpty) _hasApiKey = true;
        _apiKey.clear();
        _waNumber.text = nomor;
      });
      tampilkanPesan(context, 'Pengaturan tersimpan.');
    } catch (_) {
      if (!mounted) return;
      tampilkanPesan(context, 'Gagal menyimpan. Periksa Bot Manager di Termux.');
    } finally {
      if (mounted) setState(() => _menyimpan = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_memuat) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return TampilanError(pesan: _error!, onRetry: _muat);
    }

    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        children: [
          TextField(
            controller: _apiKey,
            obscureText: !_lihatKunci,
            autocorrect: false,
            enableSuggestions: false,
            decoration: InputDecoration(
              labelText: 'Kunci API AI Gateway',
              helperText: _hasApiKey
                  ? 'Kunci API sudah tersimpan. Kosongkan bila tidak diubah.'
                  : 'Belum ada kunci API tersimpan.',
              prefixIcon: const Icon(Icons.key_outlined),
              suffixIcon: IconButton(
                tooltip: _lihatKunci ? 'Sembunyikan' : 'Lihat',
                icon: Icon(
                    _lihatKunci ? Icons.visibility_off : Icons.visibility),
                onPressed: () => setState(() => _lihatKunci = !_lihatKunci),
              ),
            ),
          ),
          const SizedBox(height: 20),
          DropdownButtonFormField<String>(
            value: _model,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Model AI',
              prefixIcon: Icon(Icons.psychology_outlined),
            ),
            items: _daftarModel
                .map((m) => DropdownMenuItem(value: m, child: Text(m)))
                .toList(),
            onChanged: (nilai) {
              if (nilai != null) setState(() => _model = nilai);
            },
          ),
          const SizedBox(height: 20),
          TextField(
            controller: _waNumber,
            keyboardType: TextInputType.phone,
            decoration: const InputDecoration(
              labelText: 'Nomor WhatsApp Bot',
              hintText: '6281234567890',
              helperText: 'Format 62 diikuti nomor, tanpa tanda + dan spasi.',
              prefixIcon: Icon(Icons.phone_outlined),
            ),
          ),
          const SizedBox(height: 28),
          FilledButton.icon(
            onPressed: _menyimpan ? null : _simpan,
            icon: _menyimpan
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.save_outlined),
            label: const Text('Simpan Pengaturan'),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: _menyimpan ? null : _muat,
            icon: const Icon(Icons.refresh),
            label: const Text('Muat Ulang'),
          ),
        ],
      ),
    );
  }
}
