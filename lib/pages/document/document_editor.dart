import 'dart:math' as math;
import 'package:saber/pages/ablage_feder_ui.dart';
import 'package:saber/data/ablage/ablage_feder.dart';
import 'package:saber/pages/mail/share_or_mail.dart';
import 'package:saber/data/extern/extern_files.dart';
import 'package:saber/data/paper.dart';
import 'package:saber/components/pdf_print.dart';
import 'package:saber/data/ablage/edit_sessions.dart';
import 'package:saber/components/theming/feder_context_menu.dart';
import 'package:saber/components/second_screen/screen_mirror.dart';
import 'package:saber/components/file_actions.dart';
import 'package:saber/data/open_docs.dart';
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:dart_quill_delta/dart_quill_delta.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/scroll_actions.dart';
import 'package:saber/components/voice/dictation_dialog.dart';
import 'package:saber/data/voice_notes.dart';
import 'package:path_provider/path_provider.dart';
import 'package:saber/data/doc_changes.dart';
import 'package:saber/data/doc_export.dart';
import 'package:saber/pages/document/style_dialog.dart';
import 'package:saber/data/doc_images.dart';
import 'package:saber/data/doc_toc.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/documents.dart';
import 'package:saber/data/doc_shape.dart';
import 'package:saber/pages/document/shape_dialog.dart';
import 'package:saber/data/odf/odt_io.dart';
import 'package:saber/data/sheets.dart';
import 'package:saber/pages/document/sheet_table_dialog.dart';
import 'package:saber/pages/document/table_edit.dart';
import 'package:saber/pages/document/doc_image_picker.dart';
import 'package:saber/pages/document/doc_ink.dart';
import 'package:saber/components/open_docs_bar.dart';
import 'package:saber/components/ribbon.dart';
import 'package:saber/data/doc_layout.dart';
import 'package:saber/pages/document/doc_find_bar.dart';
import 'package:saber/pages/document/doc_status_bar.dart';
import 'package:saber/pages/document/doc_toolbar.dart';
import 'package:saber/pages/document/hf_editor.dart';
import 'package:saber/pages/document/paged_editor.dart';
import 'package:saber/data/spell_check.dart';
import 'package:saber/data/ai/ai_rework.dart';
import 'package:saber/data/ai/ai_tasks.dart';
import 'package:saber/pages/ai/ai_create_dialog.dart';
import 'package:saber/pages/ai/ai_dialog.dart';
import 'package:saber/pages/ai/ai_rework_dialog.dart';
import 'package:share_plus/share_plus.dart';

/// Editor für Feder-Textdokumente (A4-Blatt, Ränder, Export als PDF/Word).
class DocumentEditorPage extends StatefulWidget {
  const new({super.key, required this.path});

  final String path;

  @override
  State<DocumentEditorPage> createState() => _DocumentEditorPageState();
}

class _DocumentEditorPageState extends State<DocumentEditorPage> {
  final _mirror = ScreenMirror();
  final _zoom = ValueNotifier<double>(1);

  /// Lineale an oder aus; gilt bis zum nächsten Start der App.
  static var rulers = true;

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

  /// Letzter laufende Schreibvorgang.
  Future<void> _written = Future.value();
  var _rev = 0;
  StreamSubscription<dynamic>? _changes;
  Timer? _linkTimer;
  String _linkSig = '';

  /// Controller der Tabellenzelle, in der gerade geschrieben wird (für die Werkzeugleiste).
  final _cellCtl = ValueNotifier<QuillController?>(null);
  var _finding = false;

  String get _title => widget.path.split('/').last;

  @override
  void initState() {
    super.initState();
    EditSessions.open(widget.path);
    _load();
  }

  Future<void> _load() async {
    final doc = await Documents.load(widget.path);
    final linked = await refreshLinkedTables(doc);
    if (!mounted) return;
    final c = TrackingController(
      document: doc.delta.isEmpty
          ? Document()
          : Document.fromJson(doc.delta),
      selection: const TextSelection.collapsed(offset: 0),
      recording: () => _doc.trackChanges,
    );
    if (docRevisions(c.document.toDelta()).isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _snack('Das Dokument enthält nachverfolgte Änderungen (Menü „Änderungen prüfen“).');
      });
    }
    await _changes?.cancel();
    final old = _controller;
    _changes = c.document.changes.listen((_) => _markDirty());
    _ink.attach(doc, _markDirty);
    _linkSig = _linkSignature(doc);
    _linkTimer ??= Timer.periodic(const Duration(seconds: 3), (_) => unawaited(_checkLinks()));
    if (old != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
    }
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

  /// Stand (Größe und Änderungszeit) aller Tabellen, mit denen dieses Dokument verknüpft ist.
  String _linkSignature(FederDoc doc) {
    final paths = <String>{};
    for (final m in doc.images.values) {
      final src = m.rows?.firstOrNull?.src;
      if (src != null) paths.add('${src['p']}');
    }
    final parts = <String>[];
    for (final p in paths.toList()..sort()) {
      try {
        final st = FileManager.getFile('$p${Sheets.extension}').statSync();
        parts.add('$p:${st.size}:${st.modified.millisecondsSinceEpoch}');
      } on Object {
        parts.add('$p:-');
      }
    }
    return parts.join('|');
  }

  /// Ändert sich eine verknüpfte Tabelle (z. B. in der Tabellenkalkulation), wird das Dokument neu eingelesen,
  /// sobald gerade nichts Ungespeichertes darin steht.
  Future<void> _checkLinks() async {
    if (!mounted || _controller == null || _dirty || _saving) return;
    final sig = _linkSignature(_doc);
    if (sig == _linkSig) return;
    _linkSig = sig;
    await _load();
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
      final write = Documents.save(widget.path, _doc);
      _written = write.then((_) {}, onError: (Object _) {});
      await write;
    } finally {
      _saving = false;
    }
    if (_dirty) unawaited(_save());
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _mirror.dispose();
    _zoom.dispose();
    _linkTimer?.cancel();
    _timer?.cancel();
    _changes?.cancel();
    final c = _controller;
    if (c != null && _dirty) {
      _doc.delta = c.document.toDelta().toJson();
      _doc.pruneImages();
      final write = Documents.save(widget.path, _doc).then((_) {}, onError: (Object _) {});
      _written = Future.wait([_written, write]);
    }
    EditSessions.close(widget.path, _written);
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
    final startName = paperName(_doc.pageW, _doc.pageH);
    var paper = startName ?? '';
    var landscape = _doc.pageW > _doc.pageH;
    final ok = await showDialog<String>(useRootNavigator: false, 
      context: context,
      builder: (c) => StatefulBuilder(builder: (c, set) => AlertDialog(
        title: const Text('Seite einrichten'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Papier', style: Theme.of(c).textTheme.titleSmall),
              Wrap(
                spacing: 6,
                children: [
                  for (final name in paperFormats.keys)
                    ChoiceChip(key: Key('paper-$name'), label: Text(name), selected: paper == name, onSelected: (_) => set(() => paper = name)),
                  if (startName == null) ChoiceChip(label: const Text('Wie bisher'), selected: paper.isEmpty, onSelected: (_) => set(() => paper = '')),
                ],
              ),
              const SizedBox(height: 8),
              SegmentedButton<bool>(
                segments: const [ButtonSegment(value: false, label: Text('Hoch')), ButtonSegment(value: true, label: Text('Quer'))],
                selected: {landscape},
                onSelectionChanged: (v) => set(() => landscape = v.first),
              ),
              const SizedBox(height: 16),
              Text('Ränder (cm)', style: Theme.of(c).textTheme.titleSmall),
              Row(
                children: [
                  for (final e in fields.entries)
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: TextField(contextMenuBuilder: federContextMenu, 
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
      )),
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
      final size = paperFormats[paper] ?? (_doc.pageW, _doc.pageH);
      final short = math.min(size.$1, size.$2), long = math.max(size.$1, size.$2);
      _doc.setPage(landscape ? long : short, landscape ? short : long);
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

  Future<void> _insertShape(String kind) async {
    final c = _controller;
    if (c == null) return;
    var shape = DocShape.create(kind);
    if (kind == 'textbox') {
      final filled = await showShapeDialog(context, shape);
      if (filled == null || !mounted) return;
      shape = filled;
    }
    final (double w, double h) = switch (kind) {
      'textbox' => (200, 60),
      'line' || 'lineArrow' => (160, 2),
      'arrow' => (120, 60),
      _ => (120, 80),
    };
    final id = newDocImageId();
    _doc.images[id] = DocImage(data: Uint8List(0), ext: 'shp', wPt: w, hPt: h, shape: shape);
    final s = c.selection;
    final at = s.start.clamp(0, c.document.length - 1);
    c.replaceText(at, s.end - s.start, Embeddable(docImageEmbed, id), TextSelection.collapsed(offset: at + 1));
    c.updateSelection(TextSelection(baseOffset: at, extentOffset: at + 1), ChangeSource.local);
    _rev++;
    _markDirty();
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
    final ok = await showDialog<bool>(useRootNavigator: false, 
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
    final name = await showDialog<String>(useRootNavigator: false, 
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Als Vorlage speichern'),
        content: TextField(contextMenuBuilder: federContextMenu, 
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
      if (what == 'saveas') return await saveCopyAs(context, title: _title, kind: FederKind.doc, bytes: _doc.toBytes(), outside: () => DocxExport.bytes(_doc));
      var withInk = true;
      if (what == 'pdf' && _doc.hasInk) {
        final choice = await showDialog<bool>(useRootNavigator: false, 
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
      if (what == 'odt' && !await _confirmPlain('OpenDocument')) return;
      switch (what) {
        case 'pdf':
          final pdf = await PdfExport.build(_doc, withInk: withInk);
          if (!mounted) return;
          await PdfPrint.printPdf(context, pdf, _title);
        case 'word':
          if (_doc.hasInk) _snack('Hinweis: Zeichnungen und Unterschriften sind in der Word-Datei nicht enthalten. Dafür den PDF-Export nehmen.');
          final file = await DocxExport.build(_title, _doc);
          await shareOrMail(context, 
            ShareParams(files: [XFile(file.path)]),
          );
        case 'odt':
          if (_doc.hasInk) _snack('Hinweis: Zeichnungen und Unterschriften sind in der ODT-Datei nicht enthalten. Dafür den PDF-Export nehmen.');
          final tmp = await getTemporaryDirectory();
          final safe = _title.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
          final f = File('${tmp.path}/$safe.odt');
          await f.writeAsBytes(OdtExport.build(_doc), flush: true);
          await shareOrMail(context, ShareParams(files: [XFile(f.path)]));
        case 'toc':
          _updateToc();
        case 'index':
          _updateIndex();
        case 'track':
          _doc.trackChanges = !_doc.trackChanges;
          _markDirty();
          _snack(_doc.trackChanges ? 'Änderungen werden aufgezeichnet.' : 'Änderungen werden nicht mehr aufgezeichnet.');
        case 'styles':
          final c = _controller;
          if (c != null) {
            await showDocStylesDialog(context, _doc, c, () {
              _rev++;
              _markDirty();
            });
          }
        case 'columns':
          await _pickColumns();
        case 'changes':
          await _reviewChanges();
        case 'notes':
          await _manageEmbeds(docFootnoteEmbed);
        case 'find':
          setState(() => _finding = true);
        case 'comment':
          await _insertTextEmbed(_controller!, docCommentEmbed);
        case 'setup':
          await _pageSetup();
        case 'spell':
          await _checkSpelling();
        case 'ai':
          await _ai();
        case 'comments':
          await _manageEmbeds(docCommentEmbed);
        case 'marks':
          await _manageEmbeds(docIndexEmbed);
        case 'words':
          final n = countWords(_doc.delta);
          _snack('$n Wörter');
      }
    } catch (e) {
      _snack('Export fehlgeschlagen: $e');
    }
  }

  /// Diktat: sprechen, automatisch abschreiben, Text an der Schreibmarke einfügen
  /// (eine Markierung wird dabei ersetzt).
  Future<void> _dictate() async {
    final c = _controller;
    if (c == null) return;
    final sel = c.selection;
    final text = await dictateText(context, title: 'Diktieren');
    if (text == null || text.isEmpty || !mounted) return;
    final start = sel.start.clamp(0, c.document.length - 1);
    final end = sel.end.clamp(start, c.document.length - 1);
    c.replaceText(start, end - start, text, TextSelection.collapsed(offset: start + text.length));
    _rev++;
    _markDirty();
  }

  Future<void> _ai() async {
    final c = _controller;
    if (c == null) return;
    final sel = c.selection;
    final len = sel.end - sel.start;
    if (len <= 0) {
      // Nichts markiert: neuen Text schreiben oder das ganze Dokument überarbeiten.
      final what = await showDialog<String>(
        useRootNavigator: false,
        context: context,
        builder: (d) => SimpleDialog(
          title: const Text('KI'),
          children: [
            SimpleDialogOption(
              key: const Key('ai-doc-choose-write'),
              onPressed: () => Navigator.of(d).pop('write'),
              child: const Text('Neuen Text schreiben (an der Schreibmarke einfügen)'),
            ),
            SimpleDialogOption(
              key: const Key('ai-doc-choose-rework'),
              onPressed: () => Navigator.of(d).pop('rework'),
              child: const Text('Ganzes Dokument überarbeiten'),
            ),
          ],
        ),
      );
      if (what == null || !mounted) return;
      if (what == 'rework') {
        await _aiRework(c);
        return;
      }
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

  /// KI überarbeitet das ganze Dokument absatzweise; ein Schritt, rückgängig machbar.
  Future<void> _aiRework(QuillController c) async {
    final paras = AiRework.paragraphsOf(c.document.toPlainText());
    if (paras.every((p) => p.trim().isEmpty)) {
      _snack('Das Dokument ist leer.');
      return;
    }
    final edits = await showAiReworkDocDialog(context, paragraphs: paras);
    if (edits == null || edits.isEmpty || !mounted) return;
    // Das Dokument könnte sich während des Wartens geändert haben.
    if (AiRework.paragraphsOf(c.document.toPlainText()).join('\n') != paras.join('\n')) {
      _snack('Das Dokument wurde währenddessen geändert. Es wurde nichts übernommen.');
      return;
    }
    final rework = AiRework.docDelta(paras, edits);
    if (c is TrackingController) {
      c.composeTracked(rework, c.selection);
    } else {
      c.compose(rework, c.selection, ChangeSource.local);
    }
    _rev++;
    _markDirty();
    _snack('${edits.count} Änderung${edits.count == 1 ? '' : 'en'} übernommen. Rückgängig mit dem Pfeil oben.');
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
    await showDialog<void>(useRootNavigator: false, 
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

  /// Fügt das Stichwortverzeichnis an der Schreibmarke ein oder aktualisiert das vorhandene.
  void _updateIndex() {
    final c = _controller;
    if (c == null) return;
    _syncDoc();
    final old = c.document.toDelta().toJson();
    final had = DocIndex.exists(old);
    final next = DocIndex.rebuild(_doc.withDelta(old), insertAtLine: DocToc.lineAt(old, c.selection.start));
    final diff = Delta.fromJson(old).diff(Delta.fromJson(next));
    c.compose(diff, c.selection, ChangeSource.local);
    _rev++;
    _markDirty();
    final n = DocIndex.marks(DocToc.lines(next)).length;
    _snack(
      n == 0
          ? 'Keine Stichwörter markiert. Text markieren und in der Leiste „Stichwort“ wählen, dann Verzeichnis aktualisieren.'
          : (had ? 'Stichwortverzeichnis aktualisiert.' : 'Stichwortverzeichnis eingefügt. Nach Änderungen im ⋮-Menü aktualisieren.'),
    );
  }

  Future<String?> _askText(String title, String label, {String initial = '', int lines = 1}) {
    final ctl = TextEditingController(text: initial);
    return showDialog<String>(useRootNavigator: false, 
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: TextField(contextMenuBuilder: federContextMenu, 
          key: const Key('embed-text'),
          controller: ctl,
          autofocus: true,
          minLines: lines,
          maxLines: lines == 1 ? 1 : 6,
          decoration: InputDecoration(labelText: label),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(c).pop(), child: const Text('Abbrechen')),
          TextButton(key: const Key('embed-ok'), onPressed: () => Navigator.of(c).pop(ctl.text.trim()), child: const Text('OK')),
        ],
      ),
    );
  }

  /// Fügt hinter der Auswahl eine Einbettung mit Text ein (Fußnote oder Stichwort).
  Future<void> _insertTextEmbed(QuillController c, String key) async {
    final s = c.selection;
    final foot = key == docFootnoteEmbed;
    final comment = key == docCommentEmbed;
    var initial = '';
    if (!foot && !comment && !s.isCollapsed) {
      final all = c.document.toPlainText();
      if (s.end <= all.length) initial = all.substring(s.start, s.end).replaceAll('\uFFFC', '').replaceAll('\n', ' ').trim();
    }
    final t = await _askText(
      comment ? 'Kommentar einfügen' : (foot ? 'Fußnote einfügen' : 'Stichwort markieren'),
      comment ? 'Kommentar' : (foot ? 'Text der Fußnote' : 'Stichwort'),
      initial: initial,
      lines: foot || comment ? 3 : 1,
    );
    if (t == null || t.isEmpty) return;
    final at = s.end.clamp(0, c.document.length - 1);
    c.replaceText(at, 0, Embeddable(key, comment ? docCommentValue('', t) : t), TextSelection.collapsed(offset: at + 1));
    _rev++;
    _markDirty();
  }

  /// Alle Einbettungen der Art [key] im Haupttext: Stelle, Text und der Text davor.
  List<({int offset, String value, String before})> _embedsOf(String key) {
    final c = _controller;
    if (c == null) return const [];
    final out = <({int offset, String value, String before})>[];
    var pos = 0;
    var text = '';
    for (final op in c.document.toDelta().toJson()) {
      final ins = op['insert'];
      if (ins is String) {
        pos += ins.length;
        text = (text + ins.replaceAll('\n', ' ')).split('').reversed.take(40).toList().reversed.join();
      } else if (ins is Map) {
        if (ins[key] != null) out.add((offset: pos, value: '${ins[key]}', before: text.trim()));
        pos += 1;
      }
    }
    return out;
  }

  /// Der angetippte Kommentar: lesen, ändern oder löschen.
  Future<void> _openComment(int offset) async {
    final c = _controller;
    if (c == null) return;
    final found = _embedsOf(docCommentEmbed)
        .where((e) => e.offset == offset)
        .firstOrNull;
    if (found == null) return;
    final old = docComment(found.value);
    final text = TextEditingController(text: old.text);
    final action = await showDialog<String>(
      useRootNavigator: false,
      context: context,
      builder: (dc) => AlertDialog(
        title: Text(old.author.isEmpty ? 'Kommentar' : 'Kommentar von ${old.author}'),
        content: SizedBox(
          width: 420,
          child: TextField(
            key: const Key('comment-text'),
            controller: text,
            contextMenuBuilder: federContextMenu,
            minLines: 3,
            maxLines: 8,
            textCapitalization: TextCapitalization.sentences,
          ),
        ),
        actions: [
          TextButton(
            key: const Key('comment-delete'),
            onPressed: () => Navigator.of(dc).pop('delete'),
            child: const Text('Löschen'),
          ),
          TextButton(onPressed: () => Navigator.of(dc).pop(), child: const Text('Schließen')),
          FilledButton(
            key: const Key('comment-save'),
            onPressed: () => Navigator.of(dc).pop('save'),
            child: const Text('Speichern'),
          ),
        ],
      ),
    );
    final next = text.text.trim();
    if (!mounted || action == null) return;
    if (action == 'delete' || next.isEmpty) {
      c.replaceText(offset, 1, '', TextSelection.collapsed(offset: offset));
    } else if (next != old.text) {
      c.replaceText(offset, 1, Embeddable(docCommentEmbed, docCommentValue(old.author, next)), null);
    } else {
      return;
    }
    _rev++;
    _markDirty();
  }

  /// Liste der Fußnoten bzw. Stichwörter zum Ändern und Löschen.
  Future<void> _manageEmbeds(String key) async {
    final c = _controller;
    if (c == null) return;
    final foot = key == docFootnoteEmbed;
    final comment = key == docCommentEmbed;
    await showDialog<void>(useRootNavigator: false, 
      context: context,
      builder: (dc) => StatefulBuilder(
        builder: (dc, set) {
          final items = _embedsOf(key);
          return AlertDialog(
            title: Text(comment ? 'Kommentare' : (foot ? 'Fußnoten' : 'Stichwörter')),
            content: SizedBox(
              width: 420,
              child: items.isEmpty
                  ? Text(comment ? 'Noch keine Kommentare. In der Leiste „Kommentar einfügen“.' : (foot ? 'Noch keine Fußnoten. In der Leiste „Fußnote“ einfügen.' : 'Noch keine Stichwörter markiert.'))
                  : ListView(
                      shrinkWrap: true,
                      children: [
                        for (var i = 0; i < items.length; i++)
                          ListTile(
                            key: Key('embed-item-$i'),
                            dense: true,
                            leading: foot ? Text('${i + 1}') : Icon(comment ? Icons.comment_outlined : Icons.label_outline, size: 18),
                            title: Text(comment ? docComment(items[i].value).text : items[i].value, maxLines: comment ? 6 : 2, overflow: TextOverflow.ellipsis),
                            subtitle: Text('… ${items[i].before}', maxLines: 1, overflow: TextOverflow.ellipsis),
                            onTap: () async {
                              final old = comment ? docComment(items[i].value) : (author: '', text: items[i].value);
                              final t = await _askText(
                                comment ? 'Kommentar ändern' : (foot ? 'Fußnote ändern' : 'Stichwort ändern'),
                                comment ? 'Kommentar' : (foot ? 'Text der Fußnote' : 'Stichwort'),
                                initial: old.text,
                                lines: foot || comment ? 3 : 1,
                              );
                              if (t == null || t.isEmpty) return;
                              c.replaceText(items[i].offset, 1, Embeddable(key, comment ? docCommentValue(old.author, t) : t), null);
                              _rev++;
                              _markDirty();
                              set(() {});
                            },
                            trailing: IconButton(
                              key: Key('embed-del-$i'),
                              tooltip: comment ? 'Erledigt (entfernen)' : 'Löschen',
                              icon: Icon(comment ? Icons.check : Icons.delete_outline),
                              onPressed: () {
                                c.replaceText(items[i].offset, 1, '', null);
                                _rev++;
                                _markDirty();
                                set(() {});
                              },
                            ),
                          ),
                      ],
                    ),
            ),
            actions: [TextButton(onPressed: () => Navigator.of(dc).pop(), child: const Text('Schließen'))],
          );
        },
      ),
    );
  }

  /// Spaltenzahl, Abstand und die Absätze über die ganze Breite (Titel).
  Future<void> _pickColumns() async {
    final c = _controller;
    if (c == null) return;
    // Absätze bis einschließlich dem an der Schreibmarke
    final text = c.document.toPlainText();
    final at = c.selection.start.clamp(0, text.length);
    final here = '\n'.allMatches(text.substring(0, at)).length + 1;
    var n = _doc.columns;
    var gap = _doc.colGap;
    var span = _doc.colSpan;
    final ok = await showDialog<bool>(useRootNavigator: false,
      context: context,
      builder: (dc) => StatefulBuilder(
        builder: (dc, set) => AlertDialog(
          title: const Text('Spalten'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SegmentedButton<int>(
                key: const Key('columns-count'),
                segments: const [
                  ButtonSegment(value: 1, label: Text('1')),
                  ButtonSegment(value: 2, label: Text('2')),
                  ButtonSegment(value: 3, label: Text('3')),
                ],
                selected: {n},
                onSelectionChanged: (v) => set(() => n = v.first),
              ),
              DropdownButtonFormField<double>(
                decoration: const InputDecoration(labelText: 'Abstand'),
                initialValue: gap,
                items: [
                  for (final g in {0.5, 0.75, 1.0, 1.25, 1.5, 2.0, gap}.toList()..sort())
                    DropdownMenuItem(value: g, child: Text('${g.toStringAsFixed(2).replaceAll('.', ',')} cm')),
                ],
                onChanged: (v) => set(() => gap = v ?? gap),
              ),
              DropdownButtonFormField<int>(
                decoration: const InputDecoration(labelText: 'Über die ganze Breite (oben)'),
                initialValue: span,
                items: [
                  for (final s in {0, here, span}.toList()..sort())
                    DropdownMenuItem(value: s, child: Text(s == 0 ? 'Nichts' : (s == 1 ? 'Erster Absatz' : 'Erste $s Absätze'))),
                ],
                onChanged: (v) => set(() => span = v ?? span),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(dc).pop(), child: const Text('Abbrechen')),
            TextButton(key: const Key('columns-ok'), onPressed: () => Navigator.of(dc).pop(true), child: const Text('OK')),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    setState(() {
      _doc
        ..columns = n
        ..colGap = gap
        ..colSpan = n > 1 ? span : 0;
      _rev++;
    });
    _markDirty();
  }

  /// Nachverfolgte Änderungen einzeln oder alle annehmen bzw. ablehnen.
  Future<void> _reviewChanges() async {
    final c = _controller;
    if (c == null) return;
    await showDialog<void>(useRootNavigator: false,
      context: context,
      builder: (dc) => StatefulBuilder(
        builder: (dc, set) {
          final items = docRevisions(c.document.toDelta());
          void resolve(bool accept, [DocRevision? only]) {
            final fix = resolveChanges(c.document.toDelta(), accept: accept, only: only);
            if (fix.isEmpty) return;
            c.document.compose(fix, ChangeSource.local);
            c.updateSelection(TextSelection.collapsed(offset: c.selection.start.clamp(0, c.document.length - 1)), ChangeSource.local);
            _rev++;
            _markDirty();
            set(() {});
          }

          return AlertDialog(
            title: Text('Änderungen (${items.length})'),
            content: SizedBox(
              width: 420,
              child: items.isEmpty
                  ? const Text('Keine Änderungen. Zum Aufzeichnen im Menü „Änderungen aufzeichnen“ einschalten.')
                  : ListView.builder(
                      shrinkWrap: true,
                      itemCount: items.length,
                      itemBuilder: (_, i) {
                        final r = items[i];
                        final kind = r.inCells ? 'In Tabelle' : (r.deleted ? 'Gelöscht' : 'Eingefügt');
                        return ListTile(
                          key: Key('change-item-$i'),
                          dense: true,
                          title: Text(r.text.replaceAll('\n', '¶'), maxLines: 3, overflow: TextOverflow.ellipsis),
                          subtitle: Text('$kind · ${r.author.isEmpty ? 'ohne Namen' : r.author}'),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(key: Key('change-ok-$i'), tooltip: 'Annehmen', icon: const Icon(Icons.check), onPressed: () => resolve(true, r)),
                              IconButton(key: Key('change-no-$i'), tooltip: 'Ablehnen', icon: const Icon(Icons.close), onPressed: () => resolve(false, r)),
                            ],
                          ),
                        );
                      },
                    ),
            ),
            actions: [
              if (items.isNotEmpty) TextButton(onPressed: () => resolve(false), child: const Text('Alle ablehnen')),
              if (items.isNotEmpty) TextButton(onPressed: () => resolve(true), child: const Text('Alle annehmen')),
              TextButton(onPressed: () => Navigator.of(dc).pop(), child: const Text('Schließen')),
            ],
          );
        },
      ),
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
    final slim = slimEditor(context);
    return Scaffold(
      appBar: slim ? null : AppBar(
        // Der Speicherstand steht unter dem Namen, damit ihn die Knopfreihe nicht abschneidet.
        title: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(_title, maxLines: 1, overflow: TextOverflow.ellipsis),
            Text(_dirty || _saving ? 'Speichert …' : 'Gespeichert', maxLines: 1, style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
        actions: [ScrollActions(children: [
          _mirror.button(),
          IconButton(
            key: const Key('doc-find-btn'),
            tooltip: 'Suchen und Ersetzen',
            isSelected: _finding,
            icon: const Icon(Icons.search),
            onPressed: c == null ? null : () => setState(() => _finding = !_finding),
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
          if (VoiceNotes.supported)
            IconButton(
              key: const Key('doc-dictate'),
              tooltip: 'Diktieren (Text wird automatisch abgeschrieben)',
              icon: const Icon(Icons.keyboard_voice_outlined),
              onPressed: c == null ? null : _dictate,
            ),
          IconButton(
            tooltip: 'Bild einfügen',
            icon: const Icon(Icons.add_photo_alternate_outlined),
            onPressed: c == null ? null : _insertImage,
          ),
          PopupMenuButton<String>(
            key: const Key('doc-shapes'),
            tooltip: 'Textfeld oder Form einfügen',
            icon: const Icon(Icons.category_outlined),
            enabled: c != null,
            onSelected: _insertShape,
            itemBuilder: (_) => [
              for (final e in DocShape.kinds.entries) PopupMenuItem(value: e.key, child: Text(e.value)),
            ],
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
            tooltip: 'KI: markierten Text bearbeiten; ohne Markierung neuen Text schreiben oder das ganze Dokument überarbeiten',
            icon: const Icon(Icons.auto_awesome),
            onPressed: c == null ? null : _ai,
          ),
          IconButton(
            tooltip: 'Rechtschreibung prüfen',
            icon: const Icon(Icons.spellcheck),
            onPressed: c == null ? null : _checkSpelling,
          ),
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert),
            onSelected: _export,
            // Gleiche Reihenfolge wie in Tabelle: Suchen, Kommentare,
            // Änderungen, Bearbeiten, Prüfen/KI, Ausgabe.
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'find', child: Text('Suchen und Ersetzen …')),
              const PopupMenuItem(value: 'comment', child: Text('Kommentar …')),
              const PopupMenuItem(value: 'comments', child: Text('Alle Kommentare …')),
              const PopupMenuDivider(),
              CheckedPopupMenuItem(value: 'track', checked: _doc.trackChanges, child: const Text('Änderungen aufzeichnen')),
              const PopupMenuItem(value: 'changes', child: Text('Änderungen prüfen …')),
              const PopupMenuDivider(),
              const PopupMenuItem(value: 'styles', child: Text('Formatvorlagen …')),
              const PopupMenuItem(value: 'columns', child: Text('Spalten …')),
              const PopupMenuItem(value: 'setup', child: Text('Seite einrichten …')),
              const PopupMenuItem(value: 'toc', child: Text('Inhaltsverzeichnis erstellen / aktualisieren')),
              const PopupMenuItem(value: 'index', child: Text('Stichwortverzeichnis erstellen / aktualisieren')),
              const PopupMenuItem(value: 'notes', child: Text('Fußnoten verwalten …')),
              const PopupMenuItem(value: 'marks', child: Text('Stichwörter verwalten …')),
              const PopupMenuItem(value: 'words', child: Text('Wörter zählen')),
              const PopupMenuDivider(),
              const PopupMenuItem(value: 'spell', child: Text('Rechtschreibung prüfen …')),
              const PopupMenuItem(value: 'ai', child: Text('KI: Text bearbeiten …')),
              const PopupMenuDivider(),
              const PopupMenuItem(value: 'pdf', child: Text('Drucken / als PDF speichern')),
              const PopupMenuItem(value: 'word', child: Text('Als Word-Datei (.docx) teilen')),
              const PopupMenuItem(value: 'odt', child: Text('Als OpenDocument-Datei (.odt) teilen')),
              const PopupMenuItem(value: 'saveas', child: Text('Speichern unter (Kopie) …')),
              const PopupMenuItem(value: 'template', child: Text('Als Vorlage speichern …')),
            ],
          ),
        ])],
      ),
      body: c == null
          ? const Center(child: CircularProgressIndicator())
          : SafeArea(
              bottom: false,
              child: Column(
              children: [
                ExternalOriginalBar(
                  path: widget.path,
                  content: () {
                    _doc.delta = c.document.toDelta().toJson();
                    _doc.pruneImages();
                    return _doc.toJsonString();
                  },
                ),
                ListenableBuilder(
                  listenable: _ink,
                  builder: (_, _) => _ink.active
                      ? DocInkBar(ink: _ink, onDone: _finishInk)
                      : ValueListenableBuilder<QuillController?>(
                          valueListenable: _cellCtl,
                          builder: (context, cc, _) => KeyedSubtree(
                            key: ValueKey(cc ?? c),
                            child: slim ? _ribbon(c, cc) : buildDocToolbar(
                              cc ?? c,
                              onPageBreak: cc == null ? () => _insertPageBreak(c) : null,
                              onFootnote: cc == null ? () => _insertTextEmbed(c, docFootnoteEmbed) : null,
                              onComment: cc == null ? () => _insertTextEmbed(c, docCommentEmbed) : null,
                              onIndexMark: cc == null ? () => _insertTextEmbed(c, docIndexEmbed) : null,
                            ),
                          ),
                        ),
                ),
                if (slim) OpenDocsBar(path: widget.path, sheet: false),
                if (_finding) DocFindBar(key: ValueKey(c), controller: c, onClose: () => setState(() => _finding = false), onEdited: _markDirty),
                const Divider(height: 1),
                Expanded(child: _mirror.area(_sheet(c))),
                if (useRibbon(context))
                  DocStatusBar(
                    controller: c,
                    pages: () => _pageOf(c),
                    words: () => countWords(c.document.toDelta().toJson()),
                    state: _dirty || _saving ? 'Speichert …' : 'Gespeichert',
                    zoom: useRibbon(context) ? _zoom : null,
                  ),
              ],
            )),
    );
  }

  DocLayout? _docLayout;

  (int, int)? _pageOf(QuillController c) {
    final l = _docLayout;
    if (l == null || l.pages.isEmpty) return null;
    final at = l.caretRect(c.selection.baseOffset.clamp(0, c.document.length - 1));
    return ((at?.page ?? 0) + 1, l.pages.length);
  }

  /// Menüband für breite Bildschirme; [cc] ist der Controller der gerade bearbeiteten Tabellenzelle.
  Widget _ribbon(QuillController c, QuillController? cc) {
    Widget m(IconData icon, String label, String value) => ribbonAction(icon, label, () => unawaited(_export(value)), key: Key('rb-$value'));
    Widget a(IconData icon, String label, VoidCallback onPressed) => ribbonAction(icon, label, onPressed);
    Widget q(String key, String tip, IconData icon, VoidCallback onPressed, {bool on = false}) =>
        IconButton(key: Key(key), tooltip: tip, isSelected: on, icon: Icon(icon), onPressed: onPressed);
    return Ribbon(
      id: 'doc',
      quick: [
        _mirror.button(),
        q('doc-undo', 'Rückgängig', Icons.undo, c.undo),
        q('doc-redo', 'Wiederholen', Icons.redo, c.redo),
        q('doc-find-btn', 'Suchen und Ersetzen', Icons.search, () => setState(() => _finding = !_finding), on: _finding),
        if (VoiceNotes.supported) q('doc-dictate', 'Diktieren (Text wird automatisch abgeschrieben)', Icons.keyboard_voice_outlined, () => unawaited(_dictate())),
      ],
      tabs: [
        RibbonTab('Start', buildDocRibbonGroups(cc ?? c)),
        RibbonTab('Datei', [
          RibbonGroup('Datei', const [], big: [
            ribbonBig(Icons.note_add_outlined, 'Neu …', () => unawaited(newEditorFile(context, sheet: false, path: widget.path)), key: const Key('rb-new')),
            ribbonBig(Icons.folder_open_outlined, 'Öffnen', () => unawaited(openEditorFile(context, sheet: false)), key: const Key('rb-open')),
            ribbonBig(Icons.close, 'Schließen', () => _closeSelf(), key: const Key('rb-close')),
          ]),
          RibbonGroup('Speichern', [
            [m(Icons.save_as_outlined, 'Speichern unter (Kopie) …', 'saveas')],
            [m(Icons.bookmark_add_outlined, 'Als Vorlage …', 'template')],
          ]),
          RibbonGroup('Ausgabe', [
            [m(Icons.share_outlined, 'Word teilen', 'word')],
            [m(Icons.share_outlined, 'ODT teilen', 'odt')],
          ], big: [ribbonBig(Icons.print_outlined, 'Drucken / PDF', () => unawaited(_export('pdf')), key: const Key('rb-pdf'))]),
        ]),
        RibbonTab('Einfügen', [
          RibbonGroup('Objekte', const [], big: [
            ribbonBig(Icons.image_outlined, 'Bild', () => unawaited(_insertImage())),
            ribbonBig(Icons.table_chart_outlined, 'Tabelle', () async {
              await chooseAndInsertTable(context, c, _doc);
              _rev++;
              _markDirty();
            }),
            ribbonDrop(Icons.category_outlined, 'Formen', DocShape.kinds, _insertShape, key: const Key('doc-shapes')),
            ribbonBig(Icons.draw_outlined, 'Zeichnen', () => _ink.setActive(true)),
          ]),
          if (cc == null)
            RibbonGroup('Text', [
              [a(Icons.insert_page_break_outlined, 'Seitenumbruch', () => _insertPageBreak(c)), a(Icons.add_comment_outlined, 'Kommentar', () => unawaited(_insertTextEmbed(c, docCommentEmbed)))],
              [a(Icons.vertical_align_bottom, 'Fußnote', () => unawaited(_insertTextEmbed(c, docFootnoteEmbed))), a(Icons.bookmark_add_outlined, 'Stichwort', () => unawaited(_insertTextEmbed(c, docIndexEmbed)))],
            ]),
        ]),
        RibbonTab('Layout', [
          RibbonGroup('Seite', [
            [m(Icons.tune, 'Seite einrichten …', 'setup'), m(Icons.view_column_outlined, 'Spalten …', 'columns')],
            [m(Icons.style_outlined, 'Formatvorlagen …', 'styles')],
          ]),
        ]),
        RibbonTab('Verweise', [
          RibbonGroup('Verzeichnisse', [
            [m(Icons.toc, 'Inhaltsverzeichnis', 'toc'), m(Icons.sort_by_alpha, 'Stichwortverzeichnis', 'index')],
            [m(Icons.notes, 'Fußnoten …', 'notes'), m(Icons.bookmarks_outlined, 'Stichwörter …', 'marks')],
          ]),
        ]),
        RibbonTab('Überprüfen', [
          RibbonGroup('Prüfen', [
            [m(Icons.spellcheck, 'Rechtschreibung …', 'spell'), m(Icons.auto_awesome, 'KI: Text bearbeiten …', 'ai')],
            [m(Icons.numbers, 'Wörter zählen', 'words')],
          ]),
          RibbonGroup('Änderungen', [
            [m(Icons.track_changes, 'Aufzeichnen', 'track'), m(Icons.rate_review_outlined, 'Prüfen …', 'changes')],
            [m(Icons.add_comment_outlined, 'Kommentar …', 'comment'), m(Icons.comment_outlined, 'Alle Kommentare …', 'comments')],
          ]),
        ]),
        RibbonTab('Ansicht', [
          RibbonGroup('Ansicht', [
            [m(Icons.search, 'Suchen und Ersetzen …', 'find')],
          ], big: [ribbonBig(Icons.straighten, rulers ? 'Lineal aus' : 'Lineal an', () => setState(() => rulers = !rulers), key: const Key('rb-ruler'))]),
        ]),
      ],
    );
  }

  void _closeSelf() {
    final f = OpenDocs.files.where((f) => f.path == widget.path && !f.sheet).firstOrNull;
    if (f != null) closeTab(context, f, current: true);
  }

  Widget _sheet(QuillController c) {
    return PagedEditor(
      onLayout: (l) => _docLayout = l,
      controller: c,
      doc: _doc,
      revision: _rev,
      zoom: _zoom,
      rulers: rulers && useRibbon(context),
      onRulerTap: () => unawaited(_pageSetup()),
      onDocChanged: _markDirty,
      cellController: _cellCtl,
      ink: _ink,
      spell: true,
      onToc: _updateToc,
      onComment: () {
        final c = _controller;
        if (c != null) unawaited(_insertTextEmbed(c, docCommentEmbed));
      },
      onCommentTap: (offset) => unawaited(_openComment(offset)),
      onIndexMark: () {
        final c = _controller;
        if (c != null) unawaited(_insertTextEmbed(c, docIndexEmbed));
      },
    );
  }
}
