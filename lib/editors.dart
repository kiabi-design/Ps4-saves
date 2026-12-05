import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'sfo.dart';
import 'main.dart';

typedef SaveFn = Future<void> Function(Uint8List bytes);

Future<String?> _ask(BuildContext c, String title, String initial, String hint) {
  final t = TextEditingController(text: initial);
  return showDialog<String>(
    context: c,
    builder: (_) => AlertDialog(
      title: Text(title),
      content: TextField(
          controller: t, autofocus: true,
          decoration: InputDecoration(helperText: hint)),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: const Text('Отмена')),
        FilledButton(onPressed: () => Navigator.pop(c, t.text), child: const Text('OK')),
      ],
    ),
  );
}

Future<bool> _confirm(BuildContext c, String text) async =>
    (await showDialog<bool>(
      context: c,
      builder: (_) => AlertDialog(
        title: const Text('Записать на PS4?'),
        content: Text(text),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Нет')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Записать')),
        ],
      ),
    )) ?? false;

// ---------------- param.sfo ----------------

class SfoScreen extends StatefulWidget {
  final Uint8List bytes;
  final String name;
  final SaveFn onSave;
  const SfoScreen({super.key, required this.bytes, required this.name, required this.onSave});
  @override
  State<SfoScreen> createState() => _SfoScreenState();
}

class _SfoScreenState extends State<SfoScreen> {
  Sfo? sfo;
  String? err;
  bool dirty = false;

  @override
  void initState() {
    super.initState();
    try {
      sfo = Sfo.parse(widget.bytes);
    } catch (e) {
      err = '$e';
    }
  }

  Future<void> _edit(SfoEntry e) async {
    final hint = e.isInt
        ? 'Целое число'
        : e.isText
            ? 'Текст, максимум ${e.maxLen - 1} байт'
            : 'Ровно ${e.len} байт в hex, например 0A 1B ...';
    final v = await _ask(context, e.key, sfo!.valueOf(e), hint);
    if (v == null) return;
    try {
      sfo!.setValue(e, v);
      setState(() => dirty = true);
    } catch (x) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$x')));
      }
    }
  }

  Future<void> _save() async {
    final ok = await _confirm(context,
        'Файл ${widget.name} будет перезаписан. Копия оригинала сохранится на телефоне.\n\n'
        'Важно: если сейв зашифрован/подписан, PS4 может не принять изменения. '
        'Правь сейв, расшифрованный на консоли.');
    if (!ok) return;
    try {
      await widget.onSave(sfo!.toBytes());
      setState(() => dirty = false);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Ошибка: $e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(widget.name), actions: [
          if (dirty) IconButton(icon: const Icon(Icons.upload), onPressed: _save),
        ]),
        body: err != null
            ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(err!)))
            : ListView(children: [
                const Padding(
                  padding: EdgeInsets.all(16),
                  child: Text(
                      'Нажми на поле, чтобы изменить. ACCOUNT_ID, TITLE_ID и другие поля '
                      'из param.sfo. Значок загрузки сверху отправит файл на PS4.',
                      style: TextStyle(color: Colors.white60, fontSize: 13)),
                ),
                for (final e in sfo!.entries)
                  Card(
                    color: kCard,
                    margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
                    child: ListTile(
                      title: Text(e.key),
                      subtitle: Text(sfo!.valueOf(e),
                          style: const TextStyle(fontFamily: 'Courier')),
                      trailing: Text(e.typeName,
                          style: const TextStyle(color: Colors.white38, fontSize: 12)),
                      onTap: () => _edit(e),
                    ),
                  ),
              ]),
      );
}

// ---------------- hex ----------------

class HexScreen extends StatefulWidget {
  final Uint8List bytes;
  final String name;
  final SaveFn onSave;
  const HexScreen({super.key, required this.bytes, required this.name, required this.onSave});
  @override
  State<HexScreen> createState() => _HexScreenState();
}

class _HexScreenState extends State<HexScreen> {
  late final Uint8List data = Uint8List.fromList(widget.bytes);
  bool dirty = false;
  static const perRow = 8;

  Future<void> _edit(int i) async {
    final v = await _ask(context, 'Смещение 0x${i.toRadixString(16).toUpperCase()}',
        data[i].toRadixString(16).padLeft(2, '0').toUpperCase(), 'Один байт в hex: 00..FF');
    if (v == null) return;
    final n = int.tryParse(v.trim(), radix: 16);
    if (n == null || n < 0 || n > 255) return;
    setState(() {
      data[i] = n;
      dirty = true;
    });
  }

  Future<void> _save() async {
    final ok = await _confirm(context,
        'Файл ${widget.name} будет перезаписан. Копия оригинала сохранится на телефоне.\n\n'
        'Зашифрованный сейв так править нельзя: он сломается.');
    if (!ok) return;
    try {
      await widget.onSave(data);
      setState(() => dirty = false);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Ошибка: $e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    const mono = TextStyle(fontFamily: 'Courier', fontSize: 14);
    final rows = (data.length + perRow - 1) ~/ perRow;
    return Scaffold(
      appBar: AppBar(title: Text(widget.name), actions: [
        if (dirty) IconButton(icon: const Icon(Icons.upload), onPressed: _save),
      ]),
      body: ListView.builder(
        itemCount: rows,
        itemBuilder: (_, r) {
          final start = r * perRow;
          final end = (start + perRow).clamp(0, data.length);
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
            child: Row(children: [
              SizedBox(
                  width: 60,
                  child: Text(start.toRadixString(16).padLeft(6, '0').toUpperCase(),
                      style: mono.copyWith(color: Colors.white38))),
              for (var i = start; i < end; i++)
                InkWell(
                  onTap: () => _edit(i),
                  child: SizedBox(
                    width: 28,
                    child: Text(data[i].toRadixString(16).padLeft(2, '0').toUpperCase(),
                        style: mono.copyWith(color: kAccent)),
                  ),
                ),
              for (var i = end; i < start + perRow; i++) const SizedBox(width: 28),
              const SizedBox(width: 8),
              Text(
                  String.fromCharCodes(data
                      .sublist(start, end)
                      .map((b) => b >= 32 && b < 127 ? b : 46)),
                  style: mono.copyWith(color: Colors.white54)),
            ]),
          );
        },
      ),
    );
  }
}
