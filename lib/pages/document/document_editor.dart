import 'dart:async';

import 'package:dart_quill_delta/dart_quill_delta.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:material_ui/material_ui.dart';
import 'package:printing/printing.dart';
import 'package:saber/data/doc_export.dart';
import 'package:saber/data/doc_images.dart';
import 'package:saber/data/doc_toc.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/documents.dart';
import 'package:saber/pages/document/sheet_table_dialog.dart';
import 'package:saber/pages/document/table_edit.dart';
import 'package:saber/pages/document/doc_image_picker.dart';
import 'package:saber/pages/document/doc_ink.dart';
import 'package:saber/pages/document/doc_toolbar.dart';
import 'package:saber/pages/document/hf_editor.dart';
import 'package:saber/pages/document/paged_editor.dart';
import 'package:saber/data/spell_check.dart';
import 'package:saber/data/ai/ai_tasks.dart';
import 'package:saber/pages/ai/ai_create_dialog.dart';
import 'package:saber/pages/ai/ai_dialog.dart';
import 'package:share_plus/share_plus.dart';

/// Editor für Feder-Textdokumente (A4-Blatt, Ränder, Export als PDF/Word).
class DocumentEditorPage extends StatefulWidget {
  const new({super.key, required this.path});

  final String path;

  @override
  State<DocumentEditorPage> createState() => _DocumentEditorPageState();
}

class _DocumentEditorPageState extends State<DocumentEditorPage> {
  static const a4WidthPt = 595.28;
  static const ptPerCm = 28.3465;

  QuillController? _controller;
  final _ink = DocInk();
  FederDoc _doc = FederDoc();
  final _focus = FocusNode();
  final _scroll = ScrollController();
  Timer? _timer;
  var _dirty = false;
  var _saving = false;
  var _rev = 0;
  StreamSubscription<dynamic>? _changes;

  /// Controller der Tabellenzelle, in der gerade geschrieben wird (für die Werkzeugleiste).
  final _cellCtl = ValueNotifier<QuillController?>(null);

  String get _title => widget.path.split('/').last;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final doc = await Documents.load(widget.path);
    final linked = await refreshLinkedTables(doc);
    if (!mounted) return;
    final c = QuillController(
      document: doc.delta.isEmpty
          ? Document()
          : Document.fromJson(doc.delta),
      selection: const TextSelection.collapsed(offset: 0),
    );
    _changes = c.document.changes.listen((_) => _markDirty());
    _ink.attach(doc, _markDirty);
    setState(() {
      _doc = doc;
      _controller = c;
    });
    if (linked.changed > 0) {
      _markDirty();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${linked.changed} verknüpfte Tabelle(n) aus der Tabellenkalkulation aktualisiert.')),
      );
    }
  }

  void _markDirty() {
    _dirty = true;
    _timer?.cancel();
    _timer = Timer(const Duration(seconds: 2), _save);
    if (mounted) setState(() {});
  }

  Future<void> _save() async {
    final c = _controller;
    if (c == null || !_dirty || _saving) return;
    _saving = true;
    _dirty = false;
    try {
      _doc.delta = c.document.toDelta().toJson();
      await Documents.save(widget.path, _doc);
    } finally {
      _saving = false;
    }
    if (_dirty) unawaited(_save());
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _timer?.cancel();
    _changes?.cancel();
    final c = _controller;
    if (c != null && _dirty) {
      _doc.delta = c.document.toDelta().toJson();
      _doc.pruneImages();
      unawaited(Documents.save(widget.path, _doc));
    }
    c?.dispose();
    _ink.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _snack(String text) => ScaffoldMessenger.of(
    context,
  ).showSnackBar(SnackBar(content: Text(text)));

  Future<void> _pageSetup() async {
    final m = _doc.margins;
    final fields = {
      'Oben': TextEditingController(text: m.top.toString()),
      'Unten': TextEditingController(text: m.bottom.toString()),
      'Links': TextEditingController(text: m.left.toString()),
      'Rechts': TextEditingController(text: m.right.toString()),
    };
    final ok = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Seite einrichten'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Ränder (cm)', style: Theme.of(c).textTheme.titleSmall),
              Row(
                children: [
                  for (final e in fields.entries)
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: TextField(
                          controller: e.value,
                          decoration: InputDecoration(labelText: e.key),
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              OutlinedButton.icon(
                icon: const Icon(Icons.view_headline),
                label: const Text('Kopf- und Fußzeile bearbeiten …'),
                onPressed: () => Navigator.of(c).pop('hf'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(c).pop('no'), child: const Text('Abbrechen')),
          TextButton(onPressed: () => Navigator.of(c).pop('ok'), child: const Text('OK')),
        ],
      ),
    );
    if (ok == 'hf') {
      if (!mounted) return;
      final changed = await Navigator.of(context).push<bool>(
        MaterialPageRoute(builder: (_) => HeaderFooterPage(doc: _doc)),
      );
      if (changed == true) {
        _rev++;
        _markDirty();
      }
      return;
    }
    if (ok != 'ok') return;
    double v(String k, double fallback) {
      final x = double.tryParse(fields[k]!.text.replaceAll(',', '.'));
      return x == null ? fallback : x.clamp(0.0, 8.0).toDouble();
    }

    setState(() {
      _doc.margins = DocMargins(
        top: v('Oben', m.top),
        bottom: v('Unten', m.bottom),
        left: v('Links', m.left),
        right: v('Rechts', m.right),
      );
      _rev++;
    });
    _markDirty();
  }

  /// Zeichnung (Unterschrift, Markierung) in frei platzierte, transparente Bilder
  /// umwandeln: verschiebbar, skalierbar, mit Wahl des Textumflusses wie jedes Bild.
  Future<void> _finishInk() async {
    final c = _controller;
    _ink.setActive(false);
    if (c == null || !_doc.hasInk) return;
    final items = await _ink.takeImages();
    if (items.isEmpty || !mounted) return;
    final placed = <(int, String)>[];
    for (final it in items) {
      final id = newDocImageId();
      _doc.images[id] = DocImage(
        data: it.png,
        ext: 'png',
        wPt: it.rect.width,
        hPt: it.rect.height,
        mode: 'free',
        hrel: 'page',
        vrel: 'page',
        x: it.rect.left,
        y: it.rect.top,
      );
      var at = _ink.offsetAt?.call(it.page, it.rect.topLeft) ?? -1;
      if (at < 0) at = c.selection.start;
      placed.add((at.clamp(0, c.document.length - 1), id));
    }
    ImageStore.preload(_doc.images);
    // von hinten einfügen, damit die Positionen davor gültig bleiben
    placed.sort((a, b) => b.$1.compareTo(a.$1));
    for (final (at, id) in placed) {
      c.replaceText(at, 0, Embeddable(docImageEmbed, id), TextSelection.collapsed(offset: at + 1));
    }
    _rev++;
    _markDirty();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(items.length == 1 ? 'Als Bild übernommen. Antippen zum Verschieben, Größe und Textumfluss ändern.' : '${items.length} Zeichnungen als Bilder übernommen.')),
      );
    }
  }

  Future<void> _insertImage() async {
    final c = _controller;
    if (c == null) return;
    final m = _doc.margins;
    final maxW = 595.28 - (m.left + m.right) * ptPerCm;
    final img = await pickDocImage(context, maxWidthPt: maxW);
    if (img == null || !mounted) return;
    final id = newDocImageId();
    _doc.images[id] = img;
    ImageStore.preload(_doc.images);
    final s = c.selection;
    final at = s.start.clamp(0, c.document.length - 1);
    c.replaceText(at, s.end - s.start, Embeddable(docImageEmbed, id), TextSelection.collapsed(offset: at + 1));
    c.updateSelection(TextSelection(baseOffset: at, extentOffset: at + 1), ChangeSource.local);
    _rev++;
    _markDirty();
  }

  void _syncDoc() {
    _doc.delta = _controller!.document.toDelta().toJson();
  }

  /// Exportierte Dateien sind nicht verschlüsselt: vorher bestätigen lassen.
  Future<bool> _confirmPlain(String kind) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        icon: const Icon(Icons.lock_open),
        title: const Text('Datei wird unverschlüsselt'),
        content: Text(
          'Die $kind-Datei verlässt den geschützten Bereich von Feder und ist '
          'nicht verschlüsselt. Sie enthält den kompletten Text und alle Bilder.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(c).pop(false), child: const Text('Abbrechen')),
          TextButton(onPressed: () => Navigator.of(c).pop(true), child: const Text('Weiter')),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _saveAsTemplate() async {
    final controller = TextEditingController(text: _title);
    final name = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Als Vorlage speichern'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Name der Vorlage',
            helperText: '{Datum} im Text wird beim Anlegen durch das heutige Datum ersetzt.',
            helperMaxLines: 3,
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(c).pop(), child: const Text('Abbrechen')),
          TextButton(onPressed: () => Navigator.of(c).pop(controller.text.trim()), child: const Text('Speichern')),
        ],
      ),
    );
    if (name == null || name.isEmpty) return;
    if (FileManager.validateFilename(name) != null) {
      _snack('Der Name enthält ungültige Zeichen.');
      return;
    }
    _syncDoc();
    final path = Documents.uniquePath(Documents.templatesDir, name);
    await Documents.save(path, FederDoc.fromJsonString(_doc.toJsonString()));
    _snack('Vorlage „${Documents.baseName(path)}“ gespeichert.');
  }

  Future<void> _export(String what) async {
    if (_controller == null) return;
    _syncDoc();
    try {
      if (what == 'template') return _saveAsTemplate();
      var withInk = true;
      if (what == 'pdf' && _doc.hasInk) {
        final choice = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            icon: const Icon(Icons.draw_outlined),
            title: const Text('Zeichnung ins PDF übernehmen?'),
            content: const Text(
              'Unterschrift und Markierungen werden fest in die Seiten eingebrannt '
              'und lassen sich im PDF nicht mehr einzeln herauslösen. Der Text '
              'bleibt echter, durchsuchbarer Text.',
            ),
            actions: [
              TextButton(onPressed: () => Navigator.of(c).pop(), child: const Text('Abbrechen')),
              TextButton(onPressed: () => Navigator.of(c).pop(false), child: const Text('Ohne Zeichnung')),
              FilledButton(onPressed: () => Navigator.of(c).pop(true), child: const Text('Mit Zeichnung')),
            ],
          ),
        );
        if (choice == null) return;
        withInk = choice;
      }
      if (what == 'pdf' && !await _confirmPlain('PDF')) return;
      if (what == 'word' && !await _confirmPlain('Word')) return;
      switch (what) {
        case 'pdf':
          await Printing.layoutPdf(
            name: _title,
            onLayout: (_) => PdfExport.build(_doc, withInk: withInk),
          );
        case 'word':
          if (_doc.hasInk) _snack('Hinweis: Zeichnungen und Unterschriften sind in der Word-Datei nicht enthalten. Dafür den PDF-Export nehmen.');
          final file = await DocxExport.build(_title, _doc);
          await SharePlus.instance.share(
            ShareParams(files: [XFile(file.path)]),
          );
        case 'toc':
          _updateToc();
        case 'words':
          final n = countWords(_doc.delta);
          _snack('$n Wörter');
      }
    } catch (e) {
      _snack('Export fehlgeschlagen: $e');
    }
  }

  Future<void> _ai() async {
    final c = _controller;
    if (c == null) return;
    final sel = c.selection;
    final len = sel.end - sel.start;
    if (len <= 0) {
      // Nichts markiert: die KI schreibt einen neuen Text an die Schreibmarke.
      final text = await showAiWriteDialog(context);
      if (text == null || text.trim().isEmpty || !mounted) return;
      final at = sel.baseOffset.clamp(0, c.document.length - 1);
      c.replaceText(at, 0, text, TextSelection.collapsed(offset: at + text.length));
      _rev++;
      _markDirty();
      return;
    }
    final text = c.document.toPlainText().substring(sel.start, sel.end);
    if (text.contains('\uFFFC')) {
      _snack('Die Markierung enthält Bilder oder Tabellen. Markiere nur Text.');
      return;
    }
    final result = await showAiDialog(context, text: text, tasks: docTasks, canApply: true);
    if (result == null || !mounted) return;
    c.replaceText(sel.start, len, result, TextSelection(baseOffset: sel.start, extentOffset: sel.start + result.length));
    _rev++;
    _markDirty();
  }

  Future<void> _checkSpelling() async {
    final c = _controller;
    if (c != null) await _spell(c.document.toPlainText());
  }

  Future<void> _spell(String text) async {
    final sw = Stopwatch()..start();
    final issues = await SpellCheck.check(text);
    final hs = await SpellCheck.engine;
    sw.stop();
    if (!mounted) return;
    final seen = <String>{};
    final lines = <String>[];
    for (final i in issues) {
      if (!seen.add(i.word)) continue;
      if (lines.length >= 40) break;
      lines.add('${i.word} → ${hs.suggest(i.word, max: 3).join(', ')}');
    }
    final body = issues.isEmpty
        ? 'Keine Fehler (${text.length} Zeichen, ${sw.elapsedMilliseconds} ms, '
              '${hs.wordCount} Wörter im Wörterbuch).'
        : '${issues.length} Fehler (${sw.elapsedMilliseconds} ms):\n\n${lines.join('\n')}';
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Rechtschreibung (Hunspell, Deutsch)'),
        content: SingleChildScrollView(child: Text(body)),
        actions: [
          TextButton(onPressed: () => Navigator.of(c).pop(), child: const Text('OK')),
        ],
      ),
    );
  }

  /// Fügt ein Inhaltsverzeichnis an der Schreibmarke ein oder aktualisiert das vorhandene
  /// (Überschriften der Ebenen 1–3, Seitenzahlen aus dem echten Seitenlayout).
  void _updateToc() {
    final c = _controller;
    if (c == null) return;
    _syncDoc();
    final old = c.document.toDelta().toJson();
    final had = DocToc.exists(old);
    final next = DocToc.rebuild(_doc.withDelta(old), insertAtLine: DocToc.lineAt(old, c.selection.start));
    final diff = Delta.fromJson(old).diff(Delta.fromJson(next));
    c.compose(diff, c.selection, ChangeSource.local);
    _rev++;
    _markDirty();
    final n = DocToc.headings(DocToc.lines(next)).length;
    _snack(
      n == 0
          ? 'Keine Überschriften gefunden. Überschriften (Ebene 1–3) im Format-Menü setzen, dann Verzeichnis aktualisieren.'
          : (had ? 'Inhaltsverzeichnis aktualisiert ($n Einträge).' : 'Inhaltsverzeichnis eingefügt ($n Einträge). Nach Änderungen im ⋮-Menü aktualisieren.'),
    );
  }

  /// Fügt an der Schreibmarke einen harten Seitenumbruch als eigenen Absatz ein.
  void _insertPageBreak(QuillController c) {
    final at = c.selection.start.clamp(0, c.document.length - 1);
    final len = (c.selection.end - c.selection.start).clamp(0, c.document.length - 1 - at);
    c.replaceText(at, len, '\n', null);
    c.replaceText(at + 1, 0, Embeddable(docBreakEmbed, '1'), null);
    c.replaceText(at + 2, 0, '\n', TextSelection.collapsed(offset: at + 3));
    _rev++;
    _markDirty();
  }

  @override
  Widget build(BuildContext context) {
    final c = _controller;
    return Scaffold(
      appBar: AppBar(
        title: Text(_title),
        actions: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Center(
              child: Text(
                _dirty || _saving ? 'Speichert …' : 'Gespeichert',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          ),
          IconButton(
            tooltip: 'Seite einrichten (Ränder, Kopf- und Fußzeile)',
            icon: const Icon(Icons.tune),
            onPressed: c == null ? null : _pageSetup,
          ),
          ListenableBuilder(
            listenable: _ink,
            builder: (context, _) => IconButton(
              tooltip: 'Zeichnen, unterschreiben, markieren',
              isSelected: _ink.active,
              icon: const Icon(Icons.draw_outlined),
              onPressed: c == null ? null : () => _ink.setActive(!_ink.active),
            ),
          ),
          IconButton(
            tooltip: 'Bild einfügen',
            icon: const Icon(Icons.add_photo_alternate_outlined),
            onPressed: c == null ? null : _insertImage,
          ),
          IconButton(
            tooltip: 'Tabelle einfügen',
            icon: const Icon(Icons.table_chart_outlined),
            onPressed: c == null
                ? null
                : () async {
                    await chooseAndInsertTable(context, c, _doc);
                    _rev++;
                    _markDirty();
                  },
          ),
          IconButton(
            tooltip: 'KI: markierten Text bearbeiten, ohne Markierung neuen Text schreiben',
            icon: const Icon(Icons.auto_awesome),
            onPressed: c == null ? null : _ai,
          ),
          IconButton(
            tooltip: 'Rechtschreibung prüfen',
            icon: const Icon(Icons.spellcheck),
            onPressed: c == null ? null : _checkSpelling,
          ),
          PopupMenuButton<String>(
            tooltip: 'Exportieren, teilen und mehr',
            icon: const Icon(Icons.ios_share),
            onSelected: _export,
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'word', child: Text('Als Word-Datei (.docx) teilen')),
              PopupMenuItem(value: 'pdf', child: Text('Drucken / als PDF speichern')),
              PopupMenuDivider(),
              PopupMenuItem(value: 'template', child: Text('Als Vorlage speichern …')),
              PopupMenuItem(value: 'toc', child: Text('Inhaltsverzeichnis erstellen / aktualisieren')),
              PopupMenuItem(value: 'words', child: Text('Wörter zählen')),
            ],
          ),
        ],
      ),
      body: c == null
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                ListenableBuilder(
                  listenable: _ink,
                  builder: (_, _) => _ink.active
                      ? DocInkBar(ink: _ink, onDone: _finishInk)
                      : ValueListenableBuilder<QuillController?>(
                          valueListenable: _cellCtl,
                          builder: (_, cc, _) => KeyedSubtree(
                            key: ValueKey(cc ?? c),
                            child: buildDocToolbar(cc ?? c, onPageBreak: cc == null ? () => _insertPageBreak(c) : null),
                          ),
                        ),
                ),
                const Divider(height: 1),
                Expanded(child: _sheet(c)),
              ],
            ),
    );
  }

  Widget _sheet(QuillController c) {
    return PagedEditor(
      controller: c,
      doc: _doc,
      revision: _rev,
      onDocChanged: _markDirty,
      cellController: _cellCtl,
      ink: _ink,
      spell: true,
      onToc: _updateToc,
    );
  }
}
