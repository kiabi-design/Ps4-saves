import 'dart:convert';
import 'dart:typed_data';

class SfoEntry {
  final String key;
  final int fmt; // 0x0004 raw/hex, 0x0204 текст, 0x0404 число
  int len;
  final int maxLen;
  final int dataOff;
  final int indexOff;
  SfoEntry(this.key, this.fmt, this.len, this.maxLen, this.dataOff, this.indexOff);

  bool get isText => fmt == 0x0204;
  bool get isInt => fmt == 0x0404;
  String get typeName => isText ? 'текст' : (isInt ? 'число' : 'hex');
}

/// Разбор и правка param.sfo. Правит байты на месте, ничего не пересчитывает.
class Sfo {
  final Uint8List buf;
  final List<SfoEntry> entries = [];
  Sfo._(this.buf);

  static Sfo parse(Uint8List src) {
    final b = Uint8List.fromList(src);
    final bd = ByteData.sublistView(b);
    if (b.length < 20 || bd.getUint32(0, Endian.little) != 0x46535000) {
      throw Exception('Это не param.sfo (нет заголовка PSF)');
    }
    final keyOff = bd.getUint32(8, Endian.little);
    final dataOff = bd.getUint32(12, Endian.little);
    final count = bd.getUint32(16, Endian.little);
    final s = Sfo._(b);
    for (var i = 0; i < count; i++) {
      final o = 20 + i * 16;
      final kOff = bd.getUint16(o, Endian.little);
      final fmt = bd.getUint16(o + 2, Endian.little);
      final len = bd.getUint32(o + 4, Endian.little);
      final max = bd.getUint32(o + 8, Endian.little);
      final dOff = bd.getUint32(o + 12, Endian.little);
      var e = keyOff + kOff;
      var end = e;
      while (end < b.length && b[end] != 0) {
        end++;
      }
      final key = ascii.decode(b.sublist(e, end), allowInvalid: true);
      s.entries.add(SfoEntry(key, fmt, len, max, dataOff + dOff, o));
    }
    return s;
  }

  String valueOf(SfoEntry e) {
    if (e.isInt) {
      return ByteData.sublistView(buf).getUint32(e.dataOff, Endian.little).toString();
    }
    final raw = buf.sublist(e.dataOff, e.dataOff + e.len);
    if (e.isText) {
      final z = raw.indexOf(0);
      return utf8.decode(z >= 0 ? raw.sublist(0, z) : raw, allowMalformed: true);
    }
    return raw.map((x) => x.toRadixString(16).padLeft(2, '0')).join(' ').toUpperCase();
  }

  void setValue(SfoEntry e, String v) {
    final bd = ByteData.sublistView(buf);
    if (e.isInt) {
      bd.setUint32(e.dataOff, int.parse(v.trim()), Endian.little);
    } else if (e.isText) {
      final b = [...utf8.encode(v), 0];
      if (b.length > e.maxLen) {
        throw Exception('Слишком длинно: максимум ${e.maxLen - 1} байт');
      }
      buf.fillRange(e.dataOff, e.dataOff + e.maxLen, 0);
      buf.setRange(e.dataOff, e.dataOff + b.length, b);
      e.len = b.length;
      bd.setUint32(e.indexOff + 4, e.len, Endian.little);
    } else {
      final hex = v.replaceAll(RegExp(r'[^0-9a-fA-F]'), '');
      if (hex.length != e.len * 2) {
        throw Exception('Нужно ровно ${e.len} байт (${e.len * 2} hex-символов)');
      }
      for (var i = 0; i < e.len; i++) {
        buf[e.dataOff + i] = int.parse(hex.substring(i * 2, i * 2 + 2), radix: 16);
      }
    }
  }

  Uint8List toBytes() => Uint8List.fromList(buf);
}
