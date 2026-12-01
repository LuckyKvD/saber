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

  /// Für pdfrx `openCustom`: liest bis zu [size] Byte ab [position] an den
  /// Anfang von [buffer] und gibt die Anzahl zurück.
  int readAt(Uint8List buffer, int position, int size) {
    final buf = malloc<Uint8>(size);
    try {
      var done = 0;
      while (done < size) {
        final n = _pread(fd, buf + done, size - done, position + done);
        if (n <= 0) break;
        done += n;
      }
      buffer.setRange(0, done, buf.asTypedList(done));
      return done;
    } finally {
      malloc.free(buf);
    }
  }
}
