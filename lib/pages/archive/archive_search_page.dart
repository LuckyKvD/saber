import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:saber/data/archive/archive_search.dart';
import 'package:saber/data/archive/archive_search_service.dart';
import 'package:saber/data/archive/archive_session.dart';
import 'package:saber/pages/archive/archive_release.dart';
import 'package:saber/pages/archive/archive_viewer_page.dart';
import 'package:saber/pages/archive/archive_widgets.dart';

/// Volltextsuche im geöffneten Archiv.
class ArchiveSearchPage extends StatefulWidget {
  const ArchiveSearchPage({super.key, required this.session, this.initialQuery = ''});
  final ArchiveSession session;
  final String initialQuery;

  @override
  State<ArchiveSearchPage> createState() => _ArchiveSearchPageState();
}

class _ArchiveSearchPageState extends State<ArchiveSearchPage> with ClosesOnArchiveLock {
  @override
  ArchiveSession get archiveSession => widget.session;

  late final _input = TextEditingController(text: widget.initialQuery);
  ArchiveSearchService? _service;
  ArchiveResult? _result;
  String? _error;
  var _pending = 0;
  var _folder = '';
  DateTimeRange? _range;
  var _noText = false;
  var _sort = ArchiveSort.best;
  var _limit = 50;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    try {
      final service = await widget.session.searcher();
      if (!mounted) return;
      service.onIndexing = (pending) {
        if (!mounted) return;
        final finished = _pending > 0 && pending == 0;
        setState(() => _pending = pending);
        if (finished) _search();
      };
      _service = service;
      _search();
    } on Object {
      if (mounted) setState(() => _error = 'Der Suchindex lässt sich nicht öffnen.');
    }
  }

  @override
  void dispose() {
    _service?.onIndexing = null;
    _input.dispose();
    super.dispose();
  }

  ArchiveRequest get _request => ArchiveRequest(
    _input.text,
    folder: _folder,
    from: _range?.start.millisecondsSinceEpoch,
    to: _range == null ? null : DateTime(_range!.end.year, _range!.end.month, _range!.end.day + 1).millisecondsSinceEpoch,
    noText: _noText,
    sort: _sort,
    limit: _limit,
  );

  void _search() {
    _service?.search(_request, (r) {
      if (mounted) setState(() => _result = r);
    });
  }

  void _change(VoidCallback change) {
    widget.session.touch();
    setState(() {
      change();
      _limit = 50;
    });
    _search();
  }

  Future<void> _pickFolder() async {
    final folders = widget.session.catalog.folders;
    final pick = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Nur in diesem Ordner'),
        children: [
          SimpleDialogOption(onPressed: () => Navigator.pop(context, ''), child: const Text('Alle Ordner')),
          for (final f in folders) SimpleDialogOption(onPressed: () => Navigator.pop(context, f), child: Text(f)),
        ],
      ),
    );
    if (pick != null && mounted) _change(() => _folder = pick);
  }

  Future<void> _pickRange() async {
    final range = await showDateRangePicker(context: context, firstDate: DateTime(1980), lastDate: DateTime(2100), initialDateRange: _range);
    if (range != null && mounted) _change(() => _range = range);
  }

  Future<void> _open(ArchiveHit hit) async {
    final doc = widget.session.catalog.byId(hit.id);
    if (doc == null) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ArchiveViewerPage(session: widget.session, doc: doc, page: hit.page, terms: hit.terms),
      ),
    );
  }

  static String date(int ms) {
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    return '${d.day}.${d.month}.${d.year}';
  }

  Widget _chips() => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 12),
    child: Wrap(
      spacing: 8,
      runSpacing: 4,
      children: [
        InputChip(
          avatar: const Icon(Icons.folder_outlined, size: 18),
          label: Text(_folder.isEmpty ? 'Alle Ordner' : _folder),
          onPressed: _pickFolder,
          onDeleted: _folder.isEmpty ? null : () => _change(() => _folder = ''),
        ),
        InputChip(
          avatar: const Icon(Icons.date_range, size: 18),
          label: Text(_range == null ? 'Jeder Zeitraum' : '${date(_range!.start.millisecondsSinceEpoch)} – ${date(_range!.end.millisecondsSinceEpoch)}'),
          onPressed: _pickRange,
          onDeleted: _range == null ? null : () => _change(() => _range = null),
        ),
        FilterChip(label: const Text('Ohne durchsuchbaren Text'), selected: _noText, onSelected: (v) => _change(() => _noText = v)),
        PopupMenuButton<ArchiveSort>(
          onSelected: (v) => _change(() => _sort = v),
          itemBuilder: (context) => [for (final s in ArchiveSort.values) PopupMenuItem(value: s, child: Text(s.label))],
          child: Chip(avatar: const Icon(Icons.sort, size: 18), label: Text(_sort.label)),
        ),
      ],
    ),
  );

  Widget _snippet(ArchiveHit h) {
    final spans = <TextSpan>[];
    var at = 0;
    for (final m in h.marks) {
      if (m.start < at || m.end > h.snippet.length) continue;
      spans
        ..add(TextSpan(text: h.snippet.substring(at, m.start)))
        ..add(
          TextSpan(
            text: h.snippet.substring(m.start, m.end),
            style: const TextStyle(backgroundColor: Color(0x66FFD600), fontWeight: FontWeight.bold),
          ),
        );
      at = m.end;
    }
    spans.add(TextSpan(text: h.snippet.substring(at)));
    return Text.rich(TextSpan(children: spans), maxLines: 2, overflow: TextOverflow.ellipsis);
  }

  Widget _hit(ArchiveHit h) => ListTile(
    leading: const Icon(Icons.picture_as_pdf_outlined),
    title: Text(h.name),
    isThreeLine: h.snippet.isNotEmpty,
    subtitle: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Der ganze Ordnerpfad, ungekürzt.
        Text(h.folder.isEmpty ? 'Oberste Ebene' : h.folder.split('/').join(' › ')),
        Text(
          [
            if (h.nameDate != null) 'Laut Name ${date(h.nameDate!.millisecondsSinceEpoch)}',
            'Dateidatum ${date(h.modified)}',
            archiveSize(h.size),
            if (h.page > 0) 'Seite ${h.page}',
            if (h.noText) 'nur Name durchsuchbar',
            if (h.fuzzy) 'ähnlich',
          ].join(' · '),
        ),
        if (h.snippet.isNotEmpty) _snippet(h),
      ],
    ),
    onTap: () => _open(h),
  );

  List<Widget> _results() {
    final r = _result;
    if (r == null) return const [];
    if (r.failed) return const [ListTile(title: Text('Die Suche ist gescheitert. Ändere die Eingabe oder öffne die Suche neu.'))];
    if (_input.text.trim().isEmpty && !_noText) return const [ListTile(title: Text('Wörter, Wortteile, „genaue Folge“ oder -ausschließen eingeben.'))];
    return [
      if (r.hits.isEmpty && r.complete)
        ListTile(
          title: const Text('Nichts gefunden.'),
          subtitle: r.nameOnly == 0 ? null : Text('${r.nameOnly} Dokumente haben keinen durchsuchbaren Text und sind nur über den Namen auffindbar.'),
        ),
      if (r.total > 0) ListTile(dense: true, title: Text('${r.total} Treffer · ${r.millis} ms')),
      for (final h in r.hits) _hit(h),
      if (r.total > r.hits.length)
        TextButton(
          onPressed: () {
            _limit += 50;
            _search();
          },
          child: const Text('Mehr zeigen'),
        ),
      if (!r.complete) const ListTile(dense: true, title: Text('Suche auch ähnliche Schreibweisen …')),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final rows = _results();
    return Listener(
      onPointerDown: (_) => widget.session.touch(),
      child: Scaffold(
        appBar: AppBar(
          title: TextField(
            key: const Key('archive-search-input'),
            controller: _input,
            autofocus: true,
            autocorrect: false,
            enableSuggestions: false,
            enableIMEPersonalizedLearning: false,
            decoration: const InputDecoration(hintText: 'Suchen: a b · a ODER b · -ohne', border: InputBorder.none),
            onChanged: (_) => _change(() {}),
          ),
          actions: [
            if (_result?.hits.isNotEmpty ?? false)
              PopupMenuButton<ArchiveAction>(
                key: const Key('archive-hits-menu'),
                tooltip: 'Gezeigte Treffer weitergeben',
                onSelected: (a) => unawaited(
                  releaseDocuments(context, widget.session, a, [for (final h in _result!.hits) ?widget.session.catalog.byId(h.id)]),
                ),
                itemBuilder: (context) => [
                  for (final a in [ArchiveAction.share, ArchiveAction.export, ArchiveAction.library])
                    PopupMenuItem(value: a, child: Text('${a.label}: ${_result!.hits.length} Treffer')),
                ],
              ),
            if (_input.text.isNotEmpty)
              IconButton(
                tooltip: 'Eingabe löschen',
                onPressed: () {
                  _input.clear();
                  _change(() {});
                },
                icon: const Icon(Icons.close),
              ),
          ],
        ),
        body: Column(
          children: [
            _chips(),
            if (_pending > 0)
              ListTile(dense: true, leading: const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)), title: Text('Suchindex wird aufgebaut: noch $_pending Dokumente')),
            if (_error != null) ListTile(title: Text(_error!)),
            Expanded(
              child: ListView.builder(itemCount: rows.length, itemBuilder: (context, i) => rows[i]),
            ),
          ],
        ),
      ),
    );
  }
}
