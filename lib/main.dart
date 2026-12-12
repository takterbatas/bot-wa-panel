import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_contacts/flutter_contacts.dart' as fc;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

const Color hijauWa = Color(0xFF128C7E);
const Color hijauTerang = Color(0xFF0B9B4D);
const Color hijauGelap = Color(0xFF056B3A);
const String alamatDefault = 'http://127.0.0.1:3030';
const String versiAplikasi = '2.0.1';
const int buildAplikasi = 14;
/// Latar kartu lembut yang mengikuti mode terang/gelap. Kartu berwarna
/// terang hardcode membuat teks bawaan (putih di mode gelap) tidak
/// terbaca, jadi semua kartu lembut wajib lewat helper ini.
Color latarLembut(BuildContext context, Color terang, Color gelap) =>
    Theme.of(context).brightness == Brightness.dark ? gelap : terang;

/// Warna teks sekunder yang terbaca di mode terang dan gelap.
Color teksSekunder(BuildContext context) =>
    Theme.of(context).colorScheme.onSurfaceVariant;

const String pesanManagerMati =
    'Bot Manager belum berjalan. Ketuk ikon Pemeriksaan Awal di Beranda '
    'lalu Aktifkan Sekarang, atau buka Termux dan jalankan: '
    'cd ~/bot-baileys && node manager.js';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Api.muatAlamat();
  await NotifikasiLokal.mulai();
  runApp(const BotWaPanelApp());
}

/// Notifikasi lokal (tanpa server push). Bekerja selama aplikasi tidak
/// ditutup paksa; pemicunya polling status berkala di Beranda.
class NotifikasiLokal {
  static final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  static bool _siap = false;
  static int _idBerikutnya = 100;

  static Future<void> mulai() async {
    try {
      const pengaturan = InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      );
      await _plugin.initialize(pengaturan);
      _siap = true;
      await mintaIzin();
    } catch (e) {
      _siap = false;
    }
  }

  static Future<bool> mintaIzin() async {
    try {
      final android = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      return await android?.requestNotificationsPermission() ?? false;
    } catch (e) {
      return false;
    }
  }

  static Future<void> tampil(String judul, String isi) async {
    if (!_siap) return;
    try {
      await _plugin.show(
        _idBerikutnya++,
        judul,
        isi,
        const NotificationDetails(
          android: AndroidNotificationDetails(
            'bot_wa_panel',
            'Bot WA Panel',
            channelDescription:
                'Peringatan bot terputus, pertanyaan belum terjawab, dan blast selesai',
            importance: Importance.high,
            priority: Priority.high,
            icon: '@mipmap/ic_launcher',
          ),
        ),
      );
    } catch (e) {
      // Notifikasi gagal tidak boleh mengganggu aplikasi.
    }
  }
}

/// Klien HTTP ke Bot Manager. Alamat server disimpan lokal dan bisa diganti
/// di halaman Pengaturan, jadi backend boleh pindah perangkat.
class Api {
  static String baseUrl = alamatDefault;

  static Future<void> muatAlamat() async {
    final prefs = await SharedPreferences.getInstance();
    baseUrl = prefs.getString('server_url') ?? alamatDefault;
  }

  static Future<void> simpanAlamat(String alamat) async {
    baseUrl = alamat.trim().replaceAll(RegExp(r'/+$'), '');
    if (baseUrl.isEmpty) baseUrl = alamatDefault;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('server_url', baseUrl);
  }

  static Uri _uri(String path) => Uri.parse('$baseUrl$path');

  static Map<String, dynamic> _decode(http.Response res) {
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('Server menjawab HTTP ${res.statusCode}');
    }
    final data = jsonDecode(res.body);
    if (data is Map<String, dynamic>) return data;
    return <String, dynamic>{};
  }

  static Future<Map<String, dynamic>> get(String path) async {
    final res = await http.get(_uri(path)).timeout(const Duration(seconds: 5));
    return _decode(res);
  }

  /// GET yang hasilnya bisa berupa daftar, bukan hanya objek.
  static Future<dynamic> getRaw(String path) async {
    final res = await http.get(_uri(path)).timeout(const Duration(seconds: 5));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('Server menjawab HTTP ${res.statusCode}');
    }
    return jsonDecode(res.body);
  }

  /// GET yang hasilnya teks mentah (mis. file CSV untuk export).
  static Future<String> getText(String path) async {
    final res = await http.get(_uri(path)).timeout(const Duration(seconds: 15));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('Server menjawab HTTP ${res.statusCode}');
    }
    return res.body;
  }

  static Future<Map<String, dynamic>> post(
    String path, [
    Map<String, dynamic>? body,
    Duration timeout = const Duration(seconds: 5),
  ]) async {
    final res = await http
        .post(
          _uri(path),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode(body ?? <String, dynamic>{}),
        )
        .timeout(timeout);
    return _decode(res);
  }

  static Future<Map<String, dynamic>> put(
    String path,
    Map<String, dynamic> body,
  ) async {
    final res = await http
        .put(
          _uri(path),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode(body),
        )
        .timeout(const Duration(seconds: 5));
    return _decode(res);
  }

  static Future<Map<String, dynamic>> delete(String path) async {
    final res =
        await http.delete(_uri(path)).timeout(const Duration(seconds: 5));
    return _decode(res);
  }
}

class StatusBot {
  final bool botRunning;
  final bool waConnected;
  final String? pairingCode;
  final String waNumber;
  final int? connectedAt;
  final int totalMessages;

  StatusBot({
    required this.botRunning,
    required this.waConnected,
    required this.pairingCode,
    required this.waNumber,
    required this.connectedAt,
    required this.totalMessages,
  });

  factory StatusBot.fromJson(Map<String, dynamic> json) {
    return StatusBot(
      botRunning: json['botRunning'] == true,
      waConnected: json['waConnected'] == true,
      pairingCode: json['pairingCode'] as String?,
      waNumber: (json['waNumber'] ?? '').toString(),
      connectedAt: (json['connectedAt'] as num?)?.toInt(),
      totalMessages: (json['totalMessages'] as num?)?.toInt() ?? 0,
    );
  }
}

class ChatItem {
  final int time;
  final String from;
  final String direction;
  final String text;

  ChatItem({
    required this.time,
    required this.from,
    required this.direction,
    required this.text,
  });

  factory ChatItem.fromJson(Map<String, dynamic> json) {
    return ChatItem(
      time: (json['time'] as num?)?.toInt() ?? 0,
      from: (json['from'] ?? '').toString(),
      direction: (json['direction'] ?? 'in').toString(),
      text: (json['text'] ?? '').toString(),
    );
  }

  bool get masuk => direction != 'out';
}

class KbFile {
  final String name;
  final int size;

  KbFile({required this.name, required this.size});

  factory KbFile.fromJson(Map<String, dynamic> json) {
    return KbFile(
      name: (json['name'] ?? '').toString(),
      size: (json['size'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Ambil daftar dari respons yang bisa berupa List langsung atau
/// Map dengan salah satu kunci yang diberikan.
List<Map<String, dynamic>> daftarDari(dynamic data, List<String> kunci) {
  dynamic raw = data;
  if (data is Map) {
    raw = null;
    for (final k in kunci) {
      if (data[k] is List) {
        raw = data[k];
        break;
      }
    }
  }
  if (raw is! List) return [];
  return raw.whereType<Map<String, dynamic>>().toList();
}

String formatNomor(String nomor) {
  final digit = nomor.replaceAll(RegExp(r'\D'), '');
  if (digit.isEmpty) return '-';
  return '+$digit';
}

String formatUkuran(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}

String duaDigit(int n) => n.toString().padLeft(2, '0');

String formatJam(int epochMs) {
  final t = DateTime.fromMillisecondsSinceEpoch(epochMs);
  return '${duaDigit(t.hour)}:${duaDigit(t.minute)}';
}

String formatTanggalJam(int epochMs) {
  const bulan = [
    'Januari',
    'Februari',
    'Maret',
    'April',
    'Mei',
    'Juni',
    'Juli',
    'Agustus',
    'September',
    'Oktober',
    'November',
    'Desember',
  ];
  final t = DateTime.fromMillisecondsSinceEpoch(epochMs);
  return '${t.day} ${bulan[t.month - 1]} ${t.year}, ${formatJam(epochMs)}';
}

String formatDurasi(int? connectedAt) {
  if (connectedAt == null) return '-';
  final d = DateTime.now().difference(
    DateTime.fromMillisecondsSinceEpoch(connectedAt),
  );
  if (d.inMinutes < 1) return 'baru saja';
  if (d.inHours < 1) return '${d.inMinutes} menit';
  if (d.inDays < 1) return '${d.inHours} jam ${d.inMinutes % 60} menit';
  return '${d.inDays} hari ${d.inHours % 24} jam';
}

void tampilPesan(BuildContext context, String pesan) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(pesan)),
  );
}

Future<bool> konfirmasi(
  BuildContext context,
  String judul,
  String isi,
  String tombolYa,
) async {
  final hasil = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(judul),
      content: Text(isi),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Batal'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(tombolYa),
        ),
      ],
    ),
  );
  return hasil == true;
}

/// Kunci PIN aplikasi, tersimpan lokal di HP (hash sederhana + garam,
/// PIN aslinya tidak disimpan). Ini penghalang orang iseng membuka panel,
/// bukan keamanan tingkat bank.
class KunciPin {
  static const String _kAktif = 'pin_aktif';
  static const String _kHash = 'pin_hash';
  static const String _kPanjang = 'pin_panjang';

  static String _hash(String pin) {
    var h = 5381;
    final bahan = 'bot-wa-panel:$pin';
    for (final c in bahan.codeUnits) {
      h = ((h << 5) + h + c) & 0x7fffffff;
    }
    return h.toRadixString(16);
  }

  static Future<bool> aktif() async {
    final prefs = await SharedPreferences.getInstance();
    return (prefs.getBool(_kAktif) ?? false) &&
        (prefs.getString(_kHash) ?? '').isNotEmpty;
  }

  static Future<bool> punyaPin() async {
    final prefs = await SharedPreferences.getInstance();
    return (prefs.getString(_kHash) ?? '').isNotEmpty;
  }

  static Future<int> panjang() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt(_kPanjang) ?? 4;
  }

  static Future<bool> cocok(String pin) async {
    final prefs = await SharedPreferences.getInstance();
    final tersimpan = prefs.getString(_kHash) ?? '';
    return tersimpan.isNotEmpty && tersimpan == _hash(pin);
  }

  static Future<void> simpan(String pin) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kHash, _hash(pin));
    await prefs.setInt(_kPanjang, pin.length);
    await prefs.setBool(_kAktif, true);
  }

  static Future<void> setAktif(bool nilai) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kAktif, nilai);
  }

  static Future<void> hapus() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_kHash);
    await prefs.remove(_kPanjang);
    await prefs.setBool(_kAktif, false);
  }
}

/// Gerbang PIN: bila kunci PIN aktif, layar PIN tampil sebelum Beranda.
class GerbangPin extends StatefulWidget {
  const GerbangPin({super.key});

  @override
  State<GerbangPin> createState() => _GerbangPinState();
}

class _GerbangPinState extends State<GerbangPin> {
  bool? _terkunci;

  @override
  void initState() {
    super.initState();
    KunciPin.aktif().then((aktif) {
      if (mounted) setState(() => _terkunci = aktif);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_terkunci == null) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }
    if (_terkunci!) {
      return PinPadPage(
        onBerhasil: () => setState(() => _terkunci = false),
      );
    }
    return const HomeShell();
  }
}

/// Layar PIN pad layar penuh: titik PIN + keypad angka.
class PinPadPage extends StatefulWidget {
  final VoidCallback onBerhasil;

  const PinPadPage({super.key, required this.onBerhasil});

  @override
  State<PinPadPage> createState() => _PinPadPageState();
}

class _PinPadPageState extends State<PinPadPage> {
  String _pin = '';
  int _panjang = 4;
  String? _pesan;

  @override
  void initState() {
    super.initState();
    KunciPin.panjang().then((p) {
      if (mounted) setState(() => _panjang = p);
    });
  }

  Future<void> _tekan(String angka) async {
    if (_pin.length >= _panjang) return;
    setState(() {
      _pin += angka;
      _pesan = null;
    });
    if (_pin.length == _panjang) {
      final benar = await KunciPin.cocok(_pin);
      if (!mounted) return;
      if (benar) {
        widget.onBerhasil();
      } else {
        setState(() {
          _pin = '';
          _pesan = 'PIN salah, coba lagi';
        });
      }
    }
  }

  Widget _tombol(String label, VoidCallback onTap, {IconData? ikon}) {
    return SizedBox(
      width: 72,
      height: 72,
      child: Material(
        color: Theme.of(context).colorScheme.surface,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: Center(
            child: ikon != null
                ? Icon(ikon, size: 26)
                : Text(
                    label,
                    style: const TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            const Spacer(),
            Container(
              width: 64,
              height: 64,
              decoration: const BoxDecoration(
                color: hijauTerang,
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.lock, color: Colors.white, size: 32),
            ),
            const SizedBox(height: 14),
            const Text(
              'Masukkan PIN',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 6),
            const Text('Bot WA Panel terkunci'),
            const SizedBox(height: 20),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 0; i < _panjang; i++)
                  Container(
                    width: 16,
                    height: 16,
                    margin: const EdgeInsets.symmetric(horizontal: 7),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: i < _pin.length
                          ? hijauTerang
                          : Colors.grey.shade400,
                    ),
                  ),
              ],
            ),
            SizedBox(
              height: 34,
              child: _pesan == null
                  ? null
                  : Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Text(
                        _pesan!,
                        style: const TextStyle(color: Colors.red),
                      ),
                    ),
            ),
            for (final baris in const [
              ['1', '2', '3'],
              ['4', '5', '6'],
              ['7', '8', '9'],
            ])
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (final angka in baris) ...[
                      _tombol(angka, () => _tekan(angka)),
                      const SizedBox(width: 18),
                    ],
                  ],
                ),
              ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const SizedBox(width: 72),
                  const SizedBox(width: 18),
                  _tombol('0', () => _tekan('0')),
                  const SizedBox(width: 18),
                  _tombol(
                    '',
                    () {
                      if (_pin.isNotEmpty) {
                        setState(
                            () => _pin = _pin.substring(0, _pin.length - 1));
                      }
                    },
                    ikon: Icons.backspace_outlined,
                  ),
                ],
              ),
            ),
            const Spacer(),
          ],
        ),
      ),
    );
  }
}

class BotWaPanelApp extends StatelessWidget {
  const BotWaPanelApp({super.key});

  ThemeData _tema(ColorScheme scheme) {
    final gelap = scheme.brightness == Brightness.dark;
    return ThemeData(
      colorScheme: scheme,
      scaffoldBackgroundColor:
          gelap ? const Color(0xFF101613) : const Color(0xFFF6F8F7),
      cardTheme: CardThemeData(
        elevation: 0,
        margin: const EdgeInsets.symmetric(vertical: 3),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: scheme.outlineVariant),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 60,
        backgroundColor: scheme.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysHide,
        iconTheme: WidgetStateProperty.all(const IconThemeData(size: 24)),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size.fromHeight(48),
          backgroundColor: hijauTerang,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          textStyle: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size.fromHeight(48),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          textStyle: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 14,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final schemeTerang = ColorScheme.fromSeed(
      seedColor: hijauWa,
      brightness: Brightness.light,
    );
    final schemeGelap = ColorScheme.fromSeed(
      seedColor: hijauWa,
      brightness: Brightness.dark,
    );
    return MaterialApp(
      title: 'AI WhatsApp Bot Manager',
      debugShowCheckedModeBanner: false,
      theme: _tema(schemeTerang),
      darkTheme: _tema(schemeGelap),
      themeMode: ThemeMode.system,
      builder: (context, child) {
        final scheme = Theme.of(context).colorScheme;
        final gelap = scheme.brightness == Brightness.dark;
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: SystemUiOverlayStyle(
            statusBarColor: hijauTerang,
            statusBarIconBrightness: Brightness.light,
            statusBarBrightness: Brightness.dark,
            systemNavigationBarColor: scheme.surface,
            systemNavigationBarDividerColor: scheme.surface,
            systemNavigationBarIconBrightness:
                gelap ? Brightness.light : Brightness.dark,
          ),
          child: child ?? const SizedBox.shrink(),
        );
      },
      home: const GerbangPin(),
    );
  }
}

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final gelap = scheme.brightness == Brightness.dark;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle(
        statusBarColor: hijauTerang,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
        systemNavigationBarColor: scheme.surface,
        systemNavigationBarDividerColor: scheme.surface,
        systemNavigationBarIconBrightness:
            gelap ? Brightness.light : Brightness.dark,
      ),
      child: Scaffold(
      body: IndexedStack(
        index: _index,
        children: const [
          BerandaPage(),
          LogPage(tampilKembali: false),
          PengaturanPage(tampilKembali: false),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        height: 60,
        backgroundColor: scheme.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysHide,
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_outlined, size: 24),
            selectedIcon: Icon(Icons.home, size: 24),
            label: 'Beranda',
            tooltip: 'Beranda',
          ),
          NavigationDestination(
            icon: Icon(Icons.chat_bubble_outline, size: 24),
            selectedIcon: Icon(Icons.chat_bubble, size: 24),
            label: 'Log',
            tooltip: 'Log',
          ),
          NavigationDestination(
            icon: Icon(Icons.settings_outlined, size: 24),
            selectedIcon: Icon(Icons.settings, size: 24),
            label: 'Pengaturan',
            tooltip: 'Pengaturan',
          ),
        ],
      ),
      ),
    );
  }
}

AppBar appBarHijau(String judul, {List<Widget>? actions}) {
  return AppBar(
    title: Text(
      judul,
      style: const TextStyle(fontWeight: FontWeight.w700, color: Colors.white),
    ),
    backgroundColor: hijauTerang,
    foregroundColor: Colors.white,
    systemOverlayStyle: const SystemUiOverlayStyle(
      statusBarColor: hijauTerang,
      statusBarIconBrightness: Brightness.light,
      statusBarBrightness: Brightness.dark,
    ),
    actions: actions,
  );
}

class KartuError extends StatelessWidget {
  final String pesan;
  final VoidCallback onCobaLagi;

  const KartuError({super.key, required this.pesan, required this.onCobaLagi});

  @override
  Widget build(BuildContext context) {
    return Card(
      color: latarLembut(
        context,
        const Color(0xFFFFF3E0),
        const Color(0xFF3E2A12),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.cloud_off, color: Color(0xFFE65100)),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    pesan,
                    style: const TextStyle(fontSize: 15),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: onCobaLagi,
              icon: const Icon(Icons.refresh),
              label: const Text('Coba Lagi'),
            ),
          ],
        ),
      ),
    );
  }
}


// ---------------------------------------------------------------------------
// Pemeriksaan awal + aktivasi mudah lewat intent resmi Termux.
// Pengguna awam tidak perlu membuka Termux dan mengetik kode setelah
// HP mati/restart: cukup ketuk Aktifkan Sekarang di modal pemeriksaan.
// ---------------------------------------------------------------------------

class HasilPemeriksaan {
  final bool managerTerhubung;
  final bool botBerjalan;
  final bool waTerhubung;
  final bool kunciTerisi;

  const HasilPemeriksaan({
    required this.managerTerhubung,
    required this.botBerjalan,
    required this.waTerhubung,
    required this.kunciTerisi,
  });

  bool get semuaBeres =>
      managerTerhubung && botBerjalan && waTerhubung && kunciTerisi;
}

Future<HasilPemeriksaan> periksaAwal() async {
  var manager = false;
  var berjalan = false;
  var wa = false;
  var kunci = false;
  try {
    final status = await Api.get('/status');
    manager = true;
    berjalan = status['botRunning'] == true;
    wa = status['waConnected'] == true;
    try {
      final settings = await Api.get('/settings');
      kunci = settings['hasApiKey'] == true;
    } catch (e) {
      // Kunci dianggap belum terisi bila pengaturan tidak terbaca.
    }
  } catch (e) {
    manager = false;
  }
  return HasilPemeriksaan(
    managerTerhubung: manager,
    botBerjalan: berjalan,
    waTerhubung: wa,
    kunciTerisi: kunci,
  );
}

/// Saluran ke kode Android (MainActivity) untuk izin runtime Termux.
const MethodChannel _saluranTermux = MethodChannel('bot_wa_panel/termux');

/// Minta izin runtime com.termux.permission.RUN_COMMAND. Izin ini
/// berbahaya (dangerous) sehingga Android tidak memberikannya hanya
/// karena tercantum di manifest: harus diminta saat aplikasi berjalan,
/// kalau tidak intent RUN_COMMAND diabaikan/ditolak diam-diam dan
/// tombol Aktifkan tidak menyalakan apa pun.
Future<bool> mintaIzinRunCommand() async {
  try {
    final hasil =
        await _saluranTermux.invokeMethod<bool>('mintaIzinRunCommand');
    return hasil ?? false;
  } catch (e) {
    return false;
  }
}

/// Buka Pengaturan > Aplikasi > Bot WA Panel agar pengguna memberi izin
/// "Jalankan perintah di lingkungan Termux" secara manual.
Future<void> bukaPengaturanAplikasi() async {
  try {
    await _saluranTermux.invokeMethod<bool>('bukaPengaturanAplikasi');
  } catch (e) {
    // Abaikan: pesan di modal sudah menjelaskan jalurnya manual.
  }
}

/// Buka aplikasi Termux (launcher-nya) tanpa mengetik apa pun. Dipakai
/// bila Termux pernah di-force-stop: Android memblokir intent ke aplikasi
/// yang force-stop sampai pengguna membukanya sekali secara manual.
Future<void> bukaTermux() async {
  try {
    await _saluranTermux.invokeMethod<bool>('bukaTermux');
  } catch (e) {
    // Abaikan: pesan di modal sudah menjelaskan langkah manualnya.
  }
}

/// Menyalakan Bot Manager + bot di Termux lewat intent RUN_COMMAND resmi
/// Termux, tanpa pengguna mengetik apa pun. Intent dikirim dari kode
/// native (MainActivity) sebagai intent EKSPLISIT ke komponen service
/// com.termux.app.RunCommandService dengan startService, karena
/// RUN_COMMAND adalah service, bukan activity: mengirimnya sebagai
/// intent activity (action + package saja) tidak akan pernah sampai.
/// Syarat sekali saja di Termux: allow-external-apps=true di
/// ~/.termux/termux.properties (ada di Panduan Instalasi).
/// Mengembalikan false bila izin runtime RUN_COMMAND ditolak pengguna;
/// melempar error bila intent gagal dikirim (mis. Termux belum
/// terinstall atau sedang force-stop).
Future<bool> aktifkanLewatTermux() async {
  final diizinkan = await mintaIzinRunCommand();
  if (!diizinkan) return false;
  const perintah =
      'termux-wake-lock; cd ~/bot-baileys && '
      '(curl -s -m 3 http://127.0.0.1:3030/status >/dev/null || '
      '(nohup node manager.js > manager.log 2>&1 & sleep 3)); '
      'curl -s -X POST http://127.0.0.1:3030/start';
  final terkirim = await _saluranTermux.invokeMethod<bool>(
    'jalankanPerintahTermux',
    <String, dynamic>{'perintah': perintah},
  );
  if (terkirim != true) {
    throw StateError('Intent RUN_COMMAND gagal dikirim ke Termux');
  }
  return true;
}

/// Tampilkan modal Pemeriksaan Awal. Bila [hanyaBilaBelumBeres] true
/// (dipakai saat aplikasi dibuka), modal tidak tampil bila semua beres.
Future<void> tampilPemeriksaanAwal(
  BuildContext context, {
  bool hanyaBilaBelumBeres = false,
}) async {
  HasilPemeriksaan? awal;
  if (hanyaBilaBelumBeres) {
    awal = await periksaAwal();
    if (awal.semuaBeres || !context.mounted) return;
  }
  if (!context.mounted) return;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => PemeriksaanAwalSheet(hasilAwal: awal),
  );
}

class PemeriksaanAwalSheet extends StatefulWidget {
  final HasilPemeriksaan? hasilAwal;

  const PemeriksaanAwalSheet({super.key, this.hasilAwal});

  @override
  State<PemeriksaanAwalSheet> createState() => _PemeriksaanAwalSheetState();
}

class _PemeriksaanAwalSheetState extends State<PemeriksaanAwalSheet> {
  HasilPemeriksaan? _hasil;
  bool _memeriksa = true;
  bool _mengaktifkan = false;
  String? _pesanGagal;
  bool _izinTermuxDitolak = false;
  bool _aktivasiGagal = false;
  Timer? _timerPolling;
  int _percobaanPolling = 0;

  @override
  void initState() {
    super.initState();
    _hasil = widget.hasilAwal;
    _periksa();
  }

  @override
  void dispose() {
    _timerPolling?.cancel();
    super.dispose();
  }

  Future<void> _periksa() async {
    if (mounted) setState(() => _memeriksa = true);
    final hasil = await periksaAwal();
    if (!mounted) return;
    setState(() {
      _hasil = hasil;
      _memeriksa = false;
      if (hasil.managerTerhubung) {
        _mengaktifkan = false;
        _pesanGagal = null;
        _izinTermuxDitolak = false;
        _aktivasiGagal = false;
        _timerPolling?.cancel();
      }
    });
  }

  Future<void> _aktifkan() async {
    setState(() {
      _mengaktifkan = true;
      _pesanGagal = null;
      _izinTermuxDitolak = false;
      _aktivasiGagal = false;
      _percobaanPolling = 0;
    });
    try {
      final terkirim = await aktifkanLewatTermux();
      if (!terkirim) {
        if (!mounted) return;
        setState(() {
          _mengaktifkan = false;
          _izinTermuxDitolak = true;
          _pesanGagal =
              'Izin menjalankan perintah di Termux belum diberikan, '
              'jadi aplikasi tidak bisa menyalakan bot. Ketuk tombol '
              'di bawah, lalu buka Izin dan izinkan "Jalankan perintah '
              'di lingkungan Termux", sesudah itu ketuk Aktifkan '
              'Sekarang lagi.';
        });
        return;
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _mengaktifkan = false;
        _aktivasiGagal = true;
        _pesanGagal =
            'Tidak bisa memerintahkan Termux. Kemungkinan Termux belum '
            'terinstall, izin aplikasi luar belum diaktifkan, atau '
            'Termux pernah dihentikan paksa (force-stop). Buka aplikasi '
            'Termux sekali (tidak perlu mengetik apa pun), lalu kembali '
            'dan ketuk Aktifkan Sekarang lagi.';
      });
      return;
    }
    // Periksa ulang tiap 3 detik sampai Bot Manager terhubung.
    _timerPolling?.cancel();
    _timerPolling = Timer.periodic(const Duration(seconds: 3), (_) async {
      _percobaanPolling++;
      await _periksa();
      if (!mounted) return;
      if (_hasil?.managerTerhubung == true) {
        _timerPolling?.cancel();
      } else if (_percobaanPolling >= 10) {
        // 30 detik belum terhubung: kemungkinan izin sekali saja belum
        // diaktifkan di Termux (intent terkirim tapi diabaikan Termux).
        _timerPolling?.cancel();
        setState(() {
          _mengaktifkan = false;
          _aktivasiGagal = true;
          _pesanGagal =
              'Bot Manager belum juga terhubung. Bila Termux pernah '
              'dihentikan paksa (force-stop), Android memblokir perintah '
              'dari aplikasi ini sampai Termux dibuka manual. Buka '
              'aplikasi Termux sekali (tidak perlu mengetik apa pun), '
              'lalu kembali dan ketuk Aktifkan Sekarang lagi. Bila masih '
              'gagal, periksa izin aplikasi luar Termux (langkah sekali '
              'saja di Panduan Instalasi).';
        });
      }
    });
  }

  void _bukaHalaman(Widget halaman) {
    final nav = Navigator.of(context);
    nav.pop();
    nav.push(MaterialPageRoute(builder: (_) => halaman));
  }

  Widget _baris(
    String label,
    bool ok, {
    String? labelAksi,
    VoidCallback? onAksi,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Icon(
            ok ? Icons.check_circle : Icons.cancel_outlined,
            color: ok ? hijauTerang : Colors.red.shade400,
            size: 24,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(label, style: const TextStyle(fontSize: 15)),
          ),
          if (!ok && labelAksi != null)
            FilledButton(
              onPressed: _mengaktifkan ? null : onAksi,
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 44),
                padding: const EdgeInsets.symmetric(horizontal: 14),
              ),
              child: Text(labelAksi),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final hasil = _hasil;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 2, 18, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(Icons.fact_check, color: hijauGelap),
                SizedBox(width: 10),
                Text(
                  'Pemeriksaan Awal',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              hasil != null && hasil.semuaBeres
                  ? 'Semua beres. Bot siap bekerja.'
                  : 'Ada yang belum beres. Ketuk tombol di sampingnya, '
                      'tidak perlu mengetik kode di Termux.',
              style: const TextStyle(fontSize: 14, height: 1.35),
            ),
            const SizedBox(height: 10),
            if (_memeriksa && hasil == null)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 14),
                child: Row(
                  children: [
                    SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2.5),
                    ),
                    SizedBox(width: 10),
                    Text('Memeriksa...'),
                  ],
                ),
              )
            else if (hasil != null) ...[
              _baris(
                'Bot Manager',
                hasil.managerTerhubung,
                labelAksi: 'Aktifkan Sekarang',
                onAksi: _aktifkan,
              ),
              _baris(
                'Bot Berjalan',
                hasil.botBerjalan,
                labelAksi: 'Aktifkan Sekarang',
                onAksi: _aktifkan,
              ),
              _baris(
                'WhatsApp Terhubung',
                hasil.waTerhubung,
                labelAksi: 'Buka Halaman Bot',
                onAksi: () => _bukaHalaman(const BotPage()),
              ),
              _baris(
                'Kunci API',
                hasil.kunciTerisi,
                labelAksi: 'Isi Kunci API',
                onAksi: () => _bukaHalaman(
                  const PengaturanPage(tampilKembali: true),
                ),
              ),
            ],
            if (_mengaktifkan) ...[
              const SizedBox(height: 10),
              const Row(
                children: [
                  SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2.5),
                  ),
                  SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Mengaktifkan lewat Termux, memeriksa ulang '
                      'tiap 3 detik...',
                    ),
                  ),
                ],
              ),
            ],
            if (_pesanGagal != null) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: latarLembut(
                    context,
                    const Color(0xFFFFF3E0),
                    const Color(0xFF3E2A12),
                  ),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _pesanGagal!,
                      style: const TextStyle(fontSize: 14, height: 1.35),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        if (_aktivasiGagal)
                          FilledButton.icon(
                            onPressed: bukaTermux,
                            icon: const Icon(Icons.terminal),
                            label: const Text('Buka Termux'),
                          ),
                        if (_izinTermuxDitolak)
                          FilledButton.icon(
                            onPressed: bukaPengaturanAplikasi,
                            icon: const Icon(Icons.settings),
                            label: const Text('Buka Pengaturan Aplikasi'),
                          ),
                        FilledButton.icon(
                          onPressed: () =>
                              _bukaHalaman(const PanduanPage()),
                          icon: const Icon(Icons.menu_book),
                          label: const Text('Buka Panduan Instalasi'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Nanti'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _memeriksa ? null : _periksa,
                    icon: const Icon(Icons.refresh),
                    label: const Text('Periksa Ulang'),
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

class BerandaPage extends StatefulWidget {
  const BerandaPage({super.key});

  @override
  State<BerandaPage> createState() => _BerandaPageState();
}

class _BerandaPageState extends State<BerandaPage> {
  StatusBot? _status;
  String? _error;
  Timer? _timer;
  bool _aksiBerjalan = false;
  // Keadaan sebelumnya untuk notifikasi lokal (null = belum ada acuan).
  bool? _waTerhubungSebelumnya;
  int? _belumTerjawabSebelumnya;
  String? _statusBlastSebelumnya;
  int _hitungPolling = 0;

  @override
  void initState() {
    super.initState();
    _muat();
    _timer = Timer.periodic(const Duration(seconds: 3), (_) => _muat());
    // Modal Pemeriksaan Awal: tampil hanya bila ada yang belum beres.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        tampilPemeriksaanAwal(context, hanyaBilaBelumBeres: true);
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _muat() async {
    try {
      final data = await Api.get('/status');
      if (!mounted) return;
      final status = StatusBot.fromJson(data);
      if (_waTerhubungSebelumnya == true && !status.waConnected) {
        NotifikasiLokal.tampil(
          'WhatsApp terputus',
          'Bot tidak lagi terhubung ke WhatsApp. Buka aplikasi untuk menghubungkan ulang.',
        );
      }
      _waTerhubungSebelumnya = status.waConnected;
      setState(() {
        _status = status;
        _error = null;
      });
      // Cek pertanyaan belum terjawab & blast tiap ~9 detik.
      _hitungPolling++;
      if (_hitungPolling % 3 == 0) _cekNotifikasiLain();
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = pesanManagerMati);
    }
  }

  Future<void> _cekNotifikasiLain() async {
    try {
      final data = await Api.getRaw('/unanswered');
      final jumlah = daftarDari(data, ['unanswered', 'items', 'data']).length;
      if (_belumTerjawabSebelumnya != null &&
          jumlah > _belumTerjawabSebelumnya!) {
        NotifikasiLokal.tampil(
          'Pertanyaan belum terjawab',
          'Ada ${jumlah - _belumTerjawabSebelumnya!} pertanyaan baru yang belum bisa dijawab bot.',
        );
      }
      _belumTerjawabSebelumnya = jumlah;
    } catch (e) {
      // Endpoint belum tersedia / manager mati: abaikan.
    }
    try {
      final data = await Api.get('/blast');
      final raw = data['campaign'];
      final statusBlast =
          raw is Map<String, dynamic> ? (raw['status'] ?? '').toString() : '';
      if (_statusBlastSebelumnya != null &&
          _statusBlastSebelumnya != 'done' &&
          statusBlast == 'done') {
        final sent = raw is Map<String, dynamic>
            ? ((raw['sent'] as num?)?.toInt() ?? 0)
            : 0;
        NotifikasiLokal.tampil(
          'Blast selesai',
          'Pengiriman blast selesai, $sent pesan terkirim.',
        );
      }
      _statusBlastSebelumnya = statusBlast;
    } catch (e) {
      // Abaikan, dicoba lagi polling berikutnya.
    }
  }

  Future<void> _toggleBot(bool nyalakan) async {
    if (_aksiBerjalan) return;
    setState(() => _aksiBerjalan = true);
    try {
      await Api.post(nyalakan ? '/start' : '/stop');
      await _muat();
    } catch (e) {
      if (mounted) tampilPesan(context, pesanManagerMati);
    } finally {
      if (mounted) setState(() => _aksiBerjalan = false);
    }
  }

  void _buka(Widget halaman) {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => halaman),
    );
  }

  @override
  Widget build(BuildContext context) {
    final status = _status;
    final aktif = status?.botRunning ?? false;
    final terhubung = status?.waConnected ?? false;
    return ListView(
      padding: EdgeInsets.zero,
      children: [
        Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              colors: [hijauGelap, hijauTerang],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
          ),
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
              child: Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: const BoxDecoration(
                      color: Colors.white,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.smart_toy,
                      size: 26,
                      color: hijauGelap,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: const [
                        Text(
                          'AI WhatsApp Bot Manager',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        SizedBox(height: 2),
                        Text(
                          'Satu Mesin, Banyak Kemungkinan',
                          style: TextStyle(color: Colors.white, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Pemeriksaan Awal',
                    icon: const Icon(Icons.fact_check, color: Colors.white),
                    onPressed: () => tampilPemeriksaanAwal(context),
                  ),
                ],
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 14),
          child: Column(
            children: [
              if (_error != null && status == null) ...[
                KartuError(pesan: _error!, onCobaLagi: _muat),
                const SizedBox(height: 10),
              ],
              Card(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 7,
                  ),
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 18,
                        backgroundColor:
                            aktif ? hijauTerang : Colors.grey.shade400,
                        child: Icon(
                          aktif ? Icons.check : Icons.power_settings_new,
                          color: Colors.white,
                          size: 21,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              aktif ? 'Bot Aktif' : 'Bot Tidak Aktif',
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              terhubung
                                  ? 'Terhubung ke WhatsApp'
                                  : 'Belum terhubung ke WhatsApp',
                              style: TextStyle(
                                color: teksSekunder(context),
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Switch(
                        value: aktif,
                        onChanged: _aksiBerjalan ? null : _toggleBot,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),
              GridView.count(
                crossAxisCount: 3,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 7,
                crossAxisSpacing: 7,
                childAspectRatio: 1.08,
                children: [
                  _MenuKartu(
                    ikon: Icons.smart_toy,
                    warna: const Color(0xFF1565C0),
                    latar: const Color(0xFFE3F0FC),
                    judul: 'Bot',
                    onTap: () => _buka(const BotPage()),
                  ),
                  _MenuKartu(
                    ikon: Icons.forum,
                    warna: const Color(0xFF1976D2),
                    latar: const Color(0xFFE3F0FC),
                    judul: 'Prompt',
                    onTap: () => _buka(const PromptPage()),
                  ),
                  _MenuKartu(
                    ikon: Icons.storage,
                    warna: const Color(0xFF7B1FA2),
                    latar: const Color(0xFFF3E8FA),
                    judul: 'Knowledge Base',
                    onTap: () => _buka(const KnowledgePage()),
                  ),
                  _MenuKartu(
                    ikon: Icons.description,
                    warna: hijauGelap,
                    latar: const Color(0xFFE2F4E6),
                    judul: 'Log',
                    onTap: () => _buka(const LogPage(tampilKembali: true)),
                  ),
                  _MenuKartu(
                    ikon: Icons.campaign,
                    warna: const Color(0xFFE65100),
                    latar: const Color(0xFFFFF0E0),
                    judul: 'Blast & Jadwal',
                    onTap: () => _buka(const BlastJadwalPage()),
                  ),
                  _MenuKartu(
                    ikon: Icons.list_alt,
                    warna: const Color(0xFF6A1B9A),
                    latar: const Color(0xFFF3E5F5),
                    judul: 'Menu & Kata Kunci',
                    onTap: () => _buka(const MenuKataKunciPage()),
                  ),
                  _MenuKartu(
                    ikon: Icons.menu_book,
                    warna: const Color(0xFF00695C),
                    latar: const Color(0xFFE0F2F1),
                    judul: 'Panduan Instalasi',
                    onTap: () => _buka(const PanduanPage()),
                  ),
                  _MenuKartu(
                    ikon: Icons.help_outline,
                    warna: const Color(0xFFAD1457),
                    latar: const Color(0xFFFCE4EC),
                    judul: 'Belum Terjawab',
                    onTap: () => _buka(const BelumTerjawabPage()),
                  ),
                  _MenuKartu(
                    ikon: Icons.science_outlined,
                    warna: const Color(0xFF00838F),
                    latar: const Color(0xFFE0F7FA),
                    judul: 'Tes Bot',
                    onTap: () => _buka(const TesBotPage()),
                  ),
                  _MenuKartu(
                    ikon: Icons.bar_chart,
                    warna: const Color(0xFF283593),
                    latar: const Color(0xFFE8EAF6),
                    judul: 'Statistik',
                    onTap: () => _buka(const StatistikPage()),
                  ),
                  _MenuKartu(
                    ikon: Icons.inventory_2_outlined,
                    warna: const Color(0xFF00838F),
                    latar: const Color(0xFFE0F7FA),
                    judul: 'Paket Contoh',
                    onTap: () => _buka(const PaketContohPage()),
                  ),
                  _MenuKartu(
                    ikon: Icons.settings,
                    warna: const Color(0xFF546E7A),
                    latar: const Color(0xFFEAF1F8),
                    judul: 'Pengaturan',
                    onTap: () =>
                        _buka(const PengaturanPage(tampilKembali: true)),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _MenuKartu extends StatelessWidget {
  final IconData ikon;
  final Color warna;
  final Color latar;
  final String judul;
  final VoidCallback onTap;

  const _MenuKartu({
    required this.ikon,
    required this.warna,
    required this.latar,
    required this.judul,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      color: latar,
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 6),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(ikon, size: 28, color: warna),
              const SizedBox(height: 4),
              Text(
                judul,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Color(0xFF1A1A1A),
                  fontSize: 12,
                  height: 1.1,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class BotPage extends StatefulWidget {
  const BotPage({super.key});

  @override
  State<BotPage> createState() => _BotPageState();
}

class _BotPageState extends State<BotPage> {
  StatusBot? _status;
  String? _error;
  Timer? _timer;
  bool _aksiBerjalan = false;
  bool _tampilKode = false;

  @override
  void initState() {
    super.initState();
    _muat();
    _timer = Timer.periodic(const Duration(seconds: 3), (_) => _muat());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _muat() async {
    try {
      final data = await Api.get('/status');
      if (!mounted) return;
      setState(() {
        _status = StatusBot.fromJson(data);
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = pesanManagerMati);
    }
  }

  Future<void> _aksi(String path, String pesanSukses) async {
    if (_aksiBerjalan) return;
    setState(() => _aksiBerjalan = true);
    try {
      await Api.post(path);
      if (mounted) tampilPesan(context, pesanSukses);
      await _muat();
    } catch (e) {
      if (mounted) tampilPesan(context, pesanManagerMati);
    } finally {
      if (mounted) setState(() => _aksiBerjalan = false);
    }
  }

  Future<void> _hubungkan() async {
    setState(() => _tampilKode = true);
    await _aksi('/pairing', 'Meminta kode pairing...');
  }

  Future<void> _hentikan() async {
    final yakin = await konfirmasi(
      context,
      'Hentikan Bot?',
      'Bot akan berhenti membalas pesan sampai dijalankan lagi.',
      'Hentikan',
    );
    if (yakin) await _aksi('/stop', 'Bot dihentikan');
  }

  @override
  Widget build(BuildContext context) {
    final status = _status;
    final aktif = status?.botRunning ?? false;
    final terhubung = status?.waConnected ?? false;
    final kode = status?.pairingCode;
    return Scaffold(
      appBar: appBarHijau('Bot'),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Row(
                children: [
                  Container(
                    width: 72,
                    height: 72,
                    decoration: const BoxDecoration(
                      color: Color(0xFF25D366),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.chat,
                      color: Colors.white,
                      size: 40,
                    ),
                  ),
                  const SizedBox(width: 16),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'WhatsApp Bot',
                          style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        SizedBox(height: 4),
                        Text(
                          'Kelola koneksi dan\nstatus bot Anda',
                          style: TextStyle(fontSize: 15),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          if (_error != null && status == null) ...[
            KartuError(pesan: _error!, onCobaLagi: _muat),
            const SizedBox(height: 14),
          ],
          Card(
            color: terhubung
                ? latarLembut(
                    context,
                    const Color(0xFFE2F4E6),
                    const Color(0xFF123524),
                  )
                : latarLembut(
                    context,
                    const Color(0xFFFFF3E0),
                    const Color(0xFF3E2A12),
                  ),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 22,
                    backgroundColor:
                        terhubung ? hijauTerang : Colors.orange.shade700,
                    child: Icon(
                      terhubung ? Icons.check : Icons.link_off,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          terhubung
                              ? 'Status: Aktif'
                              : (aktif
                                  ? 'Status: Menunggu Koneksi'
                                  : 'Status: Tidak Aktif'),
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          terhubung && status?.connectedAt != null
                              ? 'Terhubung pada: ${formatTanggalJam(status!.connectedAt!)}'
                              : 'WhatsApp belum terhubung',
                        ),
                      ],
                    ),
                  ),
                  const Icon(Icons.signal_cellular_alt, color: hijauGelap),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            onPressed: _aksiBerjalan ? null : _hubungkan,
            icon: const Icon(Icons.link),
            label: const Text('Hubungkan WhatsApp'),
          ),
          if (_tampilKode) ...[
            const SizedBox(height: 14),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  children: [
                    if (terhubung) ...[
                      const Icon(
                        Icons.check_circle,
                        color: hijauTerang,
                        size: 44,
                      ),
                      const SizedBox(height: 10),
                      const Text(
                        'WhatsApp sudah terhubung.',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ] else if (kode != null && kode.isNotEmpty) ...[
                      const Text(
                        'Kode pairing Anda:',
                        style: TextStyle(fontSize: 15),
                      ),
                      const SizedBox(height: 8),
                      SelectableText(
                        kode,
                        style: const TextStyle(
                          fontSize: 38,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 4,
                        ),
                      ),
                      const SizedBox(height: 10),
                      const Text(
                        'Di WhatsApp: Pengaturan > Perangkat tertaut > '
                        'Tautkan perangkat > Tautkan dengan nomor telepon, '
                        'lalu masukkan kode ini.',
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                        onPressed: () {
                          Clipboard.setData(ClipboardData(text: kode));
                          tampilPesan(context, 'Kode pairing disalin');
                        },
                        icon: const Icon(Icons.copy),
                        label: const Text('Salin Kode'),
                      ),
                    ] else ...[
                      const CircularProgressIndicator(),
                      const SizedBox(height: 12),
                      const Text(
                        'Meminta kode pairing, tunggu sebentar...',
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: (_aksiBerjalan || !aktif) ? null : _hentikan,
            icon: const Icon(Icons.stop),
            label: const Text('Hentikan Bot'),
            style: OutlinedButton.styleFrom(
              foregroundColor: Colors.red.shade700,
              backgroundColor: const Color(0xFFFFEBEE),
              side: BorderSide(color: Colors.red.shade300),
            ),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _aksiBerjalan
                ? null
                : () => _aksi('/start', 'Bot dijalankan'),
            icon: const Icon(Icons.play_arrow),
            label: const Text('Jalankan Bot'),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: _aksiBerjalan
                ? null
                : () => _aksi('/restart', 'Bot direstart'),
            icon: const Icon(Icons.restart_alt),
            label: const Text('Restart Bot'),
          ),
          const SizedBox(height: 24),
          const Text(
            'Informasi Koneksi',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 12),
          _BarisInfo(
            ikon: Icons.phone,
            label: 'Nomor WhatsApp',
            nilai: formatNomor(status?.waNumber ?? ''),
          ),
          _BarisInfo(
            ikon: Icons.schedule,
            label: 'Durasi Aktif',
            nilai: terhubung ? formatDurasi(status?.connectedAt) : '-',
          ),
          _BarisInfo(
            ikon: Icons.chat_bubble_outline,
            label: 'Total Pesan',
            nilai: '${status?.totalMessages ?? 0} pesan',
          ),
        ],
      ),
    );
  }
}

class _BarisInfo extends StatelessWidget {
  final IconData ikon;
  final String label;
  final String nilai;

  const _BarisInfo({
    required this.ikon,
    required this.label,
    required this.nilai,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        children: [
          Icon(ikon, size: 22, color: teksSekunder(context)),
          const SizedBox(width: 12),
          SizedBox(
            width: 150,
            child: Text(label, style: const TextStyle(fontSize: 15)),
          ),
          const Text(':  '),
          Expanded(
            child: Text(
              nilai,
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class PromptPage extends StatefulWidget {
  const PromptPage({super.key});

  @override
  State<PromptPage> createState() => _PromptPageState();
}

class _PromptPageState extends State<PromptPage> {
  final TextEditingController _controller = TextEditingController();
  bool _memuat = true;
  bool _menyimpan = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _controller.addListener(() => setState(() {}));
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
      final data = await Api.get('/prompt');
      if (!mounted) return;
      _controller.text = (data['text'] ?? '').toString();
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = pesanManagerMati);
    } finally {
      if (mounted) setState(() => _memuat = false);
    }
  }

  Future<void> _simpan() async {
    if (_menyimpan) return;
    setState(() => _menyimpan = true);
    try {
      await Api.put('/prompt', {'text': _controller.text});
      if (mounted) tampilPesan(context, 'Prompt tersimpan');
    } catch (e) {
      if (mounted) tampilPesan(context, pesanManagerMati);
    } finally {
      if (mounted) setState(() => _menyimpan = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: appBarHijau(
        'Prompt',
        actions: [
          IconButton(
            tooltip: 'Simpan',
            onPressed: _menyimpan ? null : _simpan,
            icon: const Icon(Icons.save),
          ),
        ],
      ),
      body: _memuat
          ? const Center(child: CircularProgressIndicator())
          : Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (_error != null) ...[
                    KartuError(pesan: _error!, onCobaLagi: _muat),
                    const SizedBox(height: 14),
                  ],
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: latarLembut(
                        context,
                        const Color(0xFFE3F0FC),
                        const Color(0xFF12283D),
                      ),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(Icons.info, color: Color(0xFF1565C0)),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Prompt berisi instruksi untuk AI, tentang peran, '
                            'gaya bahasa dan aturan menjawab.',
                            style: TextStyle(
                              color: latarLembut(
                                context,
                                const Color(0xFF0D47A1),
                                const Color(0xFF90CAF9),
                              ),
                              fontSize: 15,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),
                  const Text(
                    'Instruksi Prompt',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Expanded(
                    child: TextField(
                      controller: _controller,
                      expands: true,
                      maxLines: null,
                      minLines: null,
                      textAlignVertical: TextAlignVertical.top,
                      decoration: const InputDecoration(
                        hintText: 'Tulis instruksi untuk AI di sini...',
                        alignLabelWithHint: true,
                      ),
                      style: const TextStyle(fontSize: 16, height: 1.45),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerRight,
                    child: Text(
                      '${_controller.text.length} / 2000',
                      style: TextStyle(color: teksSekunder(context)),
                    ),
                  ),
                  const SizedBox(height: 10),
                  FilledButton.icon(
                    onPressed: _menyimpan ? null : _simpan,
                    icon: const Icon(Icons.save),
                    label: Text(_menyimpan ? 'Menyimpan...' : 'Simpan Prompt'),
                  ),
                ],
              ),
            ),
    );
  }
}

class KnowledgePage extends StatefulWidget {
  /// Teks awalan yang ditambahkan di akhir editor setelah data dimuat,
  /// dipakai dari halaman Belum Terjawab.
  final String? teksAwal;

  const KnowledgePage({super.key, this.teksAwal});

  @override
  State<KnowledgePage> createState() => _KnowledgePageState();
}

class _KnowledgePageState extends State<KnowledgePage> {
  final TextEditingController _controller = TextEditingController();
  List<KbFile> _files = [];
  bool _memuat = true;
  bool _menyimpan = false;
  bool _mengupload = false;
  String? _error;
  String _mode = 'editor';

  @override
  void initState() {
    super.initState();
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
      final data = await Api.get('/knowledge');
      final fileData = await Api.get('/knowledge/files');
      if (!mounted) return;
      var isi = (data['text'] ?? '').toString();
      final awal = widget.teksAwal;
      if (awal != null && awal.isNotEmpty && !isi.contains(awal.trim())) {
        isi = isi.isEmpty ? awal : '$isi\n\n$awal';
      }
      _controller.text = isi;
      _controller.selection =
          TextSelection.collapsed(offset: _controller.text.length);
      final daftar = (fileData['files'] as List?) ?? [];
      setState(() {
        _files = daftar
            .whereType<Map<String, dynamic>>()
            .map(KbFile.fromJson)
            .toList();
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = pesanManagerMati);
    } finally {
      if (mounted) setState(() => _memuat = false);
    }
  }

  Future<void> _muatFiles() async {
    try {
      final fileData = await Api.get('/knowledge/files');
      if (!mounted) return;
      final daftar = (fileData['files'] as List?) ?? [];
      setState(() {
        _files = daftar
            .whereType<Map<String, dynamic>>()
            .map(KbFile.fromJson)
            .toList();
      });
    } catch (e) {
      // Daftar file gagal dimuat tidak menghalangi editor.
    }
  }

  Future<void> _simpanIndeksUlang() async {
    if (_menyimpan) return;
    setState(() => _menyimpan = true);
    try {
      await Api.put('/knowledge', {'text': _controller.text});
      final hasil = await Api.post('/knowledge/reindex');
      if (!mounted) return;
      final chunks = (hasil['chunks'] as num?)?.toInt();
      tampilPesan(
        context,
        chunks == null
            ? 'Knowledge base tersimpan dan diindeks ulang'
            : 'Tersimpan, $chunks potongan pengetahuan terindeks',
      );
    } catch (e) {
      if (mounted) tampilPesan(context, pesanManagerMati);
    } finally {
      if (mounted) setState(() => _menyimpan = false);
    }
  }

  Future<void> _upload() async {
    setState(() => _mode = 'upload');
    if (_mengupload) return;
    try {
      final hasil = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['txt', 'md', 'csv', 'json', 'pdf'],
        withData: true,
      );
      if (hasil == null || hasil.files.isEmpty) return;
      final file = hasil.files.first;
      final bytes = file.bytes;
      if (bytes == null) {
        if (mounted) tampilPesan(context, 'File tidak bisa dibaca');
        return;
      }
      setState(() => _mengupload = true);
      final respons = await Api.post(
        '/knowledge/upload',
        {'name': file.name, 'base64': base64Encode(bytes)},
        const Duration(seconds: 30),
      );
      if (!mounted) return;
      final chars = (respons['chars'] as num?)?.toInt();
      tampilPesan(
        context,
        chars == null
            ? '${file.name} terupload'
            : '${file.name} terupload, $chars karakter masuk knowledge base',
      );
      await _muatFiles();
      final data = await Api.get('/knowledge');
      if (!mounted) return;
      _controller.text = (data['text'] ?? '').toString();
    } catch (e) {
      if (mounted) tampilPesan(context, 'Upload gagal: $e');
    } finally {
      if (mounted) setState(() => _mengupload = false);
    }
  }

  Future<void> _paste() async {
    setState(() => _mode = 'paste');
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final teks = data?.text ?? '';
    if (teks.isEmpty) {
      if (mounted) tampilPesan(context, 'Clipboard kosong');
      return;
    }
    final sekarang = _controller.text;
    _controller.text =
        sekarang.isEmpty ? teks : '$sekarang\n\n$teks';
    _controller.selection = TextSelection.collapsed(
      offset: _controller.text.length,
    );
    if (mounted) {
      tampilPesan(context, 'Teks ditempel ke editor, jangan lupa simpan');
    }
  }

  Future<void> _hapusFile(KbFile file) async {
    final yakin = await konfirmasi(
      context,
      'Hapus file?',
      '${file.name} akan dihapus dari daftar knowledge base.',
      'Hapus',
    );
    if (!yakin) return;
    try {
      await Api.delete(
        '/knowledge/files?name=${Uri.encodeQueryComponent(file.name)}',
      );
      if (!mounted) return;
      tampilPesan(context, '${file.name} dihapus');
      await _muatFiles();
    } catch (e) {
      if (mounted) tampilPesan(context, pesanManagerMati);
    }
  }

  Widget _chip(String mode, IconData ikon, String label, VoidCallback aksi) {
    final terpilih = _mode == mode;
    return ChoiceChip(
      avatar: Icon(
        ikon,
        size: 19,
        color: terpilih ? Colors.white : teksSekunder(context),
      ),
      label: Text(label),
      selected: terpilih,
      showCheckmark: false,
      selectedColor: hijauTerang,
      labelStyle: TextStyle(
        color: terpilih ? Colors.white : Colors.grey.shade900,
        fontWeight: FontWeight.w600,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      onSelected: (_) => aksi(),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: appBarHijau(
        'Knowledge Base',
        actions: [
          IconButton(
            tooltip: 'Simpan & Indeks Ulang',
            onPressed: _menyimpan ? null : _simpanIndeksUlang,
            icon: const Icon(Icons.save),
          ),
        ],
      ),
      body: _memuat
          ? const Center(child: CircularProgressIndicator())
          : Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (_error != null) ...[
                    KartuError(pesan: _error!, onCobaLagi: _muat),
                    const SizedBox(height: 14),
                  ],
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      _chip(
                        'editor',
                        Icons.description_outlined,
                        'Editor',
                        () => setState(() => _mode = 'editor'),
                      ),
                      _chip(
                        'upload',
                        Icons.upload_file,
                        _mengupload ? 'Mengupload...' : 'Upload',
                        _upload,
                      ),
                      _chip(
                        'paste',
                        Icons.content_paste,
                        'Paste',
                        _paste,
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Expanded(
                    child: TextField(
                      controller: _controller,
                      expands: true,
                      maxLines: null,
                      minLines: null,
                      textAlignVertical: TextAlignVertical.top,
                      decoration: const InputDecoration(
                        hintText:
                            'Tulis atau tempel sumber pengetahuan bot di sini...',
                        alignLabelWithHint: true,
                      ),
                      style: const TextStyle(fontSize: 16, height: 1.45),
                    ),
                  ),
                  if (_files.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 170),
                      child: ListView.separated(
                        shrinkWrap: true,
                        itemCount: _files.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 8),
                        itemBuilder: (context, i) {
                          final file = _files[i];
                          final pdf = file.name.toLowerCase().endsWith('.pdf');
                          return Card(
                            child: ListTile(
                              minTileHeight: 56,
                              leading: Icon(
                                pdf
                                    ? Icons.picture_as_pdf
                                    : Icons.description,
                                color: pdf
                                    ? Colors.red.shade700
                                    : hijauGelap,
                                size: 32,
                              ),
                              title: Text(
                                file.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              subtitle: Text(formatUkuran(file.size)),
                              trailing: IconButton(
                                tooltip: 'Hapus',
                                onPressed: () => _hapusFile(file),
                                icon: const Icon(Icons.close),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  FilledButton.icon(
                    onPressed: _menyimpan ? null : _simpanIndeksUlang,
                    icon: const Icon(Icons.sync),
                    label: Text(
                      _menyimpan
                          ? 'Menyimpan & Mengindeks...'
                          : 'Simpan & Indeks Ulang',
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}

class LogPage extends StatefulWidget {
  final bool tampilKembali;

  const LogPage({super.key, required this.tampilKembali});

  @override
  State<LogPage> createState() => _LogPageState();
}

class _LogPageState extends State<LogPage> {
  List<ChatItem> _chats = [];
  String _filter = 'semua';
  String? _error;
  bool _memuatAwal = true;
  Timer? _timer;
  final ScrollController _scroll = ScrollController();
  int _jumlahTerakhir = -1;

  @override
  void initState() {
    super.initState();
    _muat();
    _timer = Timer.periodic(const Duration(seconds: 3), (_) => _muat());
  }

  @override
  void dispose() {
    _timer?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _muat() async {
    try {
      final data = await Api.get('/chats');
      if (!mounted) return;
      final daftar = (data['chats'] as List?) ?? [];
      setState(() {
        _chats = daftar
            .whereType<Map<String, dynamic>>()
            .map(ChatItem.fromJson)
            .toList();
        _error = null;
        _memuatAwal = false;
      });
      if (_chats.length != _jumlahTerakhir) {
        _jumlahTerakhir = _chats.length;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_scroll.hasClients) {
            _scroll.jumpTo(_scroll.position.maxScrollExtent);
          }
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = pesanManagerMati;
        _memuatAwal = false;
      });
    }
  }

  List<ChatItem> get _tampil {
    if (_filter == 'masuk') return _chats.where((c) => c.masuk).toList();
    if (_filter == 'keluar') return _chats.where((c) => !c.masuk).toList();
    return _chats;
  }

  int get _hariIni {
    final sekarang = DateTime.now();
    return _chats.where((c) {
      final t = DateTime.fromMillisecondsSinceEpoch(c.time);
      return t.year == sekarang.year &&
          t.month == sekarang.month &&
          t.day == sekarang.day;
    }).length;
  }

  Widget _chipFilter(String nilai, String label) {
    final terpilih = _filter == nilai;
    return ChoiceChip(
      label: Text(label),
      selected: terpilih,
      showCheckmark: false,
      selectedColor: hijauTerang,
      labelStyle: TextStyle(
        color: terpilih ? Colors.white : Colors.grey.shade900,
        fontWeight: FontWeight.w600,
        fontSize: 15,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      onSelected: (_) => setState(() => _filter = nilai),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tampil = _tampil;
    final isi = Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
          child: Row(
            children: [
              _chipFilter('semua', 'Semua'),
              const SizedBox(width: 10),
              _chipFilter('masuk', 'Masuk'),
              const SizedBox(width: 10),
              _chipFilter('keluar', 'Keluar'),
            ],
          ),
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
            child: KartuError(pesan: _error!, onCobaLagi: _muat),
          ),
        Expanded(
          child: _memuatAwal
              ? const Center(child: CircularProgressIndicator())
              : tampil.isEmpty
                  ? const Center(
                      child: Padding(
                        padding: EdgeInsets.all(24),
                        child: Text(
                          'Belum ada riwayat chat.',
                          style: TextStyle(fontSize: 16),
                        ),
                      ),
                    )
                  : ListView.builder(
                      controller: _scroll,
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                      itemCount: tampil.length,
                      itemBuilder: (context, i) {
                        final chat = tampil[i];
                        final digit =
                            chat.from.replaceAll(RegExp(r'\D'), '');
                        return _GelembungChat(
                          chat: chat,
                          onTap: digit.isEmpty
                              ? null
                              : () => Navigator.of(context).push(
                                    MaterialPageRoute(
                                      builder: (_) =>
                                          ChatNomorPage(nomor: chat.from),
                                    ),
                                  ),
                        );
                      },
                    ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          child: Row(
            children: [
              Expanded(
                child: _KartuStatistik(
                  ikon: Icons.forum,
                  label: 'Total Chat',
                  nilai: '${_chats.length}',
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _KartuStatistik(
                  ikon: Icons.calendar_today,
                  label: 'Hari Ini',
                  nilai: '$_hariIni',
                ),
              ),
            ],
          ),
        ),
      ],
    );
    if (!widget.tampilKembali) {
      return Scaffold(
        appBar: appBarHijau('Log'),
        body: isi,
      );
    }
    return Scaffold(
      appBar: appBarHijau('Log'),
      body: isi,
    );
  }
}

class _GelembungChat extends StatelessWidget {
  final ChatItem chat;
  final String? label;
  final VoidCallback? onTap;

  const _GelembungChat({required this.chat, this.label, this.onTap});

  @override
  Widget build(BuildContext context) {
    final masuk = chat.masuk;
    final isi = Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        mainAxisAlignment:
            masuk ? MainAxisAlignment.start : MainAxisAlignment.end,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (masuk) ...[
            const CircleAvatar(
              radius: 20,
              backgroundColor: Color(0xFF25D366),
              child: Icon(Icons.chat, color: Colors.white, size: 20),
            ),
            const SizedBox(width: 10),
          ],
          Flexible(
            child: Container(
              constraints: BoxConstraints(
                maxWidth: MediaQuery.of(context).size.width * 0.72,
              ),
              padding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 10,
              ),
              decoration: BoxDecoration(
                color: masuk
                    ? latarLembut(
                        context,
                        Colors.white,
                        const Color(0xFF1F2C26),
                      )
                    : latarLembut(
                        context,
                        const Color(0xFFD9F5DF),
                        const Color(0xFF0B3D2E),
                      ),
                borderRadius: BorderRadius.only(
                  topLeft: Radius.circular(masuk ? 4 : 16),
                  topRight: Radius.circular(masuk ? 16 : 4),
                  bottomLeft: const Radius.circular(16),
                  bottomRight: const Radius.circular(16),
                ),
                border: Border.all(
                  color: latarLembut(
                    context,
                    Colors.grey.shade300,
                    Colors.grey.shade700,
                  ),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        label ?? (masuk ? 'Pengguna' : 'Bot'),
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 15,
                        ),
                      ),
                      const SizedBox(width: 18),
                      Text(
                        formatJam(chat.time),
                        style: TextStyle(
                          color: teksSekunder(context),
                          fontSize: 13,
                        ),
                      ),
                      if (!masuk) ...[
                        const SizedBox(width: 4),
                        const Icon(
                          Icons.done_all,
                          size: 16,
                          color: Color(0xFF34B7F1),
                        ),
                      ],
                    ],
                  ),
                  if (masuk && chat.from.isNotEmpty)
                    Text(
                      formatNomor(chat.from),
                      style: TextStyle(
                        color: teksSekunder(context),
                        fontSize: 12,
                      ),
                    ),
                  const SizedBox(height: 4),
                  SelectableText(
                    chat.text,
                    style: const TextStyle(fontSize: 15, height: 1.35),
                  ),
                ],
              ),
            ),
          ),
          if (!masuk) ...[
            const SizedBox(width: 10),
            const CircleAvatar(
              radius: 20,
              backgroundColor: Color(0xFF7B1FA2),
              child: Icon(Icons.smart_toy, color: Colors.white, size: 20),
            ),
          ],
        ],
      ),
    );
    if (onTap == null) return isi;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: isi,
    );
  }
}

class _KartuStatistik extends StatelessWidget {
  final IconData ikon;
  final String label;
  final String nilai;

  const _KartuStatistik({
    required this.ikon,
    required this.label,
    required this.nilai,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      color: latarLembut(
        context,
        const Color(0xFFF0F4F2),
        const Color(0xFF1B2420),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Icon(
              ikon,
              color: latarLembut(context, hijauGelap, const Color(0xFF4ADE80)),
              size: 30,
            ),
            const SizedBox(width: 12),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(color: teksSekunder(context)),
                ),
                Text(
                  nilai,
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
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

// ---------------------------------------------------------------------------
// Balas manual per nomor, Pertanyaan Belum Terjawab, Simulator Tes Bot
// ---------------------------------------------------------------------------

class ChatNomorPage extends StatefulWidget {
  final String nomor;

  const ChatNomorPage({super.key, required this.nomor});

  @override
  State<ChatNomorPage> createState() => _ChatNomorPageState();
}

class _ChatNomorPageState extends State<ChatNomorPage> {
  final _tulis = TextEditingController();
  final ScrollController _scroll = ScrollController();
  List<ChatItem> _chats = [];
  int? _aiDijedaSampai;
  bool _memuatAwal = true;
  bool _mengirim = false;
  String? _error;
  Timer? _timer;
  int _jumlahTerakhir = -1;

  String get _digit => widget.nomor.replaceAll(RegExp(r'\D'), '');

  @override
  void initState() {
    super.initState();
    _muat();
    _timer = Timer.periodic(const Duration(seconds: 3), (_) => _muat());
  }

  @override
  void dispose() {
    _timer?.cancel();
    _tulis.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _muat() async {
    try {
      final data = await Api.get('/chats');
      final daftar = (data['chats'] as List?) ?? [];
      final semua = daftar
          .whereType<Map<String, dynamic>>()
          .map(ChatItem.fromJson)
          .where((c) => c.from.replaceAll(RegExp(r'\D'), '') == _digit)
          .toList();
      int? dijeda;
      try {
        final jedaData = await Api.getRaw('/ai-paused');
        dijeda = _bacaJeda(jedaData);
      } catch (e) {
        // Status jeda tidak terbaca tidak menghalangi chat.
      }
      if (!mounted) return;
      setState(() {
        _chats = semua;
        _aiDijedaSampai = dijeda;
        _error = null;
        _memuatAwal = false;
      });
      if (_chats.length != _jumlahTerakhir) {
        _jumlahTerakhir = _chats.length;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_scroll.hasClients) {
            _scroll.jumpTo(_scroll.position.maxScrollExtent);
          }
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = pesanManagerMati;
        _memuatAwal = false;
      });
    }
  }

  int? _bacaJeda(dynamic data) {
    dynamic peta = data;
    if (data is Map) {
      peta = data['paused'] ?? data['aiPaused'] ?? data['data'] ?? data;
    }
    if (peta is Map) {
      for (final e in peta.entries) {
        if (e.key.toString().replaceAll(RegExp(r'\D'), '') == _digit) {
          final nilai = e.value;
          final sampai = nilai is num
              ? nilai.toInt()
              : int.tryParse(nilai.toString());
          if (sampai != null &&
              sampai > DateTime.now().millisecondsSinceEpoch) {
            return sampai;
          }
          return null;
        }
      }
    }
    if (peta is List) {
      for (final item in peta.whereType<Map<String, dynamic>>()) {
        final nomor =
            (item['number'] ?? item['from'] ?? '').toString();
        if (nomor.replaceAll(RegExp(r'\D'), '') == _digit) {
          final sampai =
              ((item['until'] ?? item['pausedUntil']) as num?)?.toInt();
          if (sampai != null &&
              sampai > DateTime.now().millisecondsSinceEpoch) {
            return sampai;
          }
        }
      }
    }
    return null;
  }

  Future<void> _kirim() async {
    final teks = _tulis.text.trim();
    if (teks.isEmpty || _mengirim) return;
    setState(() => _mengirim = true);
    try {
      await Api.post(
        '/send',
        {'to': _digit, 'text': teks, 'pauseHours': 24},
        const Duration(seconds: 30),
      );
      _tulis.clear();
      await _muat();
      if (mounted) {
        tampilPesan(context, 'Terkirim. AI dijeda 24 jam untuk nomor ini.');
      }
    } catch (e) {
      if (mounted) tampilPesan(context, 'Gagal mengirim. Periksa Bot Manager.');
    } finally {
      if (mounted) setState(() => _mengirim = false);
    }
  }

  Future<void> _aturJeda(int jam) async {
    try {
      await Api.post('/ai-pause', {'number': _digit, 'hours': jam});
      await _muat();
      if (mounted) {
        tampilPesan(
          context,
          jam == 0
              ? 'AI dinyalakan lagi untuk nomor ini'
              : 'AI dijeda $jam jam untuk nomor ini',
        );
      }
    } catch (e) {
      if (mounted) tampilPesan(context, pesanManagerMati);
    }
  }

  @override
  Widget build(BuildContext context) {
    final dijeda = _aiDijedaSampai;
    return Scaffold(
      appBar: appBarHijau(
        formatNomor(widget.nomor),
        actions: [
          PopupMenuButton<int>(
            tooltip: 'Jeda AI',
            icon: const Icon(Icons.smart_toy_outlined),
            onSelected: _aturJeda,
            itemBuilder: (context) => const [
              PopupMenuItem(value: 1, child: Text('Jeda AI 1 jam')),
              PopupMenuItem(value: 24, child: Text('Jeda AI 24 jam')),
              PopupMenuItem(value: 72, child: Text('Jeda AI 3 hari')),
              PopupMenuItem(value: 0, child: Text('Nyalakan AI lagi')),
            ],
          ),
        ],
      ),
      body: Column(
        children: [
          if (dijeda != null)
            Container(
              width: double.infinity,
              color: latarLembut(
                context,
                const Color(0xFFFFF8E1),
                const Color(0xFF3A2F10),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Text(
                'AI sedang dijeda untuk nomor ini sampai '
                '${formatTanggalJam(dijeda)}. Balasan manual Anda yang berlaku.',
                style: const TextStyle(fontSize: 13),
              ),
            ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
              child: KartuError(pesan: _error!, onCobaLagi: _muat),
            ),
          Expanded(
            child: _memuatAwal
                ? const Center(child: CircularProgressIndicator())
                : _chats.isEmpty
                    ? const Center(
                        child: Padding(
                          padding: EdgeInsets.all(24),
                          child: Text('Belum ada percakapan dengan nomor ini.'),
                        ),
                      )
                    : ListView.builder(
                        controller: _scroll,
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                        itemCount: _chats.length,
                        itemBuilder: (context, i) =>
                            _GelembungChat(chat: _chats[i]),
                      ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: TextField(
                      controller: _tulis,
                      minLines: 1,
                      maxLines: 4,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: const InputDecoration(
                        hintText: 'Tulis balasan manual...',
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  SizedBox(
                    height: 52,
                    width: 52,
                    child: FilledButton(
                      onPressed: _mengirim ? null : _kirim,
                      style: FilledButton.styleFrom(
                        padding: EdgeInsets.zero,
                        shape: const CircleBorder(),
                      ),
                      child: _mengirim
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.send),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PertanyaanBelum {
  final int ts;
  final String from;
  final String text;

  _PertanyaanBelum({required this.ts, required this.from, required this.text});

  factory _PertanyaanBelum.fromJson(Map<String, dynamic> json) {
    return _PertanyaanBelum(
      ts: ((json['ts'] ?? json['time']) as num?)?.toInt() ?? 0,
      from: (json['from'] ?? '').toString(),
      text: (json['text'] ?? '').toString(),
    );
  }
}

class BelumTerjawabPage extends StatefulWidget {
  const BelumTerjawabPage({super.key});

  @override
  State<BelumTerjawabPage> createState() => _BelumTerjawabPageState();
}

class _BelumTerjawabPageState extends State<BelumTerjawabPage> {
  List<_PertanyaanBelum> _daftar = [];
  bool _memuat = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _muat();
  }

  Future<void> _muat() async {
    setState(() {
      _memuat = true;
      _error = null;
    });
    try {
      final data = await Api.getRaw('/unanswered');
      if (!mounted) return;
      setState(() {
        _daftar = daftarDari(data, ['unanswered', 'items', 'data'])
            .map(_PertanyaanBelum.fromJson)
            .toList()
          ..sort((a, b) => b.ts.compareTo(a.ts));
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = pesanManagerMati);
    } finally {
      if (mounted) setState(() => _memuat = false);
    }
  }

  Future<void> _hapus(_PertanyaanBelum item) async {
    final ya = await konfirmasi(
      context,
      'Hapus pertanyaan?',
      'Pertanyaan ini dihapus dari daftar belum terjawab.',
      'Hapus',
    );
    if (!ya || !mounted) return;
    try {
      await Api.delete('/unanswered?ts=${Uri.encodeComponent('${item.ts}')}');
      await _muat();
      if (mounted) tampilPesan(context, 'Pertanyaan dihapus');
    } catch (e) {
      if (mounted) tampilPesan(context, pesanManagerMati);
    }
  }

  void _tambahKeKnowledge(_PertanyaanBelum item) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => KnowledgePage(
          teksAwal: 'Pertanyaan: ${item.text}\nJawaban: ',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: appBarHijau(
        'Belum Terjawab',
        actions: [
          IconButton(
            tooltip: 'Muat ulang',
            onPressed: _muat,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: _memuat
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
              children: [
                const Text(
                  'Pertanyaan yang belum bisa dijawab bot dari knowledge '
                  'base. Lengkapi jawabannya agar bot bisa menjawab '
                  'pertanyaan serupa berikutnya.',
                  style: TextStyle(fontSize: 14, height: 1.4),
                ),
                const SizedBox(height: 14),
                if (_error != null) ...[
                  KartuError(pesan: _error!, onCobaLagi: _muat),
                  const SizedBox(height: 14),
                ],
                if (_daftar.isEmpty && _error == null)
                  const Card(
                    child: Padding(
                      padding: EdgeInsets.all(18),
                      child: Text(
                        'Tidak ada pertanyaan belum terjawab. '
                        'Knowledge base bot sudah cukup lengkap.',
                      ),
                    ),
                  ),
                for (final item in _daftar)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SelectableText(
                            item.text,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              height: 1.35,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            '${formatNomor(item.from)}'
                            '${item.ts > 0 ? ' • ${formatTanggalJam(item.ts)}' : ''}',
                            style: TextStyle(
                              color: teksSekunder(context),
                              fontSize: 12,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: FilledButton.icon(
                                  onPressed: () => _tambahKeKnowledge(item),
                                  icon: const Icon(Icons.storage),
                                  label: const Text('Tambah ke Knowledge'),
                                ),
                              ),
                              const SizedBox(width: 8),
                              IconButton(
                                tooltip: 'Hapus',
                                onPressed: () => _hapus(item),
                                icon: const Icon(
                                  Icons.delete_outline,
                                  color: Colors.red,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}

class _PesanSimulasi {
  final bool dariSaya;
  final String teks;

  const _PesanSimulasi({required this.dariSaya, required this.teks});
}

class TesBotPage extends StatefulWidget {
  const TesBotPage({super.key});

  @override
  State<TesBotPage> createState() => _TesBotPageState();
}

class _TesBotPageState extends State<TesBotPage> {
  final _tulis = TextEditingController();
  final ScrollController _scroll = ScrollController();
  final List<_PesanSimulasi> _pesan = [];
  bool _mengirim = false;

  @override
  void dispose() {
    _tulis.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _gulirKeBawah() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _kirim() async {
    final teks = _tulis.text.trim();
    if (teks.isEmpty || _mengirim) return;
    setState(() {
      _pesan.add(_PesanSimulasi(dariSaya: true, teks: teks));
      _mengirim = true;
    });
    _tulis.clear();
    _gulirKeBawah();
    try {
      final hasil = await Api.post(
        '/simulate',
        {'text': teks},
        const Duration(seconds: 60),
      );
      final balasan = (hasil['reply'] ?? '').toString();
      if (!mounted) return;
      setState(() {
        _pesan.add(
          _PesanSimulasi(
            dariSaya: false,
            teks: balasan.isEmpty ? '(bot tidak membalas)' : balasan,
          ),
        );
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _pesan.add(
          const _PesanSimulasi(
            dariSaya: false,
            teks: 'Gagal menguji. Periksa Bot Manager dan kunci API.',
          ),
        );
      });
    } finally {
      if (mounted) setState(() => _mengirim = false);
      _gulirKeBawah();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: appBarHijau(
        'Tes Bot',
        actions: [
          IconButton(
            tooltip: 'Bersihkan',
            onPressed: _pesan.isEmpty
                ? null
                : () => setState(() => _pesan.clear()),
            icon: const Icon(Icons.delete_sweep_outlined),
          ),
        ],
      ),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            color: latarLembut(
              context,
              const Color(0xFFE0F7FA),
              const Color(0xFF0E2A30),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: const Text(
              'Simulasi saja, tidak terkirim ke WhatsApp. '
              'Coba pertanyaan seperti pelanggan sebelum bot dipakai live.',
              style: TextStyle(fontSize: 13),
            ),
          ),
          Expanded(
            child: _pesan.isEmpty
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        'Ketik pertanyaan di bawah untuk menguji jawaban bot.',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  )
                : ListView.builder(
                    controller: _scroll,
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                    itemCount: _pesan.length,
                    itemBuilder: (context, i) {
                      final pesan = _pesan[i];
                      return _GelembungChat(
                        label: pesan.dariSaya ? 'Anda' : 'Bot',
                        chat: ChatItem(
                          time: DateTime.now().millisecondsSinceEpoch,
                          from: '',
                          direction: pesan.dariSaya ? 'out' : 'in',
                          text: pesan.teks,
                        ),
                      );
                    },
                  ),
          ),
          if (_mengirim)
            const Padding(
              padding: EdgeInsets.only(bottom: 6),
              child: Text('Bot sedang menjawab...'),
            ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: TextField(
                      controller: _tulis,
                      minLines: 1,
                      maxLines: 4,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: const InputDecoration(
                        hintText: 'Tulis pertanyaan uji...',
                      ),
                      onSubmitted: (_) => _kirim(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  SizedBox(
                    height: 52,
                    width: 52,
                    child: FilledButton(
                      onPressed: _mengirim ? null : _kirim,
                      style: FilledButton.styleFrom(
                        padding: EdgeInsets.zero,
                        shape: const CircleBorder(),
                      ),
                      child: const Icon(Icons.send),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Statistik: angka hari ini, grafik 7 hari, pertanyaan terbanyak, export CSV
// ---------------------------------------------------------------------------

class StatistikPage extends StatefulWidget {
  const StatistikPage({super.key});

  @override
  State<StatistikPage> createState() => _StatistikPageState();
}

class _StatistikPageState extends State<StatistikPage> {
  Map<String, dynamic>? _data;
  bool _memuat = true;
  bool _exportProses = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _muat();
  }

  Future<void> _muat() async {
    setState(() {
      _memuat = true;
      _error = null;
    });
    try {
      final data = await Api.get('/stats');
      if (!mounted) return;
      setState(() => _data = data);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = pesanManagerMati);
    } finally {
      if (mounted) setState(() => _memuat = false);
    }
  }

  int _angka(String kunci) => (_data?[kunci] as num?)?.toInt() ?? 0;

  Future<void> _exportCsv(String path, String namaFile, String label) async {
    if (_exportProses) return;
    setState(() => _exportProses = true);
    try {
      final isi = await Api.getText(path);
      final tujuan = await FilePicker.platform.saveFile(
        dialogTitle: 'Simpan $label',
        fileName: namaFile,
        type: FileType.custom,
        allowedExtensions: ['csv'],
        bytes: Uint8List.fromList(utf8.encode(isi)),
      );
      if (!mounted) return;
      tampilPesan(
        context,
        tujuan == null ? 'Export dibatalkan' : '$label berhasil diexport',
      );
    } catch (e) {
      if (mounted) {
        tampilPesan(context, 'Export gagal. Periksa Bot Manager.');
      }
    } finally {
      if (mounted) setState(() => _exportProses = false);
    }
  }

  Widget _kartuAngka(IconData ikon, Color warna, String nilai, String label) {
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(ikon, color: warna, size: 24),
            const SizedBox(height: 6),
            Text(
              nilai,
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
            ),
            Text(label, style: TextStyle(color: teksSekunder(context))),
          ],
        ),
      ),
    );
  }

  Widget _grafikMinggu(List<int> minggu) {
    const namaHari = ['Sen', 'Sel', 'Rab', 'Kam', 'Jum', 'Sab', 'Min'];
    final maks = minggu.fold<int>(0, (a, b) => b > a ? b : a);
    final hariIni = DateTime.now();
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Pesan Masuk 7 Hari Terakhir',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 14),
            SizedBox(
              height: 150,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (var i = 0; i < minggu.length; i++)
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          Text(
                            '${minggu[i]}',
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Container(
                            width: 26,
                            height: maks == 0
                                ? 4
                                : 8 + (minggu[i] / maks) * 96,
                            decoration: BoxDecoration(
                              color: i == minggu.length - 1
                                  ? hijauTerang
                                  : hijauWa.withValues(alpha: 0.45),
                              borderRadius: const BorderRadius.vertical(
                                top: Radius.circular(6),
                              ),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            namaHari[
                                hariIni
                                        .subtract(
                                          Duration(
                                            days: minggu.length - 1 - i,
                                          ),
                                        )
                                        .weekday -
                                    1],
                            style: TextStyle(
                              fontSize: 12,
                              color: teksSekunder(context),
                              fontWeight: i == minggu.length - 1
                                  ? FontWeight.w800
                                  : FontWeight.normal,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final minggu = ((_data?['week'] as List?) ?? const [])
        .map((e) => (e as num?)?.toInt() ?? 0)
        .toList();
    while (minggu.length < 7) {
      minggu.insert(0, 0);
    }
    final teratas = ((_data?['topQuestions'] as List?) ?? const [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    return Scaffold(
      appBar: appBarHijau(
        'Statistik',
        actions: [
          IconButton(
            tooltip: 'Muat ulang',
            icon: const Icon(Icons.refresh),
            onPressed: _memuat ? null : _muat,
          ),
        ],
      ),
      body: _memuat
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
              children: [
                if (_error != null) ...[
                  KartuError(pesan: _error!, onCobaLagi: _muat),
                  const SizedBox(height: 12),
                ],
                GridView.count(
                  crossAxisCount: 2,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  mainAxisSpacing: 8,
                  crossAxisSpacing: 8,
                  childAspectRatio: 1.55,
                  children: [
                    _kartuAngka(Icons.call_received, hijauGelap,
                        '${_angka('todayIn')}', 'Pesan masuk hari ini'),
                    _kartuAngka(Icons.call_made, const Color(0xFF1565C0),
                        '${_angka('todayOut')}', 'Pesan keluar hari ini'),
                    _kartuAngka(Icons.help_outline, const Color(0xFFAD1457),
                        '${_angka('unanswered')}', 'Belum terjawab'),
                    _kartuAngka(Icons.people, const Color(0xFFE65100),
                        '${_angka('contacts')}', 'Kontak tersimpan'),
                  ],
                ),
                const SizedBox(height: 10),
                _grafikMinggu(minggu.sublist(minggu.length - 7)),
                const SizedBox(height: 16),
                const Text(
                  'Pertanyaan Terbanyak',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 8),
                if (teratas.isEmpty)
                  const Text(
                    'Belum ada data pertanyaan. Setelah bot menerima '
                    'pesan, pertanyaan yang paling sering masuk tampil di sini.',
                  )
                else
                  for (var i = 0; i < teratas.length; i++)
                    Card(
                      child: ListTile(
                        leading: CircleAvatar(
                          backgroundColor: hijauTerang,
                          child: Text(
                            '${i + 1}',
                            style: const TextStyle(color: Colors.white),
                          ),
                        ),
                        title: Text('${teratas[i]['text'] ?? ''}'),
                        trailing: Chip(
                          label: Text(
                            '${(teratas[i]['count'] as num?)?.toInt() ?? 0}x',
                          ),
                        ),
                      ),
                    ),
                const SizedBox(height: 16),
                const Text(
                  'Export Data (CSV)',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 4),
                const Text(
                  'File CSV bisa dibuka di Excel atau Google Sheets.',
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: _exportProses
                            ? null
                            : () => _exportCsv(
                                  '/export/contacts',
                                  'kontak-bot.csv',
                                  'Kontak CSV',
                                ),
                        icon: const Icon(Icons.people_outline),
                        label: const Text('Export Kontak'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _exportProses
                            ? null
                            : () => _exportCsv(
                                  '/export/chats',
                                  'log-chat.csv',
                                  'Log CSV',
                                ),
                        icon: const Icon(Icons.description_outlined),
                        label: const Text('Export Log'),
                      ),
                    ),
                  ],
                ),
                if (_exportProses) ...[
                  const SizedBox(height: 12),
                  const Center(child: CircularProgressIndicator()),
                ],
              ],
            ),
    );
  }
}

class PengaturanPage extends StatefulWidget {
  final bool tampilKembali;

  const PengaturanPage({super.key, required this.tampilKembali});

  @override
  State<PengaturanPage> createState() => _PengaturanPageState();
}

class _PengaturanPageState extends State<PengaturanPage> {
  final TextEditingController _apiKey = TextEditingController();
  final TextEditingController _baseUrl = TextEditingController();
  final TextEditingController _modelCtrl = TextEditingController();
  final TextEditingController _nomor = TextEditingController();
  final TextEditingController _server = TextEditingController();
  final TextEditingController _maxToken = TextEditingController();
  final TextEditingController _pesanLuarJam = TextEditingController();

  // Provider AI: nilai, label, base URL bawaan, contoh model.
  static const Map<String, Map<String, String>> _providerTersedia = {
    'gemini': {
      'label': 'Google Gemini (gratis)',
      'baseUrl': 'https://generativelanguage.googleapis.com/v1beta/openai',
      'model': 'gemini-2.5-flash-lite',
    },
    'vercel': {
      'label': 'Vercel AI Gateway',
      'baseUrl': 'https://ai-gateway.vercel.sh/v1',
      'model': 'google/gemini-2.5-flash-lite',
    },
    'openai': {
      'label': 'OpenAI',
      'baseUrl': 'https://api.openai.com/v1',
      'model': 'gpt-4o-mini',
    },
    'openrouter': {
      'label': 'OpenRouter',
      'baseUrl': 'https://openrouter.ai/api/v1',
      'model': 'google/gemini-2.5-flash-lite',
    },
    'deepseek': {
      'label': 'DeepSeek',
      'baseUrl': 'https://api.deepseek.com',
      'model': 'deepseek-chat',
    },
    'custom': {
      'label': 'Custom (OpenAI-compatible)',
      'baseUrl': '',
      'model': '',
    },
  };

  String _provider = 'vercel';
  bool _ragMode = false;
  bool _hasApiKey = false;
  bool _lihatApiKey = false;
  bool _memuat = true;
  bool _menyimpan = false;
  bool _backupProses = false;
  String? _error;
  bool _jamLayananAktif = false;
  TimeOfDay _jamMulai = const TimeOfDay(hour: 7, minute: 0);
  TimeOfDay _jamSelesai = const TimeOfDay(hour: 21, minute: 0);
  bool _pinAktif = false;
  bool _pinPunya = false;
  bool _cekVersiProses = false;
  String? _hasilCekVersi;
  bool _versiBaruAda = false;
  String? _versiBaru;
  bool _unduhProses = false;
  double? _progresUnduh;
  bool _warmupAktif = true;
  bool _jamBlastAktif = true;
  TimeOfDay _jamBlastMulai = const TimeOfDay(hour: 8, minute: 0);
  TimeOfDay _jamBlastSelesai = const TimeOfDay(hour: 20, minute: 0);

  @override
  void initState() {
    super.initState();
    _server.text = Api.baseUrl;
    _muatPin();
    _muat();
  }

  @override
  void dispose() {
    _apiKey.dispose();
    _baseUrl.dispose();
    _modelCtrl.dispose();
    _nomor.dispose();
    _server.dispose();
    _maxToken.dispose();
    _pesanLuarJam.dispose();
    super.dispose();
  }

  Future<void> _muat() async {
    setState(() {
      _memuat = true;
      _error = null;
    });
    try {
      final data = await Api.get('/settings');
      if (!mounted) return;
      setState(() {
        _provider = (data['provider'] ?? 'vercel').toString();
        if (!_providerTersedia.containsKey(_provider)) _provider = 'custom';
        _baseUrl.text = (data['baseUrl'] ??
                _providerTersedia[_provider]!['baseUrl']!)
            .toString();
        _modelCtrl.text = (data['model'] ??
                _providerTersedia[_provider]!['model']!)
            .toString();
        _nomor.text = (data['waNumber'] ?? '').toString();
        _hasApiKey = data['hasApiKey'] == true;
        _ragMode = data['ragMode'] == true;
        _maxToken.text =
            ((data['maxTokens'] as num?)?.toInt() ?? 1000).toString();
        _jamLayananAktif = data['serviceHoursEnabled'] == true;
        _jamMulai = _parseJam(data['serviceStart'], _jamMulai);
        _jamSelesai = _parseJam(data['serviceEnd'], _jamSelesai);
        _warmupAktif = data['warmupEnabled'] != false;
        _jamBlastAktif = data['blastActiveEnabled'] != false;
        _jamBlastMulai = _parseJam(data['blastStart'], _jamBlastMulai);
        _jamBlastSelesai = _parseJam(data['blastEnd'], _jamBlastSelesai);
        _pesanLuarJam.text = (data['serviceMessage'] ??
                'Terima kasih sudah menghubungi kami. Saat ini di luar '
                    'jam layanan, pesan Anda akan kami balas pada jam '
                    'layanan berikutnya.')
            .toString();
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = pesanManagerMati);
    } finally {
      if (mounted) setState(() => _memuat = false);
    }
  }

  Future<void> _simpan() async {
    if (_menyimpan) return;
    if (_baseUrl.text.trim().isEmpty) {
      tampilPesan(context, 'Base URL provider AI belum diisi');
      return;
    }
    if (_modelCtrl.text.trim().isEmpty) {
      tampilPesan(context, 'Model AI belum diisi');
      return;
    }
    final alamat = _server.text.trim();
    if (alamat.isNotEmpty &&
        !alamat.startsWith('http://') &&
        !alamat.startsWith('https://')) {
      tampilPesan(context, 'Alamat server harus diawali http:// atau https://');
      return;
    }
    final maxToken = int.tryParse(_maxToken.text.trim());
    if (maxToken == null || maxToken <= 0) {
      tampilPesan(context, 'Max Token harus angka lebih dari 0');
      return;
    }
    setState(() => _menyimpan = true);
    try {
      await Api.simpanAlamat(alamat.isEmpty ? alamatDefault : alamat);
      _server.text = Api.baseUrl;
      final body = <String, dynamic>{
        'provider': _provider,
        'baseUrl': _baseUrl.text.trim(),
        'model': _modelCtrl.text.trim(),
        'waNumber': _nomor.text.replaceAll(RegExp(r'\D'), ''),
        'ragMode': _ragMode,
        'maxTokens': maxToken,
        'serviceHoursEnabled': _jamLayananAktif,
        'serviceStart': _formatJam(_jamMulai),
        'serviceEnd': _formatJam(_jamSelesai),
        'serviceMessage': _pesanLuarJam.text.trim(),
        'warmupEnabled': _warmupAktif,
        'blastActiveEnabled': _jamBlastAktif,
        'blastStart': _formatJam(_jamBlastMulai),
        'blastEnd': _formatJam(_jamBlastSelesai),
      };
      if (_apiKey.text.trim().isNotEmpty) {
        body['apiKey'] = _apiKey.text.trim();
      }
      await Api.put('/settings', body);
      if (!mounted) return;
      if (_apiKey.text.trim().isNotEmpty) {
        _hasApiKey = true;
        _apiKey.clear();
      }
      tampilPesan(context, 'Pengaturan tersimpan');
    } catch (e) {
      if (mounted) {
        tampilPesan(
          context,
          'Gagal menyimpan. Periksa alamat server dan Bot Manager.',
        );
      }
    } finally {
      if (mounted) setState(() => _menyimpan = false);
    }
  }


  Future<void> _exportBackup() async {
    if (_backupProses) return;
    setState(() => _backupProses = true);
    try {
      final data = await Api.get('/backup');
      final isi = const JsonEncoder.withIndent('  ').convert(data);
      final tujuan = await FilePicker.platform.saveFile(
        dialogTitle: 'Simpan Backup Bot',
        fileName: 'bot-wa-backup.json',
        type: FileType.custom,
        allowedExtensions: ['json'],
        bytes: Uint8List.fromList(utf8.encode(isi)),
      );
      if (!mounted) return;
      if (tujuan == null) {
        tampilPesan(context, 'Export backup dibatalkan');
      } else {
        tampilPesan(context, 'Backup berhasil diexport');
      }
    } catch (e) {
      if (mounted) {
        tampilPesan(context, 'Export backup gagal. Periksa Bot Manager.');
      }
    } finally {
      if (mounted) setState(() => _backupProses = false);
    }
  }

  Future<void> _importBackup() async {
    if (_backupProses) return;
    setState(() => _backupProses = true);
    try {
      final hasil = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['json'],
        withData: true,
      );
      if (!mounted) return;
      if (hasil == null || hasil.files.isEmpty) {
        tampilPesan(context, 'Import backup dibatalkan');
        return;
      }
      final bytes = hasil.files.first.bytes;
      if (bytes == null) {
        tampilPesan(context, 'File backup tidak bisa dibaca');
        return;
      }
      final decoded = jsonDecode(utf8.decode(bytes));
      if (decoded is! Map<String, dynamic>) {
        tampilPesan(context, 'Format file backup tidak valid');
        return;
      }
      await Api.post(
        '/backup',
        {'backup': decoded},
        const Duration(seconds: 30),
      );
      if (!mounted) return;
      tampilPesan(context, 'Backup berhasil diimport');
      await _muat();
    } catch (e) {
      if (mounted) {
        tampilPesan(context, 'Import backup gagal. Periksa file dan Bot Manager.');
      }
    } finally {
      if (mounted) setState(() => _backupProses = false);
    }
  }

  Widget _judulBagian(IconData ikon, String judul) {
    return Padding(
      padding: const EdgeInsets.only(top: 20, bottom: 12),
      child: Row(
        children: [
          Icon(ikon, color: hijauGelap, size: 26),
          const SizedBox(width: 10),
          Text(
            judul,
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }

  Widget _barisField(String label, Widget field) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          SizedBox(
            width: 104,
            child: Text(label, style: const TextStyle(fontSize: 15)),
          ),
          Expanded(child: field),
        ],
      ),
    );
  }

  TimeOfDay _parseJam(dynamic nilai, TimeOfDay bawaan) {
    final bagian = (nilai ?? '').toString().split(':');
    if (bagian.length != 2) return bawaan;
    final jam = int.tryParse(bagian[0]);
    final menit = int.tryParse(bagian[1]);
    if (jam == null || menit == null || jam < 0 || jam > 23 ||
        menit < 0 || menit > 59) {
      return bawaan;
    }
    return TimeOfDay(hour: jam, minute: menit);
  }

  String _formatJam(TimeOfDay t) =>
      '${t.hour.toString().padLeft(2, '0')}:'
      '${t.minute.toString().padLeft(2, '0')}';

  Future<void> _muatPin() async {
    final aktif = await KunciPin.aktif();
    final punya = await KunciPin.punyaPin();
    if (!mounted) return;
    if (aktif != _pinAktif || punya != _pinPunya) {
      setState(() {
        _pinAktif = aktif;
        _pinPunya = punya;
      });
    }
  }

  /// Dialog isi PIN, mengembalikan PIN atau null bila batal.
  Future<String?> _dialogPin(String judul, String label) async {
    final ctrl = TextEditingController();
    final hasil = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(judul),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          obscureText: true,
          keyboardType: TextInputType.number,
          maxLength: 6,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: InputDecoration(
            labelText: label,
            hintText: '4-6 digit angka',
            counterText: '',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('OK'),
          ),
        ],
      ),
    );
    return hasil;
  }

  bool _pinValid(String? pin) =>
      pin != null && pin.length >= 4 && pin.length <= 6;

  /// Minta PIN baru + ulangi, simpan bila cocok.
  Future<bool> _aturPinBaru() async {
    final baru = await _dialogPin('Atur PIN', 'PIN baru (4-6 digit)');
    if (!mounted) return false;
    if (baru == null) return false;
    if (!_pinValid(baru)) {
      tampilPesan(context, 'PIN harus 4-6 digit angka');
      return false;
    }
    final ulangi = await _dialogPin('Ulangi PIN', 'Ketik ulang PIN baru');
    if (!mounted) return false;
    if (ulangi != baru) {
      tampilPesan(context, 'PIN ulangan tidak sama, dibatalkan');
      return false;
    }
    await KunciPin.simpan(baru);
    await _muatPin();
    if (mounted) tampilPesan(context, 'Kunci PIN aktif');
    return true;
  }

  Future<bool> _verifikasiPinLama() async {
    final lama = await _dialogPin('Verifikasi PIN', 'Masukkan PIN saat ini');
    if (!mounted || lama == null) return false;
    final benar = await KunciPin.cocok(lama);
    if (!benar && mounted) tampilPesan(context, 'PIN salah');
    return benar;
  }

  Future<void> _togglePin(bool nilai) async {
    if (nilai) {
      if (_pinPunya) {
        await KunciPin.setAktif(true);
        await _muatPin();
        if (mounted) tampilPesan(context, 'Kunci PIN aktif');
      } else {
        await _aturPinBaru();
      }
    } else {
      if (await _verifikasiPinLama()) {
        await KunciPin.setAktif(false);
        await _muatPin();
        if (mounted) tampilPesan(context, 'Kunci PIN dimatikan');
      }
    }
  }

  Future<void> _cekVersiBaru() async {
    if (_cekVersiProses) return;
    setState(() {
      _cekVersiProses = true;
      _hasilCekVersi = null;
      _versiBaruAda = false;
    });
    try {
      final res = await http
          .get(Uri.parse(
            'https://raw.githubusercontent.com/takterbatas/'
            'bot-wa-panel/main/pubspec.yaml',
          ))
          .timeout(const Duration(seconds: 10));
      if (res.statusCode != 200) {
        throw Exception('HTTP ${res.statusCode}');
      }
      final cocok = RegExp(r'^version:\s*([0-9]+\.[0-9]+\.[0-9]+)\+(\d+)',
              multiLine: true)
          .firstMatch(res.body);
      if (cocok == null) throw Exception('versi tidak terbaca');
      final versiJauh = cocok.group(1)!;
      final buildJauh = int.tryParse(cocok.group(2)!) ?? 0;
      List<int> bagian(String v) =>
          v.split('.').map((e) => int.tryParse(e) ?? 0).toList();
      final a = bagian(versiJauh);
      final b = bagian(versiAplikasi);
      var lebihBaru = false;
      for (var i = 0; i < 3; i++) {
        if (a[i] != b[i]) {
          lebihBaru = a[i] > b[i];
          break;
        }
      }
      if (a.toString() == b.toString()) {
        lebihBaru = buildJauh > buildAplikasi;
      }
      if (!mounted) return;
      setState(() {
        _versiBaruAda = lebihBaru;
        _versiBaru = lebihBaru ? versiJauh : null;
        _hasilCekVersi = lebihBaru
            ? 'Ada versi baru: $versiJauh+$buildJauh '
                '(terpasang $versiAplikasi+$buildAplikasi). '
                'Ketuk Update Sekarang, APK diunduh di dalam aplikasi.'
            : 'Sudah versi terbaru ($versiAplikasi+$buildAplikasi).';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _hasilCekVersi =
            'Gagal memeriksa versi baru. Periksa koneksi internet '
            'lalu coba lagi.';
      });
    } finally {
      if (mounted) setState(() => _cekVersiProses = false);
    }
  }

  /// Unduh APK rilis GitHub di dalam aplikasi lalu buka installer.
  Future<void> _updateSekarang() async {
    final versi = _versiBaru;
    if (versi == null || _unduhProses) return;
    setState(() {
      _unduhProses = true;
      _progresUnduh = null;
    });
    final url = 'https://github.com/takterbatas/bot-wa-panel/'
        'releases/download/v$versi/BotWA-v$versi.apk';
    try {
      final client = http.Client();
      final req = http.Request('GET', Uri.parse(url));
      final res = await client.send(req).timeout(
            const Duration(seconds: 30),
          );
      if (res.statusCode == 404) {
        throw Exception(
          'File update v$versi belum tersedia di GitHub Release. '
          'Coba lagi nanti.',
        );
      }
      if (res.statusCode != 200) {
        throw Exception('Unduhan gagal (HTTP ${res.statusCode}).');
      }
      final total = res.contentLength ?? 0;
      final bytes = <int>[];
      await for (final potong in res.stream) {
        bytes.addAll(potong);
        if (mounted && total > 0) {
          setState(() => _progresUnduh = bytes.length / total);
        }
      }
      client.close();
      if (bytes.length < 5 * 1024 * 1024 ||
          (total > 0 && bytes.length != total)) {
        throw Exception(
          'Unduhan tidak lengkap (${bytes.length} byte). Coba lagi.',
        );
      }
      const kanal = MethodChannel('bot_wa_panel/termux');
      final folder = await kanal.invokeMethod<String>('folderUnduhan');
      if (folder == null || folder.isEmpty) {
        throw Exception('Folder unduhan tidak tersedia di HP ini.');
      }
      final berkas = File('$folder/BotWA-v$versi.apk');
      await berkas.writeAsBytes(bytes, flush: true);
      if (await berkas.length() != bytes.length) {
        throw Exception('File update rusak saat disimpan. Coba lagi.');
      }
      final hasil = await kanal.invokeMethod<String>(
        'pasangApk',
        {'path': berkas.path},
      );
      if (!mounted) return;
      if (hasil == 'izin') {
        tampilPesan(
          context,
          'Izinkan "Install aplikasi tidak dikenal" untuk Bot WA '
          'Panel, lalu ketuk Update Sekarang lagi.',
        );
      } else if (hasil == 'ok') {
        tampilPesan(context, 'Ketuk Install untuk memasang versi baru.');
      } else {
        tampilPesan(context, 'Gagal membuka installer: $hasil');
      }
    } catch (e) {
      if (mounted) {
        tampilPesan(
          context,
          e.toString().replaceFirst('Exception: ', ''),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _unduhProses = false;
          _progresUnduh = null;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    // Segarkan status PIN (bisa berubah dari halaman Pengaturan lain).
    WidgetsBinding.instance.addPostFrameCallback((_) => _muatPin());
    return Scaffold(
      appBar: appBarHijau('Pengaturan'),
      body: _memuat
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
              children: [
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  KartuError(pesan: _error!, onCobaLagi: _muat),
                ],
                _judulBagian(Icons.auto_awesome, 'API & Model AI'),
                _barisField(
                  'Provider AI',
                  DropdownButtonFormField<String>(
                    key: ValueKey('provider-$_provider'),
                    initialValue: _provider,
                    isExpanded: true,
                    items: _providerTersedia.entries
                        .map(
                          (e) => DropdownMenuItem<String>(
                            value: e.key,
                            child: Text(
                              e.value['label']!,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (nilai) {
                      if (nilai == null) return;
                      setState(() {
                        _provider = nilai;
                        _baseUrl.text =
                            _providerTersedia[nilai]!['baseUrl']!;
                        _modelCtrl.text =
                            _providerTersedia[nilai]!['model']!;
                      });
                    },
                  ),
                ),
                if (_provider == 'gemini')
                  const Padding(
                    padding: EdgeInsets.only(left: 104, bottom: 4),
                    child: Text(
                      'Kunci gratis tanpa kartu kredit: buka '
                      'aistudio.google.com > Get API key, lalu tempel '
                      'kuncinya di kolom API Key.',
                      style: TextStyle(fontSize: 13),
                    ),
                  ),
                _barisField(
                  'Base URL',
                  TextField(
                    controller: _baseUrl,
                    keyboardType: TextInputType.url,
                    decoration: const InputDecoration(
                      hintText: 'https://...',
                    ),
                  ),
                ),
                _barisField(
                  'API Key',
                  TextField(
                    controller: _apiKey,
                    obscureText: !_lihatApiKey,
                    decoration: InputDecoration(
                      hintText: _hasApiKey
                          ? 'Sudah tersimpan, isi untuk mengganti'
                          : 'Tempel kunci API di sini',
                      suffixIcon: IconButton(
                        tooltip: _lihatApiKey ? 'Sembunyikan' : 'Lihat',
                        onPressed: () =>
                            setState(() => _lihatApiKey = !_lihatApiKey),
                        icon: Icon(
                          _lihatApiKey
                              ? Icons.visibility_off
                              : Icons.visibility,
                        ),
                      ),
                    ),
                  ),
                ),
                _barisField(
                  'Model AI',
                  TextField(
                    controller: _modelCtrl,
                    decoration: InputDecoration(
                      hintText:
                          _providerTersedia[_provider]!['model']!.isEmpty
                              ? 'Nama model'
                              : _providerTersedia[_provider]!['model'],
                      helperText: 'Bebas diisi sesuai model provider.',
                    ),
                  ),
                ),
                _judulBagian(Icons.chat, 'WhatsApp'),
                _barisField(
                  'Nomor Bot',
                  TextField(
                    controller: _nomor,
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(
                      hintText: '628xxxxxxxxxx',
                    ),
                  ),
                ),
                _judulBagian(Icons.dns_outlined, 'Alamat Server'),
                TextField(
                  controller: _server,
                  keyboardType: TextInputType.url,
                  decoration: const InputDecoration(
                    hintText: alamatDefault,
                    helperText:
                        'Backend di HP ini: $alamatDefault. Ganti bila '
                        'mesin bot pindah perangkat.',
                  ),
                ),
                _judulBagian(Icons.settings, 'Pengaturan Lain'),
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Mode RAG',
                        style: TextStyle(fontSize: 16),
                      ),
                    ),
                    Switch(
                      value: _ragMode,
                      onChanged: (nilai) =>
                          setState(() => _ragMode = nilai),
                    ),
                  ],
                ),
                _barisField(
                  'Max Token',
                  TextField(
                    controller: _maxToken,
                    keyboardType: TextInputType.number,
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                    ],
                    decoration: const InputDecoration(hintText: '1000'),
                  ),
                ),
                _judulBagian(Icons.schedule, 'Jam Layanan'),
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Aktifkan jam layanan',
                        style: TextStyle(fontSize: 16),
                      ),
                    ),
                    Switch(
                      value: _jamLayananAktif,
                      onChanged: (nilai) =>
                          setState(() => _jamLayananAktif = nilai),
                    ),
                  ],
                ),
                const Text(
                  'Di luar jam ini bot membalas teks di bawah dan '
                  'tidak menjawab dengan AI.',
                  style: TextStyle(fontSize: 13),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          final dipilih = await showTimePicker(
                            context: context,
                            initialTime: _jamMulai,
                            helpText: 'Jam mulai layanan',
                          );
                          if (dipilih != null && mounted) {
                            setState(() => _jamMulai = dipilih);
                          }
                        },
                        icon: const Icon(Icons.access_time),
                        label: Text('Mulai ${_formatJam(_jamMulai)}'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          final dipilih = await showTimePicker(
                            context: context,
                            initialTime: _jamSelesai,
                            helpText: 'Jam selesai layanan',
                          );
                          if (dipilih != null && mounted) {
                            setState(() => _jamSelesai = dipilih);
                          }
                        },
                        icon: const Icon(Icons.access_time_filled),
                        label: Text('Selesai ${_formatJam(_jamSelesai)}'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _pesanLuarJam,
                  minLines: 2,
                  maxLines: 4,
                  decoration: const InputDecoration(
                    labelText: 'Balasan di luar jam layanan',
                    alignLabelWithHint: true,
                  ),
                ),
                const SizedBox(height: 22),
                FilledButton.icon(
                  onPressed: _menyimpan ? null : _simpan,
                  icon: const Icon(Icons.save),
                  label: Text(
                    _menyimpan ? 'Menyimpan...' : 'Simpan Pengaturan',
                  ),
                ),
                _judulBagian(Icons.shield_outlined, 'Anti-Banned Blast'),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Warm-up otomatis'),
                  subtitle: const Text(
                    'Batas kirim harian naik bertahap: hari 1-3 maks 20, '
                    '4-7 maks 50, 8-14 maks 100, sesudahnya batas Anda. '
                    'Melindungi nomor baru dari banned.',
                  ),
                  value: _warmupAktif,
                  onChanged: (v) => setState(() => _warmupAktif = v),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Jam aktif blast'),
                  subtitle: const Text(
                    'Blast hanya terkirim pada jam wajar. Di luar jam '
                    'ini antrean menunggu dan lanjut otomatis.',
                  ),
                  value: _jamBlastAktif,
                  onChanged: (v) => setState(() => _jamBlastAktif = v),
                ),
                if (_jamBlastAktif)
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () async {
                            final t = await showTimePicker(
                              context: context,
                              initialTime: _jamBlastMulai,
                            );
                            if (t != null) {
                              setState(() => _jamBlastMulai = t);
                            }
                          },
                          icon: const Icon(Icons.schedule),
                          label: Text('Mulai ${_formatJam(_jamBlastMulai)}'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () async {
                            final t = await showTimePicker(
                              context: context,
                              initialTime: _jamBlastSelesai,
                            );
                            if (t != null) {
                              setState(() => _jamBlastSelesai = t);
                            }
                          },
                          icon: const Icon(Icons.schedule),
                          label:
                              Text('Selesai ${_formatJam(_jamBlastSelesai)}'),
                        ),
                      ),
                    ],
                  ),
                const Text(
                  'Perubahan anti-banned tersimpan bersama tombol '
                  'Simpan Pengaturan di atas.',
                  style: TextStyle(fontSize: 13),
                ),
                _judulBagian(Icons.notifications_outlined, 'Notifikasi'),
                const Text(
                  'Aplikasi memberi notifikasi bila WhatsApp terputus, '
                  'ada pertanyaan belum terjawab baru, atau blast selesai. '
                  'Notifikasi bekerja selama aplikasi tidak ditutup paksa '
                  '(jangan di-swipe dari daftar aplikasi terakhir dan '
                  'matikan hemat baterai untuk aplikasi ini).',
                  style: TextStyle(fontSize: 14, height: 1.4),
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: () async {
                    final diizinkan = await NotifikasiLokal.mintaIzin();
                    if (!context.mounted) return;
                    if (diizinkan) {
                      await NotifikasiLokal.tampil(
                        'Notifikasi aktif',
                        'Peringatan bot akan muncul di HP ini.',
                      );
                      tampilPesan(context, 'Izin notifikasi diberikan');
                    } else {
                      tampilPesan(
                        context,
                        'Izin notifikasi belum diberikan. '
                        'Aktifkan lewat Pengaturan HP > Aplikasi.',
                      );
                    }
                  },
                  icon: const Icon(Icons.notifications_active_outlined),
                  label: const Text('Izinkan & Tes Notifikasi'),
                ),
                _judulBagian(Icons.backup, 'Backup Data Bot'),
                const Text(
                  'Simpan semua pengaturan, prompt, knowledge base, '
                  'kontak, dan jadwal ke satu file. File ini bisa '
                  'diimport lagi di HP lain atau setelah pasang ulang.',
                  style: TextStyle(fontSize: 14, height: 1.4),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: _backupProses ? null : _exportBackup,
                        icon: const Icon(Icons.upload_file),
                        label: const Text('Export Backup'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _backupProses ? null : _importBackup,
                        icon: const Icon(Icons.download),
                        label: const Text('Import Backup'),
                      ),
                    ),
                  ],
                ),
                if (_backupProses) ...[
                  const SizedBox(height: 12),
                  const Center(child: CircularProgressIndicator()),
                ],
                _judulBagian(Icons.lock_outline, 'Kunci PIN Aplikasi'),
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Kunci aplikasi dengan PIN',
                        style: TextStyle(fontSize: 16),
                      ),
                    ),
                    Switch(
                      value: _pinAktif,
                      onChanged: _togglePin,
                    ),
                  ],
                ),
                const Text(
                  'Bila aktif, setiap membuka aplikasi harus memasukkan '
                  'PIN 4-6 digit dulu. PIN tersimpan lokal di HP ini.',
                  style: TextStyle(fontSize: 13),
                ),
                if (_pinPunya) ...[
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () async {
                            if (await _verifikasiPinLama()) {
                              await _aturPinBaru();
                            }
                          },
                          icon: const Icon(Icons.pin_outlined),
                          label: const Text('Ubah PIN'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () async {
                            if (await _verifikasiPinLama()) {
                              await KunciPin.hapus();
                              await _muatPin();
                              if (context.mounted) {
                                tampilPesan(context, 'PIN dihapus');
                              }
                            }
                          },
                          icon: const Icon(Icons.lock_open_outlined),
                          label: const Text('Hapus PIN'),
                        ),
                      ),
                    ],
                  ),
                ],
                _judulBagian(Icons.info_outline, 'Tentang'),
                Text(
                  'Bot WA Panel versi $versiAplikasi+$buildAplikasi',
                  style: const TextStyle(fontSize: 15),
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: _cekVersiProses ? null : _cekVersiBaru,
                  icon: const Icon(Icons.system_update_outlined),
                  label: Text(
                    _cekVersiProses
                        ? 'Memeriksa...'
                        : 'Cek Versi Baru',
                  ),
                ),
                if (_hasilCekVersi != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    _hasilCekVersi!,
                    style: TextStyle(
                      fontSize: 14,
                      height: 1.4,
                      color: _versiBaruAda ? hijauGelap : null,
                      fontWeight:
                          _versiBaruAda ? FontWeight.w700 : FontWeight.normal,
                    ),
                  ),
                ],
                if (_versiBaruAda) ...[
                  const SizedBox(height: 10),
                  FilledButton.icon(
                    onPressed: _unduhProses ? null : _updateSekarang,
                    icon: const Icon(Icons.system_update_alt),
                    label: Text(
                      _unduhProses
                          ? 'Mengunduh update...'
                          : 'Update Sekarang ke v$_versiBaru',
                    ),
                  ),
                  if (_unduhProses) ...[
                    const SizedBox(height: 10),
                    LinearProgressIndicator(value: _progresUnduh),
                    const SizedBox(height: 6),
                    Text(
                      _progresUnduh == null
                          ? 'Menyiapkan unduhan...'
                          : 'Terunduh '
                              '${(_progresUnduh! * 100).toStringAsFixed(0)}%',
                      style: const TextStyle(fontSize: 13),
                    ),
                  ],
                ],
              ],
            ),
    );
  }
}

// ---------------------------------------------------------------------------
// Panduan Instalasi untuk pengguna awam + Menu & Kata Kunci
// ---------------------------------------------------------------------------

// ---------------------------------------------------------------------------
// Paket Contoh per bidang: isi awal prompt + menu + knowledge siap pakai.
// ---------------------------------------------------------------------------

class _PaketContoh {
  final String nama;
  final String ringkas;
  final IconData ikon;
  final Color warna;
  final String prompt;
  final String menu;
  final String knowledge;
  const _PaketContoh({
    required this.nama,
    required this.ringkas,
    required this.ikon,
    required this.warna,
    required this.prompt,
    required this.menu,
    required this.knowledge,
  });
}

const List<_PaketContoh> _daftarPaket = [
  _PaketContoh(
    nama: 'Sekolah',
    ringkas: 'PPDB, biaya, syarat, jadwal, ekstrakurikuler',
    ikon: Icons.school,
    warna: Color(0xFF1565C0),
    prompt: r'''Anda adalah admin layanan informasi [GANTI: nama sekolah] yang ramah dan sopan. Jawab singkat, jelas, dalam Bahasa Indonesia, hanya berdasarkan base knowledge. Bila informasi tidak ada, katakan jujur belum ada informasinya dan arahkan menghubungi tata usaha di [GANTI: nomor TU]. Sapa penanya dengan hangat, jangan mengarang biaya, tanggal, atau syarat. Bila ditanya di luar urusan sekolah, arahkan kembali dengan sopan.''',
    menu: r'''menu = *Menu Informasi Sekolah*\n1. Pendaftaran\n2. Biaya\n3. Syarat\n4. Jadwal\n5. Ekstrakurikuler\n6. Alamat\n\nKetik angka atau kata kuncinya, atau tulis pertanyaan bebas.
1 = *Pendaftaran Peserta Didik Baru*\nPendaftaran dibuka [GANTI: tanggal mulai] sampai [GANTI: tanggal selesai].\nDaftar langsung ke sekolah atau lewat [GANTI: tautan/cara daftar].\nKetik *syarat* untuk berkas yang diperlukan.
pendaftaran = *Pendaftaran Peserta Didik Baru*\nPendaftaran dibuka [GANTI: tanggal mulai] sampai [GANTI: tanggal selesai].\nKetik *syarat* untuk berkas, *biaya* untuk rincian biaya.
2 = *Biaya*\n[GANTI: rincian biaya, mis. SPP per bulan, uang gedung, seragam]\nPembayaran melalui [GANTI: cara bayar].
biaya = *Biaya*\n[GANTI: rincian biaya, mis. SPP per bulan, uang gedung, seragam]\nPembayaran melalui [GANTI: cara bayar].
3 = *Syarat Pendaftaran*\n- Fotokopi KK dan akta kelahiran\n- Fotokopi KTP orang tua\n- Pas foto [GANTI: ukuran dan jumlah]\n- [GANTI: syarat lain, mis. ijazah/SKHUN untuk jenjang lanjutan]
syarat = *Syarat Pendaftaran*\n- Fotokopi KK dan akta kelahiran\n- Fotokopi KTP orang tua\n- Pas foto [GANTI: ukuran dan jumlah]
4 = *Jadwal*\nJam belajar: [GANTI: hari dan jam]\nLibur: [GANTI: hari libur]
jadwal = *Jadwal*\nJam belajar: [GANTI: hari dan jam]
5 = *Ekstrakurikuler*\n[GANTI: daftar ekstrakurikuler]
ekstrakurikuler = *Ekstrakurikuler*\n[GANTI: daftar ekstrakurikuler]
6 = *Alamat*\n[GANTI: alamat lengkap sekolah]\nTelepon: [GANTI: nomor telepon]
alamat = *Alamat*\n[GANTI: alamat lengkap sekolah]
halo = Assalamualaikum, selamat datang di layanan informasi [GANTI: nama sekolah]. Ketik *menu* untuk melihat pilihan informasi.''',
    knowledge: r'''Nama sekolah: [GANTI: nama sekolah]. Alamat: [GANTI: alamat lengkap]. Telepon tata usaha: [GANTI: nomor]. Jam layanan TU: [GANTI: hari dan jam].

Pendaftaran peserta didik baru dibuka [GANTI: tanggal mulai] sampai [GANTI: tanggal selesai] untuk jenjang [GANTI: jenjang/kelas]. Pendaftaran dilakukan [GANTI: datang langsung/online lewat tautan]. Kuota tahun ini [GANTI: jumlah siswa].

Syarat pendaftaran: fotokopi KK, fotokopi akta kelahiran, fotokopi KTP kedua orang tua, pas foto [GANTI: ukuran/jumlah], dan [GANTI: syarat tambahan]. Berkas diserahkan ke tata usaha pada jam layanan.

Biaya: [GANTI: rincian lengkap, mis. uang pendaftaran, SPP per bulan, uang gedung, seragam, buku]. Pembayaran melalui [GANTI: tunai/transfer ke rekening]. Tersedia keringanan/beasiswa untuk [GANTI: kriteria, bila ada; bila tidak ada hapus kalimat ini].

Jam belajar [GANTI: hari dan jam]. Ekstrakurikuler: [GANTI: daftar]. Fasilitas: [GANTI: perpustakaan, lab, lapangan, musholla, dll].

Pertanyaan tentang nilai, absensi, atau urusan kelas diarahkan ke wali kelas. Pertanyaan yang tidak ada jawabannya di sini diarahkan ke tata usaha.''',
  ),
  _PaketContoh(
    nama: 'Pesantren / Yayasan',
    ringkas: 'Pendaftaran santri, syahriyah, program, kunjungan',
    ikon: Icons.mosque,
    warna: Color(0xFF00695C),
    prompt: r'''Anda adalah admin layanan informasi [GANTI: nama pesantren/yayasan] yang ramah, sopan, dan menjaga adab. Jawab singkat dan jelas dalam Bahasa Indonesia, hanya berdasarkan base knowledge. Bila informasi tidak ada, katakan jujur belum ada informasinya dan arahkan menghubungi kantor di [GANTI: nomor kantor]. Jangan mengarang biaya, tanggal, atau syarat. Gunakan sapaan yang santun untuk wali santri.''',
    menu: r'''menu = *Menu Informasi*\n1. Pendaftaran Santri\n2. Syarat\n3. Biaya / Syahriyah\n4. Program & Kegiatan\n5. Kunjungan Wali\n6. Alamat\n\nKetik angka atau kata kuncinya, atau tulis pertanyaan bebas.
1 = *Pendaftaran Santri Baru*\nDibuka [GANTI: tanggal mulai] sampai [GANTI: tanggal selesai].\nKetik *syarat* untuk berkas yang diperlukan.
pendaftaran = *Pendaftaran Santri Baru*\nDibuka [GANTI: tanggal mulai] sampai [GANTI: tanggal selesai].\nKetik *syarat* untuk berkas, *biaya* untuk rincian biaya.
2 = *Syarat Pendaftaran*\n- Fotokopi KK dan akta kelahiran\n- Fotokopi KTP orang tua/wali\n- Pas foto [GANTI: ukuran dan jumlah]\n- [GANTI: syarat lain]
syarat = *Syarat Pendaftaran*\n- Fotokopi KK dan akta kelahiran\n- Fotokopi KTP orang tua/wali\n- Pas foto [GANTI: ukuran dan jumlah]
3 = *Biaya / Syahriyah*\n[GANTI: rincian biaya masuk dan syahriyah per bulan, bila boleh diumumkan]\nPembayaran melalui [GANTI: cara bayar].
biaya = *Biaya / Syahriyah*\n[GANTI: rincian biaya, bila boleh diumumkan]
syahriyah = *Syahriyah*\n[GANTI: besaran dan cara pembayaran syahriyah]
4 = *Program & Kegiatan*\n[GANTI: program unggulan, kitab yang dikaji, tahfidz, sekolah formal]
program = *Program & Kegiatan*\n[GANTI: program unggulan dan kegiatan harian]
5 = *Kunjungan Wali*\nKunjungan wali setiap [GANTI: hari dan jam].\n[GANTI: aturan kunjungan dan kirim paket]
kunjungan = *Kunjungan Wali*\nSetiap [GANTI: hari dan jam].
6 = *Alamat*\n[GANTI: alamat lengkap]\nTelepon kantor: [GANTI: nomor]
alamat = *Alamat*\n[GANTI: alamat lengkap]
halo = Assalamualaikum warahmatullahi wabarakatuh, selamat datang di layanan informasi [GANTI: nama pesantren/yayasan]. Ketik *menu* untuk melihat pilihan informasi.''',
    knowledge: r'''Nama lembaga: [GANTI: nama pesantren/yayasan]. Alamat: [GANTI: alamat lengkap]. Telepon kantor: [GANTI: nomor]. Jam layanan kantor: [GANTI: hari dan jam].

Lembaga yang dikelola: [GANTI: daftar lembaga, mis. pondok putra, pondok putri, MTs, MA, madin].

Pendaftaran santri baru dibuka [GANTI: tanggal mulai] sampai [GANTI: tanggal selesai]. Syarat: fotokopi KK, akta kelahiran, KTP orang tua/wali, pas foto [GANTI: ukuran/jumlah], dan [GANTI: syarat tambahan]. Pendaftaran dilakukan [GANTI: datang langsung/online].

Biaya: [GANTI: biaya masuk dan syahriyah per bulan, hanya bila boleh diumumkan ke publik; bila tidak, tulis bahwa rincian biaya disampaikan langsung oleh kantor]. Pembayaran melalui [GANTI: cara bayar].

Program: [GANTI: program unggulan, pengajian kitab, tahfidz, sekolah formal, ekstrakurikuler]. Kegiatan harian santri: [GANTI: ringkasan jadwal harian].

Kunjungan wali: [GANTI: hari, jam, dan aturan]. Pengiriman paket untuk santri: [GANTI: cara dan alamat paket].

Pertanyaan tentang kondisi santri tertentu diarahkan ke pengurus/wali asuh. Pertanyaan yang tidak ada jawabannya di sini diarahkan ke kantor.''',
  ),
  _PaketContoh(
    nama: 'Toko / UMKM',
    ringkas: 'Katalog, harga, cara pesan, pengiriman, pembayaran',
    ikon: Icons.storefront,
    warna: Color(0xFFE65100),
    prompt: r'''Anda adalah admin toko [GANTI: nama toko] yang ramah dan membantu. Jawab singkat dan jelas dalam Bahasa Indonesia, hanya berdasarkan base knowledge. Bantu pelanggan memilih produk, jelaskan harga dan cara pesan. Bila stok atau harga tidak ada di knowledge, katakan akan dicekkan ke admin, jangan mengarang. Arahkan pemesanan sesuai cara yang tertulis di knowledge.''',
    menu: r'''menu = *Menu [GANTI: nama toko]*\n1. Katalog & Harga\n2. Cara Pesan\n3. Pengiriman\n4. Pembayaran\n5. Jam Buka & Alamat\n\nKetik angka atau kata kuncinya, atau tulis pertanyaan bebas.
1 = *Katalog & Harga*\n[GANTI: daftar produk dan harga]\nHarga bisa berubah, konfirmasi ke admin saat pesan.
katalog = *Katalog & Harga*\n[GANTI: daftar produk dan harga]
harga = *Harga*\n[GANTI: daftar harga produk utama]
2 = *Cara Pesan*\n1. Sebutkan produk dan jumlahnya\n2. Admin konfirmasi stok dan total\n3. Transfer, lalu kirim bukti\n4. Pesanan diproses/dikirim
pesan = *Cara Pesan*\nSebutkan produk dan jumlahnya di chat ini, admin akan konfirmasi stok dan totalnya.
order = *Cara Pesan*\nSebutkan produk dan jumlahnya di chat ini, admin akan konfirmasi stok dan totalnya.
3 = *Pengiriman*\n[GANTI: area pengiriman, kurir, ongkir, estimasi]
pengiriman = *Pengiriman*\n[GANTI: area, kurir, dan estimasi pengiriman]
ongkir = *Ongkos Kirim*\n[GANTI: ketentuan ongkir]
4 = *Pembayaran*\n[GANTI: transfer bank/e-wallet/COD dan nomornya]
pembayaran = *Pembayaran*\n[GANTI: metode pembayaran yang diterima]
5 = *Jam Buka & Alamat*\nBuka [GANTI: hari dan jam]\n[GANTI: alamat toko]
alamat = *Alamat Toko*\n[GANTI: alamat toko]\nBuka [GANTI: hari dan jam]
halo = Halo, selamat datang di [GANTI: nama toko]. Ketik *menu* untuk katalog dan cara pesan.''',
    knowledge: r'''Nama toko: [GANTI: nama toko]. Alamat: [GANTI: alamat]. Jam buka: [GANTI: hari dan jam]. Kontak admin: [GANTI: nomor].

Produk dan harga: [GANTI: daftar produk, varian, dan harga satuan/grosir]. Produk terlaris: [GANTI: sebutkan]. Minimum pembelian: [GANTI: bila ada].

Cara pesan: pelanggan menyebutkan produk dan jumlah di WhatsApp, admin konfirmasi stok dan total, pelanggan transfer dan mengirim bukti, pesanan diproses. Pesanan sebelum jam [GANTI: jam] dikirim hari yang sama.

Pengiriman: [GANTI: kurir yang dipakai, area layanan, estimasi, ketentuan ongkir/gratis ongkir]. Bisa ambil di toko pada jam buka.

Pembayaran: [GANTI: bank dan nomor rekening, e-wallet, COD bila ada]. Retur/komplain: [GANTI: ketentuan, mis. barang rusak diganti dengan video unboxing].

Bila ditanya stok real-time atau harga di luar daftar, katakan akan dicekkan ke admin.''',
  ),
  _PaketContoh(
    nama: 'Klinik / Layanan',
    ringkas: 'Jadwal praktik, layanan, biaya, reservasi',
    ikon: Icons.local_hospital,
    warna: Color(0xFFAD1457),
    prompt: r'''Anda adalah admin layanan informasi [GANTI: nama klinik/layanan] yang ramah dan empatik. Jawab singkat dan jelas dalam Bahasa Indonesia, hanya berdasarkan base knowledge: jadwal, layanan, biaya, dan cara reservasi. Anda BUKAN tenaga medis: jangan memberi diagnosis, resep, atau saran pengobatan. Bila penanya menggambarkan keluhan, sarankan periksa langsung dan bantu arahkan reservasi. Keadaan darurat arahkan ke IGD/119.''',
    menu: r'''menu = *Menu Informasi*\n1. Jadwal Praktik\n2. Layanan\n3. Biaya\n4. Reservasi\n5. Alamat & Jam Buka\n\nKetik angka atau kata kuncinya, atau tulis pertanyaan bebas.
1 = *Jadwal Praktik*\n[GANTI: nama dokter/tenaga dan jadwalnya]
jadwal = *Jadwal Praktik*\n[GANTI: jadwal praktik per dokter/layanan]
2 = *Layanan*\n[GANTI: daftar layanan yang tersedia]
layanan = *Layanan*\n[GANTI: daftar layanan]
3 = *Biaya*\n[GANTI: kisaran biaya konsultasi dan tindakan umum]\nBiaya pasti tergantung pemeriksaan dokter.
biaya = *Biaya*\n[GANTI: kisaran biaya]
4 = *Reservasi*\nKirim nama, tanggal, dan layanan yang diinginkan di chat ini.\nAdmin akan konfirmasi jadwalnya.
reservasi = *Reservasi*\nKirim nama, tanggal, dan layanan yang diinginkan di chat ini.
daftar = *Reservasi*\nKirim nama, tanggal, dan layanan yang diinginkan di chat ini.
5 = *Alamat & Jam Buka*\n[GANTI: alamat]\nBuka [GANTI: hari dan jam]
alamat = *Alamat*\n[GANTI: alamat]\nBuka [GANTI: hari dan jam]
halo = Halo, selamat datang di layanan informasi [GANTI: nama klinik/layanan]. Ketik *menu* untuk jadwal dan reservasi.''',
    knowledge: r'''Nama klinik/layanan: [GANTI: nama]. Alamat: [GANTI: alamat lengkap]. Telepon/WA admin: [GANTI: nomor]. Jam buka: [GANTI: hari dan jam].

Layanan yang tersedia: [GANTI: daftar layanan, mis. poli umum, gigi, KIA, laboratorium, fisioterapi]. Fasilitas: [GANTI: apotek, lab, USG, dll].

Jadwal praktik: [GANTI: nama dokter/tenaga, hari, dan jam praktik masing-masing]. Jadwal dapat berubah pada hari libur; konfirmasi ke admin.

Biaya: [GANTI: kisaran biaya konsultasi dan tindakan umum]. Menerima pembayaran [GANTI: tunai, transfer, BPJS/asuransi bila berlaku]. Biaya pasti ditentukan setelah pemeriksaan.

Reservasi: kirim nama pasien, tanggal, dan layanan yang diinginkan lewat WhatsApp; admin mengonfirmasi. Datang 15 menit sebelum jadwal dan bawa [GANTI: KTP/kartu berobat/kartu BPJS].

Bot tidak memberi diagnosis atau resep. Keluhan yang berat/darurat diarahkan ke IGD terdekat atau 119.''',
  ),
];

class PaketContohPage extends StatefulWidget {
  const PaketContohPage({super.key});

  @override
  State<PaketContohPage> createState() => _PaketContohPageState();
}

class _PaketContohPageState extends State<PaketContohPage> {
  bool _proses = false;

  Future<void> _pakai(_PaketContoh paket) async {
    final yakin = await konfirmasi(
      context,
      'Pakai Paket ${paket.nama}?',
      'Prompt, menu kata kunci, dan knowledge base akan DITIMPA '
          'dengan contoh paket ${paket.nama}.\n\n'
          'Bila isi sekarang penting, backup dulu lewat '
          'Pengaturan > Backup Data Bot > Export Backup.\n\n'
          'Sesudah terpasang, ganti semua penanda [GANTI: ...] '
          'dengan data Anda.',
      'Timpa & Pakai',
    );
    if (!yakin || !mounted) return;
    setState(() => _proses = true);
    try {
      await Api.put('/prompt', {'text': paket.prompt});
      await Api.put('/menu', {'text': paket.menu});
      await Api.put('/knowledge', {'text': paket.knowledge});
      if (!mounted) return;
      tampilPesan(
        context,
        'Paket ${paket.nama} terpasang. Ganti penanda [GANTI: ...] '
        'di Prompt, Menu & Kata Kunci, dan Knowledge Base.',
      );
    } catch (e) {
      if (mounted) tampilPesan(context, pesanManagerMati);
    } finally {
      if (mounted) setState(() => _proses = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Paket Contoh',
          style: TextStyle(fontWeight: FontWeight.w700, color: Colors.white),
        ),
        backgroundColor: hijauTerang,
        foregroundColor: Colors.white,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
        children: [
          Card(
            color: latarLembut(
              context,
              const Color(0xFFE2F4E6),
              const Color(0xFF123524),
            ),
            child: const Padding(
              padding: EdgeInsets.all(14),
              child: Text(
                'Pilih bidang Anda, prompt, menu, dan knowledge contoh '
                'langsung terisi. Tinggal ganti penanda [GANTI: ...] '
                'dengan data Anda, bot langsung bisa menjawab.',
                style: TextStyle(fontSize: 14, height: 1.4),
              ),
            ),
          ),
          const SizedBox(height: 14),
          for (final paket in _daftarPaket) ...[
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        CircleAvatar(
                          radius: 24,
                          backgroundColor: paket.warna,
                          child: Icon(
                            paket.ikon,
                            color: Colors.white,
                            size: 26,
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                paket.nama,
                                style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(paket.ringkas),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    FilledButton(
                      onPressed: _proses ? null : () => _pakai(paket),
                      child: const Text('Pakai'),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
          ],
          if (_proses) const Center(child: CircularProgressIndicator()),
          const Text(
            'Memakai paket menimpa isi yang ada. Backup dulu bila '
            'isi sekarang masih diperlukan.',
            style: TextStyle(fontSize: 13),
          ),
        ],
      ),
    );
  }
}

class PanduanPage extends StatefulWidget {
  const PanduanPage({super.key});

  @override
  State<PanduanPage> createState() => _PanduanPageState();
}

class _LangkahPanduan {
  final String judul;
  final String keterangan;
  final String? labelTombol;
  final String? tautan;
  final bool salinPerintah;
  final String? perintah;
  final String? halamanTujuan;

  const _LangkahPanduan({
    required this.judul,
    required this.keterangan,
    this.labelTombol,
    this.tautan,
    this.salinPerintah = false,
    this.perintah,
    this.halamanTujuan,
  });
}

class _PanduanPageState extends State<PanduanPage> {
  static const String _perintahPasang =
      'pkg update -y && pkg install -y curl && '
      'curl -fsSL https://raw.githubusercontent.com/takterbatas/'
      'bot-wa-panel/main/backend/install.sh | bash';

  static const List<_LangkahPanduan> _langkah = [
    _LangkahPanduan(
      judul: 'Install Termux',
      keterangan:
          'Termux adalah tempat mesin bot berjalan di HP ini. '
          'Ketuk tombol di bawah, lalu install Termux dari F-Droid. '
          'Jangan install Termux dari Play Store karena versinya sudah lama.',
      labelTombol: 'Buka Halaman Termux',
      tautan: 'https://f-droid.org/packages/com.termux/',
    ),
    _LangkahPanduan(
      judul: 'Install Termux:Boot',
      keterangan:
          'Termux:Boot membuat bot menyala sendiri setelah HP restart. '
          'Install dari F-Droid, lalu buka aplikasinya sekali saja '
          'supaya aktif.',
      labelTombol: 'Buka Halaman Termux:Boot',
      tautan: 'https://f-droid.org/packages/com.termux.boot/',
    ),
    _LangkahPanduan(
      judul: 'Pasang Mesin Bot di Termux',
      keterangan:
          'Buka Termux, tempel perintah di bawah ini, lalu tekan Enter. '
          'Tunggu sampai selesai. Perintah ini memasang semua yang '
          'dibutuhkan bot secara otomatis.',
      labelTombol: 'Salin Perintah',
      salinPerintah: true,
    ),
    _LangkahPanduan(
      judul: 'Aktifkan Tombol Aktifkan Sekarang (sekali saja)',
      keterangan:
          'Langkah ini hanya sekali. Tempel perintah di bawah ini di '
          'Termux lalu tekan Enter, sesudah itu tutup Termux dan buka '
          'lagi. Setelah langkah ini, bila HP mati atau restart Anda '
          'tidak perlu membuka Termux dan mengetik kode lagi: cukup '
          'buka aplikasi ini dan ketuk Aktifkan Sekarang di modal '
          'Pemeriksaan Awal. Pertama kali tombol itu diketuk, aplikasi '
          'akan meminta izin menjalankan perintah di Termux: ketuk '
          'Izinkan. Izin itu hanya diminta sekali.',
      labelTombol: 'Salin Perintah',
      salinPerintah: true,
      perintah:
          'mkdir -p ~/.termux && echo "allow-external-apps=true" '
          '>> ~/.termux/termux.properties',
    ),
    _LangkahPanduan(
      judul: 'Buat Kunci AI Gratis',
      keterangan:
          'Bot memakai AI Google Gemini yang gratis tanpa kartu kredit. '
          'Ketuk tombol di bawah, masuk dengan akun Google, lalu ketuk '
          '"Create API key" dan salin kuncinya.',
      labelTombol: 'Buka Google AI Studio',
      tautan: 'https://aistudio.google.com/apikey',
    ),
    _LangkahPanduan(
      judul: 'Isi Kunci API di Pengaturan',
      keterangan:
          'Buka halaman Pengaturan, pilih Provider AI "Google Gemini '
          '(gratis)", tempel kunci API tadi, isi Nomor Bot dengan nomor '
          'WhatsApp khusus bot, lalu ketuk Simpan Pengaturan.',
      labelTombol: 'Ke Halaman Pengaturan',
      halamanTujuan: 'pengaturan',
    ),
    _LangkahPanduan(
      judul: 'Hubungkan WhatsApp',
      keterangan:
          'Buka halaman Bot, ketuk Hubungkan WhatsApp. Kode pairing '
          '8 digit akan tampil. Di WhatsApp nomor bot: Pengaturan > '
          'Perangkat tertaut > Tautkan perangkat > Tautkan dengan '
          'nomor telepon, lalu masukkan kode itu.',
      labelTombol: 'Ke Halaman Bot',
      halamanTujuan: 'bot',
    ),
    _LangkahPanduan(
      judul: 'Tes Kirim Pesan',
      keterangan:
          'Dari nomor lain, kirim pesan WhatsApp ke nomor bot, misalnya '
          '"Halo" atau "menu". Bila bot membalas, pemasangan berhasil. '
          'Setelah itu sesuaikan Prompt dan Knowledge Base dengan '
          'kebutuhan Anda.',
    ),
    _LangkahPanduan(
      judul: 'Matikan Hemat Baterai',
      keterangan:
          'Supaya bot tidak dimatikan HP: buka Pengaturan HP > '
          'Aplikasi > Termux > Baterai, pilih "Tidak dibatasi". '
          'Lakukan hal yang sama untuk aplikasi Bot WA Panel ini. '
          'Nama menunya bisa sedikit berbeda di tiap merek HP.',
    ),
  ];

  final Set<int> _selesai = {};
  bool _memeriksa = true;
  bool _managerTerhubung = false;
  bool _botBerjalan = false;
  bool _waTerhubung = false;
  bool _kunciTerisi = false;

  @override
  void initState() {
    super.initState();
    _muatCentang();
    _periksaStatus();
  }

  Future<void> _muatCentang() async {
    final prefs = await SharedPreferences.getInstance();
    final tersimpan = prefs.getStringList('panduan_selesai') ?? [];
    if (!mounted) return;
    setState(() {
      _selesai
        ..clear()
        ..addAll(tersimpan.map(int.tryParse).whereType<int>());
    });
  }

  Future<void> _ubahCentang(int index, bool nilai) async {
    setState(() {
      if (nilai) {
        _selesai.add(index);
      } else {
        _selesai.remove(index);
      }
    });
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(
      'panduan_selesai',
      _selesai.map((e) => e.toString()).toList(),
    );
  }

  Future<void> _periksaStatus() async {
    setState(() => _memeriksa = true);
    var manager = false;
    var berjalan = false;
    var wa = false;
    var kunci = false;
    try {
      final status = await Api.get('/status');
      manager = true;
      berjalan = status['botRunning'] == true;
      wa = status['waConnected'] == true;
      try {
        final settings = await Api.get('/settings');
        kunci = settings['hasApiKey'] == true;
      } catch (e) {
        // Kunci dianggap belum terisi bila pengaturan tidak terbaca.
      }
    } catch (e) {
      manager = false;
    }
    if (!mounted) return;
    setState(() {
      _managerTerhubung = manager;
      _botBerjalan = berjalan;
      _waTerhubung = wa;
      _kunciTerisi = kunci;
      _memeriksa = false;
    });
  }

  Future<void> _bukaTautan(String tautan) async {
    final uri = Uri.parse(tautan);
    final berhasil = await launchUrl(
      uri,
      mode: LaunchMode.externalApplication,
    );
    if (!berhasil && mounted) {
      tampilPesan(context, 'Tidak bisa membuka tautan. Salin manual: $tautan');
    }
  }

  Future<void> _salinPerintah([String? perintah]) async {
    await Clipboard.setData(
      ClipboardData(text: perintah ?? _perintahPasang),
    );
    if (mounted) {
      tampilPesan(context, 'Perintah tersalin. Tempel di Termux lalu Enter.');
    }
  }

  Widget _barisStatus(String label, bool ok) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Icon(
            ok ? Icons.check_circle : Icons.cancel_outlined,
            color: ok ? hijauTerang : Colors.grey,
            size: 22,
          ),
          const SizedBox(width: 10),
          Expanded(child: Text(label, style: const TextStyle(fontSize: 15))),
          Text(
            ok ? 'Ya' : 'Belum',
            style: TextStyle(
              fontWeight: FontWeight.w700,
              color: ok
                  ? latarLembut(context, hijauGelap, const Color(0xFF4ADE80))
                  : teksSekunder(context),
            ),
          ),
        ],
      ),
    );
  }

  Widget _kartuLangkah(int index, _LangkahPanduan langkah) {
    final selesai = _selesai.contains(index);
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CircleAvatar(
                  radius: 16,
                  backgroundColor: selesai ? hijauTerang : hijauWa,
                  child: Text(
                    '${index + 1}',
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    langkah.judul,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                Checkbox(
                  value: selesai,
                  onChanged: (nilai) => _ubahCentang(index, nilai ?? false),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(left: 42),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    langkah.keterangan,
                    style: const TextStyle(fontSize: 14.5, height: 1.4),
                  ),
                  if (langkah.salinPerintah) ...[
                    const SizedBox(height: 10),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFF10231C),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: SelectableText(
                        langkah.perintah ?? _perintahPasang,
                        style: const TextStyle(
                          color: Color(0xFFB9F6CA),
                          fontFamily: 'monospace',
                          fontSize: 12.5,
                          height: 1.4,
                        ),
                      ),
                    ),
                  ],
                  if (langkah.labelTombol != null) ...[
                    const SizedBox(height: 10),
                    FilledButton.icon(
                      onPressed: () {
                        if (langkah.salinPerintah) {
                          _salinPerintah(langkah.perintah);
                        } else if (langkah.tautan != null) {
                          _bukaTautan(langkah.tautan!);
                        } else if (langkah.halamanTujuan == 'pengaturan') {
                          Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) =>
                                  const PengaturanPage(tampilKembali: true),
                            ),
                          );
                        } else if (langkah.halamanTujuan == 'bot') {
                          Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => const BotPage(),
                            ),
                          );
                        }
                      },
                      icon: Icon(
                        langkah.salinPerintah
                            ? Icons.copy
                            : langkah.tautan != null
                                ? Icons.open_in_new
                                : Icons.arrow_forward,
                      ),
                      label: Text(langkah.labelTombol!),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: appBarHijau('Panduan Instalasi'),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
        children: [
          Card(
            color: latarLembut(
              context,
              const Color(0xFFE2F4E6),
              const Color(0xFF123524),
            ),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Status Pemasangan',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 6),
                  if (_memeriksa)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 8),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2.5),
                          ),
                          SizedBox(width: 10),
                          Text('Memeriksa...'),
                        ],
                      ),
                    )
                  else ...[
                    _barisStatus('Bot Manager terhubung', _managerTerhubung),
                    _barisStatus('Bot berjalan', _botBerjalan),
                    _barisStatus('WhatsApp terhubung', _waTerhubung),
                    _barisStatus('Kunci API terisi', _kunciTerisi),
                  ],
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: _memeriksa ? null : _periksaStatus,
                    icon: const Icon(Icons.refresh),
                    label: const Text('Periksa Ulang'),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            'Ikuti langkah 1 sampai ${_langkah.length} berurutan, '
            'centang yang sudah '
            'selesai. Selesai: ${_selesai.length} dari ${_langkah.length} langkah.',
            style: const TextStyle(fontSize: 14.5, height: 1.4),
          ),
          const SizedBox(height: 8),
          for (var i = 0; i < _langkah.length; i++) _kartuLangkah(i, _langkah[i]),
        ],
      ),
    );
  }
}

class MenuKataKunciPage extends StatefulWidget {
  const MenuKataKunciPage({super.key});

  @override
  State<MenuKataKunciPage> createState() => _MenuKataKunciPageState();
}

class _MenuKataKunciPageState extends State<MenuKataKunciPage> {
  final TextEditingController _controller = TextEditingController();
  bool _memuat = true;
  bool _menyimpan = false;
  String? _error;

  @override
  void initState() {
    super.initState();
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
      final data = await Api.get('/menu');
      if (!mounted) return;
      _controller.text = (data['text'] ?? '').toString();
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = pesanManagerMati);
    } finally {
      if (mounted) setState(() => _memuat = false);
    }
  }

  Future<void> _simpan() async {
    if (_menyimpan) return;
    setState(() => _menyimpan = true);
    try {
      await Api.put('/menu', {'text': _controller.text});
      if (mounted) tampilPesan(context, 'Menu & kata kunci tersimpan');
    } catch (e) {
      if (mounted) tampilPesan(context, pesanManagerMati);
    } finally {
      if (mounted) setState(() => _menyimpan = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: appBarHijau(
        'Menu & Kata Kunci',
        actions: [
          IconButton(
            tooltip: 'Simpan',
            onPressed: _menyimpan ? null : _simpan,
            icon: const Icon(Icons.save),
          ),
        ],
      ),
      body: _memuat
          ? const Center(child: CircularProgressIndicator())
          : Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (_error != null) ...[
                    KartuError(pesan: _error!, onCobaLagi: _muat),
                    const SizedBox(height: 14),
                  ],
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: latarLembut(
                        context,
                        const Color(0xFFE3F0FC),
                        const Color(0xFF12283D),
                      ),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(Icons.info, color: Color(0xFF1565C0)),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Satu baris satu kata kunci, formatnya:\n'
                            'kata kunci = jawaban\n\n'
                            'Contoh:\n'
                            'menu = Silakan pilih:\\n1. Pendaftaran\\n'
                            '2. Biaya\\n3. Lokasi\n'
                            '1 = Pendaftaran dibuka setiap hari kerja.\n'
                            'harga = Biaya mulai Rp50.000.\n\n'
                            'Bila pengguna mengetik kata kunci persis, '
                            'bot menjawab itu tanpa AI. Ketik "menu" '
                            'menampilkan menu.',
                            style: TextStyle(
                              color: latarLembut(
                                context,
                                const Color(0xFF0D47A1),
                                const Color(0xFF90CAF9),
                              ),
                              fontSize: 14.5,
                              height: 1.45,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'Daftar Kata Kunci',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Expanded(
                    child: TextField(
                      controller: _controller,
                      expands: true,
                      maxLines: null,
                      minLines: null,
                      textAlignVertical: TextAlignVertical.top,
                      decoration: const InputDecoration(
                        hintText: 'menu = ...\n1 = ...\nharga = ...',
                        alignLabelWithHint: true,
                      ),
                      style: const TextStyle(fontSize: 16, height: 1.45),
                    ),
                  ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: _menyimpan ? null : _simpan,
                    icon: const Icon(Icons.save),
                    label: Text(
                      _menyimpan ? 'Menyimpan...' : 'Simpan Kata Kunci',
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}

// ---------------------------------------------------------------------------
// Blast & Penjadwalan anti-banned
// ---------------------------------------------------------------------------

class Kontak {
  final String id;
  final String name;
  final String number;
  final bool optIn;
  final String group;
  final String label;

  Kontak({
    required this.id,
    required this.name,
    required this.number,
    required this.optIn,
    this.group = '',
    this.label = '',
  });

  factory Kontak.fromJson(Map<String, dynamic> json) {
    return Kontak(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      number: (json['number'] ?? '').toString(),
      optIn: json['optIn'] == true,
      group: (json['group'] ?? '').toString(),
      label: (json['label'] ?? '').toString(),
    );
  }
}

class TemplatePesan {
  final String id;
  final String name;
  final String text;

  TemplatePesan({required this.id, required this.name, required this.text});

  factory TemplatePesan.fromJson(Map<String, dynamic> json) {
    return TemplatePesan(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      text: (json['text'] ?? '').toString(),
    );
  }
}

class Kampanye {
  final String id;
  final int total;
  final int sent;
  final int failed;
  final int pending;
  final String status;
  final String message;
  final String reason;

  Kampanye({
    required this.id,
    required this.total,
    required this.sent,
    required this.failed,
    required this.pending,
    required this.status,
    required this.message,
    this.reason = '',
  });

  factory Kampanye.fromJson(Map<String, dynamic> json) {
    return Kampanye(
      id: (json['id'] ?? '').toString(),
      total: (json['total'] as num?)?.toInt() ?? 0,
      sent: (json['sent'] as num?)?.toInt() ?? 0,
      failed: (json['failed'] as num?)?.toInt() ?? 0,
      pending: (json['pending'] as num?)?.toInt() ?? 0,
      status: (json['status'] ?? '').toString(),
      message: (json['message'] ?? '').toString(),
      reason: (json['reason'] ?? json['pauseReason'] ?? '').toString(),
    );
  }

  String get labelStatus {
    switch (status) {
      case 'running':
        return 'Berjalan';
      case 'paused':
        return 'Jeda';
      case 'paused_auto':
        return 'Dijeda Otomatis';
      case 'waiting_hours':
        return 'Menunggu Jam Aktif';
      case 'done':
        return 'Selesai';
      case 'cancelled':
        return 'Dibatalkan';
      default:
        return status.isEmpty ? '-' : status;
    }
  }

  bool get aktif =>
      status == 'running' ||
      status == 'paused' ||
      status == 'paused_auto' ||
      status == 'waiting_hours';
}

class Jadwal {
  final String id;
  final String message;
  final int at;
  final String repeat;
  final bool enabled;
  final int? lastRun;

  Jadwal({
    required this.id,
    required this.message,
    required this.at,
    required this.repeat,
    required this.enabled,
    required this.lastRun,
  });

  factory Jadwal.fromJson(Map<String, dynamic> json) {
    return Jadwal(
      id: (json['id'] ?? '').toString(),
      message: (json['message'] ?? '').toString(),
      at: (json['at'] as num?)?.toInt() ?? 0,
      repeat: (json['repeat'] ?? 'none').toString(),
      enabled: json['enabled'] != false,
      lastRun: (json['lastRun'] as num?)?.toInt(),
    );
  }

  String get labelUlang {
    switch (repeat) {
      case 'daily':
        return 'Harian';
      case 'weekly':
        return 'Mingguan';
      default:
        return 'Sekali';
    }
  }
}

List<Kontak> parseKontak(Map<String, dynamic> data) {
  final raw = data['contacts'];
  if (raw is! List) return [];
  return raw
      .whereType<Map<String, dynamic>>()
      .map(Kontak.fromJson)
      .toList();
}

class BlastJadwalPage extends StatelessWidget {
  const BlastJadwalPage({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: const Text(
            'Blast & Jadwal',
            style: TextStyle(fontWeight: FontWeight.w700, color: Colors.white),
          ),
          backgroundColor: hijauTerang,
          foregroundColor: Colors.white,
          bottom: const TabBar(
            labelColor: Colors.white,
            unselectedLabelColor: Color(0xFFD8F3DC),
            indicatorColor: Colors.white,
            indicatorWeight: 3,
            tabs: [
              Tab(icon: Icon(Icons.campaign), text: 'Blast'),
              Tab(icon: Icon(Icons.schedule), text: 'Jadwal'),
              Tab(icon: Icon(Icons.contacts), text: 'Kontak'),
            ],
          ),
        ),
        body: const TabBarView(
          children: [
            _BlastTab(),
            _JadwalTab(),
            _KontakTab(),
          ],
        ),
      ),
    );
  }
}

Widget judulBagian(String teks) {
  return Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Text(
      teks,
      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
    ),
  );
}

class _KontakTab extends StatefulWidget {
  const _KontakTab();

  @override
  State<_KontakTab> createState() => _KontakTabState();
}

class _KontakTabState extends State<_KontakTab> {
  final _nama = TextEditingController();
  final _nomor = TextEditingController();
  final _grupBaru = TextEditingController();
  final _labelBaru = TextEditingController();
  final _impor = TextEditingController();
  List<Kontak> _kontak = [];
  String _filterGrup = '';
  String _filterLabel = '';
  bool _optInBaru = true;
  bool _memuat = true;
  bool _proses = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _muat();
  }

  @override
  void dispose() {
    _nama.dispose();
    _nomor.dispose();
    _grupBaru.dispose();
    _labelBaru.dispose();
    _impor.dispose();
    super.dispose();
  }

  Future<void> _muat() async {
    try {
      final data = await Api.get('/contacts');
      if (!mounted) return;
      setState(() {
        _kontak = parseKontak(data);
        _error = null;
        _memuat = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = pesanManagerMati;
        _memuat = false;
      });
    }
  }

  Future<void> _tambah() async {
    final nomor = _nomor.text.replaceAll(RegExp(r'\D'), '');
    if (nomor.length < 9) {
      tampilPesan(context, 'Nomor WhatsApp belum benar');
      return;
    }
    setState(() => _proses = true);
    try {
      await Api.post('/contacts', {
        'name': _nama.text.trim(),
        'number': nomor,
        'optIn': _optInBaru,
        'group': _grupBaru.text.trim(),
        'label': _labelBaru.text.trim(),
      });
      _nama.clear();
      _nomor.clear();
      await _muat();
      if (mounted) tampilPesan(context, 'Kontak ditambahkan');
    } catch (e) {
      if (mounted) tampilPesan(context, pesanManagerMati);
    } finally {
      if (mounted) setState(() => _proses = false);
    }
  }

  Future<void> _imporKontak() async {
    if (_impor.text.trim().isEmpty) {
      tampilPesan(context, 'Tempel daftar nomor dulu');
      return;
    }
    setState(() => _proses = true);
    try {
      final hasil = await Api.post('/contacts/import', {'text': _impor.text});
      final added = (hasil['added'] as num?)?.toInt() ?? 0;
      _impor.clear();
      await _muat();
      if (mounted) tampilPesan(context, '$added kontak berhasil diimpor');
    } catch (e) {
      if (mounted) tampilPesan(context, pesanManagerMati);
    } finally {
      if (mounted) setState(() => _proses = false);
    }
  }

  Future<void> _dariKontakHp() async {
    final jumlah = await Navigator.of(context).push<int>(
      MaterialPageRoute(builder: (_) => const _PilihKontakHpPage()),
    );
    if (jumlah == null || !mounted) return;
    await _muat();
    if (mounted) {
      tampilPesan(context, '$jumlah kontak dari HP berhasil diimpor');
    }
  }

  Future<void> _ubahOptIn(Kontak kontak, bool nilai) async {
    setState(() {
      _kontak = _kontak
          .map(
            (k) => k.id == kontak.id
                ? Kontak(
                    id: k.id,
                    name: k.name,
                    number: k.number,
                    optIn: nilai,
                    group: k.group,
                    label: k.label,
                  )
                : k,
          )
          .toList();
    });
    try {
      await Api.put('/contacts', {'id': kontak.id, 'optIn': nilai});
    } catch (e) {
      if (mounted) tampilPesan(context, pesanManagerMati);
      await _muat();
    }
  }

  Future<void> _hapus(Kontak kontak) async {
    final nama = kontak.name.isEmpty ? formatNomor(kontak.number) : kontak.name;
    final ya = await konfirmasi(
      context,
      'Hapus kontak?',
      'Kontak $nama akan dihapus dari daftar penerima.',
      'Hapus',
    );
    if (!ya || !mounted) return;
    try {
      await Api.delete('/contacts?id=${Uri.encodeComponent(kontak.id)}');
      await _muat();
      if (mounted) tampilPesan(context, 'Kontak dihapus');
    } catch (e) {
      if (mounted) tampilPesan(context, pesanManagerMati);
    }
  }

  Future<void> _editLabel(Kontak kontak) async {
    final hasil = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => _EditLabelPage(kontak: kontak),
      ),
    );
    if (hasil == null || !mounted) return;
    try {
      await Api.put('/contacts', {'id': kontak.id, 'label': hasil});
      await _muat();
      if (mounted) tampilPesan(context, 'Label kontak diperbarui');
    } catch (e) {
      if (mounted) tampilPesan(context, pesanManagerMati);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_memuat) {
      return const Center(child: CircularProgressIndicator());
    }
    final jumlahOptIn = _kontak.where((k) => k.optIn).length;
    final daftarGrup = _kontak
        .map((k) => k.group.trim())
        .where((g) => g.isNotEmpty)
        .toSet()
        .toList()
      ..sort();
    final daftarLabel = _kontak
        .map((k) => k.label.trim())
        .where((l) => l.isNotEmpty)
        .toSet()
        .toList()
      ..sort();
    var kontakTampil = _filterGrup.isEmpty
        ? _kontak
        : _filterGrup == '__tanpa_grup__'
            ? _kontak.where((k) => k.group.trim().isEmpty).toList()
            : _kontak.where((k) => k.group.trim() == _filterGrup).toList();
    if (_filterLabel.isNotEmpty) {
      kontakTampil = _filterLabel == '__tanpa_label__'
          ? kontakTampil.where((k) => k.label.trim().isEmpty).toList()
          : kontakTampil
              .where((k) => k.label.trim() == _filterLabel)
              .toList();
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
      children: [
        if (_error != null) ...[
          KartuError(pesan: _error!, onCobaLagi: _muat),
          const SizedBox(height: 14),
        ],
        Card(
          color: latarLembut(
            context,
            const Color(0xFFE2F4E6),
            const Color(0xFF123524),
          ),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                const Icon(Icons.verified_user, color: hijauGelap),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Hanya kontak opt-in yang menerima blast. '
                    'Saat ini $jumlahOptIn dari ${_kontak.length} kontak opt-in.',
                    style: const TextStyle(fontSize: 14),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 18),
        FilledButton.icon(
          onPressed: _proses ? null : _dariKontakHp,
          icon: const Icon(Icons.contacts),
          label: const Text('Dari Kontak HP'),
        ),
        const SizedBox(height: 18),
        judulBagian('Tambah Kontak'),
        TextField(
          controller: _nama,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(
            labelText: 'Nama',
            hintText: 'Nama penerima',
            prefixIcon: Icon(Icons.person_outline),
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _nomor,
          keyboardType: TextInputType.phone,
          decoration: const InputDecoration(
            labelText: 'Nomor WhatsApp',
            hintText: '6281234567890',
            prefixIcon: Icon(Icons.phone_outlined),
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _grupBaru,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(
            labelText: 'Grup (opsional)',
            hintText: 'Contoh: Wali Santri, Alumni, Pelanggan',
            prefixIcon: Icon(Icons.group_outlined),
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _labelBaru,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(
            labelText: 'Label (opsional)',
            hintText: 'Contoh: Sudah Daftar, Follow Up, VIP',
            prefixIcon: Icon(Icons.label_outline),
          ),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Opt-in menerima blast'),
          subtitle: const Text('Kontak setuju menerima pesan broadcast'),
          value: _optInBaru,
          onChanged: (v) => setState(() => _optInBaru = v),
        ),
        FilledButton.icon(
          onPressed: _proses ? null : _tambah,
          icon: const Icon(Icons.person_add),
          label: const Text('Tambah Kontak'),
        ),
        const SizedBox(height: 22),
        judulBagian('Impor Banyak Kontak'),
        const Text(
          'Tempel satu kontak per baris. Format: nama,nomor atau nomor saja.',
          style: TextStyle(fontSize: 13),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _impor,
          minLines: 4,
          maxLines: 8,
          decoration: const InputDecoration(
            hintText: 'Budi,6281234567890\nSiti,6289876543210\n6285551234567',
            alignLabelWithHint: true,
          ),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: _proses ? null : _imporKontak,
          icon: const Icon(Icons.upload_file),
          label: const Text('Impor Kontak'),
        ),
        const SizedBox(height: 22),
        Row(
          children: [
            Expanded(child: judulBagian('Daftar Kontak (${_kontak.length})')),
            IconButton(
              tooltip: 'Muat ulang',
              onPressed: _muat,
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        if (daftarGrup.isNotEmpty) ...[
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ChoiceChip(
                label: const Text('Semua grup'),
                selected: _filterGrup.isEmpty,
                showCheckmark: false,
                selectedColor: hijauTerang,
                labelStyle: TextStyle(
                  color: _filterGrup.isEmpty
                      ? Colors.white
                      : Colors.grey.shade900,
                  fontWeight: FontWeight.w600,
                ),
                onSelected: (_) => setState(() => _filterGrup = ''),
              ),
              for (final grup in daftarGrup)
                ChoiceChip(
                  label: Text(grup),
                  selected: _filterGrup == grup,
                  showCheckmark: false,
                  selectedColor: hijauTerang,
                  labelStyle: TextStyle(
                    color:
                        _filterGrup == grup ? Colors.white : Colors.grey.shade900,
                    fontWeight: FontWeight.w600,
                  ),
                  onSelected: (_) => setState(() => _filterGrup = grup),
                ),
              ChoiceChip(
                label: const Text('Tanpa grup'),
                selected: _filterGrup == '__tanpa_grup__',
                showCheckmark: false,
                selectedColor: hijauTerang,
                labelStyle: TextStyle(
                  color: _filterGrup == '__tanpa_grup__'
                      ? Colors.white
                      : Colors.grey.shade900,
                  fontWeight: FontWeight.w600,
                ),
                onSelected: (_) =>
                    setState(() => _filterGrup = '__tanpa_grup__'),
              ),
            ],
          ),
          const SizedBox(height: 12),
        ],
        if (daftarLabel.isNotEmpty) ...[
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ChoiceChip(
                label: const Text('Semua label'),
                selected: _filterLabel.isEmpty,
                showCheckmark: false,
                selectedColor: hijauTerang,
                labelStyle: TextStyle(
                  color: _filterLabel.isEmpty
                      ? Colors.white
                      : Colors.grey.shade900,
                  fontWeight: FontWeight.w600,
                ),
                onSelected: (_) => setState(() => _filterLabel = ''),
              ),
              for (final label in daftarLabel)
                ChoiceChip(
                  label: Text(label),
                  selected: _filterLabel == label,
                  showCheckmark: false,
                  selectedColor: hijauTerang,
                  labelStyle: TextStyle(
                    color: _filterLabel == label
                        ? Colors.white
                        : Colors.grey.shade900,
                    fontWeight: FontWeight.w600,
                  ),
                  onSelected: (_) => setState(() => _filterLabel = label),
                ),
              ChoiceChip(
                label: const Text('Tanpa label'),
                selected: _filterLabel == '__tanpa_label__',
                showCheckmark: false,
                selectedColor: hijauTerang,
                labelStyle: TextStyle(
                  color: _filterLabel == '__tanpa_label__'
                      ? Colors.white
                      : Colors.grey.shade900,
                  fontWeight: FontWeight.w600,
                ),
                onSelected: (_) =>
                    setState(() => _filterLabel = '__tanpa_label__'),
              ),
            ],
          ),
          const SizedBox(height: 12),
        ],
        if (kontakTampil.isEmpty)
          const Card(
            child: Padding(
              padding: EdgeInsets.all(18),
              child: Text('Belum ada kontak. Tambahkan atau impor kontak.'),
            ),
          ),
        for (final kontak in kontakTampil)
          Card(
            child: ListTile(
              leading: CircleAvatar(
                backgroundColor:
                    kontak.optIn ? hijauTerang : Colors.grey.shade400,
                child: const Icon(Icons.person, color: Colors.white),
              ),
              title: Text(
                kontak.name.isEmpty ? formatNomor(kontak.number) : kontak.name,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              subtitle: Text(
                '${formatNomor(kontak.number)}\n'
                '${kontak.optIn ? 'Opt-in' : 'Tidak opt-in'}'
                '${kontak.group.trim().isEmpty ? '' : ' • Grup: ${kontak.group.trim()}'}'
                '${kontak.label.trim().isEmpty ? '' : ' • Label: ${kontak.label.trim()}'}',
              ),
              isThreeLine: true,
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Switch(
                    value: kontak.optIn,
                    onChanged: (v) => _ubahOptIn(kontak, v),
                  ),
                  IconButton(
                    tooltip: 'Ubah label',
                    onPressed: () => _editLabel(kontak),
                    icon: const Icon(Icons.label_outline),
                  ),
                  IconButton(
                    tooltip: 'Hapus kontak',
                    onPressed: () => _hapus(kontak),
                    icon: const Icon(Icons.delete_outline, color: Colors.red),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}


class _EditLabelPage extends StatefulWidget {
  final Kontak kontak;
  const _EditLabelPage({required this.kontak});

  @override
  State<_EditLabelPage> createState() => _EditLabelPageState();
}

class _EditLabelPageState extends State<_EditLabelPage> {
  late final TextEditingController _ctrl =
      TextEditingController(text: widget.kontak.label);

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final nama = widget.kontak.name.isEmpty
        ? formatNomor(widget.kontak.number)
        : widget.kontak.name;
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Label Kontak',
          style: TextStyle(fontWeight: FontWeight.w700, color: Colors.white),
        ),
        backgroundColor: hijauTerang,
        foregroundColor: Colors.white,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
        children: [
          Text(
            'Label untuk $nama',
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          const Text(
            'Contoh: Sudah Daftar, Follow Up, VIP. Kontak bisa '
            'difilter dan di-blast per label. Kosongkan untuk '
            'menghapus label.',
            style: TextStyle(fontSize: 13, height: 1.4),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            children: [
              for (final contoh in const [
                'Sudah Daftar',
                'Follow Up',
                'VIP',
                'Baru',
              ])
                ActionChip(
                  label: Text(contoh),
                  onPressed: () => setState(() => _ctrl.text = contoh),
                ),
            ],
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _ctrl,
            autofocus: true,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(
              labelText: 'Label',
              prefixIcon: Icon(Icons.label_outline),
            ),
          ),
          const SizedBox(height: 18),
          FilledButton.icon(
            onPressed: () => Navigator.pop(context, _ctrl.text.trim()),
            icon: const Icon(Icons.save),
            label: const Text('Simpan Label'),
          ),
        ],
      ),
    );
  }
}

String normalisasiNomorHp(String mentah) {
  var digit = mentah.replaceAll(RegExp(r'\D'), '');
  if (digit.startsWith('0')) {
    digit = '62${digit.substring(1)}';
  } else if (digit.startsWith('8')) {
    digit = '62$digit';
  }
  return digit;
}

class _KontakHp {
  final String nama;
  final String nomor;

  const _KontakHp({required this.nama, required this.nomor});
}

class _PilihKontakHpPage extends StatefulWidget {
  const _PilihKontakHpPage();

  @override
  State<_PilihKontakHpPage> createState() => _PilihKontakHpPageState();
}

class _PilihKontakHpPageState extends State<_PilihKontakHpPage> {
  final _cari = TextEditingController();
  List<_KontakHp> _semua = [];
  final Set<String> _terpilih = {};
  bool _memuat = true;
  bool _mengimpor = false;
  bool _izinDitolak = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _muat();
  }

  @override
  void dispose() {
    _cari.dispose();
    super.dispose();
  }

  Future<void> _muat() async {
    setState(() {
      _memuat = true;
      _error = null;
      _izinDitolak = false;
    });
    try {
      final status = await fc.FlutterContacts.permissions.request(
        fc.PermissionType.read,
      );
      if (status != fc.PermissionStatus.granted &&
          status != fc.PermissionStatus.limited) {
        if (!mounted) return;
        setState(() {
          _izinDitolak = true;
          _memuat = false;
        });
        return;
      }
      final daftar = await fc.FlutterContacts.getAll(
        properties: {fc.ContactProperty.phone},
      );
      final unik = <String, _KontakHp>{};
      for (final kontak in daftar) {
        final nama = (kontak.displayName ?? '').trim();
        for (final telepon in kontak.phones) {
          final nomor = normalisasiNomorHp(telepon.number);
          if (nomor.length < 9) continue;
          unik.putIfAbsent(
            nomor,
            () => _KontakHp(nama: nama, nomor: nomor),
          );
        }
      }
      final hasil = unik.values.toList()
        ..sort((a, b) => a.nama.toLowerCase().compareTo(b.nama.toLowerCase()));
      if (!mounted) return;
      setState(() {
        _semua = hasil;
        _memuat = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Kontak HP tidak bisa dibaca: $e';
        _memuat = false;
      });
    }
  }

  List<_KontakHp> get _tersaring {
    final kata = _cari.text.trim().toLowerCase();
    if (kata.isEmpty) return _semua;
    return _semua
        .where(
          (k) =>
              k.nama.toLowerCase().contains(kata) || k.nomor.contains(kata),
        )
        .toList();
  }

  Future<void> _impor() async {
    if (_terpilih.isEmpty) {
      tampilPesan(context, 'Pilih minimal satu kontak');
      return;
    }
    setState(() => _mengimpor = true);
    try {
      final baris = _semua
          .where((k) => _terpilih.contains(k.nomor))
          .map((k) {
            final nama = k.nama.replaceAll(RegExp(r'[,\n\r;]'), ' ').trim();
            return nama.isEmpty ? k.nomor : '$nama,${k.nomor}';
          })
          .join('\n');
      final hasil = await Api.post('/contacts/import', {'text': baris});
      final added = (hasil['added'] as num?)?.toInt() ?? _terpilih.length;
      if (!mounted) return;
      Navigator.of(context).pop(added);
    } catch (e) {
      if (mounted) tampilPesan(context, pesanManagerMati);
    } finally {
      if (mounted) setState(() => _mengimpor = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final daftar = _tersaring;
    return Scaffold(
      appBar: appBarHijau('Pilih Kontak HP'),
      body: _memuat
          ? const Center(child: CircularProgressIndicator())
          : _izinDitolak
              ? Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Icon(Icons.contacts, size: 52, color: hijauGelap),
                      const SizedBox(height: 16),
                      const Text(
                        'Izin kontak ditolak',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Aplikasi memerlukan izin membaca kontak HP agar '
                        'kontak bisa dipilih dan diimpor sebagai penerima blast.',
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 18),
                      FilledButton.icon(
                        onPressed: _muat,
                        icon: const Icon(Icons.lock_open),
                        label: const Text('Minta Izin Lagi'),
                      ),
                      const SizedBox(height: 10),
                      OutlinedButton.icon(
                        onPressed: () =>
                            fc.FlutterContacts.permissions.openSettings(),
                        icon: const Icon(Icons.settings),
                        label: const Text('Buka Pengaturan Izin'),
                      ),
                    ],
                  ),
                )
              : Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
                      child: TextField(
                        controller: _cari,
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(
                          hintText: 'Cari nama atau nomor',
                          prefixIcon: const Icon(Icons.search),
                          suffixIcon: _cari.text.isEmpty
                              ? null
                              : IconButton(
                                  tooltip: 'Hapus pencarian',
                                  onPressed: () {
                                    _cari.clear();
                                    setState(() {});
                                  },
                                  icon: const Icon(Icons.clear),
                                ),
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${_terpilih.length} dipilih dari '
                              '${daftar.length} kontak',
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: daftar.isEmpty
                                ? null
                                : () => setState(() {
                                      _terpilih.addAll(
                                        daftar.map((k) => k.nomor),
                                      );
                                    }),
                            child: const Text('Pilih Semua'),
                          ),
                          TextButton(
                            onPressed: _terpilih.isEmpty
                                ? null
                                : () => setState(_terpilih.clear),
                            child: const Text('Bersihkan'),
                          ),
                        ],
                      ),
                    ),
                    if (_error != null)
                      Padding(
                        padding: const EdgeInsets.all(12),
                        child: KartuError(pesan: _error!, onCobaLagi: _muat),
                      ),
                    Expanded(
                      child: daftar.isEmpty
                          ? const Center(
                              child: Text('Tidak ada kontak yang cocok.'),
                            )
                          : ListView.builder(
                              padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                              itemCount: daftar.length,
                              itemBuilder: (context, i) {
                                final kontak = daftar[i];
                                return Card(
                                  child: CheckboxListTile(
                                    value: _terpilih.contains(kontak.nomor),
                                    onChanged: (nilai) {
                                      setState(() {
                                        if (nilai == true) {
                                          _terpilih.add(kontak.nomor);
                                        } else {
                                          _terpilih.remove(kontak.nomor);
                                        }
                                      });
                                    },
                                    secondary: CircleAvatar(
                                      backgroundColor: hijauTerang,
                                      child: const Icon(
                                        Icons.person,
                                        color: Colors.white,
                                      ),
                                    ),
                                    title: Text(
                                      kontak.nama.isEmpty
                                          ? formatNomor(kontak.nomor)
                                          : kontak.nama,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    subtitle: Text(formatNomor(kontak.nomor)),
                                    controlAffinity:
                                        ListTileControlAffinity.leading,
                                  ),
                                );
                              },
                            ),
                    ),
                  ],
                ),
      bottomNavigationBar: _izinDitolak || _memuat
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                child: FilledButton.icon(
                  onPressed: _mengimpor || _terpilih.isEmpty ? null : _impor,
                  icon: _mengimpor
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.download),
                  label: Text('Impor Terpilih (${_terpilih.length})'),
                ),
              ),
            ),
    );
  }
}

class _BlastTab extends StatefulWidget {
  const _BlastTab();

  @override
  State<_BlastTab> createState() => _BlastTabState();
}

class _BlastTabState extends State<_BlastTab> {
  final _pesan = TextEditingController();
  final _jedaMin = TextEditingController(text: '20');
  final _jedaMax = TextEditingController(text: '60');
  final _batasHarian = TextEditingController(text: '100');
  final _namaTemplate = TextEditingController();
  List<Kontak> _kontak = [];
  List<TemplatePesan> _templates = [];
  final Set<String> _terpilih = {};
  Kampanye? _kampanye;
  String _modePenerima = 'semua';
  String _grupTerpilih = '';
  String _labelTerpilih = '';
  Map<String, dynamic>? _infoWarmup;
  String _modeLampiran = 'none';
  String? _fileSama;
  List<String> _filePerPenerima = [];
  bool _menguploadLampiran = false;
  int _aiPauseHours = 0;
  bool _memuat = true;
  bool _proses = false;
  String? _error;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _muat();
    _timer = Timer.periodic(
      const Duration(seconds: 3),
      (_) => _muatKampanye(),
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    _pesan.dispose();
    _namaTemplate.dispose();
    _jedaMin.dispose();
    _jedaMax.dispose();
    _batasHarian.dispose();
    super.dispose();
  }

  Future<void> _muat() async {
    try {
      final kontakData = await Api.get('/contacts');
      final settings = await Api.get('/settings');
      final blastData = await Api.get('/blast');
      List<TemplatePesan> templates = [];
      try {
        final templateData = await Api.getRaw('/templates');
        templates = daftarDari(templateData, ['templates', 'items', 'data'])
            .map(TemplatePesan.fromJson)
            .toList();
      } catch (e) {
        // Template gagal dimuat tidak menghalangi blast.
      }
      if (!mounted) return;
      setState(() {
        _kontak = parseKontak(kontakData);
        _templates = templates;
        _jedaMin.text =
            ((settings['blastDelayMin'] as num?)?.toInt() ?? 20).toString();
        _jedaMax.text =
            ((settings['blastDelayMax'] as num?)?.toInt() ?? 60).toString();
        _batasHarian.text =
            ((settings['blastDailyLimit'] as num?)?.toInt() ?? 100).toString();
        _kampanye = _parseKampanye(blastData);
        _infoWarmup = blastData['warmup'] is Map<String, dynamic>
            ? blastData['warmup'] as Map<String, dynamic>
            : null;
        _error = null;
        _memuat = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = pesanManagerMati;
        _memuat = false;
      });
    }
  }

  Kampanye? _parseKampanye(Map<String, dynamic> data) {
    final raw = data['campaign'];
    if (raw is Map<String, dynamic>) return Kampanye.fromJson(raw);
    return null;
  }

  Future<void> _muatKampanye() async {
    try {
      final data = await Api.get('/blast');
      if (!mounted) return;
      setState(() {
        _kampanye = _parseKampanye(data);
        _infoWarmup = data['warmup'] is Map<String, dynamic>
            ? data['warmup'] as Map<String, dynamic>
            : _infoWarmup;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = pesanManagerMati);
    }
  }

  List<Kontak> get _kontakOptIn => _kontak.where((k) => k.optIn).toList();

  List<String> get _daftarGrup => _kontakOptIn
      .map((k) => k.group.trim())
      .where((g) => g.isNotEmpty)
      .toSet()
      .toList()
    ..sort();

  List<Kontak> get _kontakGrup => _kontakOptIn
      .where((k) => k.group.trim() == _grupTerpilih)
      .toList();

  List<String> get _daftarLabel => _kontakOptIn
      .map((k) => k.label.trim())
      .where((l) => l.isNotEmpty)
      .toSet()
      .toList()
    ..sort();

  List<Kontak> get _kontakLabel => _kontakOptIn
      .where((k) => k.label.trim() == _labelTerpilih)
      .toList();

  int get _jumlahPenerima {
    switch (_modePenerima) {
      case 'terpilih':
        return _terpilih.length;
      case 'grup':
        return _kontakGrup.length;
      case 'label':
        return _kontakLabel.length;
      default:
        return _kontakOptIn.length;
    }
  }

  Future<void> _muatTemplates() async {
    try {
      final data = await Api.getRaw('/templates');
      if (!mounted) return;
      setState(() {
        _templates = daftarDari(data, ['templates', 'items', 'data'])
            .map(TemplatePesan.fromJson)
            .toList();
      });
    } catch (e) {
      // Abaikan, daftar lama tetap tampil.
    }
  }

  Future<void> _simpanTemplate() async {
    final nama = _namaTemplate.text.trim();
    if (_pesan.text.trim().isEmpty) {
      tampilPesan(context, 'Tulis pesan blast dulu sebelum disimpan');
      return;
    }
    if (nama.isEmpty) {
      tampilPesan(context, 'Isi nama template dulu');
      return;
    }
    try {
      await Api.post('/templates', {'name': nama, 'text': _pesan.text.trim()});
      _namaTemplate.clear();
      await _muatTemplates();
      if (mounted) tampilPesan(context, 'Template "$nama" tersimpan');
    } catch (e) {
      if (mounted) tampilPesan(context, pesanManagerMati);
    }
  }

  Future<void> _hapusTemplate(TemplatePesan template) async {
    final ya = await konfirmasi(
      context,
      'Hapus template?',
      'Template "${template.name}" akan dihapus.',
      'Hapus',
    );
    if (!ya || !mounted) return;
    try {
      await Api.delete(
        '/templates?id=${Uri.encodeComponent(template.id)}',
      );
      await _muatTemplates();
      if (mounted) tampilPesan(context, 'Template dihapus');
    } catch (e) {
      if (mounted) tampilPesan(context, pesanManagerMati);
    }
  }

  Future<bool> _simpanPengaturan() async {
    final min = int.tryParse(_jedaMin.text.trim());
    final max = int.tryParse(_jedaMax.text.trim());
    final batas = int.tryParse(_batasHarian.text.trim());
    if (min == null || max == null || batas == null) {
      tampilPesan(context, 'Pengaturan anti-banned harus berupa angka');
      return false;
    }
    if (min < 5 || max < min || batas < 1) {
      tampilPesan(
        context,
        'Jeda minimum minimal 5 detik, jeda maksimum tidak boleh '
        'lebih kecil dari minimum, batas harian minimal 1',
      );
      return false;
    }
    await Api.put('/settings', {
      'blastDelayMin': min,
      'blastDelayMax': max,
      'blastDailyLimit': batas,
    });
    return true;
  }

  Future<void> _simpanPengaturanSaja() async {
    setState(() => _proses = true);
    try {
      if (await _simpanPengaturan() && mounted) {
        tampilPesan(context, 'Pengaturan anti-banned tersimpan');
      }
    } catch (e) {
      if (mounted) tampilPesan(context, pesanManagerMati);
    } finally {
      if (mounted) setState(() => _proses = false);
    }
  }

  Future<String?> _uploadSatuFile(PlatformFile file) async {
    final bytes = file.bytes;
    if (bytes == null) return null;
    final hasil = await Api.post(
      '/blast/file',
      {'name': file.name, 'base64': base64Encode(bytes)},
      const Duration(seconds: 60),
    );
    final nama = (hasil['file'] ?? file.name).toString();
    return nama.isEmpty ? file.name : nama;
  }

  Future<void> _pilihDokumenSama() async {
    if (_menguploadLampiran) return;
    try {
      final hasil = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['pdf', 'jpg', 'jpeg', 'png', 'docx', 'xlsx'],
        withData: true,
      );
      if (hasil == null || hasil.files.isEmpty) return;
      setState(() => _menguploadLampiran = true);
      final nama = await _uploadSatuFile(hasil.files.first);
      if (!mounted) return;
      if (nama == null) {
        tampilPesan(context, 'Dokumen tidak bisa dibaca');
        return;
      }
      setState(() => _fileSama = nama);
      tampilPesan(context, '$nama siap dilampirkan');
    } catch (e) {
      if (mounted) tampilPesan(context, 'Upload dokumen gagal: $e');
    } finally {
      if (mounted) setState(() => _menguploadLampiran = false);
    }
  }

  Future<void> _pilihDokumenBerbeda() async {
    if (_menguploadLampiran) return;
    try {
      final hasil = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['pdf', 'jpg', 'jpeg', 'png', 'docx', 'xlsx'],
        allowMultiple: true,
        withData: true,
      );
      if (hasil == null || hasil.files.isEmpty) return;
      setState(() => _menguploadLampiran = true);
      final terupload = <String>[];
      for (final file in hasil.files) {
        final nama = await _uploadSatuFile(file);
        if (nama != null) terupload.add(nama);
      }
      if (!mounted) return;
      setState(() {
        _filePerPenerima = {..._filePerPenerima, ...terupload}.toList();
      });
      tampilPesan(
        context,
        '${terupload.length} dokumen terupload untuk dicocokkan per penerima',
      );
    } catch (e) {
      if (mounted) tampilPesan(context, 'Upload dokumen gagal: $e');
    } finally {
      if (mounted) setState(() => _menguploadLampiran = false);
    }
  }

  Future<void> _mulai() async {
    if (_pesan.text.trim().isEmpty && _modeLampiran == 'none') {
      tampilPesan(context, 'Pesan blast belum diisi');
      return;
    }
    if (_modeLampiran == 'same' && (_fileSama == null || _fileSama!.isEmpty)) {
      tampilPesan(context, 'Pilih dokumen yang akan dilampirkan dulu');
      return;
    }
    if (_modeLampiran == 'perContact' && _filePerPenerima.isEmpty) {
      tampilPesan(context, 'Pilih dokumen per penerima dulu');
      return;
    }
    if (_jumlahPenerima == 0) {
      tampilPesan(
        context,
        _modePenerima == 'semua'
            ? 'Belum ada kontak opt-in'
            : _modePenerima == 'grup'
                ? 'Pilih grup yang ada kontak opt-in-nya'
                : _modePenerima == 'label'
                    ? 'Pilih label yang ada kontak opt-in-nya'
                    : 'Pilih minimal satu penerima',
      );
      return;
    }
    final ya = await konfirmasi(
      context,
      'Mulai blast?',
      'Pesan akan dikirim bertahap ke $_jumlahPenerima penerima '
          'dengan jeda acak anti-banned.'
          '${_modeLampiran == 'same' ? '\nLampiran: $_fileSama untuk semua penerima.' : ''}'
          '${_modeLampiran == 'perContact' ? '\nLampiran berbeda: ${_filePerPenerima.length} file dicocokkan per penerima.' : ''}'
          '${_aiPauseHours == 0 ? '' : '\nAI diam $_aiPauseHours jam untuk penerima blast.'}',
      'Mulai Blast',
    );
    if (!ya || !mounted) return;
    setState(() => _proses = true);
    try {
      if (!await _simpanPengaturan()) return;
      final body = <String, dynamic>{
        'message': _pesan.text.trim(),
        'contactIds': _modePenerima == 'semua'
            ? null
            : _modePenerima == 'grup'
                ? _kontakGrup.map((k) => k.id).toList()
                : _modePenerima == 'label'
                    ? _kontakLabel.map((k) => k.id).toList()
                    : _terpilih.toList(),
        'aiPauseHours': _aiPauseHours,
      };
      if (_modePenerima == 'grup') body['group'] = _grupTerpilih;
      if (_modePenerima == 'label') body['label'] = _labelTerpilih;
      if (_modeLampiran == 'same') {
        body['attachment'] = {'mode': 'same', 'file': _fileSama};
      } else if (_modeLampiran == 'perContact') {
        body['attachment'] = {
          'mode': 'perContact',
          'files': _filePerPenerima,
        };
      }
      final hasil = await Api.post('/blast', body);
      if (!mounted) return;
      setState(() => _kampanye = _parseKampanye(hasil));
      tampilPesan(context, 'Blast dimulai ke $_jumlahPenerima penerima');
      await _muatKampanye();
    } catch (e) {
      if (mounted) tampilPesan(context, pesanManagerMati);
    } finally {
      if (mounted) setState(() => _proses = false);
    }
  }

  Future<void> _aksiKampanye(String aksi) async {
    if (aksi == 'cancel') {
      final ya = await konfirmasi(
        context,
        'Batalkan blast?',
        'Pesan yang belum terkirim tidak akan dikirim.',
        'Batalkan Blast',
      );
      if (!ya || !mounted) return;
    }
    setState(() => _proses = true);
    try {
      await Api.post('/blast/$aksi');
      await _muatKampanye();
    } catch (e) {
      if (mounted) tampilPesan(context, pesanManagerMati);
    } finally {
      if (mounted) setState(() => _proses = false);
    }
  }

  Widget _kartuKampanye(Kampanye k) {
    final selesai = k.sent + k.failed;
    final progres = k.total == 0 ? 0.0 : selesai / k.total;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  k.status == 'running'
                      ? Icons.send
                      : k.status == 'paused'
                          ? Icons.pause_circle
                          : Icons.check_circle,
                  color: hijauGelap,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Kampanye: ${k.labelStatus}',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Text('$selesai/${k.total}'),
              ],
            ),
            const SizedBox(height: 12),
            LinearProgressIndicator(
              value: progres.clamp(0, 1),
              minHeight: 10,
              borderRadius: BorderRadius.circular(8),
              color: hijauTerang,
              backgroundColor: const Color(0xFFE2F4E6),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 16,
              runSpacing: 6,
              children: [
                Text('Terkirim: ${k.sent}'),
                Text('Gagal: ${k.failed}'),
                Text('Sisa: ${k.pending}'),
              ],
            ),
            if (k.reason.isNotEmpty) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: latarLembut(
                    context,
                    const Color(0xFFFFF8E1),
                    const Color(0xFF3A2F10),
                  ),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  k.reason,
                  style: const TextStyle(fontSize: 13, height: 1.4),
                ),
              ),
            ],
            if (k.message.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(
                k.message,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: teksSekunder(context)),
              ),
            ],
            if (k.aktif) ...[
              const SizedBox(height: 14),
              Row(
                children: [
                  if (k.status == 'running')
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed:
                            _proses ? null : () => _aksiKampanye('pause'),
                        icon: const Icon(Icons.pause),
                        label: const Text('Jeda'),
                      ),
                    ),
                  if (k.status == 'paused' || k.status == 'paused_auto')
                    Expanded(
                      child: FilledButton.icon(
                        onPressed:
                            _proses ? null : () => _aksiKampanye('resume'),
                        icon: const Icon(Icons.play_arrow),
                        label: const Text('Lanjut'),
                      ),
                    ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed:
                          _proses ? null : () => _aksiKampanye('cancel'),
                      icon: const Icon(Icons.stop, color: Colors.red),
                      label: const Text(
                        'Batalkan',
                        style: TextStyle(color: Colors.red),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _fieldAngka(
    TextEditingController controller,
    String label,
    String suffix,
  ) {
    return TextField(
      controller: controller,
      keyboardType: TextInputType.number,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      decoration: InputDecoration(labelText: label, suffixText: suffix),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_memuat) {
      return const Center(child: CircularProgressIndicator());
    }
    final kampanye = _kampanye;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
      children: [
        if (_error != null) ...[
          KartuError(pesan: _error!, onCobaLagi: _muat),
          const SizedBox(height: 14),
        ],
        if (kampanye != null) ...[
          _kartuKampanye(kampanye),
          const SizedBox(height: 18),
        ],
        judulBagian('Pesan Blast'),
        TextField(
          controller: _pesan,
          minLines: 5,
          maxLines: 10,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(
            hintText: '{Halo|Assalamualaikum} {nama}, ada info terbaru...',
            alignLabelWithHint: true,
          ),
        ),
        const SizedBox(height: 8),
        const Text(
          'Variabel: {nama} diganti nama kontak. '
          'Spintax: {halo|hai|assalamualaikum} memilih variasi acak '
          'agar pesan tidak identik massal.',
          style: TextStyle(fontSize: 13),
        ),
        const SizedBox(height: 16),
        judulBagian('Template Pesan'),
        if (_templates.isEmpty)
          const Text(
            'Belum ada template. Tulis pesan di atas, beri nama, '
            'lalu simpan untuk dipakai lagi.',
            style: TextStyle(fontSize: 13),
          ),
        for (final template in _templates)
          Card(
            child: ListTile(
              dense: true,
              leading: const Icon(Icons.bookmark_outline, color: hijauGelap),
              title: Text(
                template.name,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              subtitle: Text(
                template.text,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextButton(
                    onPressed: () {
                      setState(() => _pesan.text = template.text);
                      tampilPesan(
                        context,
                        'Template "${template.name}" dipakai',
                      );
                    },
                    child: const Text('Pakai'),
                  ),
                  IconButton(
                    tooltip: 'Hapus template',
                    onPressed: () => _hapusTemplate(template),
                    icon: const Icon(Icons.delete_outline, color: Colors.red),
                  ),
                ],
              ),
            ),
          ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _namaTemplate,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'Nama template',
                  hintText: 'Contoh: Pengumuman Libur',
                ),
              ),
            ),
            const SizedBox(width: 10),
            OutlinedButton.icon(
              onPressed: _proses ? null : _simpanTemplate,
              icon: const Icon(Icons.bookmark_add_outlined),
              label: const Text('Simpan'),
            ),
          ],
        ),
        const SizedBox(height: 20),
        judulBagian('Lampiran Dokumen'),
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(
              value: 'none',
              icon: Icon(Icons.text_snippet_outlined),
              label: Text('Tanpa'),
            ),
            ButtonSegment(
              value: 'same',
              icon: Icon(Icons.description_outlined),
              label: Text('Sama'),
            ),
            ButtonSegment(
              value: 'perContact',
              icon: Icon(Icons.folder_copy_outlined),
              label: Text('Berbeda'),
            ),
          ],
          selected: {_modeLampiran},
          onSelectionChanged: (pilihan) {
            setState(() => _modeLampiran = pilihan.first);
          },
        ),
        const SizedBox(height: 8),
        Text(
          _modeLampiran == 'none'
              ? 'Tanpa dokumen, hanya pesan teks.'
              : _modeLampiran == 'same'
                  ? 'Satu dokumen yang sama untuk semua penerima. '
                      'Pesan teks di atas menjadi caption dokumen.'
                  : 'Dokumen berbeda untuk tiap penerima. Pesan teks '
                      'di atas menjadi caption dokumen.',
          style: const TextStyle(fontSize: 13),
        ),
        if (_modeLampiran == 'same') ...[
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: _menguploadLampiran ? null : _pilihDokumenSama,
            icon: _menguploadLampiran
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.attach_file),
            label: Text(
              _fileSama == null ? 'Pilih Dokumen' : 'Ganti Dokumen',
            ),
          ),
          if (_fileSama != null)
            Card(
              child: ListTile(
                leading: const Icon(Icons.description, color: hijauGelap),
                title: Text(_fileSama!),
                subtitle: const Text('Untuk semua penerima'),
                trailing: IconButton(
                  tooltip: 'Hapus lampiran',
                  onPressed: () => setState(() => _fileSama = null),
                  icon: const Icon(Icons.close),
                ),
              ),
            ),
        ],
        if (_modeLampiran == 'perContact') ...[
          const SizedBox(height: 10),
          Card(
            color: latarLembut(
              context,
              const Color(0xFFE3F0FC),
              const Color(0xFF12283D),
            ),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.info_outline, color: Color(0xFF1565C0)),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text(
                      'Aturan pencocokan: nama file harus sama dengan nomor '
                      'penerima, contoh 6281234567890.pdf, atau sama dengan '
                      'nama kontak, contoh Budi.pdf.',
                      style: TextStyle(fontSize: 13),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: _menguploadLampiran ? null : _pilihDokumenBerbeda,
            icon: _menguploadLampiran
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.upload_file),
            label: const Text('Pilih Banyak Dokumen'),
          ),
          if (_filePerPenerima.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              '${_filePerPenerima.length} dokumen siap dicocokkan:',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            for (final nama in _filePerPenerima)
              Card(
                child: ListTile(
                  dense: true,
                  leading: const Icon(Icons.description, color: hijauGelap),
                  title: Text(nama),
                  trailing: IconButton(
                    tooltip: 'Hapus dokumen',
                    onPressed: () => setState(
                      () => _filePerPenerima.remove(nama),
                    ),
                    icon: const Icon(Icons.close),
                  ),
                ),
              ),
          ],
        ],
        const SizedBox(height: 20),
        judulBagian('Balasan AI Setelah Blast'),
        SegmentedButton<int>(
          segments: const [
            ButtonSegment(value: 0, label: Text('Tetap AI')),
            ButtonSegment(value: 24, label: Text('Diam 24 Jam')),
            ButtonSegment(value: 72, label: Text('Diam 3 Hari')),
          ],
          selected: {_aiPauseHours},
          onSelectionChanged: (pilihan) {
            setState(() => _aiPauseHours = pilihan.first);
          },
        ),
        const SizedBox(height: 8),
        const Text(
          'Penerima blast tidak dijawab AI selama masa jeda agar '
          'admin bisa membalas manual.',
          style: TextStyle(fontSize: 13),
        ),
        const SizedBox(height: 20),
        judulBagian('Penerima'),
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(
              value: 'semua',
              icon: Icon(Icons.groups),
              label: Text('Semua'),
            ),
            ButtonSegment(
              value: 'grup',
              icon: Icon(Icons.group_work_outlined),
              label: Text('Per Grup'),
            ),
            ButtonSegment(
              value: 'label',
              icon: Icon(Icons.label_outline),
              label: Text('Label'),
            ),
            ButtonSegment(
              value: 'terpilih',
              icon: Icon(Icons.checklist),
              label: Text('Pilih'),
            ),
          ],
          selected: {_modePenerima},
          onSelectionChanged: (pilihan) {
            setState(() => _modePenerima = pilihan.first);
          },
        ),
        const SizedBox(height: 10),
        if (_modePenerima == 'grup') ...[
          if (_daftarGrup.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(16),
                child: Text(
                  'Belum ada grup kontak opt-in. Isi kolom Grup saat '
                  'menambah kontak di tab Kontak.',
                ),
              ),
            )
          else
            DropdownButtonFormField<String>(
              key: ValueKey('grup-$_grupTerpilih'),
              initialValue:
                  _daftarGrup.contains(_grupTerpilih) ? _grupTerpilih : null,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Grup penerima',
                prefixIcon: Icon(Icons.group_outlined),
              ),
              items: _daftarGrup
                  .map(
                    (g) => DropdownMenuItem<String>(
                      value: g,
                      child: Text(g, overflow: TextOverflow.ellipsis),
                    ),
                  )
                  .toList(),
              onChanged: (nilai) {
                if (nilai != null) {
                  setState(() => _grupTerpilih = nilai);
                }
              },
            ),
          const SizedBox(height: 8),
        ],
        if (_modePenerima == 'label') ...[
          if (_daftarLabel.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(16),
                child: Text(
                  'Belum ada label kontak opt-in. Isi label saat '
                  'menambah kontak atau ketuk ikon label di tab Kontak.',
                ),
              ),
            )
          else
            DropdownButtonFormField<String>(
              key: ValueKey('label-$_labelTerpilih'),
              initialValue:
                  _daftarLabel.contains(_labelTerpilih)
                      ? _labelTerpilih
                      : null,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Label penerima',
                prefixIcon: Icon(Icons.label_outline),
              ),
              items: _daftarLabel
                  .map(
                    (l) => DropdownMenuItem<String>(
                      value: l,
                      child: Text(l, overflow: TextOverflow.ellipsis),
                    ),
                  )
                  .toList(),
              onChanged: (nilai) {
                if (nilai != null) {
                  setState(() => _labelTerpilih = nilai);
                }
              },
            ),
          const SizedBox(height: 8),
        ],
        Text(
          _modePenerima == 'semua'
              ? '${_kontakOptIn.length} kontak opt-in akan menerima pesan.'
              : _modePenerima == 'grup'
                  ? '${_kontakGrup.length} kontak opt-in di grup '
                      '"$_grupTerpilih" akan menerima pesan.'
                  : _modePenerima == 'label'
                      ? '${_kontakLabel.length} kontak opt-in berlabel '
                          '"$_labelTerpilih" akan menerima pesan.'
                      : '${_terpilih.length} kontak dipilih.',
        ),
        if (_modePenerima == 'terpilih') ...[
          const SizedBox(height: 8),
          if (_kontakOptIn.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(16),
                child: Text(
                  'Belum ada kontak opt-in. Tambahkan di tab Kontak.',
                ),
              ),
            ),
          for (final kontak in _kontakOptIn)
            Card(
              child: CheckboxListTile(
                value: _terpilih.contains(kontak.id),
                onChanged: (nilai) {
                  setState(() {
                    if (nilai == true) {
                      _terpilih.add(kontak.id);
                    } else {
                      _terpilih.remove(kontak.id);
                    }
                  });
                },
                title: Text(
                  kontak.name.isEmpty
                      ? formatNomor(kontak.number)
                      : kontak.name,
                ),
                subtitle: Text(
                  '${formatNomor(kontak.number)}'
                  '${kontak.group.trim().isEmpty ? '' : ' • ${kontak.group.trim()}'}',
                ),
                controlAffinity: ListTileControlAffinity.leading,
              ),
            ),
        ],
        const SizedBox(height: 20),
        judulBagian('Anti-Banned'),
        Card(
          color: latarLembut(
            context,
            const Color(0xFFFFF8E1),
            const Color(0xFF3A2F10),
          ),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.shield_outlined, color: Color(0xFFE65100)),
                const SizedBox(width: 10),
                const Expanded(
                  child: Text(
                    'Kirim bertahap hanya ke kontak opt-in, jeda acak '
                    'antar pesan, dan patuhi batas harian. '
                    'Tidak ada jaminan anti-banned pada jalur tidak resmi.',
                    style: TextStyle(fontSize: 13),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (_infoWarmup != null) ...[
          const SizedBox(height: 10),
          Text(
            _infoWarmup!['enabled'] == true
                ? 'Warm-up aktif: hari ke-${_infoWarmup!['day'] ?? '-'} '
                    'sejak blast pertama, batas efektif hari ini '
                    '${_infoWarmup!['effectiveLimit'] ?? '-'} pesan '
                    '(batas Anda ${_infoWarmup!['dailyLimit'] ?? '-'}). '
                    'Atur di Pengaturan > Anti-Banned Blast.'
                : 'Warm-up dimatikan. Batas harian mengikuti '
                    'pengaturan Anda.',
            style: const TextStyle(fontSize: 13, height: 1.4),
          ),
        ],
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(child: _fieldAngka(_jedaMin, 'Jeda minimum', 'detik')),
            const SizedBox(width: 12),
            Expanded(child: _fieldAngka(_jedaMax, 'Jeda maksimum', 'detik')),
          ],
        ),
        const SizedBox(height: 12),
        _fieldAngka(_batasHarian, 'Batas kirim per hari', 'pesan'),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: _proses ? null : _simpanPengaturanSaja,
          icon: const Icon(Icons.save_outlined),
          label: const Text('Simpan Pengaturan Anti-Banned'),
        ),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: _proses || (kampanye?.aktif ?? false) ? null : _mulai,
          icon: const Icon(Icons.campaign),
          label: Text(
            kampanye?.aktif ?? false
                ? 'Blast Sedang Berjalan'
                : 'Mulai Blast ($_jumlahPenerima penerima)',
          ),
        ),
      ],
    );
  }
}

class _JadwalTab extends StatefulWidget {
  const _JadwalTab();

  @override
  State<_JadwalTab> createState() => _JadwalTabState();
}

class _JadwalTabState extends State<_JadwalTab> {
  final _pesan = TextEditingController();
  List<Jadwal> _jadwal = [];
  int _jumlahOptIn = 0;
  DateTime _waktu = DateTime.now().add(const Duration(hours: 1));
  String _ulang = 'none';
  bool _memuat = true;
  bool _proses = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _muat();
  }

  @override
  void dispose() {
    _pesan.dispose();
    super.dispose();
  }

  Future<void> _muat() async {
    try {
      final data = await Api.get('/schedules');
      final kontakData = await Api.get('/contacts');
      if (!mounted) return;
      final raw = data['schedules'];
      setState(() {
        _jadwal = raw is List
            ? raw
                .whereType<Map<String, dynamic>>()
                .map(Jadwal.fromJson)
                .toList()
            : [];
        _jadwal.sort((a, b) => a.at.compareTo(b.at));
        _jumlahOptIn = parseKontak(kontakData).where((k) => k.optIn).length;
        _error = null;
        _memuat = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = pesanManagerMati;
        _memuat = false;
      });
    }
  }

  Future<void> _pilihTanggal() async {
    final tanggal = await showDatePicker(
      context: context,
      initialDate: _waktu,
      firstDate: DateTime.now().subtract(const Duration(days: 1)),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (tanggal == null || !mounted) return;
    setState(() {
      _waktu = DateTime(
        tanggal.year,
        tanggal.month,
        tanggal.day,
        _waktu.hour,
        _waktu.minute,
      );
    });
  }

  Future<void> _pilihJam() async {
    final jam = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_waktu),
    );
    if (jam == null || !mounted) return;
    setState(() {
      _waktu = DateTime(
        _waktu.year,
        _waktu.month,
        _waktu.day,
        jam.hour,
        jam.minute,
      );
    });
  }

  Future<void> _tambah() async {
    if (_pesan.text.trim().isEmpty) {
      tampilPesan(context, 'Pesan jadwal belum diisi');
      return;
    }
    if (_ulang == 'none' && _waktu.isBefore(DateTime.now())) {
      tampilPesan(context, 'Waktu jadwal sekali kirim harus di masa depan');
      return;
    }
    setState(() => _proses = true);
    try {
      await Api.post('/schedules', {
        'message': _pesan.text.trim(),
        'at': _waktu.millisecondsSinceEpoch,
        'repeat': _ulang,
      });
      _pesan.clear();
      await _muat();
      if (mounted) tampilPesan(context, 'Jadwal ditambahkan');
    } catch (e) {
      if (mounted) tampilPesan(context, pesanManagerMati);
    } finally {
      if (mounted) setState(() => _proses = false);
    }
  }

  Future<void> _hapus(Jadwal jadwal) async {
    final ya = await konfirmasi(
      context,
      'Hapus jadwal?',
      'Jadwal ${jadwal.labelUlang} pada '
          '${formatTanggalJam(jadwal.at)} akan dihapus.',
      'Hapus',
    );
    if (!ya || !mounted) return;
    try {
      await Api.delete('/schedules?id=${Uri.encodeComponent(jadwal.id)}');
      await _muat();
      if (mounted) tampilPesan(context, 'Jadwal dihapus');
    } catch (e) {
      if (mounted) tampilPesan(context, pesanManagerMati);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_memuat) {
      return const Center(child: CircularProgressIndicator());
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
      children: [
        if (_error != null) ...[
          KartuError(pesan: _error!, onCobaLagi: _muat),
          const SizedBox(height: 14),
        ],
        judulBagian('Tambah Jadwal'),
        TextField(
          controller: _pesan,
          minLines: 4,
          maxLines: 8,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(
            hintText: '{Halo|Assalamualaikum} {nama}, pengingat untuk...',
            alignLabelWithHint: true,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'Penerima: semua kontak opt-in ($_jumlahOptIn kontak). '
          'Variabel {nama} dan spintax {halo|hai} didukung.',
          style: const TextStyle(fontSize: 13),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _pilihTanggal,
                icon: const Icon(Icons.calendar_month),
                label: Text(
                  formatTanggalJam(_waktu.millisecondsSinceEpoch)
                      .split(',')
                      .first,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _pilihJam,
                icon: const Icon(Icons.access_time),
                label: Text(formatJam(_waktu.millisecondsSinceEpoch)),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'none', label: Text('Sekali')),
            ButtonSegment(value: 'daily', label: Text('Harian')),
            ButtonSegment(value: 'weekly', label: Text('Mingguan')),
          ],
          selected: {_ulang},
          onSelectionChanged: (pilihan) {
            setState(() => _ulang = pilihan.first);
          },
        ),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: _proses ? null : _tambah,
          icon: const Icon(Icons.schedule),
          label: const Text('Tambah Jadwal'),
        ),
        const SizedBox(height: 22),
        Row(
          children: [
            Expanded(child: judulBagian('Daftar Jadwal (${_jadwal.length})')),
            IconButton(
              tooltip: 'Muat ulang',
              onPressed: _muat,
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        if (_jadwal.isEmpty)
          const Card(
            child: Padding(
              padding: EdgeInsets.all(18),
              child: Text('Belum ada jadwal. Tambahkan jadwal pertama.'),
            ),
          ),
        for (final jadwal in _jadwal)
          Card(
            child: ListTile(
              leading: CircleAvatar(
                backgroundColor:
                    jadwal.enabled ? hijauTerang : Colors.grey.shade400,
                child: const Icon(Icons.schedule, color: Colors.white),
              ),
              title: Text(
                jadwal.message,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              subtitle: Text(
                '${formatTanggalJam(jadwal.at)} • ${jadwal.labelUlang}\n'
                '${jadwal.enabled ? 'Aktif' : 'Nonaktif'}'
                '${jadwal.lastRun == null ? '' : ' • Terakhir ${formatTanggalJam(jadwal.lastRun!)}'}',
              ),
              isThreeLine: true,
              trailing: IconButton(
                tooltip: 'Hapus jadwal',
                onPressed: () => _hapus(jadwal),
                icon: const Icon(Icons.delete_outline, color: Colors.red),
              ),
            ),
          ),
      ],
    );
  }
}
