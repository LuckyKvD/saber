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

  static List<String> _walkDocs(String dir) {
    final r = Documents.list(dir);
    return [
      for (final d in r.docs) '$dir/$d',
      for (final f in r.folders) ..._walkDocs('$dir/$f'),
    ];
  }

  static List<String> _walkSheets(String dir) {
    final r = Sheets.list(dir);
    return [
      for (final d in r.files) '$dir/$d',
      for (final f in r.folders) ..._walkSheets('$dir/$f'),
    ];
  }

  Future<void> _load() async {
    final notes = <String>[];
    try {
      notes.addAll(await FileManager.getAllFiles());
    } catch (_) {}
    final docs = _walkDocs(Documents.root);
    final sheets = _walkSheets(Sheets.root);
    final all = <FederLink>[
      for (final p in notes)
        if (!Documents.isDocPath(p) && !p.startsWith('${Sheets.root}/') && !Attachments.isAttachmentPath(p)) FederLink(p),
      for (final p in docs) if (!p.contains('/Aus der Ablage/')) FederLink(p),
      for (final p in sheets) if (!p.contains('/Aus der Ablage/')) FederLink(p),
    ]..sort((a, b) => a.path.toLowerCase().compareTo(b.path.toLowerCase()));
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
    final q = _query.toLowerCase();
    final shown = [
      for (final l in _all ?? const <FederLink>[])
        if ((_kind == null || l.kind == _kind) && (q.isEmpty || l.path.toLowerCase().contains(q))) l,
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
                  : shown.isEmpty
                  ? const Center(child: Text('Nichts gefunden.'))
                  : ListView.builder(
                      itemCount: shown.length,
                      itemBuilder: (c, i) {
                        final l = shown[i];
                        return ListTile(
                          dense: true,
                          leading: Icon(_icon(l.kind)),
                          title: Text(l.label, maxLines: 1, overflow: TextOverflow.ellipsis),
                          subtitle: Text(l.path, maxLines: 1, overflow: TextOverflow.ellipsis),
                          onTap: () {
                            final page = int.tryParse(_page.text.trim());
                            final withPage = (l.kind == FederLinkKind.note || l.kind == FederLinkKind.diary) && page != null && page >= 1;
                            Navigator.of(context).pop(withPage ? FederLink(l.path, page: page - 1) : l);
                          },
                        );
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
