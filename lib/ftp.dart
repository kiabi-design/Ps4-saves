import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

class FtpEntry {
  final String name;
  final bool isDir;
  final int size;
  FtpEntry(this.name, this.isDir, this.size);
}

class FtpResp {
  final int code;
  final String text;
  FtpResp(this.code, this.text);
}

/// Минимальный FTP-клиент (пассивный режим) под GoldHEN FTP.
class FtpClient {
  final String host;
  final int port;
  FtpClient(this.host, this.port);

  Socket? _s;
  final List<String> _lines = [];
  Completer<void>? _wait;
  bool _closed = false;

  Future<void> connect() async {
    _s = await Socket.connect(host, port,
        timeout: const Duration(seconds: 8));
    _s!
        .cast<List<int>>()
        .transform(const Utf8Decoder(allowMalformed: true))
        .transform(const LineSplitter())
        .listen((l) {
      _lines.add(l);
      _wait?.complete();
      _wait = null;
    }, onDone: () {
      _closed = true;
      _wait?.complete();
      _wait = null;
    });
    await _resp(); // 220
    var r = await cmd('USER anonymous');
    if (r.code == 331) r = await cmd('PASS anonymous@');
    if (r.code >= 400) throw Exception('FTP отказал во входе: ${r.text}');
    await cmd('TYPE I');
  }

  Future<String> _line() async {
    while (_lines.isEmpty) {
      if (_closed) throw Exception('Соединение с PS4 закрыто');
      _wait = Completer<void>();
      await _wait!.future.timeout(const Duration(seconds: 20));
    }
    return _lines.removeAt(0);
  }

  Future<FtpResp> _resp() async {
    final first = await _line();
    final code = first.length >= 3 ? int.tryParse(first.substring(0, 3)) ?? 0 : 0;
    if (first.length > 3 && first[3] == '-') {
      final end = '${first.substring(0, 3)} ';
      while (true) {
        final l = await _line();
        if (l.startsWith(end)) break;
      }
    }
    return FtpResp(code, first);
  }

  Future<FtpResp> cmd(String c) async {
    _s!.write('$c\r\n');
    return _resp();
  }

  Future<Socket> _pasv() async {
    final r = await cmd('PASV');
    final m = RegExp(r'(\d+),(\d+),(\d+),(\d+),(\d+),(\d+)').firstMatch(r.text);
    if (m == null) throw Exception('PASV не поддерживается: ${r.text}');
    final p = int.parse(m.group(5)!) * 256 + int.parse(m.group(6)!);
    return Socket.connect(host, p, timeout: const Duration(seconds: 8));
  }

  Future<Uint8List> _collect(Socket d) async {
    final b = BytesBuilder();
    await for (final c in d) {
      b.add(c);
    }
    return b.takeBytes();
  }

  Future<List<FtpEntry>> list(String path) async {
    final d = await _pasv();
    final r = await cmd('LIST $path');
    if (r.code >= 400) {
      d.destroy();
      throw Exception(r.text);
    }
    final data = await _collect(d);
    await _resp();
    final out = <FtpEntry>[];
    final re = RegExp(r'^([\-dl])\S*\s+\d+\s+\S+\s+\S+\s+(\d+)\s+\w+\s+\d+\s+\S+\s+(.+)$');
    for (final line in utf8.decode(data, allowMalformed: true).split('\n')) {
      final t = line.trim();
      if (t.isEmpty) continue;
      final m = re.firstMatch(t);
      if (m == null) continue;
      final name = m.group(3)!;
      if (name == '.' || name == '..') continue;
      out.add(FtpEntry(name, m.group(1) != '-', int.parse(m.group(2)!)));
    }
    return out;
  }

  Future<Uint8List> download(String path) async {
    final d = await _pasv();
    final r = await cmd('RETR $path');
    if (r.code >= 400) {
      d.destroy();
      throw Exception(r.text);
    }
    final data = await _collect(d);
    await _resp();
    return data;
  }

  Future<void> upload(String path, Uint8List bytes) async {
    final d = await _pasv();
    final r = await cmd('STOR $path');
    if (r.code >= 400) {
      d.destroy();
      throw Exception(r.text);
    }
    d.add(bytes);
    await d.flush();
    await d.close();
    final done = await _resp();
    if (done.code >= 400) throw Exception(done.text);
  }

  Future<int> downloadDir(
      String remote, String local, void Function(String) onFile) async {
    await Directory(local).create(recursive: true);
    var n = 0;
    for (final e in await list(remote)) {
      final rp = remote.endsWith('/') ? '$remote${e.name}' : '$remote/${e.name}';
      final lp = '$local/${e.name}';
      if (e.isDir) {
        n += await downloadDir(rp, lp, onFile);
      } else {
        onFile(rp);
        await File(lp).writeAsBytes(await download(rp));
        n++;
      }
    }
    return n;
  }

  Future<void> mkdir(String p) async {
    await cmd('MKD $p'); // если папка уже есть, FTP вернёт ошибку: это нормально
  }

  Future<int> uploadDir(
      String local, String remote, void Function(String) onFile) async {
    await mkdir(remote);
    var n = 0;
    for (final e in Directory(local).listSync()) {
      final name = e.path.split('/').last;
      final rp = remote.endsWith('/') ? '$remote$name' : '$remote/$name';
      if (e is Directory) {
        n += await uploadDir(e.path, rp, onFile);
      } else if (e is File) {
        onFile(rp);
        await upload(rp, await e.readAsBytes());
        n++;
      }
    }
    return n;
  }

  void close() {
    try {
      _s?.write('QUIT\r\n');
      _s?.destroy();
    } catch (_) {}
  }
}
