import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:saber/data/kino/kino_player_service.dart';
import 'package:saber/data/pdf_library/pdf_library.dart';
import 'package:saber/pages/pdf_library/pdf_cover.dart';

/// PDF als schwebendes Fenster („Bild-in-Bild“) über allen Seiten der App: lässt sich verschieben,
/// in der Größe ändern und auf eine kleine Blase verkleinern, während man in Mail, Notizen usw. weiterarbeitet.
abstract class PdfPip {
  static OverlayEntry? _entry;
  static final _state = ValueNotifier<_PipState?>(null);

  static bool get isOpen => _entry != null;

  /// Zeigt eine PDF aus den Bytes (z. B. Mail-Anhang) im Schwebefenster. Ein schon offenes Fenster wird ersetzt.
  static bool show(Uint8List bytes, String name) => _open(_PipState(name, bytes: bytes));

  /// Zeigt ein Buch der Lesestube im Schwebefenster, ab Seite [page] (ab 0). Das Fenster öffnet die Datei selbst.
  static bool showBook(PdfBook book, {int page = 0}) => _open(_PipState(book.title, book: book, page: page));

  static bool _open(_PipState st) {
    final overlay = kinoNavigatorKey.currentState?.overlay;
    if (overlay == null) return false;
    close();
    _state.value = st;
    _entry = OverlayEntry(builder: (_) => _PipHost(state: _state));
    overlay.insert(_entry!);
    return true;
  }

  static void close() {
    _entry?.remove();
    _entry?.dispose();
    _entry = null;
    _state.value = null;
  }
}

class _PipState {
  _PipState(this.name, {this.bytes, this.book, this.page = 0});

  final Uint8List? bytes;
  final PdfBook? book;
  final String name;
  final int page;
}

/// Eine PDF in einem Schwebefenster: Seite für Seite mit Blättern, Zoomen mit zwei Fingern.
class _PipBody extends StatefulWidget {
  const _PipBody({super.key, required this.st});

  final _PipState st;

  @override
  State<_PipBody> createState() => _PipBodyState();
}

class _PipBodyState extends State<_PipBody> {
  PdfDocument? _doc;
  PdfOpened? _opened;
  Object? _error;
  late var _page = widget.st.page;

  @override
  void initState() {
    super.initState();
    _open();
  }

  Future<void> _open() async {
    try {
      final b = widget.st.book;
      if (b != null) {
        final o = await PdfOpened.open(b);
        if (!mounted) {
          await o.dispose();
          return;
        }
        setState(() {
          _opened = o;
          _doc = o.document;
          _page = _page.clamp(0, o.document.pages.length - 1);
        });
      } else {
        final d = await PdfDocument.openData(widget.st.bytes!, sourceName: widget.st.name);
        if (!mounted) {
          await d.dispose();
          return;
        }
        setState(() => _doc = d);
      }
    } on Object catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  @override
  void dispose() {
    final o = _opened;
    if (o != null) {
      o.dispose();
    } else {
      _doc?.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final d = _doc;
    if (_error != null) return Center(child: Padding(padding: const EdgeInsets.all(12), child: Text('PDF nicht lesbar: $_error', textAlign: TextAlign.center)));
    if (d == null) return const Center(child: CircularProgressIndicator());
    final n = d.pages.length;
    return Column(
      children: [
        Expanded(
          child: InteractiveViewer(
            maxScale: 6,
            child: Center(child: PdfPageView(key: ValueKey('pip$_page'), document: d, pageNumber: _page + 1)),
          ),
        ),
        Container(
          height: 36,
          color: Theme.of(context).colorScheme.surfaceContainerHigh,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(key: const Key('pip-prev'), visualDensity: VisualDensity.compact, icon: const Icon(Icons.chevron_left), onPressed: _page > 0 ? () => setState(() => _page--) : null),
              Text('${_page + 1} / $n', key: const Key('pip-page')),
              IconButton(key: const Key('pip-next'), visualDensity: VisualDensity.compact, icon: const Icon(Icons.chevron_right), onPressed: _page < n - 1 ? () => setState(() => _page++) : null),
            ],
          ),
        ),
      ],
    );
  }
}

class _PipHost extends StatefulWidget {
  const _PipHost({required this.state});

  final ValueNotifier<_PipState?> state;

  @override
  State<_PipHost> createState() => _PipHostState();
}

class _PipHostState extends State<_PipHost> {
  Offset _pos = const Offset(24, 80);
  Size _size = const Size(340, 460);
  var _mini = false;

  static const _minSize = Size(220, 220);

  @override
  Widget build(BuildContext context) {
    final st = widget.state.value;
    if (st == null) return const SizedBox.shrink();
    final screen = MediaQuery.sizeOf(context);
    final size = Size(_size.width.clamp(_minSize.width, screen.width), _size.height.clamp(_minSize.height, screen.height));
    final extent = _mini ? const Size(64, 64) : size;
    final pos = Offset(_pos.dx.clamp(0, (screen.width - extent.width).clamp(0, double.infinity)).toDouble(), _pos.dy.clamp(0, (screen.height - extent.height).clamp(0, double.infinity)).toDouble());
    final scheme = Theme.of(context).colorScheme;
    return Positioned(
      left: pos.dx,
      top: pos.dy,
      width: extent.width,
      height: extent.height,
      child: _mini
          ? GestureDetector(
              key: const Key('pip-bubble'),
              onPanUpdate: (d) => setState(() => _pos = pos + d.delta),
              onTap: () => setState(() => _mini = false),
              child: Material(
                elevation: 8,
                shape: const CircleBorder(),
                color: scheme.primaryContainer,
                child: Icon(Icons.picture_as_pdf_outlined, color: scheme.onPrimaryContainer, size: 30),
              ),
            )
          : Material(
              key: const Key('pip-window'),
              elevation: 12,
              borderRadius: BorderRadius.circular(12),
              clipBehavior: Clip.antiAlias,
              color: scheme.surface,
              child: Stack(
                children: [
                  Column(
                    children: [
                      GestureDetector(
                        key: const Key('pip-title'),
                        behavior: HitTestBehavior.opaque,
                        onPanUpdate: (d) => setState(() => _pos = pos + d.delta),
                        child: Container(
                          color: scheme.secondaryContainer,
                          height: 40,
                          padding: const EdgeInsets.only(left: 12),
                          child: Row(
                            children: [
                              Expanded(child: Text(st.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: scheme.onSecondaryContainer))),
                              IconButton(key: const Key('pip-mini'), tooltip: 'Verkleinern', visualDensity: VisualDensity.compact, icon: const Icon(Icons.minimize), onPressed: () => setState(() => _mini = true)),
                              IconButton(key: const Key('pip-close'), tooltip: 'Schließen', visualDensity: VisualDensity.compact, icon: const Icon(Icons.close), onPressed: PdfPip.close),
                            ],
                          ),
                        ),
                      ),
                      Expanded(child: _PipBody(key: ObjectKey(st), st: st)),
                    ],
                  ),
                  Positioned(
                    right: 0,
                    bottom: 0,
                    child: GestureDetector(
                      key: const Key('pip-resize'),
                      behavior: HitTestBehavior.opaque,
                      onPanUpdate: (d) => setState(() => _size = Size(size.width + d.delta.dx, size.height + d.delta.dy)),
                      child: Container(
                        width: 36,
                        height: 36,
                        alignment: Alignment.bottomRight,
                        padding: const EdgeInsets.all(4),
                        child: Icon(Icons.open_in_full, size: 18, color: scheme.primary),
                      ),
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}
