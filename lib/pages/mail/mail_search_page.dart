import 'package:saber/components/theming/feder_edit_bar.dart';
import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:saber/data/mail/mail_account.dart';
import 'package:saber/data/mail/mail_color.dart';
import 'package:saber/data/mail/mail_db.dart';
import 'package:saber/data/mail/mail_sync.dart';
import 'package:saber/pages/mail/mail_actions.dart';
import 'package:saber/pages/mail/mail_read_page.dart';

/// Suche: sofort in den geladenen Kopfzeilen (Absender, Empfänger, Betreff),
/// auf Wunsch zusätzlich auf dem Server (auch ältere Mails, optional im Text).
class MailSearchPage extends StatefulWidget {
  const MailSearchPage({super.key, required this.account, required this.db, required this.folders, this.folder, this.allAccounts = const []});

  /// Sammeleingang: Suche über alle diese Konten (lokal überall, auf dem Server in den Posteingängen).
  final List<MailAccount> allAccounts;

  final MailAccount account;
  final MailDb db;
  final List<MailFolder> folders;
  final MailFolder? folder;

  @override
  State<MailSearchPage> createState() => _MailSearchPageState();
}

class _MailSearchPageState extends State<MailSearchPage> {
  final _query = TextEditingController();
  late final _queryFocus = FocusNode()..addListener(() => setState(() {}));
  late var _onlyFolder = widget.folder != null;
  var _fullText = false;
  var _allFolders = true;
  List<({String path, int count, String? error})> _report = const [];
  List<MailHeader> _local = const [];
  List<MailHeader>? _server;
  var _searching = false;
  String? _error;
  Timer? _debounce;

  @override
  void dispose() {
    _debounce?.cancel();
    _query.dispose();
    _queryFocus.dispose();
    super.dispose();
  }

  void _onQueryChanged() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 250), _runLocal);
  }

  void _runLocal() {
    final q = _query.text.trim();
    setState(() {
      _server = null;
      _error = null;
      if (q.length < 2) {
        _local = const [];
      } else if (widget.allAccounts.isNotEmpty) {
        _local = [for (final a in widget.allAccounts.where((a) => a.inUnified)) ...widget.db.search(a.id, q)]..sort((a, b) => b.date.compareTo(a.date));
      } else {
        _local = widget.db.search(widget.account.id, q, path: _onlyFolder ? widget.folder?.path : null);
      }
    });
  }

  MailAccount _accOf(MailHeader h) => widget.allAccounts.where((a) => a.id == h.acc).firstOrNull ?? widget.account;

  Future<void> _runServer() async {
    final q = _query.text.trim();
    final f = widget.folder;
    if (q.length < 2 || (f == null && widget.allAccounts.isEmpty)) return;
    setState(() {
      _searching = true;
      _error = null;
    });
    try {
      final List<MailHeader> res;
      final report = <({String path, int count, String? error})>[];
      if (widget.allAccounts.isNotEmpty) {
        res = [];
        for (final a in widget.allAccounts.where((a) => a.inUnified)) {
          final folders = widget.db.folders(a.id);
          final paths = _allFolders ? [for (final x in folders) x.path] : [for (final x in folders.where((x) => x.flags == 'inbox')) x.path];
          if (paths.isEmpty) continue;
          final r = await MailSync(a, widget.db).serverSearchFolders(paths, q, fullText: _fullText);
          res.addAll(r.headers);
          report.addAll(r.report);
        }
        res.sort((a, b) => b.date.compareTo(a.date));
      } else if (_allFolders) {
        final paths = [for (final x in widget.db.folders(widget.account.id)) x.path];
        final r = await MailSync(widget.account, widget.db).serverSearchFolders(paths.isEmpty ? [f!.path] : paths, q, fullText: _fullText);
        res = r.headers;
        report.addAll(r.report);
      } else {
        res = await MailSync(widget.account, widget.db).serverSearch(f!.path, q, fullText: _fullText);
        report.add((path: f.path, count: res.length, error: null));
      }
      _report = report;
      if (mounted) setState(() => _server = res);
    } catch (e) {
      if (mounted) setState(() => _error = 'Serversuche fehlgeschlagen: $e');
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  String _date(DateTime d) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(d.day)}.${two(d.month)}.${d.year % 100}';
  }

  Widget _tile(MailHeader h, {bool showFolder = false}) => MailColors.strip(MailColors.of(_accOf(h)), ListTile(
    dense: true,
    title: Row(
      children: [
        Expanded(child: Text(h.fromLabel, maxLines: 1, overflow: TextOverflow.ellipsis, style: h.seen ? null : const TextStyle(fontWeight: FontWeight.bold))),
        Text(_date(h.date), style: Theme.of(context).textTheme.bodySmall),
      ],
    ),
    subtitle: Text(
      '${showFolder ? '${h.path} · ' : ''}${h.subject.isEmpty ? '(kein Betreff)' : h.subject}',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    ),
    onTap: () async {
      final sync = MailSync(_accOf(h), widget.db);
      final plan = await Navigator.of(context).push<PlannedMailAction>(MaterialPageRoute(builder: (_) => MailReadPage(sync: sync, header: h)));
      if (plan == null) return;
      try {
        await plan.run(sync);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(plan.doneText)));
          setState(() {
            _local = _local.where((x) => !(x.acc == h.acc && x.path == h.path && x.uid == h.uid)).toList();
            _server = _server?.where((x) => !(x.acc == h.acc && x.path == h.path && x.uid == h.uid)).toList();
          });
        }
      } catch (e) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Aktion fehlgeschlagen: $e')));
      }
    },
  ));

  @override
  Widget build(BuildContext context) {
    final f = widget.folder;
    final server = _server;
    return Scaffold(
      appBar: AppBar(
        // Keine schwebende Auswahl-Leiste: direkt unter der obersten Funktionsleiste wäre sie verdeckt. Stattdessen die feste Zeile darunter.
        bottom: _queryFocus.hasFocus ? FederEditBar(controller: _query, onChanged: _onQueryChanged) : null,
        title: TextField(
          contextMenuBuilder: (_, _) => const SizedBox.shrink(),
          key: const Key('mail-search-field'),
          controller: _query,
          focusNode: _queryFocus,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'Absender, Empfänger oder Betreff', border: InputBorder.none),
          textInputAction: TextInputAction.search,
          onChanged: (_) => _onQueryChanged(),
          onSubmitted: (_) => _runLocal(),
        ),
      ),
      body: ListView(
        children: [
          if (f != null)
            SwitchListTile(
              dense: true,
              title: Text('Nur in „${f.path}“'),
              value: _onlyFolder,
              onChanged: (v) {
                setState(() => _onlyFolder = v);
                _runLocal();
              },
            ),
          if (_query.text.trim().length >= 2) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: Text('Geladene Mails: ${_local.length}${_local.length >= 300 ? '+' : ''}', style: Theme.of(context).textTheme.titleSmall),
            ),
            for (final h in _local) _tile(h, showFolder: !_onlyFolder || widget.allAccounts.isNotEmpty),
            const Divider(),
            if (f != null || widget.allAccounts.isNotEmpty) ...[
              CheckboxListTile(
                dense: true,
                title: const Text('Auch im Mailtext suchen (langsamer)'),
                value: _fullText,
                onChanged: (v) => setState(() => _fullText = v ?? false),
              ),
              CheckboxListTile(
                key: const Key('mail-search-allfolders'),
                dense: true,
                title: const Text('In allen Ordnern suchen (Archiv, Gesendet, Unterordner …)'),
                value: _allFolders,
                onChanged: (v) => setState(() => _allFolders = v ?? true),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: OutlinedButton.icon(
                  key: const Key('mail-search-server'),
                  onPressed: _searching ? null : _runServer,
                  icon: _searching ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.cloud_outlined),
                  label: Text(_allFolders ? 'Auf dem Server in allen Ordnern suchen' : (f == null ? 'Auf dem Server in allen Posteingängen suchen' : 'Auf dem Server in „${f.path}“ suchen (auch ältere)')),
                ),
              ),
            ],
            if (_error != null) Padding(padding: const EdgeInsets.all(16), child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
            if (server != null) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                child: Text('Treffer auf dem Server: ${server.length}${server.length >= 200 ? ' (die neuesten 200)' : ''}', style: Theme.of(context).textTheme.titleSmall),
              ),
              for (final h in server) _tile(h, showFolder: true),
              if (_report.isNotEmpty)
                Padding(
                  key: const Key('mail-search-report'),
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                  child: Text(
                    'Durchsucht: ${_report.length} Ordner'
                    '${_report.any((r) => r.error != null) ? '. Nicht durchsuchbar: ${[for (final r in _report.where((r) => r.error != null)) '${r.path} (${r.error})'].join('; ')}' : ''}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
            ],
          ] else
            const Padding(padding: EdgeInsets.all(24), child: Text('Mindestens zwei Zeichen eingeben.', textAlign: TextAlign.center)),
        ],
      ),
    );
  }
}
