import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'ftp.dart';
import 'browser.dart';

void main() => runApp(const App());

const kBg = Color(0xFF0B1426);
const kCard = Color(0xFF16233F);
const kAccent = Color(0xFF0070D1);

class App extends StatelessWidget {
  const App({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'PS4 Saves',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          brightness: Brightness.dark,
          scaffoldBackgroundColor: kBg,
          colorScheme: const ColorScheme.dark(primary: kAccent, surface: kCard),
          appBarTheme: const AppBarTheme(
              backgroundColor: kBg, elevation: 0, centerTitle: true),
          useMaterial3: true,
        ),
        home: const ConnectScreen(),
      );
}

class ConnectScreen extends StatefulWidget {
  const ConnectScreen({super.key});
  @override
  State<ConnectScreen> createState() => _ConnectScreenState();
}

class _ConnectScreenState extends State<ConnectScreen> {
  final _host = TextEditingController();
  final _port = TextEditingController(text: '2121');
  bool _busy = false;
  String? _err;

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      _host.text = p.getString('host') ?? '';
    });
  }

  Future<void> _connect() async {
    setState(() {
      _busy = true;
      _err = null;
    });
    final ftp = FtpClient(_host.text.trim(), int.tryParse(_port.text) ?? 2121);
    try {
      await ftp.connect();
      (await SharedPreferences.getInstance()).setString('host', _host.text.trim());
      if (!mounted) return;
      Navigator.push(context,
          MaterialPageRoute(builder: (_) => BrowserScreen(ftp: ftp)));
    } catch (e) {
      ftp.close();
      setState(() => _err = 'Не удалось подключиться: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0xFF0A2A5E), kBg]),
          ),
          child: SafeArea(
            child: ListView(padding: const EdgeInsets.all(24), children: [
              const SizedBox(height: 40),
              const Icon(Icons.sports_esports, size: 64),
              const SizedBox(height: 12),
              const Text('PS4 Saves',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 30, fontWeight: FontWeight.w300)),
              const SizedBox(height: 32),
              _step('1', 'iPhone и PS4 в одной Wi-Fi сети'),
              _step('2', 'На PS4 запусти GoldHEN (FTP включается сам)'),
              _step('3', 'IP консоли: Настройки → Сеть → Состояние подключения'),
              const SizedBox(height: 24),
              TextField(
                controller: _host,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                    labelText: 'IP PS4', hintText: '192.168.1.50',
                    border: OutlineInputBorder()),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _port,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                    labelText: 'Порт', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 20),
              FilledButton(
                onPressed: _busy ? null : _connect,
                style: FilledButton.styleFrom(
                    backgroundColor: kAccent,
                    padding: const EdgeInsets.all(16)),
                child: _busy
                    ? const SizedBox(
                        height: 20, width: 20,
                        child: CircularProgressIndicator(strokeWidth: 2))
                    : const Text('Подключиться'),
              ),
              if (_err != null)
                Padding(
                  padding: const EdgeInsets.only(top: 16),
                  child: Text(_err!,
                      style: const TextStyle(color: Colors.redAccent)),
                ),
            ]),
          ),
        ),
      );

  Widget _step(String n, String t) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(children: [
          CircleAvatar(radius: 12, backgroundColor: kAccent,
              child: Text(n, style: const TextStyle(fontSize: 12))),
          const SizedBox(width: 12),
          Expanded(child: Text(t)),
        ]),
      );
}
