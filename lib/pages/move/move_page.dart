import 'dart:async';
import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:saber/data/move/move_config.dart';
import 'package:saber/data/move/move_health.dart';
import 'package:saber/data/move/move_health_service.dart';
import 'package:saber/data/move/move_repo.dart';
import 'package:saber/data/move/move_service.dart';
import 'package:saber/data/pdf_library/pdf_state_sync.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/pages/move/coach_card.dart';
import 'package:saber/pages/move/health_page.dart';
import 'package:saber/pages/move/move_setup.dart';
import 'package:saber/pages/move/move_sources.dart';
import 'package:saber/pages/move/move_week.dart';
import 'package:saber/pages/move/week_card.dart';

/// Bereich „Bewegung“ im Organizer.
class MovePage extends StatefulWidget {
  const MovePage({super.key, this.repo, this.device, this.sources = const MoveSources()});

  final MoveSources sources;

  /// Für Tests.
  final MoveRepo? repo;
  final String? device;

  @override
  State<MovePage> createState() => _MovePageState();
}

class _MovePageState extends State<MovePage> {
  late final repo = widget.repo ?? MoveService.repo;

  /// 0 Woche, 1 Körper, 2 Einrichten.
  var _section = 0;

  @override
  void initState() {
    super.initState();
    unawaited(repo.sync().then((_) => MoveHealthService.refresh(repo)));
  }

  String get _me => widget.device ?? PdfStateSync.deviceId;

  Future<void> _open(Widget page) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

  Future<void> _setup([MoveStep step = MoveStep.work]) => _open(MoveSetupPage(repo: repo, first: step));

  Future<void> _wipe() async {
    final ok = await showDialog<bool>(
      useRootNavigator: false,
      context: context,
      builder: (x) => AlertDialog(
        title: const Text('Alle Bewegungsdaten löschen?'),
        content: const Text('Grunddaten, Vorhaben und alles Weitere aus „Bewegung“ wird gelöscht, beim nächsten Abgleich auch auf deinen anderen Geräten. Termine im Kalender bleiben.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(x, false), child: const Text('Abbrechen')),
          FilledButton(key: const Key('move-wipe-confirm'), onPressed: () => Navigator.pop(x, true), child: const Text('Löschen')),
        ],
      ),
    );
    if (ok == true) await repo.wipe();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: repo,
    builder: (context, _) {
      final s = repo.state;
      return ListView(
        padding: const EdgeInsets.all(12),
        children: [
          if (repo.error case final e?) Card(child: ListTile(leading: const Icon(Icons.error_outline), title: Text(e))),
          CoachCard(repo: repo, sources: widget.sources),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (i, (key, icon, label)) in const [
                ('eingaben', Icons.edit_note, 'Eingaben'),
                ('befunde', Icons.description_outlined, 'Befunde'),
                ('akte', Icons.folder_shared_outlined, 'Meine Akte'),
                ('berichte', Icons.picture_as_pdf_outlined, 'Berichte'),
              ].indexed)
                FilledButton.tonalIcon(
                  key: Key('health-jump-$key'),
                  icon: Icon(icon),
                  label: Text(label),
                  onPressed: () => unawaited(_open(HealthPage(repo: widget.repo, initialTab: i))),
                ),
            ],
          ),
          const SizedBox(height: 12),
          SegmentedButton<int>(
            key: const Key('move-section'),
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: 0, label: Text('Woche')),
              ButtonSegment(value: 1, label: Text('Körper')),
              ButtonSegment(value: 2, label: Text('Einrichten')),
            ],
            selected: {_section},
            onSelectionChanged: (v) => setState(() => _section = v.first),
          ),
          const SizedBox(height: 8),
          if (_section == 0 && !s.hasSetup) ...[
            const Text('Trag Arbeit, Ruhezeiten, geschützte Zeiten, Kalender und Vorhaben ein. Daraus sucht Feder später freie Lücken.'),
            const SizedBox(height: 8),
            FilledButton.icon(key: const Key('move-setup'), icon: const Icon(Icons.play_arrow), label: const Text('Einrichten'), onPressed: () => unawaited(_setup())),
          ] else if (_section == 0) ...[
            WeekPlanCard(repo: repo, sources: widget.sources),
            MoveWeekView(repo: repo, sources: widget.sources),
          ],
          if (_section == 1) _Body(MoveHealth(repo.state), widget.sources.now()),
          if (_section == 2) ...[
            for (final step in MoveStep.values)
              ListTile(
                key: Key('move-edit-${step.name}'),
                leading: const Icon(Icons.tune),
                title: Text(step.title),
                subtitle: Text(step.hint),
                onTap: () => unawaited(_setup(step)),
              ),
          ListTile(
            key: const Key('move-sources'),
            leading: const Icon(Icons.favorite_border),
            title: const Text('Quellen (Health Connect)'),
            subtitle: const Text('Zugriff, Rangfolge je Datenart'),
            onTap: () => unawaited(_open(MoveSourcesPage(repo: repo))),
          ),
          ListTile(
            key: const Key('move-sync'),
            leading: const Icon(Icons.sync),
            title: const Text('Abgleich'),
            subtitle: Text(_standLine(repo, _me)),
            onTap: () => unawaited(_open(MoveSyncPage(repo: repo, device: _me))),
          ),
          if (!s.isEmpty)
            ListTile(key: const Key('move-wipe'), leading: const Icon(Icons.delete_forever_outlined), title: const Text('Alle Bewegungsdaten löschen'), onTap: () => unawaited(_wipe())),
          ],
        ],
      );
    },
  );
}

/// Körper und Erholung: Mittel der letzten sieben Tage mit Richtung gegenüber den sieben davor.
class _Body extends StatelessWidget {
  const _Body(this.health, this.now);

  final MoveHealth health;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    String one(double v) => v.toStringAsFixed(1).replaceAll('.', ',');
    final rows = <(String, String)>[];
    void add(String label, MoveAverage? a, String Function(double) show) {
      if (a == null) return;
      final before = a.before;
      final arrow = before == null
          ? ''
          : (a.value - before).abs() < 0.05
          ? ' →'
          : a.value > before
          ? ' ↑'
          : ' ↓';
      rows.add((label, '${show(a.value)}$arrow'));
    }

    add('Schlaf', health.average('sleep', now), (v) => '${v ~/ 60} h ${(v % 60).floor()} min');
    add('Gewicht', health.average('weight', now), (v) => '${one(v)} kg');
    add('Körperfett', health.average('fat', now), (v) => '${one(v)} %');
    add('Magermasse', health.average('lean', now), (v) => '${one(v)} kg');
    add('Knochenmasse', health.average('bone', now), (v) => '${one(v)} kg');
    add('Körperwasser', health.average('water', now), (v) => '${one(v)} kg');
    add('Grundumsatz', health.average('bmr', now), (v) => '${v.round()} kcal');
    if (rows.isEmpty) return const SizedBox.shrink();
    return Card(
      key: const Key('move-body'),
      child: ExpansionTile(
        title: const Text('Körper und Erholung (Schnitt 7 Tage)'),
        children: [for (final (label, value) in rows) ListTile(dense: true, title: Text(label), trailing: Text(value))],
      ),
    );
  }
}

String moveWhen(int ms) {
  if (ms <= 0) return 'noch nie';
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  final now = DateTime.now();
  final time = moveClock(d.hour * 60 + d.minute);
  if (d.year == now.year && d.month == now.month && d.day == now.day) return time;
  return '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}. $time';
}

/// „Stand: 14:10 · Tablet“: der jüngste veröffentlichte Stand.
String _standLine(MoveRepo repo, String me) {
  if (repo.peers.isEmpty) return 'Noch kein Stand';
  final newest = repo.peers.reduce((a, b) => b.at > a.at ? b : a);
  return 'Stand: ${moveWhen(newest.at)} · ${repo.state.deviceName(newest.device)}';
}

/// Was wann zwischen den Geräten angekommen ist.
class MoveSyncPage extends StatelessWidget {
  const MoveSyncPage({super.key, required this.repo, required this.device});

  final MoveRepo repo;
  final String device;

  Future<void> _rename(BuildContext context) async {
    var name = repo.state.value('device/$device') as String? ?? '';
    final ok = await showDialog<bool>(
      useRootNavigator: false,
      context: context,
      builder: (x) => AlertDialog(
        title: const Text('Name dieses Geräts'),
        content: TextFormField(key: const Key('move-device-name'), initialValue: name, autofocus: true, onChanged: (v) => name = v),
        actions: [
          TextButton(onPressed: () => Navigator.pop(x), child: const Text('Abbrechen')),
          FilledButton(key: const Key('move-device-ok'), onPressed: () => Navigator.pop(x, true), child: const Text('Speichern')),
        ],
      ),
    );
    if (ok == true) await repo.set('device/$device', name.trim().isEmpty ? null : name.trim());
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Bewegung: Abgleich')),
    body: ListenableBuilder(
      listenable: Listenable.merge([repo, stows.movePending, stows.moveLastSync]),
      builder: (context, _) {
        final s = repo.state;
        final ids = {device, for (final p in repo.peers) p.device}.toList()..sort();
        final isBig = MediaQuery.sizeOf(context).shortestSide >= 600;
        return ListView(
          padding: const EdgeInsets.all(12),
          children: [
            if (!stows.loggedIn) const Card(child: ListTile(leading: Icon(Icons.cloud_off), title: Text('Nicht bei Nextcloud angemeldet oder Feder gesperrt: Es wird nicht abgeglichen.'))),
            if (repo.error case final e?) Card(child: ListTile(leading: const Icon(Icons.error_outline), title: Text(e))),
            for (final id in ids)
              ListTile(
                leading: Icon(id == device ? Icons.smartphone : Icons.devices_other),
                title: Text('${s.deviceName(id)}${id == device ? ' (dieses Gerät)' : ''}${s.mainDevice == id ? ' · Hauptgerät' : ''}'),
                subtitle: Text(_line(id)),
                trailing: id == device ? IconButton(key: const Key('move-device-rename'), icon: const Icon(Icons.edit_outlined), onPressed: () => unawaited(_rename(context))) : null,
              ),
            SwitchListTile(
              key: const Key('move-main-device'),
              title: const Text('Dieses Gerät ist das Hauptgerät'),
              subtitle: s.mainDevice.isEmpty && isBig ? const Text('Vorschlag: ja, das ist der große Bildschirm.') : null,
              value: s.mainDevice == device,
              onChanged: (v) => unawaited(repo.set('mainDevice', v ? device : null)),
            ),
            const SizedBox(height: 8),
            FilledButton.icon(key: const Key('move-sync-now'), icon: const Icon(Icons.sync), label: const Text('Jetzt abgleichen'), onPressed: () => unawaited(MoveService.syncNow())),
          ],
        );
      },
    ),
  );

  String _line(String id) {
    final peer = repo.peers.where((p) => p.device == id).firstOrNull;
    if (peer?.error case final e?) return 'Datei $e';
    if (id != device) return 'Stand: ${moveWhen(peer?.at ?? 0)}';
    final pending = stows.movePending.value ? 'Änderungen warten auf das Hochladen' : 'nichts wartet';
    return '$pending · zuletzt hochgeladen: ${moveWhen(max(0, stows.moveLastSync.value))}';
  }
}
