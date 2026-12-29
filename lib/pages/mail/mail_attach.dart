import 'package:saber/data/diary_export.dart';
import 'package:saber/components/theming/feder_context_menu.dart';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/folder_list.dart';
import 'package:saber/data/ablage/ablage_feder.dart';
import 'package:saber/data/ablage/ablage_ref.dart';
import 'package:saber/data/ablage/ablage_service.dart';
import 'package:saber/data/ablage/ablage_browse.dart';
import 'package:saber/data/ablage/ablage_store.dart';
import 'package:saber/pages/ablage_use_ui.dart';
import 'package:saber/data/doc_export.dart';
import 'package:saber/data/documents.dart';
import 'package:saber/data/editor/editor_core_info.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/mail/mail_compose.dart';
import 'package:saber/data/mail/mail_db.dart';
import 'package:saber/data/mail/mail_sync.dart';
import 'package:saber/data/news/news_cache.dart';
import 'package:saber/data/news/nextcloud_news.dart';
import 'package:saber/data/pdf_lab/pdf_lab_native.dart';
import 'package:saber/data/pdf_library/pdf_library.dart';
import 'package:saber/data/sheet/sheet_model.dart';
import 'package:saber/data/sheet/sheet_pdf.dart';
import 'package:saber/data/sheet/xlsx_io.dart';
import 'package:saber/pages/editor/editor.dart';
import 'package:saber/pages/mail/mail_image.dart';

/// Ergebnis: neue Anhänge und/oder Text, der in die Mail eingefügt wird.
typedef AttachResult = ({List<ComposeAttachment> attachments, ({String text, String? link})? insertText});

/// Auswahl: Datei vom Gerät, Feder-Notiz/Dokument/Tabelle, PDF aus der Lesestube, News-Artikel.
Future<AttachResult?> showMailAttachMenu(BuildContext context, {required MailDb db}) async {
  final choice = await showModalBottomSheet<String>(useRootNavigator: false, 
    context: context,
    builder: (ctx) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(leading: const Icon(Icons.folder_open), title: const Text('Datei vom Gerät'), onTap: () => Navigator.pop(ctx, 'file')),
          ListTile(key: const Key('mail-attach-ablage'), leading: const Icon(Icons.inventory_2_outlined), title: const Text('Datei aus der Ablage'), onTap: () => Navigator.pop(ctx, 'ablage')),
          ListTile(leading: const Icon(Icons.photo_library_outlined), title: const Text('Bild (Galerie, Google Fotos, Ente …) bearbeiten'), onTap: () => Navigator.pop(ctx, 'image')),
          ListTile(leading: const Icon(Icons.draw_outlined), title: const Text('Feder-Notiz (als PDF)'), onTap: () => Navigator.pop(ctx, 'note')),
          ListTile(leading: const Icon(Icons.description_outlined), title: const Text('Feder-Dokument (Word oder PDF)'), onTap: () => Navigator.pop(ctx, 'doc')),
          ListTile(leading: const Icon(Icons.table_chart_outlined), title: const Text('Feder-Tabelle (Excel oder PDF)'), onTap: () => Navigator.pop(ctx, 'sheet')),
          ListTile(leading: const Icon(Icons.menu_book_outlined), title: const Text('PDF aus der Lesestube'), onTap: () => Navigator.pop(ctx, 'pdf')),
          ListTile(leading: const Icon(Icons.newspaper_outlined), title: const Text('News-Artikel einfügen (Link oder Text)'), onTap: () => Navigator.pop(ctx, 'news')),
        ],
      ),
    ),
  );
  if (choice == null || !context.mounted) return null;
  try {
    switch (choice) {
      case 'file':
        final files = await FilePicker.pickFiles();
        final list = <ComposeAttachment>[];
        for (final f in files) {
          final bytes = await f.readAsBytes();
          list.add(ComposeAttachment(f.name, bytes));
        }
        return (attachments: list, insertText: null);
      case 'ablage':
        final store = await AblageService.open();
        final scan = await store.scan(cloudOnlyOk: true);
        final docs = [
          for (final d in scan.docs)
            if (d.deleted == 0 && !d.conflictCopy) d,
        ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
        if (!context.mounted) return null;
        final d = await pickInFolders<AblageDoc>(context, title: 'Datei aus der Ablage', items: [for (final d in docs) if (!AblageBrowse.isMarker(d)) d], folder: (d) => d.folder, label: (d) => d.name);
        if (d == null) return null;
        if (!scan.isLocal(d)) await AblageService.fetchContent(d);
        final bytes = await store.readAll(d);
        if (bytes.length != d.size || sha256.convert(bytes).toString() != d.sha256) {
          throw const AblageException('Der entschlüsselte Inhalt passt nicht zur Prüfsumme.');
        }
        final out = readableForMail((name: d.name, bytes: bytes));
        return (attachments: [ComposeAttachment(out.name, out.bytes)], insertText: null);
      case 'image':
        final r = await pickAndEditMailImage(context, defaultWidth: 1200);
        if (r == null) return null;
        return (attachments: [ComposeAttachment('Bild-${DateTime.now().millisecondsSinceEpoch ~/ 1000}.${r.ext}', r.bytes, mime: r.mime)], insertText: null);
      case 'note':
        final path = await _pickFederFile(context, 'Notiz wählen', Editor.extension);
        if (path == null || !context.mounted) return null;
        final info = await EditorCoreInfo.loadFromFilePath(path);
        if (!context.mounted) return null;
        final pdf = await DiaryExport.notePdf(info, context);
        return (attachments: [ComposeAttachment('${_base(path)}.pdf', Uint8List.fromList(await pdf.save()), mime: 'application/pdf')], insertText: null);
      case 'doc':
        final ref = await _pickAblageRef(context, 'Dokument wählen', FederKind.doc);
        if (ref == null || !context.mounted) return null;
        final asPdf = await _askFormat(context, 'Word (.docx)', 'PDF');
        if (asPdf == null) return null;
        final doc = FederDoc.fromJsonString(await _readRef(ref));
        final name = AblageRef.title(ref);
        if (asPdf) {
          return (attachments: [ComposeAttachment('$name.pdf', await PdfExport.build(doc), mime: 'application/pdf')], insertText: null);
        }
        final f = await DocxExport.build(name, doc);
        return (attachments: [ComposeAttachment('$name.docx', await f.readAsBytes())], insertText: null);
      case 'sheet':
        final ref = await _pickAblageRef(context, 'Tabelle wählen', FederKind.sheet);
        if (ref == null || !context.mounted) return null;
        final asPdf = await _askFormat(context, 'Excel (.xlsx)', 'PDF');
        if (asPdf == null) return null;
        final wb = Workbook.fromJsonString(await _readRef(ref));
        final name = AblageRef.title(ref);
        if (asPdf) {
          return (attachments: [ComposeAttachment('$name.pdf', await SheetPdf.build(wb, SheetPrintOptions(), si: 0), mime: 'application/pdf')], insertText: null);
        }
        return (attachments: [ComposeAttachment('$name.xlsx', XlsxExport.build(wb))], insertText: null);
      case 'pdf':
        final lib = PdfLibrary.instance;
        await lib.load();
        if (!context.mounted) return null;
        final b = await pickInFolders<PdfBook>(context, title: 'PDF wählen', items: lib.sorted(lib.pdfBooks), folder: (b) => b.folder, label: (b) => b.title, icon: (_) => Icons.picture_as_pdf_outlined);
        if (b == null) return null;
        return (attachments: [ComposeAttachment(b.fileName, await PdfLabNative.read(b.uri), mime: 'application/pdf')], insertText: null);
      case 'news':
        final cache = NewsCache(FileNewsStore());
        await cache.load();
        final seen = <int>{};
        final items = [
          for (final l in cache.lists.values)
            for (final i in l.items)
              if (seen.add(i.id)) i,
        ]..sort((a, b) => (b.published ?? DateTime(0)).compareTo(a.published ?? DateTime(0)));
        if (!context.mounted) return null;
        final item = await _pickFromList<NewsItem>(context, 'Artikel wählen', items, (i) => i.title, (i) => i.author);
        if (item == null || !context.mounted) return null;
        final full = await _askFormat(context, 'Nur Link', 'Ganzer Text');
        if (full == null) return null;
        if (!full) return (attachments: const <ComposeAttachment>[], insertText: (text: item.title.isEmpty ? item.url : item.title, link: item.url));
        return (attachments: const <ComposeAttachment>[], insertText: (text: '${item.title}\n${item.url}\n\n${htmlToText(item.body)}\n', link: null));
    }
  } catch (e) {
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Übernahme fehlgeschlagen: $e')));
  }
  return null;
}

String _base(String path) => path.substring(path.lastIndexOf('/') + 1);

/// true = zweite Möglichkeit, false = erste, null = abgebrochen.
Future<bool?> _askFormat(BuildContext context, String first, String second) => showModalBottomSheet<bool>(useRootNavigator: false, 
  context: context,
  builder: (ctx) => SafeArea(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ListTile(title: Text(first), onTap: () => Navigator.pop(ctx, false)),
        ListTile(title: Text(second), onTap: () => Navigator.pop(ctx, true)),
      ],
    ),
  ),
);

Future<String?> _pickAblageRef(BuildContext context, String title, FederKind kind) async {
  final docs = await AblageRef.list(kind);
  if (!context.mounted) return null;
  final d = await pickInFolders<AblageDoc>(context, title: title, items: docs, folder: (d) => d.folder, label: (d) => AblageRef.title(d.name));
  return d == null ? null : AblageRef.of(d);
}

Future<String> _readRef(String ref) async => await AblageRef.read(ref) ?? (throw const FormatException('Die Datei liegt nur in der Cloud. Bitte zuerst in der Ablage laden.'));

/// Feder-Dateien einer Endung, als Pfad ohne Endung.
Future<String?> _pickFederFile(BuildContext context, String title, String ext) async {
  final all = await FileManager.getAllFiles(includeExtensions: true);
  final paths = [for (final p in all) if (p.endsWith(ext)) p.substring(0, p.length - ext.length)]..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
  if (!context.mounted) return null;
  // Pfade beginnen mit „/“; der Ordner ist alles dazwischen.
  return pickInFolders<String>(context, title: title, items: paths, folder: (p) => p.lastIndexOf('/') > 0 ? p.substring(1, p.lastIndexOf('/')) : '', label: _base);
}

/// Auswahlliste mit Suche.
Future<T?> _pickFromList<T>(BuildContext context, String title, List<T> items, String Function(T) label, String Function(T) sub) {
  return showModalBottomSheet<T>(useRootNavigator: false, 
    context: context,
    isScrollControlled: true,
    builder: (ctx) {
      var q = '';
      return StatefulBuilder(
        builder: (ctx, setState) {
          final list = q.isEmpty ? items : items.where((i) => '${label(i)} ${sub(i)}'.toLowerCase().contains(q)).toList();
          return SafeArea(
            child: Padding(
              padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.85),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Padding(padding: const EdgeInsets.all(12), child: Text(title, style: Theme.of(ctx).textTheme.titleMedium)),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: TextField(contextMenuBuilder: federContextMenu, 
                        decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Suchen', isDense: true),
                        onChanged: (v) => setState(() => q = v.trim().toLowerCase()),
                      ),
                    ),
                    Flexible(
                      child: list.isEmpty
                          ? const Padding(padding: EdgeInsets.all(24), child: Text('Nichts gefunden.'))
                          : ListView.builder(
                              shrinkWrap: true,
                              itemCount: list.length,
                              itemBuilder: (_, i) => ListTile(
                                dense: true,
                                title: Text(label(list[i]), maxLines: 1, overflow: TextOverflow.ellipsis),
                                subtitle: sub(list[i]).isEmpty ? null : Text(sub(list[i]), maxLines: 1, overflow: TextOverflow.ellipsis),
                                onTap: () => Navigator.pop(ctx, list[i]),
                              ),
                            ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      );
    },
  );
}
