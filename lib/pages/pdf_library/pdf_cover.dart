import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:saber/data/pdf_lab/pdf_fd_reader.dart';
import 'package:saber/data/pdf_lab/pdf_lab_native.dart';
import 'package:saber/data/pdf_library/pdf_library.dart';

/// Öffnet ein PDF aus der Bibliothek ohne es ganz zu laden (Bereichslesen).
class PdfOpened {
  PdfOpened(this.document, this._fd);
  final PdfDocument document;
  final int _fd;
  var _closed = false;

  static Future<PdfOpened> open(PdfBook b) async {
    final fd = await PdfLabNative.openFd(b.uri);
    try {
      final rd = PdfFdReader(fd);
      final doc = await PdfDocument.openCustom(
        read: (buffer, position, size) => rd.readAt(buffer, position, size),
        fileSize: b.size,
        sourceName: b.fileName,
      );
      return PdfOpened(doc, fd);
    } on Object {
      await PdfLabNative.closeFd(fd);
      rethrow;
    }
  }

  Future<void> dispose() async {
    if (_closed) return;
    _closed = true;
    await document.dispose();
    await PdfLabNative.closeFd(_fd);
  }
}

/// Höchstens zwei Vorschaubilder gleichzeitig laden.
class _Gate {
  static var _free = 2;
  static final _waiting = <Completer<void>>[];

  static Future<void> enter() async {
    if (_free > 0) {
      _free--;
      return;
    }
    final c = Completer<void>();
    _waiting.add(c);
    await c.future;
  }

  static void leave() {
    if (_waiting.isNotEmpty) {
      _waiting.removeAt(0).complete();
    } else {
      _free++;
    }
  }
}

/// Vorschau der ersten Seite eines Buchs.
class PdfCover extends StatefulWidget {
  const PdfCover({super.key, required this.book});

  final PdfBook book;

  @override
  State<PdfCover> createState() => _PdfCoverState();
}

class _PdfCoverState extends State<PdfCover> {
  PdfOpened? _opened;
  Object? _error;
  var _disposed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (widget.book.size <= 0) {
      setState(() => _error = 'leer');
      return;
    }
    await _Gate.enter();
    try {
      if (_disposed) return;
      final o = await PdfOpened.open(widget.book);
      if (_disposed) {
        await o.dispose();
        return;
      }
      if (mounted) setState(() => _opened = o);
    } on Object catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      _Gate.leave();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _opened?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final o = _opened;
    Widget child;
    if (o != null) {
      child = PdfPageView(document: o.document, pageNumber: 1);
    } else if (_error != null) {
      child = Center(child: Icon(Icons.picture_as_pdf, color: cs.outline, size: 40));
    } else {
      child = const Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2)));
    }
    return DecoratedBox(
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(4),
        boxShadow: const [BoxShadow(blurRadius: 6, offset: Offset(2, 3), color: Color(0x44000000))],
      ),
      child: ClipRRect(borderRadius: BorderRadius.circular(4), child: child),
    );
  }
}
