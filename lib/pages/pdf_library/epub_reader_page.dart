import 'dart:async';
import 'package:saber/components/scroll_actions.dart';
import 'dart:io';

import 'package:flutter_epub_viewer/flutter_epub_viewer.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:saber/data/pdf_lab/pdf_lab_native.dart';
import 'package:saber/data/pdf_library/epub_state.dart';
import 'package:saber/data/pdf_library/epub_sync.dart';
import 'package:saber/data/pdf_library/epub_tap.dart';
import 'package:saber/data/pdf_library/pdf_library.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/pages/pdf_library/pdf_reader_page.dart';

/// Öffnet ein Buch der Lesestube: EPUB in der EPUB-Ansicht, alles andere im PDF-Leser.
class LibraryBookReader extends StatelessWidget {
  const LibraryBookReader({super.key, required this.bookKey});

  final String bookKey;

  @override
  Widget build(BuildContext context) {
    final lib = PdfLibrary.instance;
    return FutureBuilder<void>(
      future: lib.load(),
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Scaffold(body: Center(child: CircularProgressIndicator()));
        }
        final b = lib.byKey(bookKey);
        if (b != null && b.isEpub) return EpubReaderPage(book: b);
        return PdfReaderPage(bookKey: bookKey);
      },
    );
  }
}

/// Feder-Lesestube: EPUB lesen mit Blättern, Inhaltsverzeichnis, Schriftgröße, Hell/Dunkel und Lesestand.
class EpubReaderPage extends StatefulWidget {
  const EpubReaderPage({super.key, required this.book});

  final PdfBook book;

  @override
  State<EpubReaderPage> createState() => _EpubReaderPageState();
}

class _EpubReaderPageState extends State<EpubReaderPage> {
  final _controller = EpubController();
  final _lib = PdfLibrary.instance;
  EpubSource? _source;
  File? _tmp;
  Object? _error;
  List<EpubChapter> _chapters = const [];
  String? _cfi;
  String? _startCfi;
  var _progress = 0.0;
  Timer? _debounce;
  Offset? _touchDown;
  var _chrome = true;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      await EpubState.instance.load();
      EpubState.instance.notifyRemoteChange = () {
        if (mounted) setState(() {});
      };
      EpubSync.start();
      _startCfi = EpubState.instance.positionOf(widget.book.key);
      _cfi = _startCfi;
      final fraction = _lib.readFraction(widget.book);
      if (fraction != null) _progress = fraction;
      // Die Datei kommt über den Speicherzugriff (SAF) und wird für die Anzeige kurz zwischengespeichert.
      final bytes = await PdfLabNative.read(widget.book.uri);
      final dir = await getTemporaryDirectory();
      final f = File(p.join(dir.path, 'epub-${widget.book.key.hashCode.toUnsigned(32)}.epub'));
      await f.writeAsBytes(bytes, flush: true);
      _tmp = f;
      if (!mounted) return;
      setState(() => _source = EpubSource.fromFile(f));
    } on Object catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  void _saveSoon() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 1500), _save);
  }

  void _save() {
    final c = _cfi;
    if (c != null && c.isNotEmpty) unawaited(EpubState.instance.setPosition(widget.book.key, c));
    unawaited(_lib.markEpubProgress(widget.book, _progress));
  }

  @override
  void dispose() {
    EpubState.instance.notifyRemoteChange = null;
    _debounce?.cancel();
    _save();
    final f = _tmp;
    if (f != null) unawaited(f.delete().then((_) {}, onError: (_) {}));
    super.dispose();
  }

  bool get _hasBookmarkHere {
    final c = _cfi;
    return c != null && EpubState.instance.bookmarksOf(widget.book.key).any((b) => b.cfi == c);
  }

  Future<void> _toggleBookmark() async {
    final c = _cfi;
    if (c == null || c.isEmpty) return;
    final added = await EpubState.instance.toggleBookmark(widget.book.key, c, _progress);
    if (!mounted) return;
    setState(() {});
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(duration: const Duration(seconds: 2), content: Text(added ? 'Lesezeichen gesetzt.' : 'Lesezeichen entfernt.')));
  }

  void _goBookmark(EpubBookmark b) {
    Navigator.of(context).maybePop();
    _controller.display(cfi: b.cfi);
  }

  List<Widget> _bookmarkTiles() {
    final l = EpubState.instance.bookmarksOf(widget.book.key);
    if (l.isEmpty) return const [];
    return [
      const ListTile(dense: true, title: Text('Lesezeichen')),
      for (final b in l)
        ListTile(
          key: Key('epub-bm-${b.id}'),
          dense: true,
          leading: const Icon(Icons.bookmark, size: 20),
          title: Text('${(b.progress * 100).round()} %'),
          subtitle: Text(DateTime.fromMillisecondsSinceEpoch(b.created).toString().substring(0, 16)),
          trailing: IconButton(
            key: Key('epub-bm-del-${b.id}'),
            tooltip: 'Lesezeichen löschen',
            icon: const Icon(Icons.delete_outline, size: 20),
            onPressed: () async {
              await EpubState.instance.removeBookmark(widget.book.key, b.id);
              if (mounted) setState(() {});
            },
          ),
          onTap: () => _goBookmark(b),
        ),
      const Divider(),
      const ListTile(dense: true, title: Text('Inhalt')),
    ];
  }

  void _onTouchUp(double x, double y, BoxConstraints box) {
    final d = _touchDown;
    _touchDown = null;
    if (d == null) return;
    final zone = EpubTap.zone(downX: d.dx, downY: d.dy, upX: x, upY: y, width: box.maxWidth, height: box.maxHeight);
    if (zone == null) return;
    if (zone < 0) {
      _controller.prev();
    } else if (zone > 0) {
      _controller.next();
    } else {
      setState(() => _chrome = !_chrome);
    }
  }

  void _goChapter(String href) {
    Navigator.of(context).maybePop();
    _controller.display(cfi: href);
  }

  List<Widget> _toc(List<EpubChapter> items, int depth) => [
    for (final c in items) ...[
      ListTile(
        dense: true,
        contentPadding: EdgeInsets.only(left: 16.0 + depth * 16, right: 16),
        title: Text(c.title.trim().isEmpty ? '(ohne Titel)' : c.title.trim(), maxLines: 2, overflow: TextOverflow.ellipsis),
        onTap: () => _goChapter(c.href),
      ),
      ..._toc(c.subitems, depth + 1),
    ],
  ];

  @override
  Widget build(BuildContext context) {
    final dark = stows.epubDark.value;
    return ListenableBuilder(
      listenable: Listenable.merge([stows.epubDark, stows.epubFontSize]),
      builder: (context, _) {
        final isDark = stows.epubDark.value;
        final size = stows.epubFontSize.value;
        return Scaffold(
          key: const Key('epub-reader'),
          appBar: AppBar(
            title: Text(widget.book.title, maxLines: 1, overflow: TextOverflow.ellipsis),
            actions: [ScrollActions(children: [
              IconButton(
                key: const Key('epub-bookmark'),
                tooltip: _hasBookmarkHere ? 'Lesezeichen entfernen' : 'Lesezeichen setzen',
                icon: Icon(_hasBookmarkHere ? Icons.bookmark : Icons.bookmark_border),
                onPressed: _source == null ? null : _toggleBookmark,
              ),
              IconButton(
                key: const Key('epub-font-smaller'),
                tooltip: 'Schrift kleiner',
                icon: const Icon(Icons.text_decrease),
                onPressed: size > 12 ? () => stows.epubFontSize.value = size - 2 : null,
              ),
              IconButton(
                key: const Key('epub-font-bigger'),
                tooltip: 'Schrift größer',
                icon: const Icon(Icons.text_increase),
                onPressed: size < 40 ? () => stows.epubFontSize.value = size + 2 : null,
              ),
              IconButton(
                key: const Key('epub-dark'),
                tooltip: isDark ? 'Hell' : 'Dunkel',
                icon: Icon(isDark ? Icons.light_mode_outlined : Icons.dark_mode_outlined),
                onPressed: () => stows.epubDark.value = !isDark,
              ),
              Builder(
                builder: (ctx) => IconButton(
                  key: const Key('epub-toc'),
                  tooltip: 'Inhaltsverzeichnis',
                  icon: const Icon(Icons.list),
                  onPressed: _chapters.isEmpty ? null : () => Scaffold.of(ctx).openEndDrawer(),
                ),
              ),
            ])],
          ),
          endDrawer: Drawer(
            child: SafeArea(
              child: ListView(children: [..._bookmarkTiles(), if (EpubState.instance.bookmarksOf(widget.book.key).isEmpty) const ListTile(title: Text('Inhalt')), ..._toc(_chapters, 0)]),
            ),
          ),
          body: _error != null
              ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text('Das Buch lässt sich nicht öffnen: $_error')))
              : _source == null
              ? const Center(child: CircularProgressIndicator())
              : LayoutBuilder(
                  builder: (context, box) => EpubViewer(
                  onTouchDown: (x, y) => _touchDown = Offset(x, y),
                  onTouchUp: (x, y) => _onTouchUp(x, y, box),
                  // Neuaufbau bei Schrift- oder Farbwechsel; die Position bleibt über die gemerkte Stelle erhalten.
                  key: ValueKey('epub-$size-$isDark'),
                  epubController: _controller,
                  epubSource: _source!,
                  initialCfi: _cfi,
                  displaySettings: EpubDisplaySettings(
                    flow: EpubFlow.paginated,
                    snap: true,
                    fontSize: size,
                    theme: isDark ? EpubTheme.dark() : EpubTheme.light(),
                  ),
                  onChaptersLoaded: (chapters) {
                    if (mounted) setState(() => _chapters = chapters);
                  },
                  onRelocated: (loc) {
                    _cfi = loc.startCfi;
                    _progress = loc.progress;
                    _saveSoon();
                    if (mounted) setState(() {});
                  },
                ),
                ),
          bottomNavigationBar: !_chrome ? null : BottomAppBar(
            height: 52,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            color: isDark ? const Color(0xFF121212) : null,
            child: Row(
              children: [
                IconButton(key: const Key('epub-prev'), tooltip: 'Zurück', icon: const Icon(Icons.chevron_left), onPressed: _source == null ? null : _controller.prev),
                Expanded(
                  child: Text(
                    '${(_progress * 100).round()} %',
                    key: const Key('epub-progress'),
                    textAlign: TextAlign.center,
                    style: TextStyle(color: dark || isDark ? Colors.white70 : null),
                  ),
                ),
                IconButton(key: const Key('epub-next'), tooltip: 'Weiter', icon: const Icon(Icons.chevron_right), onPressed: _source == null ? null : _controller.next),
              ],
            ),
          ),
        );
      },
    );
  }
}
