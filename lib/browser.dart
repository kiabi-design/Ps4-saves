import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'ftp.dart';
import 'editors.dart';
import 'main.dart';

class BrowserScreen extends StatefulWidget {
  final FtpClient ftp;
  final ValueNotifier<String> pathNotifier;
  const BrowserScreen({super.key, required this.ftp, required this.pathNotifier});
  @override
  State<BrowserScreen> createState() => _BrowserScreenState();
}

class _BrowserScreenState extends State<BrowserScreen> {
  String path = '/';
  List<FtpEntry> items = [];
  bool loading = false;
  String status = '';

  @override
  void initState() {
    super.initState();
    _load('/');
  }

  String _join(String a, String b) => a.endsWith('/') ? '$a$b' : '$a/$b';
  String _parent(String p) {
    final t = p.endsWith('/') && p.length > 1 ? p.substring(0, p.length - 1) : p;
    final i = t.lastIndexOf('/');
    return i <= 0 ? '/' : t.substring(0, i);
  }

  void _msg(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _load(String p) async {
    setState(() => loading = true);
    try {
      final l = await widget.ftp.list(p);
      l.sort((a, b) => a.isDir != b.isDir
          ? (a.isDir ? -1 : 1)
          : a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      setState(() {
        path = p;
        items = l;
      });
      widget.pathNotifier.value = p;
    } catch (e) {
      _msg('Ошибка: $e');
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<Directory> _backupRoot() async {
    final d = await getApplicationDocumentsDirectory();
    final r = Directory('${d.path}/backups');
    await r.create(recursive: true);
    return r;
  }

  String _stamp() =>
      DateTime.now().toIso8601String().split('.').first.replaceAll(':', '-');

  Future<void> _backupFolder() async {
    try {
      final root = await _backupRoot();
      final name = path == '/' ? 'root' : path.split('/').where((s) => s.isNotEmpty).last;
      final target = '${root.path}/${_stamp()}_$name';
      final n = await widget.ftp.downloadDir(path, target, (f) {
        if (mounted) setState(() => status = f);
      });
      setState(() => status = '');
      _msg('Бэкап готов: $n файлов. Лежит в Файлы → PS4 Saves → backups');
    } catch (e) {
      setState(() => status = '');
      _msg('Ошибка бэкапа: $e');
    }
  }

  Future<void> _toPhone(FtpEntry e) async {
    try {
      final docs = await getApplicationDocumentsDirectory();
      final dir = Directory('${docs.path}/files');
      await dir.create(recursive: true);
      final rp = _join(path, e.name);
      if (e.isDir) {
        final n = await widget.ftp.downloadDir(rp, '${dir.path}/${e.name}', (f) {
          if (mounted) setState(() => status = f);
        });
        _msg('Скачано файлов: $n. Смотри вкладку «Телефон»');
      } else {
        setState(() => status = 'Скачиваю ${e.name}…');
        await File('${dir.path}/${e.name}').writeAsBytes(await widget.ftp.download(rp));
        _msg('Скачано. Смотри вкладку «Телефон»');
      }
    } catch (err) {
      _msg('Ошибка: $err');
    } finally {
      if (mounted) setState(() => status = '');
    }
  }

  Future<void> _openFile(FtpEntry e) async {
    if (e.size > 20 * 1024 * 1024) {
      _msg('Файл больше 20 МБ, для редактора это много');
      return;
    }
    final rp = _join(path, e.name);
    setState(() => status = 'Скачиваю ${e.name}…');
    Uint8List data;
    try {
      data = await widget.ftp.download(rp);
    } catch (err) {
      setState(() => status = '');
      _msg('Ошибка: $err');
      return;
    }
    setState(() => status = '');
    if (!mounted) return;

    Future<void> save(Uint8List out) async {
      final root = await _backupRoot();
      await File('${root.path}/${_stamp()}_orig_${e.name}').writeAsBytes(data);
      await widget.ftp.upload(rp, out);
      _msg('Сохранено на PS4. Оригинал скопирован в backups');
    }

    final isSfo = e.name.toLowerCase().endsWith('.sfo');
    Navigator.push(
        context,
        MaterialPageRoute(
            builder: (_) => isSfo
                ? SfoScreen(bytes: data, name: e.name, onSave: save)
                : HexScreen(bytes: data, name: e.name, onSave: save)));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: Text(path, style: const TextStyle(fontSize: 14)),
          leading: path == '/'
              ? null
              : IconButton(
                  icon: const Icon(Icons.arrow_back),
                  onPressed: () => _load(_parent(path))),
          actions: [
            IconButton(
                tooltip: 'Бэкап этой папки',
                icon: const Icon(Icons.backup),
                onPressed: _backupFolder),
          ],
        ),
        body: Column(children: [
          SizedBox(
            height: 48,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              children: [
                for (final p in ['/', '/user/home', '/system_data', '/data'])
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ActionChip(label: Text(p), onPressed: () => _load(p)),
                  ),
              ],
            ),
          ),
          if (loading) const LinearProgressIndicator(),
          if (status.isNotEmpty)
            Padding(
              padding: const EdgeInsets.all(8),
              child: Text(status,
                  maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12, color: Colors.white54)),
            ),
          Expanded(
            child: ListView.builder(
              itemCount: items.length,
              itemBuilder: (_, i) {
                final e = items[i];
                return Card(
                  color: kCard,
                  margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
                  child: ListTile(
                    leading: Icon(e.isDir
                        ? Icons.folder
                        : (e.name.toLowerCase().endsWith('.sfo')
                            ? Icons.description
                            : Icons.insert_drive_file)),
                    title: Text(e.name),
                    subtitle: e.isDir ? null : Text('${e.size} байт'),
                    trailing: PopupMenuButton<String>(
                      onSelected: (_) => _toPhone(e),
                      itemBuilder: (_) => const [
                        PopupMenuItem(value: 'dl', child: Text('Скачать на телефон')),
                      ],
                    ),
                    onTap: () => e.isDir ? _load(_join(path, e.name)) : _openFile(e),
                  ),
                );
              },
            ),
          ),
        ]),
      );
}
