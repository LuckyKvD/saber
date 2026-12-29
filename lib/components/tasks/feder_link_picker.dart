import 'package:saber/components/folder_list.dart';
import 'package:saber/data/ablage/ablage_store.dart';
import 'package:saber/data/ablage/ablage_feder.dart';
import 'package:saber/data/ablage/ablage_ref.dart';
import 'package:saber/components/theming/feder_context_menu.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/attachments.dart';
import 'package:saber/data/documents.dart';
import 'package:saber/data/feder_link.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/sheets.dart';

/// Lässt einen Feder-Inhalt (Notiz, Tagebuch, Dokument, Tabelle) für einen Verweis wählen.
Future<FederLink?> pickFederLink(BuildContext context) => showDialog<FederLink>(useRootNavigator: false, 
  context: context,
  builder: (_) => const _FederLinkDialog(),
);

class _FederLinkDialog extends StatefulWidget {
  const _FederLinkDialog();

  @override
  State<_FederLinkDialog> createState() => _FederLinkDialogState();
}

class _FederLinkDialogState extends State<_FederLinkDialog> {
  List<FederLink>? _all;
  FederLinkKind? _kind;
  var _query = '';
  final _folders = <String, String>{};

  /// Ablage: Ordner der Datei; sonst der Ordner aus dem Pfad.
  String _folderOf(FederLink l) {
    final ablage = _folders[l.path];
    if (ablage != null) return ablage;
    final cut = l.path.lastIndexOf('/');
    return cut > 0 ? l.path.substring(1, cut) : '';
  }
  final _page = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _page.dispose();
    super.dispose();
  }

  FederLink _ablage(AblageDoc d) {
    final ref = AblageRef.of(d);
    _folders[ref] = d.folder;
    return FederLink(ref);
  }

  Future<void> _load() async {
    final notes = <String>[];
    try {
      notes.addAll(await FileManager.getAllFiles());
    } catch (_) {}
    final all = <FederLink>[
      for (final p in notes)
        if (!Documents.isDocPath(p) && !p.startsWith('${Sheets.root}/') && !Attachments.isAttachmentPath(p)) FederLink(p),
      for (final d in [...await AblageRef.list(FederKind.doc), ...await AblageRef.list(FederKind.sheet)]) _ablage(d),
    ]..sort((a, b) => a.label.toLowerCase().compareTo(b.label.toLowerCase()));
    if (mounted) setState(() => _all = all);
  }

  static IconData _icon(FederLinkKind k) => switch (k) {
    FederLinkKind.note => Icons.sticky_note_2_outlined,
    FederLinkKind.diary => Icons.menu_book_outlined,
    FederLinkKind.doc => Icons.description_outlined,
    FederLinkKind.sheet => Icons.table_chart_outlined,
    FederLinkKind.file => Icons.attach_file,
  };

  static String _kindName(FederLinkKind k) => switch (k) {
    FederLinkKind.note => 'Notizen',
    FederLinkKind.diary => 'Tagebuch',
    FederLinkKind.doc => 'Dokumente',
    FederLinkKind.sheet => 'Tabellen',
    FederLinkKind.file => 'Anhänge',
  };

  @override
  Widget build(BuildContext context) {
    final shown = [
      for (final l in _all ?? const <FederLink>[])
        if (_kind == null || l.kind == _kind) l,
    ];
    return AlertDialog(
      title: const Text('Mit Feder-Inhalt verknüpfen'),
      content: SizedBox(
        width: 380,
        height: 500,
        child: Column(
          children: [
            TextField(contextMenuBuilder: federContextMenu, 
              key: const Key('link-search'),
              decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Suchen'),
              onChanged: (v) => setState(() => _query = v),
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 40,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(label: const Text('Alle'), selected: _kind == null, onSelected: (_) => setState(() => _kind = null)),
                  ),
                  for (final k in FederLinkKind.values.where((k) => k != FederLinkKind.file))
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(label: Text(_kindName(k)), selected: _kind == k, onSelected: (_) => setState(() => _kind = k)),
                    ),
                ],
              ),
            ),
            Expanded(
              child: _all == null
                  ? const Center(child: CircularProgressIndicator())
                  : FolderList<FederLink>(
                      // Die Suche steht oben im Dialog und geht durch alle Ordner.
                      query: _query,
                      items: shown,
                      folder: _folderOf,
                      label: (l) => l.label,
                      icon: (l) => _icon(l.kind),
                      onPick: (l) {
                        final page = int.tryParse(_page.text.trim());
                        final withPage = (l.kind == FederLinkKind.note || l.kind == FederLinkKind.diary) && page != null && page >= 1;
                        Navigator.of(context).pop(withPage ? FederLink(l.path, page: page - 1) : l);
                      },
                    ),
            ),
            TextField(contextMenuBuilder: federContextMenu, 
              key: const Key('link-page'),
              controller: _page,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Seite (optional, nur Notizen)', isDense: true),
            ),
          ],
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Abbrechen'))],
    );
  }
}
