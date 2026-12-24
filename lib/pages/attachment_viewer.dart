import 'dart:typed_data';
import 'package:saber/pages/import/open_special.dart';
import 'package:saber/pages/ablage_feder_ui.dart';
import 'package:saber/data/ablage/ablage_store.dart';
import 'package:saber/data/ablage/ablage_feder.dart';
import 'package:saber/data/ablage/ablage_drop.dart';
import 'package:saber/components/second_screen/screen_mirror.dart';
import 'package:saber/data/odf/odp_io.dart';
import 'package:saber/data/pptx/pptx_import.dart';
import 'package:saber/data/pptx/pptx_model.dart';
import 'package:saber/pages/pptx/pptx_viewer_page.dart';
import 'package:saber/components/scroll_actions.dart';

import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:saber/components/pdf_pip.dart';
import 'package:saber/components/pdf_print.dart';
import 'package:saber/data/attachments.dart';
import 'package:saber/data/doc_import.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/pdf_lab/pdf_lab_native.dart';
import 'package:saber/data/pdf_library/pdf_library.dart';
import 'package:saber/data/sheet/xlsx_io.dart';
import 'package:saber/pages/mail/mail_send_file.dart';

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
  if (name.toLowerCase().endsWith('.pptx')) {
    final bytes = await FileManager.readFile(path);
    if (bytes != null && context.mounted) {
      await openAttachmentBytes(context, name, bytes, openExternal: () async {
        final err = await Attachments.open(path);
        if (err != null) say(err);
      });
      return;
    }
  }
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

/// Wie [openAttachment], aber für Daten im Speicher (z. B. Mail-Anhänge).
/// [openExternal] übergibt an eine andere App.
Future<void> openAttachmentBytes(BuildContext context, String name, Uint8List bytes, {required Future<void> Function() openExternal}) async {
  final nav = Navigator.of(context);
  if (SpecialFiles.handles(name)) return SpecialFiles.open(context, name, bytes);
  if (await _openPresentation(context, name, bytes, openExternal)) return;
  switch (attachmentTypeOf(name)) {
    case AttachmentType.image || AttachmentType.pdf:
      await nav.push<void>(MaterialPageRoute(builder: (_) => AttachmentViewerPage.bytes(name: name, bytes: bytes, openExternal: openExternal)));
    case AttachmentType.word:
      await _importAndOpen(context, '', name, word: true, data: bytes);
    case AttachmentType.excel:
      await _importAndOpen(context, '', name, word: false, data: bytes);
    case AttachmentType.other:
      await openExternal();
  }
}

/// Eine .pptx-Datei direkt in Feder zeigen. Nur wenn die Datei nicht lesbar ist, geht sie an eine andere App.
Future<bool> _openPresentation(BuildContext context, String name, Uint8List bytes, Future<void> Function() openExternal) async {
  final lower = name.toLowerCase();
  if (!lower.endsWith('.pptx') && !lower.endsWith('.odp')) return false;
  final PptxDeck deck;
  try {
    deck = lower.endsWith('.odp') ? OdpImport.parse(bytes) : PptxImport.parse(bytes);
  } catch (e) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text('$e')));
    await openExternal();
    return true;
  }
  await PptxViewerPage.open(context, deck, name);
  return true;
}

Future<void> _importAndOpen(BuildContext context, String path, String name, {required bool word, Uint8List? data}) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final ok = await showDialog<bool>(useRootNavigator: false, 
    context: context,
    builder: (c) => AlertDialog(
      title: Text(word ? 'In Feder öffnen' : 'In Feder öffnen'),
      content: Text(
        word
            ? '„$name“ wird als Dokument in die Ablage (Ordner „Anhänge“) übernommen und geöffnet. Änderungen betreffen nur diese Kopie, nicht den Anhang.'
            : '„$name“ wird als Tabelle in die Ablage (Ordner „Anhänge“) übernommen und geöffnet. Änderungen betreffen nur diese Kopie, nicht den Anhang.',
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(c).pop(false), child: const Text('Abbrechen')),
        FilledButton(onPressed: () => Navigator.of(c).pop(true), child: const Text('Importieren und öffnen')),
      ],
    ),
  );
  if (ok != true) return;
  try {
    final bytes = data ?? await FileManager.readFile(path);
    if (bytes == null) {
      messenger?.showSnackBar(const SnackBar(content: Text('Der Anhang liegt nicht auf diesem Gerät (noch nicht synchronisiert?).')));
      return;
    }
    final base = name.replaceFirst(RegExp(r'\.(docx|xlsx)$', caseSensitive: false), '');
    final AblageDoc saved;
    if (word) {
      saved = await AblageDrop.add(FederKind.doc, AblageFolders.attachments, base, DocxImport.parse(bytes).doc.toJsonString());
    } else {
      saved = await AblageDrop.add(FederKind.sheet, AblageFolders.attachments, base, XlsxImport.parse(bytes).workbook.toJsonString());
    }
    if (!context.mounted) return;
    await openAblageFile(context, saved);
  } on DocxImportException catch (e) {
    messenger?.showSnackBar(SnackBar(content: Text(e.message)));
  } on XlsxException catch (e) {
    messenger?.showSnackBar(SnackBar(content: Text(e.message)));
  } catch (e) {
    messenger?.showSnackBar(SnackBar(content: Text('Das Öffnen ist fehlgeschlagen: $e')));
  }
}

/// Kopiert die PDF in einen Ordner der Lesestube (Kopie; das Original bleibt bestehen).
/// Ein Dialog zeigt alle Ordner der Lesestube mit ihren Unterordnern zur Auswahl.
Future<void> pdfToLibrary(BuildContext context, String name, Uint8List bytes) async {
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
    if (!context.mounted) return;
    final target = await showDialog<({PdfRoot root, String sub})>(
      context: context,
      builder: (_) => _LibraryFolderDialog(roots: [...lib.roots]),
    );
    if (target == null) return;
    final base = name.toLowerCase().endsWith('.pdf') ? name : '$name.pdf';
    await PdfLabNative.createIn(target.root.uri, base, bytes, sub: target.sub);
    await lib.rescan();
    messenger.showSnackBar(SnackBar(content: Text('In „${target.root.name}${target.sub.isEmpty ? '' : '/${target.sub}'}“ abgelegt.')));
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text('Übernahme fehlgeschlagen: $e')));
  }
}

/// Einfacher Betrachter für Bilder und PDFs aus den Anhängen.
class AttachmentViewerPage extends StatefulWidget {
  const AttachmentViewerPage({super.key, required this.path}) : name = null, initialBytes = null, openExternal = null;

  /// Anzeige von Daten im Speicher (z. B. Mail-Anhang).
  const AttachmentViewerPage.bytes({super.key, required String this.name, required Uint8List bytes, required Future<void> Function() this.openExternal})
    : path = '',
      initialBytes = bytes;

  final String path;
  final String? name;
  final Uint8List? initialBytes;
  final Future<void> Function()? openExternal;

  @override
  State<AttachmentViewerPage> createState() => _AttachmentViewerPageState();
}

class _AttachmentViewerPageState extends State<AttachmentViewerPage> {
  final _mirror = ScreenMirror();

  @override
  void dispose() {
    _mirror.dispose();
    super.dispose();
  }

  Uint8List? _bytes;
  String? _error;

  String get _name => widget.name ?? Attachments.originalName(widget.path);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (widget.initialBytes != null) {
      setState(() => _bytes = widget.initialBytes);
      return;
    }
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

  Future<void> _toLibrary(Uint8List bytes) => pdfToLibrary(context, _name, bytes);

  @override
  Widget build(BuildContext context) {
    final bytes = _bytes;
    final type = attachmentTypeOf(_name);
    return Scaffold(
      appBar: AppBar(
        title: Text(_name, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [ScrollActions(children: [
          if (bytes != null) _mirror.button(),
          if (type == AttachmentType.pdf && bytes != null)
            IconButton(
              key: const ValueKey('attachment-to-library'),
              tooltip: 'In Lesestube übernehmen',
              icon: const Icon(Icons.library_add_outlined),
              onPressed: () => _toLibrary(bytes),
            ),
          if (type == AttachmentType.pdf && bytes != null)
            IconButton(
              key: const ValueKey('attachment-pip'),
              tooltip: 'Als schwebendes Fenster',
              icon: const Icon(Icons.picture_in_picture_alt_outlined),
              onPressed: () {
                final nav = Navigator.of(context);
                if (PdfPip.show(bytes, _name)) nav.pop();
              },
            ),
          if (type == AttachmentType.pdf && bytes != null)
            PopupMenuButton<String>(
              key: const ValueKey('attachment-more'),
              tooltip: 'Drucken und Teilen',
              onSelected: (c) => switch (c) {
                'print' => PdfPrint.printPdf(context, bytes, _name),
                'mail' => sendFileByMail(context, _name, bytes),
                _ => PdfPrint.sharePdf(context, bytes, _name),
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'print', child: ListTile(leading: Icon(Icons.print_outlined), title: Text('Drucken …'))),
                PopupMenuItem(value: 'share', child: ListTile(leading: Icon(Icons.share_outlined), title: Text('Teilen …'))),
                PopupMenuItem(value: 'mail', child: ListTile(leading: Icon(Icons.forward_to_inbox_outlined), title: Text('Per E-Mail senden …'))),
              ],
            ),
          IconButton(
            tooltip: 'Mit anderer App öffnen',
            icon: const Icon(Icons.open_in_new),
            onPressed: () async {
              final ext = widget.openExternal;
              if (ext != null) {
                await ext();
                return;
              }
              final err = await Attachments.open(widget.path);
              if (err != null && context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
            },
          ),
        ])],
      ),
      body: _error != null
          ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!, textAlign: TextAlign.center)))
          : bytes == null
          ? const Center(child: CircularProgressIndicator())
          : type == AttachmentType.image
          // Fotos stehen auf dem zweiten Bildschirm vor Schwarz.
          ? _mirror.area(
              InteractiveViewer(maxScale: 8, child: Center(child: Image.memory(bytes, errorBuilder: (c, e, s) => const Text('Das Bild lässt sich nicht anzeigen.')))),
              background: Colors.black,
            )
          : _mirror.area(PdfViewer.data(bytes, sourceName: _name)),
    );
  }
}

/// Auswahl des Zielordners: alle Lesestuben-Ordner mit Unterordnern (bis zwei Ebenen) untereinander.
class _LibraryFolderDialog extends StatefulWidget {
  const _LibraryFolderDialog({required this.roots});

  final List<PdfRoot> roots;

  @override
  State<_LibraryFolderDialog> createState() => _LibraryFolderDialogState();
}

class _LibraryFolderDialogState extends State<_LibraryFolderDialog> {
  final _dirs = <String, List<String>>{};
  final _errors = <String, String>{};
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    await Future.wait([
      for (final r in widget.roots)
        PdfLabNative.listDirs(r.uri).then((l) => _dirs[r.uri] = l).catchError((Object e) {
          _errors[r.uri] = '$e';
          return <String>[];
        }),
    ]);
    if (mounted) setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('In welchen Ordner?'),
      content: SizedBox(
        width: 420,
        child: _loading
            ? const SizedBox(height: 80, child: Center(child: CircularProgressIndicator()))
            : ListView(
                shrinkWrap: true,
                children: [
                  for (final r in widget.roots) ...[
                    Padding(
                      padding: const EdgeInsets.only(top: 8, bottom: 2),
                      child: Text(r.name, style: Theme.of(context).textTheme.titleSmall),
                    ),
                    if (_errors[r.uri] != null) Text('Ordner nicht lesbar: ${_errors[r.uri]}', style: TextStyle(color: Theme.of(context).colorScheme.error)),
                    ListTile(
                      key: const ValueKey('lib-folder-default'),
                      dense: true,
                      leading: const Icon(Icons.create_new_folder_outlined),
                      title: Text((_dirs[r.uri] ?? const []).contains('Anhänge') ? 'Anhänge (empfohlen)' : 'Anhänge (neu anlegen, empfohlen)'),
                      onTap: () => Navigator.pop(context, (root: r, sub: 'Anhänge')),
                    ),
                    ListTile(
                      dense: true,
                      leading: const Icon(Icons.folder_outlined),
                      title: const Text('Hauptordner'),
                      onTap: () => Navigator.pop(context, (root: r, sub: '')),
                    ),
                    for (final d in _dirs[r.uri] ?? const <String>[])
                      if (d != 'Anhänge')
                        ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.only(left: 16.0 + 16 * '/'.allMatches(d).length, right: 16),
                          leading: const Icon(Icons.folder_open_outlined),
                          title: Text(d.split('/').last),
                          subtitle: d.contains('/') ? Text(d, maxLines: 1, overflow: TextOverflow.ellipsis) : null,
                          onTap: () => Navigator.pop(context, (root: r, sub: d)),
                        ),
                  ],
                ],
              ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Abbrechen'))],
    );
  }
}
