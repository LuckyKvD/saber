import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:saber/data/pdf_lab/pdf_fd_reader.dart';
import 'package:saber/data/pdf_lab/pdf_lab_native.dart';
import 'package:saber/data/pdf_library/pdf_cover_cache.dart';
import 'package:saber/data/pdf_library/pdf_library.dart';

/// Öffnet ein PDF aus der Bibliothek ohne es ganz zu laden (Bereichslesen).
class PdfOpened {
  PdfOpened(this.document, this._fd, this.how);
  final PdfDocument document;
  final int _fd;

  /// Welcher Weg genutzt wurde ("Pfad" = nativ über den Dateideskriptor, "Bereiche" = Dart-Rückruf).
  final String how;
  var _closed = false;

  static Future<PdfOpened> open(PdfBook b) async {
    final fd = await PdfLabNative.openFd(b.uri);
    try {
      // Der Weg über /proc/self/fd/<n> scheitert auf dem Gerät immer (FPDF_ERR_FILE), daher gleich Bereichslesen.
      // Weg 2: Bereichslesen per Rückruf.
      final rd = PdfFdReader(fd);
      final doc = await PdfDocument.openCustom(
        read: (buffer, position, size) => rd.readAt(buffer, position, size),
        fileSize: b.size,
        sourceName: b.fileName,
        // Nur die erste Seite sofort messen; ohne das liest PDFium bei großen Heften alle Seitenobjekte (Protokoll: 30 s und mehr).
        useProgressiveLoading: true,
      );
      return PdfOpened(doc, fd, 'Bereiche');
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

/// Vorschau der ersten Seite eines Buchs (aus dem Zwischenspeicher, sonst Platzhalter).
class PdfCover extends StatefulWidget {
  const PdfCover({super.key, required this.book});

  final PdfBook book;

  @override
  State<PdfCover> createState() => _PdfCoverState();
}

class _PdfCoverState extends State<PdfCover> {
  final cache = PdfCoverCache.instance;

  @override
  void initState() {
    super.initState();
    cache.addListener(_changed);
    cache.init().then((_) {
      if (!mounted) return;
      if (!widget.book.isEpub) cache.request(widget.book);
      setState(() {});
    });
  }

  @override
  void didUpdateWidget(PdfCover old) {
    super.didUpdateWidget(old);
    if (old.book.key != widget.book.key || old.book.modified != widget.book.modified || old.book.size != widget.book.size) {
      cache.release(old.book);
      if (!widget.book.isEpub) cache.request(widget.book);
    }
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    cache.removeListener(_changed);
    cache.release(widget.book);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final f = widget.book.isEpub ? null : cache.cached(widget.book);
    Widget inner;
    var aspect = 0.75;
    if (f != null) {
      aspect = cache.aspectOf(widget.book);
      inner = Image.file(f, fit: BoxFit.fill, gaplessPlayback: true, cacheWidth: 300);
    } else if (widget.book.isEpub) {
      inner = Center(child: Icon(Icons.menu_book_outlined, key: const Key('epub-cover'), color: cs.primary, size: 44));
    } else if (cache.hasFailed(widget.book)) {
      inner = Center(child: Icon(Icons.picture_as_pdf, color: cs.outline, size: 40));
    } else {
      inner = const Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2)));
    }
    // Ganze Seite zeigen (nichts abschneiden), unten auf dem Regalbrett stehend.
    return Align(
      alignment: Alignment.bottomCenter,
      child: AspectRatio(
        aspectRatio: aspect,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: cs.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(3),
            boxShadow: const [BoxShadow(blurRadius: 6, offset: Offset(2, 3), color: Color(0x44000000))],
          ),
          child: ClipRRect(borderRadius: BorderRadius.circular(3), child: inner),
        ),
      ),
    );
  }
}
