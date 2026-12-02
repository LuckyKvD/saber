import 'dart:convert';
import 'dart:io' show zlib;
import 'dart:typed_data';

/// Rein anhängender PDF-Schreiber (inkrementelles Update ohne PDFium).
///
/// Liest Xref (Tabelle, Stream, Hybrid, Objekt-Streams), findet Seite 1 und
/// hängt Annotationen mit eigenem Appearance-Stream ans Dateiende. Die
/// Original-Bytes werden nie verändert. Verschlüsselte oder nicht sauber
/// lesbare Dateien werden mit [PdfAppendError] abgelehnt.
///
/// Dart-Port von `proto/pdfappend.py` (Phase 0, §47.c). Die Tests vergleichen
/// die Ausgabe Byte für Byte mit dem Python-Prototyp.
class PdfAppendError implements Exception {
  PdfAppendError(this.message);
  final String message;
  @override
  String toString() => 'PdfAppendError: $message';
}

class PdfName {
  const PdfName(this.name);
  final String name;
}

class PdfNum {
  const PdfNum(this.raw);
  final String raw;
  int get intValue => int.parse(raw);
}

class PdfRaw {
  const PdfRaw(this.bytes);
  final Uint8List bytes;
}

class PdfRef {
  const PdfRef(this.n, this.g);
  final int n;
  final int g;
}

class PdfStream {
  PdfStream(this.dict, this.raw);
  final Map<String, Object?> dict;
  final Uint8List raw;
}

class _Kw {
  const _Kw(this.word);
  final String word;
}

bool _isWs(int c) => c == 32 || c == 9 || c == 13 || c == 10 || c == 12 || c == 0;
bool _isDelim(int c) =>
    c == 0x28 ||
    c == 0x29 ||
    c == 0x3c ||
    c == 0x3e ||
    c == 0x5b ||
    c == 0x5d ||
    c == 0x7b ||
    c == 0x7d ||
    c == 0x2f ||
    c == 0x25;
bool _isDigit(int c) => c >= 0x30 && c <= 0x39;
bool _isAlpha(int c) => (c >= 0x41 && c <= 0x5a) || (c >= 0x61 && c <= 0x7a);

int _skipWs(Uint8List b, int p) {
  while (p < b.length) {
    final c = b[p];
    if (_isWs(c)) {
      p++;
    } else if (c == 0x25) {
      while (p < b.length && b[p] != 13 && b[p] != 10) {
        p++;
      }
    } else {
      break;
    }
  }
  return p;
}

bool _startsWith(Uint8List b, int p, String s) {
  if (p < 0 || p + s.length > b.length) return false;
  for (var i = 0; i < s.length; i++) {
    if (b[p + i] != s.codeUnitAt(i)) return false;
  }
  return true;
}

int _indexOf(Uint8List b, String s, int from) {
  final n = s.length;
  final first = s.codeUnitAt(0);
  for (var i = from; i + n <= b.length; i++) {
    if (b[i] == first && _startsWith(b, i, s)) return i;
  }
  return -1;
}

int _lastIndexOf(Uint8List b, String s, int from) {
  for (var i = b.length - s.length; i >= from; i--) {
    if (_startsWith(b, i, s)) return i;
  }
  return -1;
}

/// Liest eine ganze Zahl ab [p]; Rückgabe (Wert, Ende) oder null.
(int, int)? _readInt(Uint8List b, int p) {
  var q = p;
  while (q < b.length && _isDigit(b[q])) {
    q++;
  }
  if (q == p) return null;
  return (int.parse(String.fromCharCodes(b.sublist(p, q))), q);
}

(Object?, int) _parseObj(Uint8List b, int p) {
  p = _skipWs(b, p);
  if (p >= b.length) throw PdfAppendError('Ende');
  final c = b[p];
  if (c == 0x3c && p + 1 < b.length && b[p + 1] == 0x3c) {
    p += 2;
    final d = <String, Object?>{};
    while (true) {
      p = _skipWs(b, p);
      if (_startsWith(b, p, '>>')) {
        p += 2;
        break;
      }
      final (k, p1) = _parseObj(b, p);
      if (k is! PdfName) throw PdfAppendError('Dict-Schlüssel');
      final (v, p2) = _parseObj(b, p1);
      d[k.name] = v;
      p = p2;
    }
    return (d, p);
  }
  if (c == 0x5b) {
    p++;
    final a = <Object?>[];
    while (true) {
      p = _skipWs(b, p);
      if (p < b.length && b[p] == 0x5d) {
        p++;
        break;
      }
      final (v, p1) = _parseObj(b, p);
      a.add(v);
      p = p1;
    }
    return (a, p);
  }
  if (c == 0x2f) {
    var q = p + 1;
    while (q < b.length && !_isWs(b[q]) && !_isDelim(b[q])) {
      q++;
    }
    return (PdfName(latin1.decode(b.sublist(p + 1, q))), q);
  }
  if (c == 0x28) {
    var depth = 0;
    var q = p;
    while (q < b.length) {
      final ch = b[q];
      if (ch == 0x5c) {
        q += 2;
        continue;
      }
      if (ch == 0x28) {
        depth++;
      } else if (ch == 0x29) {
        depth--;
        if (depth == 0) {
          q++;
          break;
        }
      }
      q++;
    }
    return (PdfRaw(Uint8List.sublistView(b, p, q)), q);
  }
  if (c == 0x3c) {
    var q = p;
    while (q < b.length && b[q] != 0x3e) {
      q++;
    }
    q++;
    return (PdfRaw(Uint8List.sublistView(b, p, q)), q);
  }
  if (_isDigit(c) || c == 0x2b || c == 0x2d || c == 0x2e) {
    var q = p;
    if (b[q] == 0x2b || b[q] == 0x2d) q++;
    final ds = q;
    while (q < b.length && _isDigit(b[q])) {
      q++;
    }
    final intDigits = q - ds;
    var frac = 0;
    var hasDot = false;
    if (q < b.length && b[q] == 0x2e) {
      hasDot = true;
      q++;
      final fs = q;
      while (q < b.length && _isDigit(b[q])) {
        q++;
      }
      frac = q - fs;
    }
    if (intDigits + frac == 0) throw PdfAppendError('Zahl bei $p');
    final txt = String.fromCharCodes(b.sublist(p, q));
    if (!hasDot && b[p] != 0x2b && b[p] != 0x2d) {
      // Verweis "N G R"?
      var r = q;
      final w0 = r;
      while (r < b.length && _isWs(b[r])) {
        r++;
      }
      if (r > w0) {
        final g = _readInt(b, r);
        if (g != null) {
          var r2 = g.$2;
          final w1 = r2;
          while (r2 < b.length && _isWs(b[r2])) {
            r2++;
          }
          if (r2 > w1 &&
              r2 < b.length &&
              b[r2] == 0x52 &&
              !(r2 + 1 < b.length && _isAlpha(b[r2 + 1]))) {
            return (PdfRef(int.parse(txt), g.$1), r2 + 1);
          }
        }
      }
    }
    return (PdfNum(txt), q);
  }
  if (_isAlpha(c)) {
    var q = p;
    while (q < b.length && _isAlpha(b[q])) {
      q++;
    }
    final w = String.fromCharCodes(b.sublist(p, q));
    if (w == 'true') return (true, q);
    if (w == 'false') return (false, q);
    if (w == 'null') return (null, q);
    return (_Kw(w), q);
  }
  throw PdfAppendError('Token bei $p');
}

String _fnum(num x) {
  var s = x.toStringAsFixed(4);
  if (s.contains('.')) {
    s = s.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
  }
  return s.isEmpty ? '0' : s;
}

void _ser(Object? v, BytesBuilder out) {
  if (v == null) {
    out.add(latin1.encode('null'));
  } else if (v is bool) {
    out.add(latin1.encode(v ? 'true' : 'false'));
  } else if (v is PdfName) {
    out.add(latin1.encode('/${v.name}'));
  } else if (v is PdfNum) {
    out.add(latin1.encode(v.raw));
  } else if (v is int) {
    out.add(latin1.encode(v.toString()));
  } else if (v is double) {
    out.add(latin1.encode(_fnum(v)));
  } else if (v is PdfRaw) {
    out.add(v.bytes);
  } else if (v is PdfRef) {
    out.add(latin1.encode('${v.n} ${v.g} R'));
  } else if (v is List) {
    out.addByte(0x5b);
    for (var i = 0; i < v.length; i++) {
      if (i > 0) out.addByte(0x20);
      _ser(v[i], out);
    }
    out.addByte(0x5d);
  } else if (v is Map) {
    out.add(latin1.encode('<<'));
    v.forEach((k, x) {
      out.add(latin1.encode('/$k '));
      _ser(x, out);
      out.addByte(0x20);
    });
    out.add(latin1.encode('>>'));
  } else {
    throw PdfAppendError('Serialisierung: ${v.runtimeType}');
  }
}

Uint8List _serBytes(Object? v) {
  final b = BytesBuilder();
  _ser(v, b);
  return b.toBytes();
}

int _num(Object? v) {
  if (v is PdfNum) return v.raw.contains('.') ? double.parse(v.raw).toInt() : v.intValue;
  if (v is int) return v;
  throw PdfAppendError('Zahl erwartet');
}

double _dbl(Object? v) {
  if (v is PdfNum) return double.parse(v.raw);
  if (v is int) return v.toDouble();
  throw PdfAppendError('Zahl erwartet');
}

Uint8List _decodeStream(PdfStream st) {
  final f = st.dict['Filter'];
  final fl = f is PdfName ? [f] : (f is List ? f : const []);
  final parms = st.dict['DecodeParms'];
  final pl = parms is Map ? [parms] : (parms is List ? parms : List<Object?>.filled(fl.length, null));
  var data = st.raw;
  for (var i = 0; i < fl.length; i++) {
    final name = (fl[i] as PdfName).name;
    if (name != 'FlateDecode' && name != 'Fl') throw PdfAppendError('Filter $name');
    try {
      data = Uint8List.fromList(zlib.decode(data));
    } on Object catch (e) {
      throw PdfAppendError('Flate: $e');
    }
    final pr = i < pl.length ? pl[i] : null;
    if (pr is Map && pr['Predictor'] != null && _num(pr['Predictor']) >= 10) {
      final cols = _num(pr['Columns'] ?? 1);
      final colors = _num(pr['Colors'] ?? 1);
      final bpc = _num(pr['BitsPerComponent'] ?? 8);
      final bpp = (colors * bpc ~/ 8) < 1 ? 1 : colors * bpc ~/ 8;
      final rowlen = (cols * colors * bpc + 7) ~/ 8;
      final out = BytesBuilder();
      var prev = Uint8List(rowlen);
      for (var i0 = 0; i0 < data.length; i0 += rowlen + 1) {
        final ft = data[i0];
        final end = i0 + 1 + rowlen > data.length ? data.length : i0 + 1 + rowlen;
        final row = Uint8List(rowlen)..setRange(0, end - i0 - 1, data, i0 + 1);
        for (var j = 0; j < rowlen; j++) {
          final a = j >= bpp ? row[j - bpp] : 0;
          final up = prev[j];
          final c = j >= bpp ? prev[j - bpp] : 0;
          switch (ft) {
            case 0:
              break;
            case 1:
              row[j] = (row[j] + a) & 255;
            case 2:
              row[j] = (row[j] + up) & 255;
            case 3:
              row[j] = (row[j] + (a + up) ~/ 2) & 255;
            case 4:
              final pa = (up - c).abs();
              final pb = (a - c).abs();
              final pc = (a + up - 2 * c).abs();
              final p = pa <= pb && pa <= pc ? a : (pb <= pc ? up : c);
              row[j] = (row[j] + p) & 255;
            default:
              throw PdfAppendError('PNG-Filter');
          }
        }
        out.add(row);
        prev = row;
      }
      data = out.toBytes();
    }
  }
  return data;
}

class _XEntry {
  const _XEntry(this.kind, this.a, this.b);
  final String kind; // n, c, f
  final int a;
  final int b;
}

class PdfDoc {
  PdfDoc(this.b, [this._load]) {
    _need(b.length - 65536, 65536);
    final tailStart = b.length > 4096 ? b.length - 4096 : 0;
    var e = _indexOf(b, '/Encrypt', tailStart);
    while (e >= 0) {
      if (e + 8 < b.length && _isWs(b[e + 8])) throw PdfAppendError('verschlüsselt');
      e = _indexOf(b, '/Encrypt', e + 1);
    }
    final t2 = b.length > 2048 ? b.length - 2048 : 0;
    final sx = _lastIndexOf(b, 'startxref', t2);
    if (sx < 0) throw PdfAppendError('startxref fehlt');
    var p = _skipWs(b, sx + 9);
    final r = _readInt(b, p);
    if (r == null) throw PdfAppendError('startxref fehlt');
    lastStartxref = r.$1;
    final seen = <int>{};
    int? off = lastStartxref;
    var first = true;
    while (off != null) {
      if (seen.contains(off) || off >= b.length) throw PdfAppendError('Xref-Kette');
      seen.add(off);
      _need(off, 64); // erst laden, dann prüfen, ob dort "xref" steht
      p = _skipWs(b, off);
      Map<String, Object?> tr;
      if (_startsWith(b, p, 'xref')) {
        tr = _classic(p + 4);
        if (first) firstXrefIsStream = false;
        if (tr.containsKey('XRefStm')) _xstream(_num(tr['XRefStm']));
      } else {
        tr = _xstream(off);
        if (first) firstXrefIsStream = true;
      }
      trailer ??= tr;
      first = false;
      off = tr.containsKey('Prev') ? _num(tr['Prev']) : null;
    }
    if (trailer!.containsKey('Encrypt')) throw PdfAppendError('verschlüsselt');
  }

  final Uint8List b;

  /// Lädt bei Bedarf einen Bereich in [b] nach (nur bei [PdfAppender.buildSparse]).
  final void Function(int off, int len)? _load;

  void _need(int off, int len) {
    final l = _load;
    if (l == null) return;
    var o = off < 0 ? 0 : off;
    if (o >= b.length) return;
    var n = len;
    if (o + n > b.length) n = b.length - o;
    if (n > 0) l(o, n);
  }

  final Map<int, _XEntry> x = {};
  final Map<int, Object?> _cache = {};
  Map<String, Object?>? trailer;
  bool firstXrefIsStream = false;
  late final int lastStartxref;

  Map<String, Object?> _classic(int p) {
    _need(p, 32 << 20);
    while (true) {
      p = _skipWs(b, p);
      if (_startsWith(b, p, 'trailer')) {
        final (tr, _) = _parseObj(b, p + 7);
        if (tr is! Map<String, Object?>) throw PdfAppendError('Trailer');
        return tr;
      }
      final s = _readInt(b, p);
      if (s == null) throw PdfAppendError('Xref-Unterabschnitt');
      var q = _skipWs(b, s.$2);
      final c = _readInt(b, q);
      if (c == null) throw PdfAppendError('Xref-Unterabschnitt');
      p = _skipWs(b, c.$2);
      for (var i = 0; i < c.$1; i++) {
        final o = _readInt(b, p);
        if (o == null) throw PdfAppendError('Xref-Eintrag');
        q = _skipWs(b, o.$2);
        final g = _readInt(b, q);
        if (g == null) throw PdfAppendError('Xref-Eintrag');
        q = _skipWs(b, g.$2);
        if (q >= b.length || (b[q] != 0x6e && b[q] != 0x66)) throw PdfAppendError('Xref-Eintrag');
        final isN = b[q] == 0x6e;
        p = _skipWs(b, q + 1);
        final n = s.$1 + i;
        if (!x.containsKey(n)) x[n] = isN ? _XEntry('n', o.$1, g.$1) : const _XEntry('f', 0, 0);
      }
    }
  }

  Map<String, Object?> _xstream(int off) {
    final o = _parseIndirectAt(off);
    if (o is! PdfStream) throw PdfAppendError('Xref-Stream');
    final d = o.dict;
    final data = _decodeStream(o);
    final w = (d['W']! as List).map(_num).toList();
    final size = _num(d['Size']);
    final idx = d['Index'] != null ? (d['Index']! as List).map(_num).toList() : [0, size];
    var pos = 0;
    final rl = w[0] + w[1] + w[2];
    for (var k = 0; k + 1 < idx.length; k += 2) {
      for (var i = 0; i < idx[k + 1]; i++) {
        final f = <int>[];
        var o2 = pos;
        for (var j = 0; j < 3; j++) {
          if (w[j] == 0) {
            f.add(j == 0 ? 1 : 0);
          } else {
            var v = 0;
            for (var t = 0; t < w[j]; t++) {
              v = (v << 8) | data[o2 + t];
            }
            f.add(v);
          }
          o2 += w[j];
        }
        pos += rl;
        final n = idx[k] + i;
        if (x.containsKey(n)) continue;
        if (f[0] == 1) {
          x[n] = _XEntry('n', f[1], f[2]);
        } else if (f[0] == 2) {
          x[n] = _XEntry('c', f[1], f[2]);
        } else {
          x[n] = const _XEntry('f', 0, 0);
        }
      }
    }
    return d;
  }

  Object? _parseIndirectAt(int off) {
    _need(off, 65536);
    var p = _skipWs(b, off);
    final n = _readInt(b, p);
    if (n == null) {
      final e = off + 16 > b.length ? b.length : off + 16;
      final hx = off >= 0 && off < b.length
          ? b.sublist(off, e).map((v) => v.toRadixString(16).padLeft(2, '0')).join(' ')
          : '-';
      throw PdfAppendError('obj bei $off (Länge ${b.length}, Bytes: $hx)');
    }
    p = _skipWs(b, n.$2);
    final g = _readInt(b, p);
    if (g == null) throw PdfAppendError('obj bei $off');
    p = _skipWs(b, g.$2);
    if (!_startsWith(b, p, 'obj')) throw PdfAppendError('obj bei $off');
    final (v, p1) = _parseObj(b, p + 3);
    final p2 = _skipWs(b, p1);
    if (_startsWith(b, p2, 'stream')) {
      if (v is! Map<String, Object?>) throw PdfAppendError('Stream-Dict');
      var q = p2 + 6;
      if (q + 1 < b.length && b[q] == 13 && b[q + 1] == 10) {
        q += 2;
      } else if (q < b.length && (b[q] == 10 || b[q] == 13)) {
        q += 1;
      }
      int? ln;
      final l0 = v['Length'];
      if (l0 is PdfRef) {
        ln = _num(get(l0.n));
      } else if (l0 != null) {
        ln = _num(l0);
      }
      var len = ln ?? 0;
      var ok = false;
      if (ln != null && ln >= 0) _need(q, ln + 64);
      if (ln != null && q + ln <= b.length) {
        var t = q + ln;
        final lim = q + ln + 20 > b.length ? b.length : q + ln + 20;
        while (t < lim && _isWs(b[t])) {
          t++;
        }
        ok = _startsWith(b, t, 'endstream');
      }
      if (!ok) {
        _need(q, 32 << 20);
        final e = _indexOf(b, 'endstream', q);
        if (e < 0) throw PdfAppendError('endstream');
        len = e - q;
        while (len > 0 && (b[q + len - 1] == 13 || b[q + len - 1] == 10)) {
          len--;
        }
      }
      return PdfStream(v, Uint8List.sublistView(b, q, q + len));
    }
    return v;
  }

  Object? get(int n) {
    if (_cache.containsKey(n)) return _cache[n];
    final e = x[n];
    if (e == null || e.kind == 'f') return null;
    Object? r;
    if (e.kind == 'n') {
      r = _parseIndirectAt(e.a);
    } else {
      final st = get(e.a);
      if (st is! PdfStream) throw PdfAppendError('ObjStm');
      final data = _decodeStream(st);
      final cnt = _num(st.dict['N']);
      final first = _num(st.dict['First']);
      final hdr = latin1
          .decode(data.sublist(0, first))
          .split(RegExp(r'\s+'))
          .where((s) => s.isNotEmpty)
          .map(int.parse)
          .toList();
      if (e.b >= cnt) throw PdfAppendError('ObjStm');
      r = _parseObj(data, first + hdr[2 * e.b + 1]).$1;
    }
    _cache[n] = r;
    return r;
  }

  Object? res(Object? v) {
    var guard = 0;
    while (v is PdfRef) {
      v = get(v.n);
      if (++guard > 32) throw PdfAppendError('Verweiskette');
    }
    return v;
  }

  /// Seitengröße (Breite, Höhe) aus MediaBox, auch geerbt; Rückfall A4.
  (double, double) pageSize(Map<String, Object?> page) {
    Object? node = page;
    for (var i = 0; i < 16; i++) {
      final n = res(node);
      if (n is! Map<String, Object?>) break;
      final mb = res(n['MediaBox']);
      if (mb is List && mb.length == 4) {
        final v = mb.map((e) => _dbl(res(e))).toList();
        final w = (v[2] - v[0]).abs();
        final h = (v[3] - v[1]).abs();
        if (w > 0 && h > 0 && v[0] == 0 && v[1] == 0) return (w, h);
        break;
      }
      node = n['Parent'];
    }
    return (595, 842);
  }

  /// Seite mit Nummer [index] (ab 0) samt Verweis; durchläuft den Seitenbaum über `Count`.
  (Object?, Map<String, Object?>) pageAt(int index) {
    if (index == 0) return page1();
    final root = res(trailer!['Root']);
    if (root is! Map<String, Object?>) throw PdfAppendError('Root');
    var nodeRef = root['Pages'];
    var idx = index;
    for (var depth = 0; depth < 64; depth++) {
      final node = res(nodeRef);
      if (node is! Map<String, Object?>) throw PdfAppendError('Seitenbaum');
      final kids = res(node['Kids']);
      if (kids is! List) {
        if (idx == 0) return (nodeRef, node);
        throw PdfAppendError('Seite $index fehlt');
      }
      Object? next;
      for (final k in kids) {
        final c = res(k);
        if (c is! Map<String, Object?>) throw PdfAppendError('Seitenbaum');
        if (c.containsKey('Kids')) {
          final cnt = _num(res(c['Count']));
          if (idx < cnt) {
            next = k;
            break;
          }
          idx -= cnt;
        } else {
          if (idx == 0) return (k, c);
          idx--;
        }
      }
      if (next == null) throw PdfAppendError('Seite $index fehlt');
      nodeRef = next;
    }
    throw PdfAppendError('Seitenbaum');
  }

  /// Sichtbarer Bereich der Seite (CropBox, sonst MediaBox, auch geerbt):
  /// links, unten, Breite, Höhe (unrotiert) und Drehung (0, 90, 180, 270).
  (double, double, double, double, int) pageBox(Map<String, Object?> page) {
    Object? node = page;
    Object? crop;
    Object? media;
    Object? rot;
    for (var i = 0; i < 16; i++) {
      final n = res(node);
      if (n is! Map<String, Object?>) break;
      crop ??= n['CropBox'];
      media ??= n['MediaBox'];
      rot ??= n['Rotate'];
      node = n['Parent'];
    }
    final r0 = res(rot);
    final rotation = r0 == null ? 0 : ((_num(r0) % 360) + 360) % 360;
    if (rotation % 90 != 0) throw PdfAppendError('Seitendrehung');
    final box = res(crop ?? media);
    if (box is! List || box.length != 4) throw PdfAppendError('MediaBox');
    final v = box.map((e) => _dbl(res(e))).toList();
    final x0 = v[0] < v[2] ? v[0] : v[2];
    final y0 = v[1] < v[3] ? v[1] : v[3];
    final w = (v[2] - v[0]).abs();
    final h = (v[3] - v[1]).abs();
    if (w <= 0 || h <= 0) throw PdfAppendError('MediaBox');
    return (x0, y0, w, h, rotation);
  }

  /// Objektnummern der Seiten in Dokumentreihenfolge (0, wenn die Seite kein eigenes Objekt ist).
  List<int> pageObjNums() {
    final root = res(trailer!['Root']);
    if (root is! Map<String, Object?>) throw PdfAppendError('Root');
    final out = <int>[];
    final seen = <int>{};
    void walk(Object? ref, int depth) {
      if (depth > 64) throw PdfAppendError('Seitenbaum');
      final node = res(ref);
      if (node is! Map<String, Object?>) return;
      final kids = res(node['Kids']);
      if (kids is List) {
        for (final k in kids) {
          walk(k, depth + 1);
        }
      } else {
        final n = ref is PdfRef ? ref.n : 0;
        if (n != 0 && !seen.add(n)) return;
        out.add(n);
      }
    }

    walk(root['Pages'], 0);
    return out;
  }

  int genOf(int n) => x[n]?.kind == 'n' ? x[n]!.b : 0;

  /// Alle Seitenwörterbücher in Dokumentreihenfolge (einmaliger Baumdurchlauf).
  List<Map<String, Object?>> allPages() {
    final root = res(trailer!['Root']);
    if (root is! Map<String, Object?>) throw PdfAppendError('Root');
    final out = <Map<String, Object?>>[];
    final seen = <Object>{};
    void walk(Object? ref, int depth) {
      if (depth > 64) throw PdfAppendError('Seitenbaum');
      final node = res(ref);
      if (node is! Map<String, Object?>) return;
      if (!seen.add(node)) return;
      final kids = res(node['Kids']);
      if (kids is List) {
        for (final k in kids) {
          walk(k, depth + 1);
        }
      } else {
        out.add(node);
      }
    }

    walk(root['Pages'], 0);
    return out;
  }

  (Object?, Map<String, Object?>) page1() {
    final root = res(trailer!['Root']);
    if (root is! Map<String, Object?>) throw PdfAppendError('Root');
    Object? nodeRef = root['Pages'];
    var seen = 0;
    while (true) {
      final node = res(nodeRef);
      if (node is! Map<String, Object?>) throw PdfAppendError('Seitenbaum');
      if (++seen > 64) throw PdfAppendError('Seitenbaum');
      final t = res(node['Type'] ?? const PdfName('Page'));
      if ((t is PdfName && t.name == 'Page') || !node.containsKey('Kids')) {
        return (nodeRef, node);
      }
      final kids = res(node['Kids']);
      if (kids is! List || kids.isEmpty) throw PdfAppendError('Kids');
      nodeRef = kids.first;
    }
  }
}

/// Eine anzuhängende Annotation.
class PdfAnnotSpec {
  const PdfAnnotSpec.ink({
    required this.rect,
    required this.points,
    required this.rgb,
    required this.width,
    this.alpha = 1,
    this.page = 0,
  }) : kind = 'ink',
       normalized = false;

  /// Freihandstrich mit Seitenkoordinaten von 0 bis 1 (Ursprung oben links,
  /// Breite und Höhe der Seite = 1). [width] ist der Anteil der Seitenbreite.
  /// Der Textmarker ([alpha] < 1) wird multiplikativ gezeichnet.
  const PdfAnnotSpec.stroke({
    required this.page,
    required this.points,
    required this.rgb,
    required this.width,
    this.alpha = 1,
  }) : kind = 'ink',
       rect = const [],
       normalized = true;

  const PdfAnnotSpec.highlight({
    required this.rect,
    required this.rgb,
    required this.alpha,
    this.page = 0,
  }) : kind = 'highlight',
       points = const [],
       width = 0,
       normalized = false;

  final String kind;
  final List<num> rect; // links, unten, rechts, oben (PDF-Koordinaten)
  final List<(num, num)> points;
  final List<num> rgb;
  final num width;
  final num alpha;
  final int page;
  final bool normalized;
}

/// Ergebnis: nur der angehängte Teil. Gesamtdatei = Original + [tail].
class PdfUpdate {
  PdfUpdate(this.tail, this.originalLength);
  final Uint8List tail;
  final int originalLength;

  Uint8List apply(Uint8List original) {
    final out = BytesBuilder(copy: false)
      ..add(original)
      ..add(tail);
    return out.toBytes();
  }
}

/// Zeigerkoordinaten (0..1, oben links, wie angezeigt) -> PDF-Seitenkoordinaten.
(double, double) _displayToUser(num u, num v, double x0, double y0, double w, double h, int rot) {
  switch (rot) {
    case 90:
      return (x0 + v * w, y0 + u * h);
    case 180:
      return (x0 + (1 - u) * w, y0 + v * h);
    case 270:
      return (x0 + (1 - v) * w, y0 + (1 - u) * h);
    default:
      return (x0 + u * w, y0 + (1 - v) * h);
  }
}

/// Umkehrung von [_displayToUser].
(double, double) _userToDisplay(num x, num y, double x0, double y0, double w, double h, int rot) {
  switch (rot) {
    case 90:
      return ((y - y0) / h, (x - x0) / w);
    case 180:
      return (1 - (x - x0) / w, (y - y0) / h);
    case 270:
      return (1 - (y - y0) / h, 1 - (x - x0) / w);
    default:
      return ((x - x0) / w, 1 - (y - y0) / h);
  }
}

/// Ein von Feder geschriebener Strich, wieder eingelesen (Seitenkoordinaten 0..1).
class PdfStoredStroke {
  const PdfStoredStroke({
    required this.objNum,
    required this.page,
    required this.points,
    required this.rgb,
    required this.alpha,
    required this.width,
  });
  final int objNum;
  final int page;
  final List<(double, double)> points;
  final List<double> rgb;
  final double alpha;
  final double width; // Anteil der angezeigten Seitenbreite
}

abstract class PdfAppender {
  /// Liest die von Feder geschriebenen Striche einer Seite (NM beginnt mit `feder:proto:`)
  /// und gibt die Seitendrehung zurück. Fremde Annotationen werden nicht angefasst.
  static (List<PdfStoredStroke>, int) readStrokes(
    int length,
    void Function(Uint8List dst, int off, int len) read,
    int pageIndex, {
    Uint8List? scratch,
  }) {
    try {
      final buf = scratch != null ? Uint8List.sublistView(scratch, 0, length) : Uint8List(length);
      final doc = PdfDoc(buf, (o, n) => read(buf, o, n));
      final (_, page) = doc.pageAt(pageIndex);
      final (x0, y0, w, h, rot) = doc.pageBox(page);
      final annots = doc.res(page['Annots']);
      final out = <PdfStoredStroke>[];
      if (annots is List) {
        for (final a in annots) {
          if (a is! PdfRef) continue;
          final d = doc.res(a);
          if (d is! Map<String, Object?>) continue;
          final st = doc.res(d['Subtype']);
          if (st is! PdfName || st.name != 'Ink') continue;
          final nm = doc.res(d['NM']);
          if (nm is! PdfRaw || !latin1.decode(nm.bytes).contains('feder:proto:')) continue;
          final il = doc.res(d['InkList']);
          if (il is! List || il.isEmpty) continue;
          final first = doc.res(il.first);
          if (first is! List || first.length < 2) continue;
          final nums = [for (final e in first) _dbl(doc.res(e))];
          final pts = <(double, double)>[];
          for (var i = 0; i + 1 < nums.length; i += 2) {
            pts.add(_userToDisplay(nums[i], nums[i + 1], x0, y0, w, h, rot));
          }
          final c = doc.res(d['C']);
          final rgb = c is List && c.length >= 3 ? [for (final e in c.take(3)) _dbl(doc.res(e))] : <double>[0, 0, 0];
          final ca = doc.res(d['CA']);
          final bs = doc.res(d['BS']);
          var width = 1.0;
          if (bs is Map<String, Object?> && bs['W'] != null) width = _dbl(doc.res(bs['W']));
          out.add(
            PdfStoredStroke(
              objNum: a.n,
              page: pageIndex,
              points: pts,
              rgb: rgb,
              alpha: ca == null ? 1 : _dbl(ca),
              width: width / (rot % 180 == 0 ? w : h),
            ),
          );
        }
      }
      return (out, rot);
    } on PdfAppendError {
      rethrow;
    } on Object catch (e) {
      throw PdfAppendError('unerwartet: $e');
    }
  }

  static Uint8List _streamObj(Map<String, Object?> d, Uint8List content) {
    final dd = Map<String, Object?>.of(d)..['Length'] = content.length;
    final out = BytesBuilder()
      ..add(_serBytes(dd))
      ..add(latin1.encode('\nstream\n'))
      ..add(content)
      ..add(latin1.encode('\nendstream'));
    return out.toBytes();
  }

  static Uint8List _nm(String s) => Uint8List.fromList(latin1.encode('($s)'));

  /// Baut die Update-Revision. Wirft [PdfAppendError], wenn die Datei nicht
  /// sicher angehängt werden kann (Original bleibt dann unberührt).
  static PdfUpdate build(
    Uint8List data,
    List<PdfAnnotSpec> specs, {
    Map<int, Set<int>>? remove,
    Map<int, int>? rotate,
  }) {
    try {
      return _build(data, specs, null, null, remove: remove, rotate: rotate);
    } on PdfAppendError {
      rethrow;
    } on Object catch (e) {
      // Jeder unerwartete Lesefehler gilt als "Datei nicht sicher anhängbar".
      throw PdfAppendError('unerwartet: $e');
    }
  }

  /// Wie [build], liest aber nur die benötigten Bereiche der Datei über
  /// [read] (z. B. pread auf einem Dateideskriptor). Für große Dateien.
  /// [specsFor] bekommt Breite und Höhe von Seite 1 (pt).
  static PdfUpdate buildSparse(
    int length,
    void Function(Uint8List dst, int off, int len) read,
    List<PdfAnnotSpec> Function(double w, double h) specsFor, {
    Uint8List? scratch,
    Map<int, Set<int>>? remove,
    Map<int, int>? rotate,
  }) {
    try {
      final buf = scratch != null ? Uint8List.sublistView(scratch, 0, length) : Uint8List(length);
      return _build(buf, const [], (o, n) => read(buf, o, n), specsFor, remove: remove, rotate: rotate);
    } on PdfAppendError {
      rethrow;
    } on Object catch (e) {
      throw PdfAppendError('unerwartet: $e');
    }
  }

  /// Indizes (ab 0) aller Seiten mit Anmerkungen. Links, Formularfelder und
  /// Popups zählen nicht. Liest nur die nötigen Dateibereiche.
  static List<int> annotatedPages(
    int length,
    void Function(Uint8List dst, int off, int len) read,
  ) {
    final buf = Uint8List(length);
    final doc = PdfDoc(buf, (o, n) => read(buf, o, n));
    final out = <int>[];
    var idx = 0;
    for (final page in doc.allPages()) {
      final a = doc.res(page['Annots']);
      if (a is List) {
        for (final r in a) {
          final an = doc.res(r);
          if (an is! Map<String, Object?>) continue;
          final st = doc.res(an['Subtype']);
          final name = st is PdfName ? st.name : '';
          if (name == 'Link' || name == 'Widget' || name == 'Popup' || name == 'Screen') continue;
          out.add(idx);
          break;
        }
      }
      idx++;
    }
    return out;
  }

  /// Zählt die Annotationen auf Seite 1 mit dem eigenen Parser (ohne PDFium).
  static int countPage1Annots(
    int length,
    void Function(Uint8List dst, int off, int len) read, {
    Uint8List? scratch,
  }) {
    final buf = scratch != null ? Uint8List.sublistView(scratch, 0, length) : Uint8List(length);
    final doc = PdfDoc(buf, (o, n) => read(buf, o, n));
    final (_, page) = doc.page1();
    final a = doc.res(page['Annots']);
    return a is List ? a.length : 0;
  }

  static PdfUpdate _build(
    Uint8List data,
    List<PdfAnnotSpec> specs0,
    void Function(int off, int len)? load,
    List<PdfAnnotSpec> Function(double w, double h)? specsFor, {
    Map<int, Set<int>>? remove,
    Map<int, int>? rotate,
  }) {
    final doc = PdfDoc(data, load);
    final size = _num(doc.trailer!['Size']);
    final List<PdfAnnotSpec> specs;
    if (specsFor != null) {
      final (_, p0) = doc.page1();
      final (pw, ph) = doc.pageSize(p0);
      specs = specsFor(pw, ph);
    } else {
      specs = specs0;
    }
    var nxt = size;
    final objs = <int, Uint8List>{};
    final gens = <int, int>{};
    final pages = <int, (PdfRef, Map<String, Object?>, (double, double, double, double, int))>{};
    (PdfRef, Map<String, Object?>, (double, double, double, double, int)) ensurePage(int index, bool needBox) {
      var pg = pages[index];
      if (pg == null) {
        final (r, pm) = doc.pageAt(index);
        if (r is! PdfRef) throw PdfAppendError('Seitenverweis');
        pg = (r, pm, needBox ? doc.pageBox(pm) : (0.0, 0.0, 0.0, 0.0, 0));
        pages[index] = pg;
      } else if (needBox && pg.$3.$3 == 0) {
        pg = (pg.$1, pg.$2, doc.pageBox(pg.$2));
        pages[index] = pg;
      }
      return pg;
    }

    final newRefsByPage = <int, List<Object?>>{};
    for (final sp0 in specs) {
      final pg = ensurePage(sp0.page, sp0.normalized);
      final pref = pg.$1;
      final (bx, by, bw, bh, brot) = pg.$3;
      // Seitenkoordinaten (0..1, oben links, wie angezeigt) in PDF-Koordinaten umrechnen.
      var sp = sp0;
      if (sp0.normalized) {
        final pts = [for (final q in sp0.points) _displayToUser(q.$1, q.$2, bx, by, bw, bh, brot)];
        if (pts.isEmpty) continue;
        final w = sp0.width * (brot % 180 == 0 ? bw : bh);
        var minX = pts.first.$1, maxX = minX, minY = pts.first.$2, maxY = minY;
        for (final q in pts) {
          if (q.$1 < minX) minX = q.$1;
          if (q.$1 > maxX) maxX = q.$1;
          if (q.$2 < minY) minY = q.$2;
          if (q.$2 > maxY) maxY = q.$2;
        }
        final pad = w / 2 + 1;
        sp = PdfAnnotSpec.ink(
          rect: [minX - pad, minY - pad, maxX + pad, maxY + pad],
          points: pts,
          rgb: sp0.rgb,
          width: w,
          alpha: sp0.alpha,
          page: sp0.page,
        );
      }
      final apN = nxt;
      final anN = nxt + 1;
      nxt += 2;
      final nm = 'feder:proto:$anN';
      final Map<String, Object?> annot;
      final Map<String, Object?> apd;
      final String apc;
      if (sp.kind == 'ink') {
        final soft = sp.alpha < 1;
        apd = {
          'Type': const PdfName('XObject'),
          'Subtype': const PdfName('Form'),
          'BBox': List<Object?>.of(sp.rect),
          'Resources': soft
              ? {
                  'ExtGState': {
                    'GS': {
                      'Type': const PdfName('ExtGState'),
                      'CA': sp.alpha,
                      'ca': sp.alpha,
                      'AIS': false,
                      'BM': const PdfName('Multiply'),
                    },
                  },
                }
              : <String, Object?>{},
        };
        final buf = StringBuffer(soft ? '/GS gs\n' : '');
        buf.write('${_fnum(sp.rgb[0])} ${_fnum(sp.rgb[1])} ${_fnum(sp.rgb[2])} RG ${_fnum(sp.width)} w 1 J 1 j\n');
        buf.write('${_fnum(sp.points[0].$1)} ${_fnum(sp.points[0].$2)} m\n');
        if (sp.points.length == 1) {
          // Einzelner Punkt: winzige Linie, damit die runde Kappe einen Punkt zeichnet.
          buf.write('${_fnum(sp.points[0].$1 + 0.01)} ${_fnum(sp.points[0].$2)} l\n');
        }
        for (final p in sp.points.skip(1)) {
          buf.write('${_fnum(p.$1)} ${_fnum(p.$2)} l\n');
        }
        buf.write('S\n');
        apc = buf.toString();
        annot = {
          'Type': const PdfName('Annot'),
          'Subtype': const PdfName('Ink'),
          'Rect': List<Object?>.of(sp.rect),
          'F': 4,
          'C': List<Object?>.of(sp.rgb),
          'CA': sp.alpha,
          'BS': {'W': sp.width},
          'NM': PdfRaw(_nm(nm)),
          'InkList': [
            [for (final p in sp.points) ...[p.$1, p.$2]],
          ],
          'AP': {'N': PdfRef(apN, 0)},
        };
      } else {
        final l = sp.rect[0], b = sp.rect[1], r = sp.rect[2], t = sp.rect[3];
        apd = {
          'Type': const PdfName('XObject'),
          'Subtype': const PdfName('Form'),
          'BBox': List<Object?>.of(sp.rect),
          'Resources': {
            'ExtGState': {
              'GS': {
                'Type': const PdfName('ExtGState'),
                'ca': sp.alpha,
                'AIS': false,
                'BM': const PdfName('Multiply'),
              },
            },
          },
        };
        apc =
            '/GS gs ${_fnum(sp.rgb[0])} ${_fnum(sp.rgb[1])} ${_fnum(sp.rgb[2])} rg '
            '${_fnum(l)} ${_fnum(b)} ${_fnum(r - l)} ${_fnum(t - b)} re f\n';
        annot = {
          'Type': const PdfName('Annot'),
          'Subtype': const PdfName('Highlight'),
          'Rect': List<Object?>.of(sp.rect),
          'F': 4,
          'C': List<Object?>.of(sp.rgb),
          'CA': sp.alpha,
          'NM': PdfRaw(_nm(nm)),
          'QuadPoints': [l, t, r, t, l, b, r, b],
          'AP': {'N': PdfRef(apN, 0)},
        };
      }
      annot['P'] = pref;
      objs[apN] = _streamObj(apd, Uint8List.fromList(latin1.encode(apc)));
      objs[anN] = _serBytes(annot);
      (newRefsByPage[sp0.page] ??= []).add(PdfRef(anN, 0));
    }
    final touched = <int>{...newRefsByPage.keys, ...?remove?.keys, ...?rotate?.keys};
    for (final index in touched) {
      final (pref, page, _) = ensurePage(index, false);
      final newRefs = newRefsByPage[index] ?? const <Object?>[];
      final drop = remove?[index] ?? const <int>{};
      final newRot = rotate?[index];
      gens[pref.n] = pref.g;
      final old = page['Annots'];
      var pageDict = page;
      var pageChanged = false;
      if (newRot != null) {
        pageDict = Map<String, Object?>.of(pageDict)..['Rotate'] = ((newRot % 360) + 360) % 360;
        pageChanged = true;
      }
      List<Object?> merge(List<Object?> arr) => [
        for (final x in arr)
          if (!(x is PdfRef && drop.contains(x.n))) x,
        ...newRefs,
      ];
      if (newRefs.isNotEmpty || drop.isNotEmpty) {
        if (old is PdfRef) {
          final arr = doc.get(old.n);
          if (arr is! List) throw PdfAppendError('Annots');
          objs[old.n] = _serBytes(merge(List<Object?>.of(arr)));
          gens[old.n] = old.g;
        } else {
          pageDict = Map<String, Object?>.of(pageDict)..['Annots'] = merge([if (old is List) ...old]);
          pageChanged = true;
        }
      }
      if (pageChanged) objs[pref.n] = _serBytes(pageDict);
    }
    if (objs.isEmpty) throw PdfAppendError('nichts zu speichern');

    return _emit(doc, data, objs, gens, nxt);
  }

  /// Hängt die Objekte [objs] samt Xref (Tabelle oder Stream wie im Original) an.
  static PdfUpdate _emit(PdfDoc doc, Uint8List data, Map<int, Uint8List> objs, Map<int, int> gens, int nxt) {
    final out = BytesBuilder();
    final base = data.length;
    if (data.isEmpty || data.last != 10) out.addByte(10);
    final offs = <int, int>{};
    for (final n in (objs.keys.toList()..sort())) {
      offs[n] = base + out.length;
      out
        ..add(latin1.encode('$n ${gens[n] ?? 0} obj\n'))
        ..add(objs[n]!)
        ..add(latin1.encode('\nendobj\n'));
    }
    final tr = <String, Object?>{'Root': doc.trailer!['Root']};
    for (final k in const ['Info', 'ID']) {
      if (doc.trailer!.containsKey(k)) tr[k] = doc.trailer![k];
    }
    final xpos = base + out.length;
    final nums = offs.keys.toList()..sort();
    if (doc.firstXrefIsStream) {
      final xn = nxt;
      nxt += 1;
      offs[xn] = xpos;
      final nums2 = offs.keys.toList()..sort();
      final rows = BytesBuilder();
      final idx = <Object?>[];
      var i = 0;
      while (i < nums2.length) {
        var j = i;
        while (j + 1 < nums2.length && nums2[j + 1] == nums2[j] + 1) {
          j++;
        }
        idx
          ..add(nums2[i])
          ..add(j - i + 1);
        i = j + 1;
      }
      for (final n in nums2) {
        final o = offs[n]!;
        final g = gens[n] ?? 0;
        rows.add([1, (o >> 24) & 255, (o >> 16) & 255, (o >> 8) & 255, o & 255, (g >> 8) & 255, g & 255]);
      }
      final d = Map<String, Object?>.of(tr)
        ..['Type'] = const PdfName('XRef')
        ..['Size'] = nxt
        ..['W'] = [1, 4, 2]
        ..['Index'] = idx
        ..['Prev'] = doc.lastStartxref;
      out
        ..add(latin1.encode('$xn 0 obj\n'))
        ..add(_streamObj(d, rows.toBytes()))
        ..add(latin1.encode('\nendobj\n'));
    } else {
      out.add(latin1.encode('xref\n'));
      var i = 0;
      while (i < nums.length) {
        var j = i;
        while (j + 1 < nums.length && nums[j + 1] == nums[j] + 1) {
          j++;
        }
        out.add(latin1.encode('${nums[i]} ${j - i + 1}\n'));
        for (var k = i; k <= j; k++) {
          final n = nums[k];
          out.add(
            latin1.encode(
              '${offs[n].toString().padLeft(10, '0')} ${(gens[n] ?? 0).toString().padLeft(5, '0')} n \n',
            ),
          );
        }
        i = j + 1;
      }
      final d = Map<String, Object?>.of(tr)
        ..['Size'] = nxt
        ..['Prev'] = doc.lastStartxref;
      out
        ..add(latin1.encode('trailer\n'))
        ..add(_serBytes(d))
        ..add(latin1.encode('\n'));
    }
    out.add(latin1.encode('startxref\n$xpos\n%%EOF\n'));
    return PdfUpdate(out.toBytes(), base);
  }
}

/// Eine Seite des Ergebnisses für [PdfRewriter.build].
class PdfRewriteItem {
  const PdfRewriteItem.page(this.src, this.rot) : w = 0, h = 0;
  const PdfRewriteItem.blank(this.w, this.h) : src = -1, rot = 0;

  /// Seite im Original (ab 0); -1 = leere Seite.
  final int src;

  /// Zusätzliche Viertelumdrehungen im Uhrzeigersinn.
  final int rot;
  final double w;
  final double h;
}

const Object _dead = Object();

/// Schreibt ein PDF komplett neu: nur die von den gewählten Seiten erreichbaren
/// Objekte werden übernommen, Streams byteweise unverändert. Entfernte Seiten
/// und alles, was nur an ihnen hängt, sind danach nicht mehr in der Datei.
///
/// Formularfelder (AcroForm) bleiben erhalten, soweit ihre Widgets auf
/// behaltenen Seiten liegen. Nicht übernommen werden Lesezeichen, benannte Ziele,
/// Seitenbeschriftungen und Strukturbaum. Verweise (Links) auf entfernte Seiten
/// werden entfernt. Verschlüsselte Dateien: [PdfAppendError].
abstract class PdfRewriter {
  static Uint8List build(Uint8List data, List<PdfRewriteItem> items) {
    if (items.isEmpty) throw PdfAppendError('keine Seiten');
    try {
      return _build(data, items);
    } on PdfAppendError {
      rethrow;
    } on Object catch (e) {
      throw PdfAppendError('unerwartet: $e');
    }
  }

  static Uint8List _build(Uint8List data, List<PdfRewriteItem> items) {
    final doc = PdfDoc(data);
    final k = items.length;
    // Nummern: 1 Katalog, 2 Seitenbaum, 3.. Seiten, danach übernommene Objekte.
    var next = 3 + k;
    final map = <int, int>{}; // alte Objektnummer -> neue
    final queue = <int>[];
    final keptPage = <int, int>{}; // alte Seitenobjekt-Nummer -> neue (erste Verwendung)
    final override = <int, Map<String, Object?>>{}; // geänderte Feldknoten (Kids gefiltert)
    final liveAnnots = <int>{}; // Annotationen auf behaltenen Seiten

    // Alte Seitenobjekte der behaltenen Seiten bestimmen.
    for (var i = 0; i < k; i++) {
      final it = items[i];
      if (it.src < 0) continue;
      final (ref, _) = doc.pageAt(it.src);
      if (ref is PdfRef) keptPage.putIfAbsent(ref.n, () => 3 + i);
      final an = doc.res(doc.pageAt(it.src).$2['Annots']);
      if (an is List) {
        for (final a in an) {
          if (a is PdfRef) liveAnnots.add(a.n);
        }
      }
    }

    // Feldbaum auf Felder mit Widgets auf behaltenen Seiten beschneiden.
    bool live(PdfRef r, int depth) {
      if (depth > 32) return false;
      final o = doc.get(r.n);
      if (o is! Map<String, Object?>) return false;
      final kids = doc.res(o['Kids']);
      if (kids is List) {
        final keep = <Object?>[];
        for (final c in kids) {
          if (c is PdfRef && live(c, depth + 1)) keep.add(c);
        }
        if (keep.isEmpty) return false;
        override[r.n] = Map<String, Object?>.of(o)..['Kids'] = keep;
        return true;
      }
      return liveAnnots.contains(r.n);
    }

    late Map<String, Object?> Function(Map<String, Object?>, Set<String>) convMap;

    Object? conv(Object? v) {
      if (v is PdfRef) {
        final t = doc.get(v.n);
        if (t == null) return null;
        if (t is Map<String, Object?>) {
          final ty = t['Type'];
          if (ty is PdfName && (ty.name == 'Page' || ty.name == 'Pages')) {
            final nn = keptPage[v.n];
            return nn == null ? _dead : PdfRef(nn, 0);
          }
        }
        var nn = map[v.n];
        if (nn == null) {
          nn = next++;
          map[v.n] = nn;
          queue.add(v.n);
        }
        return PdfRef(nn, 0);
      }
      if (v is Map<String, Object?>) return convMap(v, const {});
      if (v is List) {
        final out = <Object?>[];
        for (var i = 0; i < v.length; i++) {
          final c = conv(v[i]);
          if (identical(c, _dead)) {
            if (i == 0 && v.length > 1) return _dead; // Ziel-Array auf entfernte Seite
            out.add(null);
          } else {
            out.add(c);
          }
        }
        return out;
      }
      return v;
    }

    convMap = (Map<String, Object?> m, Set<String> skip) {
      final out = <String, Object?>{};
      m.forEach((key, val) {
        if (skip.contains(key)) return;
        final c = conv(val);
        if (identical(c, _dead)) return;
        out[key] = c;
      });
      return out;
    };

    // Vererbte Seiteneigenschaften sammeln.
    Object? inherited(Map<String, Object?> page, String key) {
      Object? node = page;
      for (var i = 0; i < 32; i++) {
        final d = doc.res(node);
        if (d is! Map<String, Object?>) return null;
        if (d.containsKey(key)) return d[key];
        node = d['Parent'];
        if (node == null) return null;
      }
      return null;
    }

    final pageBodies = <Uint8List>[];
    for (var i = 0; i < k; i++) {
      final it = items[i];
      Map<String, Object?> d;
      if (it.src < 0) {
        d = <String, Object?>{
          'Type': const PdfName('Page'),
          'MediaBox': [0, 0, PdfNum(_fnum(it.w)), PdfNum(_fnum(it.h))],
          'Resources': <String, Object?>{},
        };
        final r = (it.rot % 4) * 90;
        if (r != 0) d['Rotate'] = r;
      } else {
        final (_, src) = doc.pageAt(it.src);
        d = convMap(src, const {'Parent'});
        for (final key in const ['Resources', 'MediaBox', 'CropBox', 'Rotate']) {
          if (!d.containsKey(key)) {
            final iv = inherited(src, key);
            if (iv != null) {
              final c = conv(iv);
              if (!identical(c, _dead)) d[key] = c;
            }
          }
        }
        d['Type'] = const PdfName('Page');
        if (it.rot % 4 != 0) {
          final cur = d['Rotate'];
          final base = cur == null ? 0 : _num(doc.res(cur));
          d['Rotate'] = (((base ~/ 90) + it.rot) % 4) * 90;
        }
      }
      d['Parent'] = const PdfRef(2, 0);
      pageBodies.add(_serBytes(d));
    }

    // Katalog (nur unkritische Einträge).
    final srcRoot = doc.res(doc.trailer!['Root']);
    if (srcRoot is! Map<String, Object?>) throw PdfAppendError('Root');
    final cat = <String, Object?>{'Type': const PdfName('Catalog'), 'Pages': const PdfRef(2, 0)};
    for (final key in const ['Lang', 'ViewerPreferences', 'PageLayout', 'PageMode', 'Metadata', 'OCProperties']) {
      if (srcRoot.containsKey(key)) {
        final c = conv(srcRoot[key]);
        if (!identical(c, _dead) && c != null) cat[key] = c;
      }
    }
    final acro = doc.res(srcRoot['AcroForm']);
    final fieldsSrc = acro is Map<String, Object?> ? doc.res(acro['Fields']) : null;
    if (acro is Map<String, Object?> && fieldsSrc is List) {
      final keep = <Object?>[];
      for (final f in fieldsSrc) {
        if (f is PdfRef && live(f, 0)) keep.add(f);
      }
      if (keep.isNotEmpty) {
        final ad = convMap(acro, const {'Fields', 'CO', 'XFA'});
        ad['Fields'] = conv(keep);
        cat['AcroForm'] = ad;
      }
    }
    final tr = <String, Object?>{'Root': const PdfRef(1, 0)};
    if (doc.trailer!.containsKey('Info')) {
      final c = conv(doc.trailer!['Info']);
      if (c is PdfRef) tr['Info'] = c;
    }
    if (doc.trailer!.containsKey('ID')) {
      final c = conv(doc.trailer!['ID']);
      if (c is List) tr['ID'] = c;
    }

    // Übernommene Objekte abarbeiten.
    final bodies = <int, Uint8List>{};
    var qi = 0;
    while (qi < queue.length) {
      final old = queue[qi++];
      final nn = map[old]!;
      final o = override[old] ?? doc.get(old);
      if (o is PdfStream) {
        final ty = o.dict['Type'];
        if (ty is PdfName && (ty.name == 'ObjStm' || ty.name == 'XRef')) {
          bodies[nn] = _serBytes(null);
          continue;
        }
        final dd = convMap(o.dict, const {'Length'});
        dd['Length'] = o.raw.length;
        bodies[nn] = (BytesBuilder()
              ..add(_serBytes(dd))
              ..add(latin1.encode('\nstream\n'))
              ..add(o.raw)
              ..add(latin1.encode('\nendstream')))
            .toBytes();
      } else {
        final c = conv(o);
        bodies[nn] = _serBytes(identical(c, _dead) ? null : c);
      }
    }
    bodies[1] = _serBytes(cat);
    bodies[2] = _serBytes(<String, Object?>{
      'Type': const PdfName('Pages'),
      'Kids': [for (var i = 0; i < k; i++) PdfRef(3 + i, 0)],
      'Count': k,
    });
    for (var i = 0; i < k; i++) {
      bodies[3 + i] = pageBodies[i];
    }

    final out = BytesBuilder()..add(latin1.encode('%PDF-1.7\n'))..add([0x25, 0xe2, 0xe3, 0xcf, 0xd3, 0x0a]);
    final offs = List<int>.filled(next, 0);
    for (var n = 1; n < next; n++) {
      offs[n] = out.length;
      out
        ..add(latin1.encode('$n 0 obj\n'))
        ..add(bodies[n] ?? _serBytes(null))
        ..add(latin1.encode('\nendobj\n'));
    }
    final xpos = out.length;
    final xr = StringBuffer('xref\n0 $next\n0000000000 65535 f \n');
    for (var n = 1; n < next; n++) {
      xr.write('${offs[n].toString().padLeft(10, '0')} 00000 n \n');
    }
    out.add(latin1.encode(xr.toString()));
    final t = Map<String, Object?>.of(tr)..['Size'] = next;
    out
      ..add(latin1.encode('trailer\n'))
      ..add(_serBytes(t))
      ..add(latin1.encode('\nstartxref\n$xpos\n%%EOF\n'));
    return out.toBytes();
  }
}

// ==================================================================== Formulare

/// Ein ausfüllbares Formularfeld (AcroForm) auf einer Seite, in Anzeigekoordinaten 0..1
/// (links/oben, wie die Striche). Nur Werte, die sich einfach ausfüllen lassen.
class PdfFormField {
  const PdfFormField({
    required this.page,
    required this.widgetObj,
    required this.fieldObj,
    required this.kind,
    required this.name,
    required this.l,
    required this.t,
    required this.w,
    required this.h,
    required this.value,
    required this.fontSize,
    required this.align,
    required this.maxLen,
    required this.multiline,
    required this.readOnly,
    required this.password,
    required this.options,
    required this.optionValues,
    required this.onState,
    required this.pageWidthPt,
  });

  final int page;
  final int widgetObj;
  final int fieldObj;

  /// `text`, `check`, `radio`, `combo` oder `list`.
  final String kind;
  final String name;
  final double l, t, w, h;

  /// Text: Inhalt. Ankreuzfeld/Auswahlknopf: Name des gewählten Zustands (`Off` = aus).
  final String value;
  final double fontSize; // pt; 0 = automatisch
  final int align; // 0 links, 1 mitte, 2 rechts
  final int maxLen;
  final bool multiline;
  final bool readOnly;
  final bool password;
  final List<String> options;
  final List<String> optionValues;

  /// Zustandsname für „an“ (Ankreuzfeld/Auswahlknopf).
  final String onState;

  /// Seitenbreite in pt (Anzeige), zum Umrechnen der Schriftgröße.
  final double pageWidthPt;

  bool get isOn => kind == 'check' || kind == 'radio' ? value == onState : false;
}

/// Eine Änderung eines Feldes.
class PdfFormChange {
  const PdfFormChange(this.widgetObj, this.fieldObj, this.kind, {this.text = '', this.on = false, this.onState = 'Yes'});
  final int widgetObj;
  final int fieldObj;
  final String kind;
  final String text;
  final bool on;
  final String onState;
}

String? _pdfString(Object? v) {
  if (v is PdfName) return v.name;
  if (v is! PdfRaw) return null;
  final b = v.bytes;
  if (b.isEmpty) return '';
  Uint8List data;
  if (b[0] == 0x3c) {
    final hex = latin1.decode(b).replaceAll(RegExp(r'[<>\s]'), '');
    final h = hex.length.isOdd ? '${hex}0' : hex;
    data = Uint8List.fromList([for (var i = 0; i < h.length; i += 2) int.parse(h.substring(i, i + 2), radix: 16)]);
  } else {
    final out = <int>[];
    for (var i = 1; i < b.length - 1; i++) {
      final c = b[i];
      if (c != 0x5c) {
        out.add(c);
        continue;
      }
      i++;
      if (i >= b.length - 1) break;
      final e = b[i];
      switch (e) {
        case 0x6e:
          out.add(10);
        case 0x72:
          out.add(13);
        case 0x74:
          out.add(9);
        case 0x62:
          out.add(8);
        case 0x66:
          out.add(12);
        case 0x0d:
          if (i + 1 < b.length - 1 && b[i + 1] == 0x0a) i++;
        case 0x0a:
          break;
        default:
          if (e >= 0x30 && e <= 0x37) {
            var o = e - 0x30;
            var k = 0;
            while (k < 2 && i + 1 < b.length - 1 && b[i + 1] >= 0x30 && b[i + 1] <= 0x37) {
              o = o * 8 + (b[++i] - 0x30);
              k++;
            }
            out.add(o & 255);
          } else {
            out.add(e);
          }
      }
    }
    data = Uint8List.fromList(out);
  }
  if (data.length >= 2 && data[0] == 0xfe && data[1] == 0xff) {
    final units = <int>[for (var i = 2; i + 1 < data.length; i += 2) (data[i] << 8) | data[i + 1]];
    return String.fromCharCodes(units);
  }
  return latin1.decode(data, allowInvalid: true);
}

/// PDF-Textstring: Latin-1 wenn möglich, sonst UTF-16BE mit BOM.
PdfRaw _pdfStringOut(String s) {
  if (s.codeUnits.every((c) => c < 256)) {
    final b = BytesBuilder()..addByte(0x28);
    for (final c in s.codeUnits) {
      if (c == 0x28 || c == 0x29 || c == 0x5c) b.addByte(0x5c);
      b.addByte(c);
    }
    b.addByte(0x29);
    return PdfRaw(b.toBytes());
  }
  final hex = StringBuffer('<FEFF');
  for (final u in s.codeUnits) {
    hex.write(u.toRadixString(16).padLeft(4, '0').toUpperCase());
  }
  hex.write('>');
  return PdfRaw(Uint8List.fromList(latin1.encode(hex.toString())));
}

abstract class PdfFormReader {
  /// Liest alle ausfüllbaren Felder aller Seiten (ein Durchlauf). Leere Liste, wenn das PDF
  /// kein AcroForm hat. Signaturen, Knöpfe und versteckte Felder werden übersprungen.
  static List<PdfFormField> readAll(int length, void Function(Uint8List dst, int off, int len) read) {
    final buf = Uint8List(length);
    final doc = PdfDoc(buf, (o, n) => read(buf, o, n));
    final root = doc.res(doc.trailer!['Root']);
    if (root is! Map<String, Object?>) return const [];
    final acro = doc.res(root['AcroForm']);
    if (acro is! Map<String, Object?>) return const [];
    final fl = doc.res(acro['Fields']);
    if (fl is! List || fl.isEmpty) return const [];
    final out = <PdfFormField>[];
    final pages = doc.allPages();
    for (var pi = 0; pi < pages.length; pi++) {
      final an = doc.res(pages[pi]['Annots']);
      if (an is! List) continue;
      PdfFormField? mk;
      for (final r in an) {
        if (r is! PdfRef) continue;
        final wd = doc.res(r);
        if (wd is! Map<String, Object?>) continue;
        final st = doc.res(wd['Subtype']);
        if (st is! PdfName || st.name != 'Widget') continue;
        try {
          mk = _field(doc, pi, pages[pi], r, wd);
        } on PdfAppendError {
          mk = null;
        }
        if (mk != null) out.add(mk);
      }
    }
    return out;
  }

  static PdfFormField? _field(PdfDoc doc, int pi, Map<String, Object?> page, PdfRef wref, Map<String, Object?> wd) {
    final flags = wd['F'] == null ? 0 : _num(doc.res(wd['F']));
    if (flags & 2 != 0 || flags & 32 != 0) return null; // versteckt / nicht sichtbar
    // Kette Widget -> Eltern
    final chain = <(int, Map<String, Object?>)>[(wref.n, wd)];
    var cur = wd;
    for (var i = 0; i < 16; i++) {
      final p = cur['Parent'];
      if (p is! PdfRef) break;
      final pd = doc.res(p);
      if (pd is! Map<String, Object?>) break;
      chain.add((p.n, pd));
      cur = pd;
    }
    Object? inh(String key) {
      for (final c in chain) {
        if (c.$2.containsKey(key)) return doc.res(c.$2[key]);
      }
      return null;
    }

    final ftObj = inh('FT');
    if (ftObj is! PdfName) return null;
    final ft = ftObj.name;
    final ff = inh('Ff') == null ? 0 : _num(inh('Ff'));
    var fieldObj = wref.n;
    for (final c in chain) {
      if (c.$2.containsKey('FT')) {
        fieldObj = c.$1;
        break;
      }
    }
    final nameParts = <String>[];
    for (final c in chain.reversed) {
      final t = _pdfString(doc.res(c.$2['T']));
      if (t != null && t.isNotEmpty) nameParts.add(t);
    }
    final rectO = doc.res(wd['Rect']);
    if (rectO is! List || rectO.length != 4) return null;
    final rv = [for (final e in rectO) _dbl(doc.res(e))];
    final (x0, y0, bw, bh, rot) = doc.pageBox(page);
    final a = _userToDisplay(rv[0], rv[1], x0, y0, bw, bh, rot);
    final b = _userToDisplay(rv[2], rv[3], x0, y0, bw, bh, rot);
    final l = a.$1 < b.$1 ? a.$1 : b.$1;
    final t = a.$2 < b.$2 ? a.$2 : b.$2;
    final w = (a.$1 - b.$1).abs();
    final h = (a.$2 - b.$2).abs();
    if (w <= 0 || h <= 0) return null;
    final dispW = rot % 180 == 0 ? bw : bh;

    var kind = '';
    var value = '';
    var onState = 'Yes';
    final opts = <String>[];
    final optVals = <String>[];
    switch (ft) {
      case 'Tx':
        kind = 'text';
        value = _pdfString(inh('V')) ?? '';
      case 'Btn':
        if (ff & 65536 != 0) return null; // Schaltfläche
        kind = ff & 32768 != 0 ? 'radio' : 'check';
        final ap = doc.res(doc.res(wd['AP']) is Map<String, Object?> ? (doc.res(wd['AP']) as Map<String, Object?>)['N'] : null);
        if (ap is Map<String, Object?>) {
          for (final k in ap.keys) {
            if (k != 'Off') {
              onState = k;
              break;
            }
          }
        }
        final asO = doc.res(wd['AS']);
        value = asO is PdfName ? asO.name : 'Off';
        if (kind == 'check') {
          final v = inh('V');
          if (asO == null && v is PdfName) value = v.name;
        }
      case 'Ch':
        kind = ff & 131072 != 0 ? 'combo' : 'list';
        value = _pdfString(inh('V')) ?? '';
        final op = inh('Opt');
        if (op is List) {
          for (final o in op) {
            final oo = doc.res(o);
            if (oo is List && oo.length >= 2) {
              optVals.add(_pdfString(doc.res(oo[0])) ?? '');
              opts.add(_pdfString(doc.res(oo[1])) ?? '');
            } else {
              final s = _pdfString(oo) ?? '';
              optVals.add(s);
              opts.add(s);
            }
          }
        }
      default:
        return null;
    }
    var fs = 0.0;
    final da = inh('DA');
    final daS = _pdfString(da);
    if (daS != null) {
      final m = RegExp(r'([\d.]+)\s+Tf').firstMatch(daS);
      if (m != null) fs = double.tryParse(m.group(1)!) ?? 0;
    }
    return PdfFormField(
      page: pi,
      widgetObj: wref.n,
      fieldObj: fieldObj,
      kind: kind,
      name: nameParts.join('.'),
      l: l,
      t: t,
      w: w,
      h: h,
      value: value,
      fontSize: fs,
      align: inh('Q') == null ? 0 : _num(inh('Q')),
      maxLen: inh('MaxLen') == null ? 0 : _num(inh('MaxLen')),
      multiline: ff & 4096 != 0,
      readOnly: ff & 1 != 0,
      password: ff & 8192 != 0,
      options: opts,
      optionValues: optVals,
      onState: onState,
      pageWidthPt: dispW,
    );
  }
}

/// Breiten der Helvetica (WinAnsi) in 1/1000 em für Zeichen 32..126.
const _helvW = [
  278, 278, 355, 556, 556, 889, 667, 191, 333, 333, 389, 584, 278, 333, 278, 278, //  !"#$%&'()*+,-./
  556, 556, 556, 556, 556, 556, 556, 556, 556, 556, 278, 278, 584, 584, 584, 556, // 0-9:;<=>?
  1015, 667, 667, 722, 722, 667, 611, 778, 722, 278, 500, 667, 556, 833, 722, 778, // @A-O
  667, 778, 722, 667, 611, 722, 667, 944, 667, 667, 611, 278, 278, 278, 469, 556, // P-Z[\]^_
  333, 556, 556, 500, 556, 556, 278, 556, 556, 222, 222, 500, 222, 833, 556, 556, // `a-o
  556, 556, 333, 500, 278, 556, 500, 722, 500, 500, 500, 334, 260, 334, 584, // p-z{|}~
];

double _tw(String s, double fs) {
  var w = 0;
  for (final c in s.codeUnits) {
    if (c >= 32 && c <= 126) {
      w += _helvW[c - 32];
    } else if (c >= 0xc0 && c <= 0xff) {
      w += c >= 0xe0 ? 556 : 667;
    } else {
      w += 556;
    }
  }
  return w * fs / 1000;
}

/// Zeichen für den Inhaltsstrom (WinAnsi); nicht darstellbare Zeichen werden zu „?“.
String _winAnsiEsc(String s) {
  final b = StringBuffer();
  for (final c in s.codeUnits) {
    int o;
    if (c < 256) {
      o = c;
    } else if (c == 0x20ac) {
      o = 0x80;
    } else {
      o = 0x3f;
    }
    if (o == 0x28 || o == 0x29 || o == 0x5c) {
      b.write('\\${String.fromCharCode(o)}');
    } else if (o < 32 || o > 126) {
      b.write('\\${o.toRadixString(8).padLeft(3, '0')}');
    } else {
      b.writeCharCode(o);
    }
  }
  return b.toString();
}

List<String> _wrap(String text, double fs, double maxW) {
  final lines = <String>[];
  for (final para in text.split('\n')) {
    var cur = '';
    for (final word in para.split(' ')) {
      final test = cur.isEmpty ? word : '$cur $word';
      if (cur.isNotEmpty && _tw(test, fs) > maxW) {
        lines.add(cur);
        cur = word;
      } else {
        cur = test;
      }
    }
    lines.add(cur);
  }
  return lines;
}

String _colorOp(Object? arr, bool stroke) {
  if (arr is! List) return '';
  final v = [for (final e in arr) _dbl(e)];
  switch (v.length) {
    case 1:
      return '${_fnum(v[0])} ${stroke ? 'G' : 'g'} ';
    case 3:
      return '${_fnum(v[0])} ${_fnum(v[1])} ${_fnum(v[2])} ${stroke ? 'RG' : 'rg'} ';
    case 4:
      return '${_fnum(v[0])} ${_fnum(v[1])} ${_fnum(v[2])} ${_fnum(v[3])} ${stroke ? 'K' : 'k'} ';
  }
  return '';
}

abstract class PdfFormWriter {
  /// Baut die Update-Revision für [changes]. Liest nur die nötigen Dateibereiche.
  static PdfUpdate buildSparse(
    int length,
    void Function(Uint8List dst, int off, int len) read,
    List<PdfFormChange> changes,
  ) {
    try {
      final buf = Uint8List(length);
      final doc = PdfDoc(buf, (o, n) => read(buf, o, n));
      return _build(doc, buf, changes);
    } on PdfAppendError {
      rethrow;
    } on Object catch (e) {
      throw PdfAppendError('unerwartet: $e');
    }
  }

  static PdfUpdate _build(PdfDoc doc, Uint8List data, List<PdfFormChange> changes) {
    if (changes.isEmpty) throw PdfAppendError('nichts zu speichern');
    var nxt = _num(doc.trailer!['Size']);
    final objs = <int, Uint8List>{};
    final gens = <int, int>{};
    int genOf(int n) => doc.x[n]?.kind == 'n' ? doc.x[n]!.b : 0;
    int? helv;
    int? zadb;
    int fontHelv() {
      if (helv != null) return helv!;
      helv = nxt++;
      objs[helv!] = _serBytes({
        'Type': const PdfName('Font'),
        'Subtype': const PdfName('Type1'),
        'BaseFont': const PdfName('Helvetica'),
        'Encoding': const PdfName('WinAnsiEncoding'),
      });
      return helv!;
    }

    int fontZadb() {
      if (zadb != null) return zadb!;
      zadb = nxt++;
      objs[zadb!] = _serBytes({
        'Type': const PdfName('Font'),
        'Subtype': const PdfName('Type1'),
        'BaseFont': const PdfName('ZapfDingbats'),
      });
      return zadb!;
    }

    PdfRef stream(Map<String, Object?> d, String content) {
      final n = nxt++;
      objs[n] = PdfAppender._streamObj(d, Uint8List.fromList(latin1.encode(content)));
      return PdfRef(n, 0);
    }

    Map<String, Object?> dictOf(int n) {
      final o = doc.get(n);
      if (o is! Map<String, Object?>) throw PdfAppendError('Feldobjekt $n');
      return Map<String, Object?>.of(o);
    }

    String frame(Map<String, Object?> wd, double w, double h) {
      final mk = doc.res(wd['MK']);
      final sb = StringBuffer();
      if (mk is Map<String, Object?>) {
        final bg = _colorOp(doc.res(mk['BG']), false);
        if (bg.isNotEmpty) sb.write('q $bg 0 0 ${_fnum(w)} ${_fnum(h)} re f Q\n');
        final bc = _colorOp(doc.res(mk['BC']), true);
        if (bc.isNotEmpty) {
          var bwid = 1.0;
          final bs = doc.res(wd['BS']);
          if (bs is Map<String, Object?> && bs['W'] != null) bwid = _dbl(doc.res(bs['W']));
          if (bwid > 0) {
            sb.write('q $bc ${_fnum(bwid)} w ${_fnum(bwid / 2)} ${_fnum(bwid / 2)} ${_fnum(w - bwid)} ${_fnum(h - bwid)} re S Q\n');
          }
        }
      }
      return sb.toString();
    }

    (double, double) size(Map<String, Object?> wd) {
      final r = doc.res(wd['Rect']);
      if (r is! List || r.length != 4) throw PdfAppendError('Rect');
      final v = [for (final e in r) _dbl(doc.res(e))];
      return ((v[2] - v[0]).abs(), (v[3] - v[1]).abs());
    }

    PdfRef textAp(Map<String, Object?> wd, String text, {required bool multiline, required bool password, required int q, required double fs0}) {
      final (w, h) = size(wd);
      var fs = fs0;
      final shown = password ? '*' * text.length : text;
      List<String> lines;
      if (multiline) {
        if (fs <= 0) fs = 12;
        lines = _wrap(shown, fs, w - 4);
      } else {
        if (fs <= 0) {
          fs = (h - 4).clamp(4.0, 12.0).toDouble();
          final tw0 = _tw(shown, fs);
          if (tw0 > w - 4 && tw0 > 0) fs = (fs * (w - 4) / tw0).clamp(4.0, 12.0).toDouble();
        }
        lines = [shown.replaceAll('\n', ' ')];
      }
      final sb = StringBuffer(frame(wd, w, h));
      sb.write('/Tx BMC q 1 1 ${_fnum(w - 2)} ${_fnum(h - 2)} re W n BT /Helv ${_fnum(fs)} Tf 0 g\n');
      for (var i = 0; i < lines.length; i++) {
        final tw = _tw(lines[i], fs);
        final x = q == 1 ? (w - tw) / 2 : (q == 2 ? w - 2 - tw : 2.0);
        final y = multiline ? h - 2 - fs * (1 + 1.15 * i) + fs * 0.2 : (h - fs) / 2 + fs * 0.22;
        sb.write('1 0 0 1 ${_fnum(x)} ${_fnum(y)} Tm (${_winAnsiEsc(lines[i])}) Tj\n');
      }
      sb.write('ET Q EMC');
      return stream({
        'Type': const PdfName('XObject'),
        'Subtype': const PdfName('Form'),
        'BBox': [0, 0, PdfNum(_fnum(w)), PdfNum(_fnum(h))],
        'Resources': {
          'Font': {'Helv': PdfRef(fontHelv(), 0)},
        },
      }, sb.toString());
    }

    PdfRef checkAp(Map<String, Object?> wd, bool on) {
      final (w, h) = size(wd);
      final sb = StringBuffer(frame(wd, w, h));
      if (on) {
        final fs = (h < w ? h : w) * 0.8;
        sb.write('q BT /ZaDb ${_fnum(fs)} Tf 0 g ${_fnum((w - fs * 0.8) / 2)} ${_fnum((h - fs * 0.7) / 2)} Td (4) Tj ET Q');
      }
      return stream({
        'Type': const PdfName('XObject'),
        'Subtype': const PdfName('Form'),
        'BBox': [0, 0, PdfNum(_fnum(w)), PdfNum(_fnum(h))],
        'Resources': {
          'Font': {'ZaDb': PdfRef(fontZadb(), 0)},
        },
      }, sb.toString());
    }

    List<int> kidWidgets(Map<String, Object?> field, int fieldObj) {
      final k = doc.res(field['Kids']);
      if (k is! List) return [fieldObj];
      return [for (final x in k) if (x is PdfRef) x.n];
    }

    for (final ch in changes) {
      final field = dictOf(ch.fieldObj);
      gens[ch.fieldObj] = genOf(ch.fieldObj);
      switch (ch.kind) {
        case 'text' || 'combo' || 'list':
          field['V'] = _pdfStringOut(ch.text);
          final ff = field['Ff'] == null ? 0 : _num(doc.res(field['Ff']));
          final multiline = ff & 4096 != 0;
          final password = ff & 8192 != 0;
          var fs = 0.0;
          final dS = _pdfString(doc.res(field['DA']));
          if (dS != null) {
            final m = RegExp(r'([\d.]+)\s+Tf').firstMatch(dS);
            if (m != null) fs = double.tryParse(m.group(1)!) ?? 0;
          }
          final qv = field['Q'] == null ? 0 : _num(doc.res(field['Q']));
          final targets = kidWidgets(field, ch.fieldObj);
          for (final wn in targets) {
            if (wn == ch.fieldObj) {
              field['AP'] = {'N': textAp(field, ch.text, multiline: multiline, password: password, q: qv, fs0: fs)};
            } else {
              final wd = dictOf(wn);
              wd['AP'] = {'N': textAp(wd, ch.text, multiline: multiline, password: password, q: qv, fs0: fs)};
              objs[wn] = _serBytes(wd);
              gens[wn] = genOf(wn);
            }
          }
          objs[ch.fieldObj] = _serBytes(field);
        case 'check':
          final wd = ch.widgetObj == ch.fieldObj ? field : dictOf(ch.widgetObj);
          final onName = ch.onState;
          field['V'] = PdfName(ch.on ? onName : 'Off');
          wd['AS'] = PdfName(ch.on ? onName : 'Off');
          final ap = doc.res(wd['AP']);
          final n = ap is Map<String, Object?> ? doc.res(ap['N']) : null;
          if (n is! Map<String, Object?> || !n.containsKey(onName) || !n.containsKey('Off')) {
            wd['AP'] = {
              'N': {onName: checkAp(wd, true), 'Off': checkAp(wd, false)},
            };
          }
          if (identical(wd, field)) {
            objs[ch.fieldObj] = _serBytes(field);
          } else {
            objs[ch.fieldObj] = _serBytes(field);
            objs[ch.widgetObj] = _serBytes(wd);
            gens[ch.widgetObj] = genOf(ch.widgetObj);
          }
        case 'radio':
          field['V'] = PdfName(ch.on ? ch.onState : 'Off');
          for (final wn in kidWidgets(field, ch.fieldObj)) {
            final wd = wn == ch.fieldObj ? field : dictOf(wn);
            final ap = doc.res(wd['AP']);
            final n = ap is Map<String, Object?> ? doc.res(ap['N']) : null;
            String? my;
            if (n is Map<String, Object?>) {
              for (final k in n.keys) {
                if (k != 'Off') my = k;
              }
            }
            wd['AS'] = PdfName(ch.on && my == ch.onState ? ch.onState : 'Off');
            if (!identical(wd, field)) {
              objs[wn] = _serBytes(wd);
              gens[wn] = genOf(wn);
            }
          }
          objs[ch.fieldObj] = _serBytes(field);
        default:
          throw PdfAppendError('Feldtyp ${ch.kind}');
      }
    }
    return PdfAppender._emit(doc, data, objs, gens, nxt);
  }
}


// ================================================================== Lesezeichen

/// Ein Eintrag der PDF-Gliederung (Lesezeichen).
class PdfBookmark {
  const PdfBookmark(this.objNum, this.title, this.page, this.depth);
  final int objNum;
  final String title;

  /// Seite ab 0, -1 wenn das Ziel nicht aufgelöst werden konnte.
  final int page;
  final int depth;
}

/// Eine Änderung an der Gliederung.
class PdfBookmarkOp {
  const PdfBookmarkOp.add(this.title, this.page) : objNum = 0, remove = false;
  const PdfBookmarkOp.remove(this.objNum) : title = '', page = 0, remove = true;
  const PdfBookmarkOp.rename(this.objNum, this.title) : page = -1, remove = false;
  final int objNum;
  final String title;
  final int page;
  final bool remove;
  bool get isAdd => objNum == 0 && !remove;
}

abstract class PdfBookmarkReader {
  static List<PdfBookmark> readAll(int length, void Function(Uint8List dst, int off, int len) read) {
    final buf = Uint8List(length);
    final doc = PdfDoc(buf, (o, n) => read(buf, o, n));
    final root = doc.res(doc.trailer!['Root']);
    if (root is! Map<String, Object?>) return const [];
    final ol = doc.res(root['Outlines']);
    if (ol is! Map<String, Object?> || ol['First'] == null) return const [];
    final pageNums = doc.pageObjNums();
    final pageOf = {for (var i = 0; i < pageNums.length; i++) if (pageNums[i] != 0) pageNums[i]: i};
    final out = <PdfBookmark>[];
    final seen = <int>{};

    int destPage(Object? d, int guard) {
      final v = doc.res(d);
      if (v is List && v.isNotEmpty) {
        final f = v.first;
        if (f is PdfRef) return pageOf[f.n] ?? -1;
        final fv = doc.res(f);
        if (fv is PdfNum) {
          final i = fv.intValue;
          return i >= 0 && i < pageNums.length ? i : -1;
        }
        return -1;
      }
      if (guard > 0) {
        if (v is Map<String, Object?> && v.containsKey('D')) return destPage(v['D'], guard - 1);
        final name = _pdfString(v);
        if (name != null && v is! Map) {
          final target = _namedDest(doc, root, name);
          if (target != null) return destPage(target, guard - 1);
        }
      }
      return -1;
    }

    void walk(Object? first, int depth) {
      var cur = first;
      var count = 0;
      while (cur is PdfRef && count++ < 20000) {
        if (!seen.add(cur.n)) return;
        final d = doc.res(cur);
        if (d is! Map<String, Object?>) return;
        var page = -1;
        if (d['Dest'] != null) {
          page = destPage(d['Dest'], 3);
        } else if (d['A'] != null) {
          final a = doc.res(d['A']);
          if (a is Map<String, Object?>) page = destPage(a['D'], 3);
        }
        out.add(PdfBookmark(cur.n, _pdfString(doc.res(d['Title'])) ?? '', page, depth));
        if (d['First'] != null && depth < 8) walk(d['First'], depth + 1);
        cur = d['Next'];
      }
    }

    walk(ol['First'], 0);
    return out;
  }

  static Object? _namedDest(PdfDoc doc, Map<String, Object?> root, String name) {
    final dests = doc.res(root['Dests']);
    if (dests is Map<String, Object?> && dests.containsKey(name)) {
      final v = doc.res(dests[name]);
      return v is Map<String, Object?> ? v['D'] : v;
    }
    final names = doc.res(root['Names']);
    final tree = names is Map<String, Object?> ? doc.res(names['Dests']) : null;
    Object? look(Object? node, int depth) {
      final n = doc.res(node);
      if (n is! Map<String, Object?> || depth > 12) return null;
      final arr = doc.res(n['Names']);
      if (arr is List) {
        for (var i = 0; i + 1 < arr.length; i += 2) {
          if (_pdfString(doc.res(arr[i])) == name) {
            final v = doc.res(arr[i + 1]);
            return v is Map<String, Object?> ? v['D'] : v;
          }
        }
      }
      final kids = doc.res(n['Kids']);
      if (kids is List) {
        for (final k in kids) {
          final r = look(k, depth + 1);
          if (r != null) return r;
        }
      }
      return null;
    }

    return tree == null ? null : look(tree, 0);
  }
}

abstract class PdfBookmarkWriter {
  static PdfUpdate buildSparse(
    int length,
    void Function(Uint8List dst, int off, int len) read,
    List<PdfBookmarkOp> ops,
  ) {
    try {
      final buf = Uint8List(length);
      final doc = PdfDoc(buf, (o, n) => read(buf, o, n));
      return _build(doc, buf, ops);
    } on PdfAppendError {
      rethrow;
    } on Object catch (e) {
      throw PdfAppendError('unerwartet: $e');
    }
  }

  static PdfUpdate _build(PdfDoc doc, Uint8List data, List<PdfBookmarkOp> ops) {
    if (ops.isEmpty) throw PdfAppendError('nichts zu speichern');
    var nxt = _num(doc.trailer!['Size']);
    final mod = <int, Map<String, Object?>>{};
    Map<String, Object?> dict(int n) {
      final m = mod[n];
      if (m != null) return m;
      final o = doc.get(n);
      if (o is! Map<String, Object?>) throw PdfAppendError('Objekt $n');
      return mod[n] = Map<String, Object?>.of(o);
    }

    final rootRef = doc.trailer!['Root'];
    if (rootRef is! PdfRef) throw PdfAppendError('Root');
    PdfRef? olRef;
    {
      final cat = doc.res(rootRef);
      if (cat is! Map<String, Object?>) throw PdfAppendError('Root');
      final o = cat['Outlines'];
      if (o is PdfRef) {
        olRef = o;
      } else if (o != null) {
        throw PdfAppendError('Gliederung liegt direkt im Katalog');
      }
    }
    final pageNums = doc.pageObjNums();
    final fresh = <int, Uint8List>{};
    PdfRef ensureOutlines() {
      final cur = olRef;
      if (cur != null) return cur;
      final n = nxt++;
      final ref = PdfRef(n, 0);
      mod[n] = {'Type': const PdfName('Outlines'), 'Count': 0};
      dict(rootRef.n)['Outlines'] = ref;
      olRef = ref;
      return ref;
    }

    void bumpCount(Map<String, Object?> d, int delta) {
      final c = d['Count'] == null ? 0 : _num(doc.res(d['Count']));
      final nc = c >= 0 ? (c + delta).clamp(0, 1 << 30) : c;
      if (nc == 0 && d['Count'] == null) return;
      d['Count'] = nc;
    }

    for (final op in ops) {
      if (op.isAdd) {
        if (op.page < 0 || op.page >= pageNums.length || pageNums[op.page] == 0) throw PdfAppendError('Seite ${op.page + 1} nicht adressierbar');
        final ol = ensureOutlines();
        final od = dict(ol.n);
        final item = nxt++;
        final itemRef = PdfRef(item, 0);
        final last = od['Last'];
        final d = <String, Object?>{
          'Title': _pdfStringOut(op.title),
          'Parent': ol,
          'Dest': [PdfRef(pageNums[op.page], doc.genOf(pageNums[op.page])), const PdfName('XYZ'), null, null, null],
        };
        if (last is PdfRef) {
          d['Prev'] = last;
          dict(last.n)['Next'] = itemRef;
        } else {
          od['First'] = itemRef;
        }
        od['Last'] = itemRef;
        bumpCount(od, 1);
        if (od['Count'] == null) od['Count'] = 1;
        mod[item] = d;
      } else if (op.remove) {
        final d = dict(op.objNum);
        final parent = d['Parent'];
        if (parent is! PdfRef) throw PdfAppendError('Eintrag ohne Parent');
        final prev = d['Prev'];
        final next = d['Next'];
        final pd = dict(parent.n);
        if (prev is PdfRef) {
          final m = dict(prev.n);
          if (next is PdfRef) {
            m['Next'] = next;
          } else {
            m.remove('Next');
          }
        } else if (next is PdfRef) {
          pd['First'] = next;
        } else {
          pd.remove('First');
        }
        if (next is PdfRef) {
          final m = dict(next.n);
          if (prev is PdfRef) {
            m['Prev'] = prev;
          } else {
            m.remove('Prev');
          }
        } else if (prev is PdfRef) {
          pd['Last'] = prev;
        } else {
          pd.remove('Last');
        }
        final own = d['Count'] == null ? 0 : _num(doc.res(d['Count']));
        bumpCount(pd, -(1 + (own > 0 ? own : 0)));
      } else {
        dict(op.objNum)['Title'] = _pdfStringOut(op.title);
      }
    }
    final objs = <int, Uint8List>{...fresh};
    final gens = <int, int>{};
    mod.forEach((n, d) {
      objs[n] = _serBytes(d);
      gens[n] = doc.genOf(n);
    });
    return PdfAppender._emit(doc, data, objs, gens, nxt);
  }
}
