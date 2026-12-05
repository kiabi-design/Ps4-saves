import 'dart:io';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'ftp.dart';
import 'editors.dart';
import 'main.dart';

class LocalScreen extends StatefulWidget {
  final FtpClient ftp;
  final ValueNotifier<String> ps4Path;
  final ValueNotifier<int> tick;
  const LocalScreen(
      {super.key, required this.ftp, required this.ps4Path, required this.tick});
  @override
  State<LocalScreen> createState() => _LocalScreenState();
}

class _LocalScreenState extends State<LocalScreen> {
  Directory? root;
  Directory? cur;
  List<FileSystemEntity> items = [];
  String status = '';

  @override
  void initState() {
    super.initState();
    widget.tick.addListener(_refresh);
    _init();
  }

  @override
  void dispose() {
    widget.tick.removeListener(_refresh);
    super.dispose();
  }

  Future<void> _init() async {
    root = await getApplicationDocumentsDirectory();
    await Directory('${root!.path}/files').create(recursive: true);
    cur = root;
    await _refresh();
  }

  String _name(FileSystemEntity e) => e.path.split('/').last;

  Future<void> _refresh() async {
    if (cur == null || !mounted) return;
    final l = cur!.listSync().where((e) => !_name(e).startsWith('.')).toList()
      ..sort((a, b) {
        final ad = a is Directory, bd = b is Directory;
        if (ad != bd) return ad ? -1 : 1;
        return _name(a).toLowerCase().compareTo(_name(b).toLowerCase());
      });
    setState(() => items = l);
  }

  void _msg(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _import() async {
    final r = await FilePicker.platform.pickFiles(allowMultiple: true);
    if (r == null) return;
    var n = 0;
    for (final f in r.files) {
      if (f.path == null) continue;
      await File(f.path!).copy('${cur!.path}/${f.name}');
      n++;
    }
    _msg('Добавлено файлов: $n');
    _refresh();
  }

  Future<void> _open(File f) async {
    final size = await f.length();
    if (size > 20 * 1024 * 1024) {
      _msg('Файл больше 20 МБ, для редактора это много');
      return;
    }
    final data = await f.readAsBytes();
    final name = _name(f);
    Future<void> save(Uint8List out) async {
      final bak = File('${f.path}.bak');
      if (!await bak.exists()) await bak.writeAsBytes(data);
      await f.writeAsBytes(out);
      _msg('Сохранено на телефоне (оригинал: $name.bak)');
    }

    if (!mounted) return;
    Navigator.push(
        context,
        MaterialPageRoute(
            builder: (_) => name.toLowerCase().endsWith('.sfo')
                ? SfoScreen(bytes: data, name: name, onSave: save)
                : HexScreen(bytes: data, name: name, onSave: save)));
  }

  Future<void> _send(FileSystemEntity e) async {
    final base = widget.ps4Path.value;
    final ctl = TextEditingController(
        text: base.endsWith('/') ? '$base${_name(e)}' : '$base/${_name(e)}');
    final dest = await showDialog<String>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Отправить на PS4'),
        content: TextField(
          controller: ctl,
          decoration: const InputDecoration(
              helperMaxLines: 3,
              helperText: 'Путь на PS4. Если там уже есть такие файлы, они будут перезаписаны. '
                  'По умолчанию берётся папка, открытая во вкладке PS4.'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Отмена')),
          FilledButton(
              onPressed: () => Navigator.pop(context, ctl.text.trim()),
              child: const Text('Отправить')),
        ],
      ),
    );
    if (dest == null || dest.isEmpty) return;
    try {
      if (e is Directory) {
        final n = await widget.ftp.uploadDir(e.path, dest, (f) {
          if (mounted) setState(() => status = f);
        });
        _msg('Отправлено файлов: $n');
      } else if (e is File) {
        setState(() => status = 'Отправляю ${_name(e)}…');
        await widget.ftp.upload(dest, await e.readAsBytes());
        _msg('Отправлено на PS4');
      }
    } catch (err) {
      _msg('Ошибка: $err');
    } finally {
      if (mounted) setState(() => status = '');
    }
  }

  Future<void> _delete(FileSystemEntity e) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text('Удалить ${_name(e)}?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Нет')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Удалить')),
        ],
      ),
    );
    if (ok != true) return;
    await e.delete(recursive: true);
    _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final atRoot = cur == null || cur!.path == root!.path;
    return Scaffold(
      appBar: AppBar(
        title: Text(atRoot ? 'Телефон' : _name(cur!)),
        leading: atRoot
            ? null
            : IconButton(
                icon: const Icon(Icons.arrow_back),
                onPressed: () {
                  cur = cur!.parent;
                  _refresh();
                }),
        actions: [
          IconButton(
              tooltip: 'Добавить файлы с телефона',
              icon: const Icon(Icons.add),
              onPressed: cur == null ? null : _import),
        ],
      ),
      body: Column(children: [
        if (status.isNotEmpty)
          Padding(
            padding: const EdgeInsets.all(8),
            child: Text(status,
                maxLines: 1, overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12, color: Colors.white54)),
          ),
        Expanded(
          child: items.isEmpty
              ? const Center(
                  child: Padding(
                    padding: EdgeInsets.all(32),
                    child: Text(
                        'Пусто. Нажми + и выбери файлы из приложения «Файлы», '
                        'или скачай что-нибудь с PS4 (меню ⋮ у файла).',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.white54)),
                  ),
                )
              : ListView.builder(
                  itemCount: items.length,
                  itemBuilder: (_, i) {
                    final e = items[i];
                    final isDir = e is Directory;
                    return Card(
                      color: kCard,
                      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
                      child: ListTile(
                        leading: Icon(isDir
                            ? Icons.folder
                            : (_name(e).toLowerCase().endsWith('.sfo')
                                ? Icons.description
                                : Icons.insert_drive_file)),
                        title: Text(_name(e)),
                        subtitle: isDir ? null : Text('${(e as File).lengthSync()} байт'),
                        trailing: PopupMenuButton<String>(
                          onSelected: (v) => v == 'send' ? _send(e) : _delete(e),
                          itemBuilder: (_) => const [
                            PopupMenuItem(value: 'send', child: Text('Отправить на PS4')),
                            PopupMenuItem(value: 'del', child: Text('Удалить')),
                          ],
                        ),
                        onTap: () {
                          if (isDir) {
                            cur = e;
                            _refresh();
                          } else {
                            _open(e as File);
                          }
                        },
                      ),
                    );
                  },
                ),
        ),
      ]),
    );
  }
}
