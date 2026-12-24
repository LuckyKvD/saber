import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:saber/data/ablage/ablage_backend.dart';
import 'package:saber/data/ablage/ablage_import.dart';
import 'package:saber/data/archive/archive_import.dart';
import 'package:saber/data/archive/archive_inbox.dart';
import 'package:saber/data/archive/archive_platform.dart';
import 'package:saber/data/archive/archive_session.dart';
import 'package:saber/data/pdf_lab/pdf_lab_native.dart';
import 'package:saber/pages/archive/archive_widgets.dart';

/// Quelle wählen, Vorschau, Import mit Fortschritt, Bericht.
class ArchiveImportPage extends StatefulWidget {
  const ArchiveImportPage({super.key, required this.session, this.pickFolder = true, this.target = '', this.resume = false, this.shared, this.restore});
  final ArchiveSession session;
  final bool pickFolder;
  final String target;
  final bool resume;

  /// Von außen geteilte Dateien (Pfade im Cache).
  final List<String>? shared;

  /// Aus einem verschlüsselten Export gelesene Dokumente.
  final List<ArchiveCandidate>? restore;

  /// Alle Dateien unter einem gewählten Ordner als Kandidaten.
  static Future<List<ArchiveCandidate>> walk(String tree) async => [
    for (final c in await AblageImporter.walk(tree))
      ArchiveCandidate(source: tree, rel: c.rel, size: c.size, modified: c.modified, open: c.open),
  ];

  @override
  State<ArchiveImportPage> createState() => _ArchiveImportPageState();
}

class _ArchiveImportPageState extends State<ArchiveImportPage> {
  late final _target = TextEditingController(text: widget.target);
  var _keep = true;
  ArchivePlan? _plan;
  List<ArchiveCandidate> _files = const [];
  String? _tree;
  var _label = '';
  var _free = -1;
  String? _message = 'Quelle wird gelesen …';
  var _done = 0, _total = 0;
  var _running = false;
  ArchiveImportReport? _report;

  ArchiveSession get _s => widget.session;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _collect());
  }

  Future<void> _collect() async {
    try {
      final List<ArchiveCandidate> files;
      if (widget.restore != null) {
        files = widget.restore!;
      } else if (widget.shared != null) {
        files = [
          for (final path in widget.shared!)
            if (File(path).existsSync()) _shared(File(path)),
        ];
      } else if (widget.resume) {
        final job = _s.catalog.job!;
        _tree = job.source;
        _label = job.label;
        _target.text = job.target;
        _keep = job.keep;
        files = await ArchiveImportPage.walk(job.source);
      } else if (widget.pickFolder) {
        final tree = await _s.external(PdfLabNative.pickTree);
        if (tree == null) return _close();
        _tree = tree.uri;
        _label = tree.name;
        files = await ArchiveImportPage.walk(tree.uri);
      } else {
        final picked = await _s.external(AndroidArchiveKeystore.pickPdfs);
        if (picked.isEmpty) return _close();
        files = [
          for (final p in picked)
            ArchiveCandidate(source: p.uri, rel: p.name, size: p.size, modified: p.modified, open: () => SafSource(p.uri, p.size)),
        ];
      }
      if (!mounted || !_s.unlocked) return;
      _files = files;
      final plan = ArchivePlan.build(_s.catalog, files, target: _cleanTarget, keep: _keep);
      final free = await AndroidArchiveKeystore.freeSpace(_s.vault.config!.tree);
      if (!mounted) return;
      setState(() {
        _plan = plan;
        _free = free;
        _message = null;
      });
    } on Object {
      if (mounted) setState(() => _message = 'Die Quelle lässt sich nicht lesen. Ist sie noch eingesteckt und erlaubt?');
    }
  }

  /// Jede geteilte Datei ist eine eigene Quelle: gleiche Namen von Scannern
  /// sollen nie ein früheres Dokument als „neue Fassung“ ersetzen.
  static ArchiveCandidate _shared(File f) {
    final stat = f.statSync();
    final modified = stat.modified.millisecondsSinceEpoch;
    return ArchiveCandidate(
      source: 'teilen:$modified:${stat.size}',
      rel: f.uri.pathSegments.last,
      size: stat.size,
      modified: modified,
      open: () => FileSource(f),
    );
  }

  String get _cleanTarget => _target.text.split('/').map((p) => p.trim()).where((p) => p.isNotEmpty && p != '.' && p != '..').join('/');

  /// Ziel oder Struktur geändert: neu prüfen, was schon dort liegt.
  void _replan() {
    if (!_s.unlocked) return;
    setState(() => _plan = ArchivePlan.build(_s.catalog, _files, target: _cleanTarget, keep: _keep));
  }

  Future<void> _pickTarget() async {
    final folders = _s.catalog.folders;
    final picked = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Ordner im Archiv'),
        children: [
          SimpleDialogOption(onPressed: () => Navigator.pop(context, ''), child: const Text('Oberste Ebene')),
          for (final f in folders) SimpleDialogOption(onPressed: () => Navigator.pop(context, f), child: Text(f)),
        ],
      ),
    );
    if (picked == null || !mounted) return;
    _target.text = picked;
    _replan();
  }

  void _close() {
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _start() async {
    final plan = _plan!;
    final target = _cleanTarget;
    final keep = _keep;
    final tree = _tree;
    if (tree != null) _s.catalog.setJob(tree, _label, target, keep);
    setState(() {
      _running = true;
      _total = plan.todo.length;
    });
    _s.stopRequested = false;
    _s.progressLabel = 'Import';
    _s.progress.value = (done: 0, total: plan.todo.length);
    await _service(true);
    try {
      final report = await _s.runJob((catalog, files, key) async {
        final r = await ArchiveImporter(catalog, files, key, extractPdfPages).run(
          plan.todo,
          target: target,
          keepStructure: keep,
          stop: () => _s.stopRequested,
          onProgress: (d, t) {
            _s.progress.value = (done: d, total: t);
            // Zahl in der Benachrichtigung nachführen.
            if (d > 0 && d % 20 == 0) unawaited(_service(true, 'Archiv: Import $d von $t'));
            if (mounted) setState(() => _done = d);
          },
        );
        if (!r.stopped) catalog.clearJob();
        return r;
      });
      if (widget.shared != null && !report.stopped && report.failed.isEmpty) ArchiveInbox.done(widget.shared!);
      if (mounted) setState(() => _report = report);
    } on Object {
      if (mounted) setState(() => _message = 'Der Import ist abgebrochen. Du kannst ihn im Archiv fortsetzen.');
    } finally {
      _s.progress.value = null;
      await _service(false);
      if (mounted) setState(() => _running = false);
    }
  }

  /// Vordergrunddienst, damit Android den Import nicht beendet; ohne Dateinamen.
  Future<void> _service(bool on, [String text = 'Archiv: Import läuft']) async {
    try {
      final tree = _s.vault.config!.tree;
      await SafBackend.invoke(on ? 'ablSvcStart' : 'ablSvcStop', {'uri': tree, 'text': text});
    } on Object {
      // Import läuft auch ohne Dienst, solange Feder offen ist.
    }
  }

  Widget _preview(ArchivePlan p) {
    final enough = _free < 0 || _free > p.needed;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text('Neu: ${p.count(PlanState.fresh)}'),
        Text('Geändert: ${p.count(PlanState.changed)}'),
        Text('Schon vorhanden: ${p.count(PlanState.present)}'),
        Text('Nicht lesbar oder leer: ${p.count(PlanState.unreadable)}'),
        if (p.others > 0) Text('Andere Dateien (bleiben außen vor): ${p.others}'),
        Text('Zu importieren: ${archiveSize(p.bytes)}'),
        Text(_free < 0 ? 'Freier Platz: unbekannt' : 'Freier Platz: ${archiveSize(_free)}', style: enough ? null : TextStyle(color: Theme.of(context).colorScheme.error)),
        if (!enough) const Text('Der Platz reicht wahrscheinlich nicht.'),
        const SizedBox(height: 8),
        const Text('Übersprungen wird nur, was mit gleichem Inhalt und Namen schon im selben Ordner liegt. Kopien in anderen Ordnern bleiben erhalten.'),
        if (widget.restore == null)
          TextField(
          controller: _target,
          onChanged: (_) => _replan(),
          decoration: InputDecoration(
            labelText: 'Zielordner im Archiv (leer = oberste Ebene)',
            suffixIcon: IconButton(tooltip: 'Vorhandenen Ordner wählen', onPressed: _pickTarget, icon: const Icon(Icons.folder_open)),
          ),
        ),
        if (widget.shared == null && widget.restore == null)
          SwitchListTile(
            value: _keep,
            onChanged: (v) {
              _keep = v;
              _replan();
            },
            title: const Text('Ordnerstruktur der Quelle behalten'),
          ),
        const Text('Es wird nur kopiert. Die Originale bleiben, wo sie sind.'),
        const SizedBox(height: 12),
        FilledButton(key: const Key('archive-import-start'), onPressed: p.todo.isEmpty || !enough ? null : _start, child: Text('${p.todo.length} PDFs importieren')),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final report = _report;
    final Widget body;
    if (report != null) {
      body = ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(report.title, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          SelectableText(report.lines.take(500).join('\n')),
        ],
      );
    } else if (_running) {
      body = Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            LinearProgressIndicator(value: _total == 0 ? null : _done / _total),
            const SizedBox(height: 12),
            Text('$_done von $_total'),
            const SizedBox(height: 12),
            OutlinedButton(
              onPressed: _s.stopRequested ? null : () => setState(() => _s.stopRequested = true),
              child: Text(_s.stopRequested ? 'Hält nach dieser Datei an …' : 'Anhalten'),
            ),
          ],
        ),
      );
    } else if (_message != null) {
      body = Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_message!, textAlign: TextAlign.center)));
    } else {
      body = _preview(_plan!);
    }
    return Listener(
      onPointerDown: (_) => _s.touch(),
      child: Scaffold(appBar: AppBar(title: const Text('Ins Archiv importieren')), body: body),
    );
  }
}
