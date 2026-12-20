import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:saber/components/net_icon.dart';
import 'package:saber/components/offline_banner.dart';
import 'package:saber/data/calendar/cal_model.dart';
import 'package:saber/data/calendar/cal_repo.dart';
import 'package:saber/data/mail/mail_compose.dart';
import 'package:saber/data/mail/mail_db.dart';
import 'package:saber/data/net_errors.dart';
import 'package:saber/data/net/net_policy.dart';
import 'package:saber/data/net_status.dart';
import 'package:saber/data/offline/offline_queue.dart';

/// Wartende Aufgaben: alles, was Feder wegen fehlendem Netz oder einer Ablehnung noch nicht übertragen hat
/// (Aufgaben, Kontakte, Mail-Aktionen) plus vorgemerkte Mails. Einzeln oder alles auf einmal übertragen oder verwerfen.
class JobsPage extends StatefulWidget {
  const JobsPage({super.key});

  @override
  State<JobsPage> createState() => _JobsPageState();
}

class _JobsPageState extends State<JobsPage> {
  List<OfflineOp> _ops = const [];
  List<({String id, DateTime at, ComposeDraft draft, String? error})> _mails = const [];
  List<CalOp> _cal = const [];
  MailDb? _db;
  var _busy = false;

  @override
  void initState() {
    super.initState();
    OfflineQueue.instance.changed.addListener(_load);
    NetStatus.offline.addListener(_rebuild);
    NetJobs.list.addListener(_rebuild);
    unawaited(_load());
  }

  @override
  void dispose() {
    OfflineQueue.instance.changed.removeListener(_load);
    NetStatus.offline.removeListener(_rebuild);
    NetJobs.list.removeListener(_rebuild);
    super.dispose();
  }

  void _rebuild() {
    if (mounted) setState(() {});
  }

  Future<void> _load() async {
    List<OfflineOp> ops = const [];
    try {
      ops = await OfflineQueue.instance.ops();
    } on Object {
      // gesperrt
    }
    try {
      _db ??= await MailDb.instance();
    } on Object {
      _db = null;
    }
    final mails = _db?.scheduled() ?? const <({String id, DateTime at, ComposeDraft draft, String? error})>[];
    if (mounted) {
      setState(() {
        _ops = ops;
        _mails = mails;
      });
    }
    // Kalender zuletzt und mit Zeitgrenze: Eine nicht lesbare Kalenderablage darf den Rest nicht aufhalten.
    try {
      await CalRepo.instance.load().timeout(const Duration(seconds: 3));
      if (mounted) setState(() => _cal = [...CalRepo.instance.state.ops]);
    } on Object {
      // Kalender nicht lesbar
    }
  }

  Future<void> _sendAll() async {
    setState(() => _busy = true);
    NetErrors.markOnline(); // ausdrücklicher Wunsch: jetzt versuchen
    try {
      await catchUp();
    } finally {
      if (mounted) setState(() => _busy = false);
      await _load();
    }
  }

  Future<void> _discardAll() async {
    final ok = await showDialog<bool>(useRootNavigator: false, 
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Alle verwerfen?'),
        content: const Text('Wartende Änderungen werden nicht mehr übertragen und gehen verloren. Vorgemerkte Mails kommen zurück in die Entwürfe.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Abbrechen')),
          FilledButton(key: const Key('jobs-discard-all-ok'), onPressed: () => Navigator.pop(ctx, true), child: const Text('Verwerfen')),
        ],
      ),
    );
    if (ok != true) return;
    for (final o in _ops) {
      await OfflineQueue.instance.discard(o.id);
    }
    for (final m in _mails) {
      _toDrafts(m);
    }
    await _load();
  }

  void _toDrafts(({String id, DateTime at, ComposeDraft draft, String? error}) m) {
    _db?.unschedule(m.id);
    _db?.saveDraft(m.draft);
  }

  static String _calTitle(CalOp o) {
    final m = RegExp(r'^SUMMARY[^:\r\n]*:(.*)$', multiLine: true).firstMatch(o.ics ?? '');
    final t = m?.group(1)?.trim() ?? '';
    return t.isEmpty ? '(ohne Titel)' : t;
  }

  @override
  Widget build(BuildContext context) {
    final offline = NetStatus.offline.value;
    final waiting = NetJobs.list.value;
    final total = _ops.length + _mails.length + _cal.length + waiting.length;
    String two(int n) => n.toString().padLeft(2, '0');
    return Scaffold(
      appBar: AppBar(title: const Text('Wartende Aufgaben')),
      body: ListView(
        children: [
          ListTile(
            key: const Key('jobs-status'),
            leading: const NetIcon(size: 28),
            title: Text(offline ? 'Offline' : 'Online (${NetIcon.describe(NetStatus.kind.value).$2})'),
            subtitle: Text(offline ? 'Kein Netz. Feder versucht nichts, bis die Verbindung wieder da ist; dann läuft alles von selbst.' : 'Wartendes wird automatisch übertragen.'),
          ),
          if (total > 0)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Wrap(
                spacing: 8,
                children: [
                  FilledButton.tonal(key: const Key('jobs-send-all'), onPressed: _busy || offline ? null : _sendAll, child: const Text('Alle jetzt übertragen')),
                  OutlinedButton(key: const Key('jobs-discard-all'), onPressed: _busy ? null : _discardAll, child: const Text('Alle verwerfen')),
                ],
              ),
            ),
          if (total == 0) const Padding(padding: EdgeInsets.all(32), child: Text('Nichts wartet. Alles ist übertragen.', textAlign: TextAlign.center)),
          for (final j in waiting)
            ListTile(
              key: Key('job-net-${j.id}'),
              leading: const Icon(Icons.cloud_queue),
              title: Text(j.title, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text(j.wait?.label ?? 'wartet'),
              trailing: TextButton(
                key: Key('job-net-once-${j.id}'),
                onPressed: () async {
                  await NetJobs.allowOnce(j.id);
                  await _load();
                },
                child: const Text('Einmal jetzt erlauben'),
              ),
            ),
          for (final o in _cal)
            ListTile(
              key: Key('job-cal-${o.id}'),
              leading: Icon(o.state == CalOpState.pending ? Icons.event_repeat_outlined : Icons.error_outline),
              title: Text('Termin ${o.kind == CalOpKind.delete ? 'löschen' : 'speichern'}: ${_calTitle(o)}', maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text(switch (o.state) {
                CalOpState.pending => 'wartet auf Übertragung',
                CalOpState.conflict => 'Konflikt: bitte im Kalender entscheiden',
                CalOpState.rejected => 'Abgelehnt: ${o.error ?? ''} (im Kalender prüfen)',
              }, maxLines: 2, overflow: TextOverflow.ellipsis),
            ),
          for (final m in _mails)
            ListTile(
              key: Key('job-mail-${m.id}'),
              leading: const Icon(Icons.schedule_send_outlined),
              title: Text('Mail: ${m.draft.subject.isEmpty ? '(kein Betreff)' : m.draft.subject}', maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text('an ${m.draft.to}${m.at.isAfter(DateTime.now()) ? ' · geplant ${two(m.at.day)}.${two(m.at.month)}. ${two(m.at.hour)}:${two(m.at.minute)}' : ' · wartet auf Netz'}${m.error == null ? '' : '\nFehler: ${m.error}'}', maxLines: 3, overflow: TextOverflow.ellipsis),
              trailing: IconButton(
                key: Key('job-mail-drop-${m.id}'),
                tooltip: 'Zurück in die Entwürfe',
                icon: const Icon(Icons.close),
                onPressed: () async {
                  _toDrafts(m);
                  await _load();
                },
              ),
            ),
          for (final o in _ops)
            ListTile(
              key: Key('job-op-${o.id}'),
              leading: Icon(o.rejected ? Icons.error_outline : Icons.sync_outlined, color: o.rejected ? Theme.of(context).colorScheme.error : null),
              title: Text(OfflineBanner.describe(o), maxLines: 2, overflow: TextOverflow.ellipsis),
              subtitle: Text(o.rejected ? 'Abgelehnt: ${o.error ?? ''}' : 'wartet auf Übertragung', maxLines: 3, overflow: TextOverflow.ellipsis),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (o.rejected)
                    TextButton(
                      onPressed: () async {
                        await OfflineQueue.instance.retry(o.id);
                        await _sendAll();
                      },
                      child: const Text('Erneut'),
                    ),
                  IconButton(
                    key: Key('job-op-drop-${o.id}'),
                    tooltip: 'Verwerfen',
                    icon: const Icon(Icons.close),
                    onPressed: () async {
                      await OfflineQueue.instance.discard(o.id);
                      await _load();
                    },
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
