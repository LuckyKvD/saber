import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

/// Synchrones Bereichslesen aus einem Dateideskriptor (pread64, Android/Linux).
/// Der Deskriptor kommt aus `PdfLabNative.openFd`.
class PdfFdReader {
  PdfFdReader(this.fd);
  final int fd;

  static final int Function(int, Pointer<Uint8>, int, int) _pread = DynamicLibrary.process()
      .lookupFunction<
        IntPtr Function(Int32, Pointer<Uint8>, IntPtr, Int64),
        int Function(int, Pointer<Uint8>, int, int)
      >('pread64');

  final _loaded = <(int, int)>[];

  /// Liest [len] Byte ab [off] in [dst] (an derselben Position). Bereits
  /// gelesene Bereiche werden nicht erneut geholt.
  void read(Uint8List dst, int off, int len) {
    for (final r in _loaded) {
      if (off >= r.$1 && off + len <= r.$2) return;
    }
    const chunk = 4 << 20;
    final buf = malloc<Uint8>(chunk);
    try {
      var done = 0;
      while (done < len) {
        final want = len - done > chunk ? chunk : len - done;
        final n = _pread(fd, buf, want, off + done);
        if (n <= 0) throw StateError('pread lieferte $n bei ${off + done}');
        dst.setRange(off + done, off + done + n, buf.asTypedList(n));
        done += n;
      }
    } finally {
      malloc.free(buf);
    }
    _loaded.add((off, off + len));
  }

  /// Liest [len] Byte ab [off] direkt (ohne Zwischenspeicher), z. B. zur Prüfung nach dem Schreiben.
  Uint8List bytesAt(int off, int len) {
    final out = Uint8List(len);
    final buf = malloc<Uint8>(len == 0 ? 1 : len);
    try {
      var done = 0;
      while (done < len) {
        final n = _pread(fd, buf + done, len - done, off + done);
        if (n <= 0) throw StateError('pread lieferte $n bei ${off + done}');
        done += n;
      }
      out.setRange(0, len, buf.asTypedList(len));
    } finally {
      malloc.free(buf);
    }
    return out;
  }

  static const _block = 256 * 1024;
  static const _maxBlocks = 160; // ca. 40 MB
  final _cache = <int, Uint8List>{}; // LinkedHashMap: älteste zuerst

  Uint8List? _blockAt(int idx) {
    final hit = _cache.remove(idx);
    if (hit != null) {
      _cache[idx] = hit;
      return hit;
    }
    final buf = malloc<Uint8>(_block);
    try {
      var done = 0;
      while (done < _block) {
        final n = _pread(fd, buf + done, _block - done, idx * _block + done);
        if (n <= 0) break;
        done += n;
      }
      final data = Uint8List.fromList(buf.asTypedList(done));
      _cache[idx] = data;
      if (_cache.length > _maxBlocks) _cache.remove(_cache.keys.first);
      return data;
    } finally {
      malloc.free(buf);
    }
  }

  /// Für pdfrx `openCustom`: liest bis zu [size] Byte ab [position] an den
  /// Anfang von [buffer] und gibt die Anzahl zurück. Über Blöcke mit
  /// Zwischenspeicher, weil PDFium sehr viele kleine Lesezugriffe macht und
  /// jeder Zugriff auf der SD-Karte spürbar kostet.
  int readAt(Uint8List buffer, int position, int size) {
    var done = 0;
    while (done < size) {
      final pos = position + done;
      final idx = pos ~/ _block;
      final data = _blockAt(idx);
      final inBlock = pos - idx * _block;
      if (data == null || inBlock >= data.length) break;
      final take = (data.length - inBlock) < (size - done) ? data.length - inBlock : size - done;
      buffer.setRange(done, done + take, data, inBlock);
      done += take;
      if (data.length < _block) break;
    }
    return done;
  }
}
