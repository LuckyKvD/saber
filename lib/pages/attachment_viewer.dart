import 'dart:typed_data';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:saber/data/attachments.dart';
import 'package:saber/data/doc_import.dart';
import 'package:saber/data/documents.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/pdf_lab/pdf_lab_native.dart';
import 'package:saber/data/pdf_library/pdf_library.dart';
import 'package:saber/data/routes.dart';
import 'package:saber/data/sheet/xlsx_io.dart';
import 'package:saber/data/sheets.dart';

enum AttachmentType { image, pdf, word, excel, other }

AttachmentType attachmentTypeOf(String name) {
  final n = name.toLowerCase();
  if (RegExp(r'\.(png|jpe?g|gif|webp|bmp)$').hasMatch(n)) return AttachmentType.image;
  if (n.endsWith('.pdf')) return AttachmentType.pdf;
  if (n.endsWith('.docx')) return AttachmentType.word;
  if (n.endsWith('.xlsx')) return AttachmentType.excel;
  return AttachmentType.other;
}

/// Öffnet einen Anhang möglichst in Feder: Bilder und PDFs im eigenen Betrachter, Word (.docx) und
/// Excel (.xlsx) als importierte Kopie im Dokumenten- bzw. Tabellen-Editor. Alles andere
/// (und ältere Formate wie .doc/.xls) übergibt Android an eine passende App.
Future<void> openAttachment(BuildContext context, String path) async {
  final name = Attachments.originalName(path);
  final messenger = ScaffoldMessenger.maybeOf(context);
  final nav = Navigator.of(context);
  void say(String m) => messenger?.showSnackBar(SnackBar(content: Text(m)));
  switch (attachmentTypeOf(name)) {
    case AttachmentType.image || AttachmentType.pdf:
      await nav.push<void>(MaterialPageRoute(builder: (_) => AttachmentViewerPage(path: path)));
    case AttachmentType.word:
      await _importAndOpen(context, path, name, word: true);
    case AttachmentType.excel:
      await _importAndOpen(context, path, name, word: false);
    case AttachmentType.other:
      final err = await Attachments.open(path);
      if (err != null) say(err);
  }
}

Future<void> _importAndOpen(BuildContext context, String path, String name, {required bool word}) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final router = GoRouter.of(context);
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(word ? 'In Feder öffnen' : 'In Feder öffnen'),
      content: Text(
        word
            ? '„$name“ wird als Feder-Dokument importiert und dort geöffnet. Änderungen betreffen nur diese Kopie, nicht den Anhang.'
            : '„$name“ wird als Feder-Tabelle importiert und dort geöffnet. Änderungen betreffen nur diese Kopie, nicht den Anhang.',
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(c).pop(false), child: const Text('Abbrechen')),
        FilledButton(onPressed: () => Navigator.of(c).pop(true), child: const Text('Importieren und öffnen')),
      ],
    ),
  );
  if (ok != true) return;
  try {
    final bytes = await FileManager.readFile(path);
    if (bytes == null) {
      messenger?.showSnackBar(const SnackBar(content: Text('Der Anhang liegt nicht auf diesem Gerät (noch nicht synchronisiert?).')));
      return;
    }
    final base = name.replaceFirst(RegExp(r'\.(docx|xlsx)$', caseSensitive: false), '');
    if (word) {
      final r = DocxImport.parse(bytes);
      final target = Documents.uniquePath('${Documents.root}/Anhänge', base);
      await Documents.save(target, r.doc);
      router.push(RoutePaths.docPath(target));
    } else {
      final r = XlsxImport.parse(bytes);
      final target = Sheets.uniquePath('${Sheets.root}/Anhänge', base);
      await Sheets.save(target, r.workbook);
      router.push(RoutePaths.sheetPath(target));
    }
  } on DocxImportException catch (e) {
    messenger?.showSnackBar(SnackBar(content: Text(e.message)));
  } on XlsxException catch (e) {
    messenger?.showSnackBar(SnackBar(content: Text(e.message)));
  } catch (e) {
    messenger?.showSnackBar(SnackBar(content: Text('Das Öffnen ist fehlgeschlagen: $e')));
  }
}

/// Einfacher Betrachter für Bilder und PDFs aus den Anhängen.
class AttachmentViewerPage extends StatefulWidget {
  const AttachmentViewerPage({super.key, required this.path});

  final String path;

  @override
  State<AttachmentViewerPage> createState() => _AttachmentViewerPageState();
}

class _AttachmentViewerPageState extends State<AttachmentViewerPage> {
  Uint8List? _bytes;
  String? _error;

  String get _name => Attachments.originalName(widget.path);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final b = await FileManager.readFile(widget.path);
      if (!mounted) return;
      setState(() {
        _bytes = b;
        if (b == null) _error = 'Der Anhang liegt nicht auf diesem Gerät (noch nicht synchronisiert?).';
      });
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  /// Kopiert die PDF in einen Ordner der Lesestube (Kopie; der Anhang bleibt bestehen).
  Future<void> _toLibrary(Uint8List bytes) async {
    final lib = PdfLibrary.instance;
    final messenger = ScaffoldMessenger.of(context);
    try {
      if (lib.roots.isEmpty) {
        final err = await lib.addRoot();
        if (err != null) {
          messenger.showSnackBar(SnackBar(content: Text(err)));
          return;
        }
        if (lib.roots.isEmpty) return;
      }
      var root = lib.roots.first;
      if (lib.roots.length > 1) {
        if (!mounted) return;
        final picked = await showDialog<PdfRoot>(
          context: context,
          builder: (c) => SimpleDialog(
            title: const Text('In welchen Ordner?'),
            children: [
              for (final r in lib.roots) SimpleDialogOption(onPressed: () => Navigator.pop(c, r), child: Text(r.name)),
            ],
          ),
        );
        if (picked == null) return;
        root = picked;
      }
      final dirs = await PdfLabNative.listDirs(root.uri);
      if (!mounted) return;
      final folder = await showDialog<String>(
        context: context,
        builder: (c) => SimpleDialog(
          title: Text('Ablegen in „${root.name}“'),
          children: [
            SimpleDialogOption(
              key: const Key('lib-folder-default'),
              onPressed: () => Navigator.pop(c, 'Anhänge'),
              child: Text(dirs.contains('Anhänge') ? 'Anhänge (empfohlen)' : 'Anhänge (wird angelegt, empfohlen)'),
            ),
            SimpleDialogOption(onPressed: () => Navigator.pop(c, ''), child: const Text('Hauptordner')),
            for (final d in dirs)
              if (d != 'Anhänge')
                SimpleDialogOption(onPressed: () => Navigator.pop(c, d), child: Text(d)),
          ],
        ),
      );
      if (folder == null) return;
      final base = _name.toLowerCase().endsWith('.pdf') ? _name : '$_name.pdf';
      await PdfLabNative.createIn(root.uri, base, bytes, sub: folder);
      await lib.rescan();
      messenger.showSnackBar(SnackBar(content: Text('In „${root.name}${folder.isEmpty ? '' : '/$folder'}“ abgelegt.')));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Übernahme fehlgeschlagen: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final bytes = _bytes;
    final type = attachmentTypeOf(_name);
    return Scaffold(
      appBar: AppBar(
        title: Text(_name, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          if (type == AttachmentType.pdf && bytes != null)
            IconButton(
              key: const ValueKey('attachment-to-library'),
              tooltip: 'In Lesestube übernehmen',
              icon: const Icon(Icons.library_add_outlined),
              onPressed: () => _toLibrary(bytes),
            ),
          IconButton(
            tooltip: 'Mit anderer App öffnen',
            icon: const Icon(Icons.open_in_new),
            onPressed: () async {
              final err = await Attachments.open(widget.path);
              if (err != null && context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
            },
          ),
        ],
      ),
      body: _error != null
          ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!, textAlign: TextAlign.center)))
          : bytes == null
          ? const Center(child: CircularProgressIndicator())
          : type == AttachmentType.image
          ? InteractiveViewer(maxScale: 8, child: Center(child: Image.memory(bytes, errorBuilder: (c, e, s) => const Text('Das Bild lässt sich nicht anzeigen.'))))
          : PdfViewer.data(bytes, sourceName: _name),
    );
  }
}
