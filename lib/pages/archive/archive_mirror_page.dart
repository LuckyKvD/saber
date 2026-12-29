import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:saber/data/ablage/ablage_backend.dart';
import 'package:saber/data/archive/archive_import.dart';
import 'package:saber/data/archive/archive_mirror.dart';
import 'package:saber/data/archive/archive_platform.dart';
import 'package:saber/data/archive/archive_session.dart';
import 'package:saber/data/pdf_lab/pdf_lab_native.dart';
import 'package:saber/pages/archive/archive_import_page.dart';
import 'package:saber/pages/archive/archive_widgets.dart';

/// Gemerkten Ordner vergleichen, Vorschau, abgleichen.
class ArchiveMirrorPage extends StatefulWidget {
  const ArchiveMirrorPage({super.key, required this.session, this.target = ''});
  final ArchiveSession session;

  /// Ziel beim ersten Einrichten.
  final String target;

  @override
  State<ArchiveMirrorPage> createState() => _ArchiveMirrorPageState();
}

class _ArchiveMirrorPageState extends State<ArchiveMirrorPage> {
  ({String source, String label, String target, bool keep})? _mirror;
  ArchiveMirrorPlan? _plan;
  String? _message = 'Ordner wird verglichen …';
  String? _report;
  final _delete = <String>{};
  var _running = false;

  ArchiveSession get _s => widget.session;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_collect()));
  }

  Future<void> _collect({bool choose = false}) async {
    try {
      var mirror = _s.catalog.mirror;
      if (mirror == null || choose) {
        final tree = await _s.external(PdfLabNative.pickTree);
        if (tree == null) {
          if (mirror == null && mounted) Navigator.of(context).pop();
          return;
        }
        if (!_s.unlocked) return;
        mirror = (source: tree.uri, label: tree.name, target: widget.target, keep: true);
        _s.catalog.setMirror(mirror.source, mirror.label, mirror.target, mirror.keep);
      }
      if (mounted) {
        setState(() {
          _mirror = mirror;
          _plan = null;
          _report = null;
          _delete.clear();
          _message = 'Ordner wird verglichen …';
        });
      }
      final files = await ArchiveImportPage.walk(mirror.source);
      if (!mounted || !_s.unlocked) return;
      final plan = await ArchiveMirrorPlan.build(_s.catalog, mirror.source, files, target: mirror.target, keep: mirror.keep);
      if (!mounted) return;
      setState(() {
        _plan = plan;
        _message = null;
      });
    } on Object {
      if (mounted) setState(() => _message = 'Der Ordner lässt sich nicht lesen. Es wurde nichts geändert.');
    }
  }

  Future<void> _start() async {
    final plan = _plan!;
    final mirror = _mirror!;
    if (_s.importing) return;
    setState(() {
      _running = true;
      _message = 'Wird abgeglichen …';
    });
    _s.stopRequested = false;
    // Stand in der Sitzung: so ist er auch nach dem Sperren wieder zu sehen.
    _s.progressLabel = 'Abgleich';
    _s.progress.value = (done: 0, total: plan.todo.length);
    await _service(true);
    try {
      final trash = [for (final g in plan.gone) if (_delete.contains(g.doc.id)) g.doc.id];
      final report = await _s.runJob((catalog, files, key) async {
        plan.applyMoves(catalog, mirror.source);
        final r = await ArchiveImporter(catalog, files, key, extractPdfPages).run(
          plan.todo,
          target: mirror.target,
          keepStructure: mirror.keep,
          stop: () => _s.stopRequested,
          onProgress: (d, t) {
            _s.progress.value = (done: d, total: t);
            // Zahl in der Benachrichtigung nachführen.
            if (d > 0 && d % 20 == 0) unawaited(_service(true, 'Archiv: Abgleich $d von $t'));
          },
        );
        if (!r.stopped && trash.isNotEmpty) catalog.trash(trash, DateTime.now().millisecondsSinceEpoch);
        return r;
      });
      if (mounted) {
        setState(() {
          _message = null;
          _report = '${report.title} · ${plan.moves.length} nachgezogen · ${report.stopped ? 0 : trash.length} in den Papierkorb\n\n${report.lines.take(500).join('\n')}';
        });
      }
    } on Object {
      if (mounted) setState(() => _message = 'Der Abgleich ist abgebrochen. Starte ihn einfach noch einmal.');
    } finally {
      _s.progress.value = null;
      await _service(false);
      if (mounted) setState(() => _running = false);
    }
  }

  Future<void> _service(bool on, [String text = 'Archiv: Abgleich läuft']) async {
    try {
      await SafBackend.invoke(on ? 'ablSvcStart' : 'ablSvcStop', {'uri': _s.vault.config!.tree, 'text': text});
    } on Object {
      // Läuft auch ohne Dienst, solange Feder offen ist.
    }
  }

  Widget _preview(ArchiveMirrorPlan p, ({String source, String label, String target, bool keep}) m) => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      Text('Ordner: ${m.label}', style: Theme.of(context).textTheme.titleMedium),
      Text('Ziel im Archiv: ${m.target.isEmpty ? 'oberste Ebene' : m.target}'),
      TextButton.icon(
        key: const Key('mirror-choose'),
        onPressed: _running ? null : () => unawaited(_collect(choose: true)),
        icon: const Icon(Icons.folder_open),
        label: const Text('Anderen Ordner wählen'),
      ),
      if (p.empty)
        const Text('Im Ordner liegt kein PDF. Ist er noch da und eingesteckt? Es wird nichts geändert.')
      else ...[
        Text('Neu: ${p.fresh}'),
        Text('Geändert (neue Fassung): ${p.changed}'),
        Text('Umbenannt oder verschoben: ${p.moves.length}'),
        Text('Unverändert: ${p.unchanged}'),
        for (final x in p.moves.take(50)) Text('↪ ${x.oldRel} → ${x.file.rel}'),
        if (p.gone.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text('Nicht mehr im Ordner: ${p.gone.length}', style: Theme.of(context).textTheme.titleSmall),
          const Text('Nur Angehaktes geht in den Papierkorb, alles andere bleibt.'),
          CheckboxListTile(
            key: const Key('mirror-all'),
            title: const Text('Alle anhaken'),
            value: _delete.length == p.gone.length,
            onChanged: (v) => setState(() {
              _delete.clear();
              if (v == true) _delete.addAll(p.gone.map((g) => g.doc.id));
            }),
          ),
          for (final g in p.gone)
            CheckboxListTile(
              title: Text(g.doc.name),
              subtitle: Text(g.rel),
              value: _delete.contains(g.doc.id),
              onChanged: (v) => setState(() => v == true ? _delete.add(g.doc.id) : _delete.remove(g.doc.id)),
            ),
        ],
        const SizedBox(height: 12),
        FilledButton(
          key: const Key('mirror-start'),
          onPressed: _running || (p.todo.isEmpty && p.moves.isEmpty && _delete.isEmpty) ? null : _start,
          child: Text(p.nothing ? 'Alles ist auf dem Stand' : 'Abgleichen'),
        ),
      ],
    ],
  );

  @override
  Widget build(BuildContext context) {
    final Widget body;
    if (_report != null) {
      body = ListView(padding: const EdgeInsets.all(16), children: [SelectableText(_report!)]);
    } else if (_message != null) {
      body = Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_message!, textAlign: TextAlign.center),
              if (_running)
                ArchiveImportProgress(session: _s)
              else if (_message!.endsWith('…'))
                const Padding(padding: EdgeInsets.all(16), child: LinearProgressIndicator()),
              if (_running) TextButton(onPressed: () => _s.stopRequested = true, child: const Text('Anhalten')),
            ],
          ),
        ),
      );
    } else {
      body = _preview(_plan!, _mirror!);
    }
    return Listener(
      onPointerDown: (_) => _s.touch(),
      child: Scaffold(appBar: AppBar(title: const Text('Ordner abgleichen')), body: body),
    );
  }
}
