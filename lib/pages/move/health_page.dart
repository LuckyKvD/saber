import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:saber/components/ai_busy.dart';
import 'package:saber/components/day_line.dart';
import 'package:saber/components/trophy_share.dart';
import 'package:saber/pages/move/mood_page.dart';
import 'package:saber/pages/move/trophy_shelf.dart';
import 'package:saber/data/day_log.dart';
import 'package:saber/data/move/achievements.dart';
import 'package:saber/data/ai/ai_client.dart';
import 'package:saber/data/move/health_report_pdf.dart';
import 'package:saber/pages/move/due_card.dart';
import 'package:saber/pages/move/health_reports_tab.dart';
import 'package:saber/pages/move/records_card.dart';
import 'package:saber/data/move/health_archive.dart';
import 'package:saber/pages/move/steps_page.dart';
import 'package:saber/data/move/step_stats.dart';
import 'package:saber/pages/move/health_ask.dart';
import 'package:saber/pages/move/report_share.dart';
import 'package:saber/data/move/health_coach.dart';
import 'package:saber/data/move/health_due.dart';
import 'package:saber/data/move/health_findings.dart';
import 'package:saber/data/move/health_folders.dart';
import 'package:saber/data/move/health_goals.dart';
import 'package:saber/data/move/move_config.dart';
import 'package:saber/data/move/move_health.dart';
import 'package:saber/data/move/move_health_service.dart';
import 'package:saber/data/move/move_repo.dart';
import 'package:saber/data/move/move_service.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/pages/home/health_strip.dart';
import 'package:saber/pages/move/health_charts.dart';
import 'package:saber/pages/move/health_findings_card.dart';
import 'package:saber/pages/move/medication_card.dart';
import 'package:saber/pages/move/person_card.dart';

/// Gesundheitsbriefing: Ziele, Werte, Nachtragen und die Einschätzungen des KI-Coachs.
class HealthPage extends StatefulWidget {
  const HealthPage({super.key, this.repo, this.now, this.initialTab = 0});
  final int initialTab;

  /// Für Tests.
  final MoveRepo? repo;
  final DateTime? now;

  @override
  State<HealthPage> createState() => _HealthPageState();
}

/// Werte, die sich von Hand nachtragen lassen: Art → Bezeichnung.
const _manualTypes = {
  'weight': 'Gewicht (kg)',
  'fat': 'Körperfett (%)',
  'bp': 'Blutdruck (oben/unten)',
  'temp': 'Temperatur (°C)',
  'pulse': 'Puls',
  'spo2': 'Sauerstoff (%)',
  'steps': 'Schritte',
};

/// Liest eine Eingabe; Blutdruck als „130/85“. `null`, wenn sie nicht passt.
Object? parseManual(String type, String text) {
  double? number(String s) => double.tryParse(s.trim().replaceAll(',', '.'));
  if (type == 'bp') {
    final p = text.split('/');
    if (p.length != 2) return null;
    final sys = number(p[0]), dia = number(p[1]);
    if (sys == null || dia == null || sys < 50 || sys > 300 || dia < 30 || dia > 200 || dia >= sys) return null;
    return [sys.round(), dia.round()];
  }
  final v = number(text);
  if (v == null || v <= 0) return null;
  final (min, max) = switch (type) {
    'weight' => (20.0, 400.0),
    'fat' => (2.0, 80.0),
    'temp' => (30.0, 45.0),
    'pulse' => (20.0, 250.0),
    'spo2' => (50.0, 100.0),
    _ => (1.0, 200000.0),
  };
  if (v < min || v > max) return null;
  return type == 'steps' || type == 'pulse' ? v.round() : v;
}

class _HealthPageState extends State<HealthPage> {
  late final repo = widget.repo ?? MoveService.repo;
  var _busy = false;
  String? _note;

  DateTime get _now => widget.now ?? DateTime.now();

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    await repo.load();
    if (widget.repo == null) await MoveHealthService.refresh(repo);
  }

  Future<void> _changed() async {
    if (widget.repo != null) return;
    unawaited(DayLogs.capture(force: true));
    await MoveHealthService.writeWidget(repo, _now);
    await HealthStripModel.refresh();
  }

  void _shelf() => unawaited(Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const TrophyShelfPage())));

  Future<void> _goals() async {
    final g = HealthGoals.of(repo.state);
    String s(num? v) => v == null ? '' : '$v'.replaceAll('.', ',');
    final current = healthWeight(MoveHealth(repo.state), _now);
    final steps = TextEditingController(text: s(g.steps));
    final weight = TextEditingController(text: s(g.weight));
    final start = TextEditingController(text: s(g.weightStart ?? (current == null ? null : double.parse(current.toStringAsFixed(1)))));
    final sys = TextEditingController(text: s(g.sys));
    final dia = TextEditingController(text: s(g.dia));
    Widget field(String key, TextEditingController c, String label, {String? hint}) => TextField(
      key: Key(key),
      controller: c,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: InputDecoration(labelText: label, helperText: hint, helperMaxLines: 3),
    );
    final ok = await showDialog<bool>(
      context: context,
      useRootNavigator: false,
      builder: (d) => AlertDialog(
        title: const Text('Ziele'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              field('goal-steps', steps, 'Schritte je Tag'),
              field('goal-weight', weight, 'Zielgewicht (kg)'),
              field('goal-start', start, 'Startgewicht (kg)'),
              field('goal-sys', sys, 'Blutdruck oben, höchstens'),
              field('goal-dia', dia, 'Blutdruck unten, höchstens', hint: 'Für Messungen zu Hause gilt 135/85 als Grenzwert. Dein persönliches Ziel legt dein Arzt fest.'),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Abbrechen')),
          FilledButton(key: const Key('goal-save'), onPressed: () => Navigator.pop(d, true), child: const Text('Speichern')),
        ],
      ),
    );
    if (ok != true) return;
    double? n(TextEditingController c) {
      final v = double.tryParse(c.text.trim().replaceAll(',', '.'));
      return v == null || v <= 0 ? null : v;
    }

    final target = n(weight);
    final from = n(start) ?? current;
    final same = target == g.weight && from == g.weightStart;
    final next = HealthGoals(
      steps: n(steps)?.round(),
      weight: target,
      weightStart: target == null ? null : from,
      since: target == null ? null : (same ? g.since : null) ?? _now,
      sys: n(sys)?.round(),
      dia: n(dia)?.round(),
    );
    await repo.setAll(next.toValues());
    await _changed();
  }

  Future<void> _manual() async {
    var type = 'weight';
    var day = _now;
    var bad = false;
    final text = TextEditingController();
    final result = await showDialog<(String, DateTime, Object)>(
      context: context,
      useRootNavigator: false,
      builder: (d) => StatefulBuilder(
        builder: (d, set) => AlertDialog(
          title: const Text('Wert nachtragen'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButton<String>(
                  key: const Key('manual-type'),
                  isExpanded: true,
                  value: type,
                  items: [for (final e in _manualTypes.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
                  onChanged: (v) => set(() => type = v ?? type),
                ),
                TextField(
                  key: const Key('manual-value'),
                  controller: text,
                  decoration: InputDecoration(labelText: _manualTypes[type], errorText: bad ? 'Wert passt nicht' : null),
                ),
                TextButton.icon(
                  icon: const Icon(Icons.event),
                  label: Text('${day.day}.${day.month}.${day.year}'),
                  onPressed: () async {
                    final picked = await showDatePicker(context: d, initialDate: day, firstDate: DateTime(_now.year - 5), lastDate: _now);
                    if (picked != null) set(() => day = picked);
                  },
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d), child: const Text('Abbrechen')),
            FilledButton(
              key: const Key('manual-save'),
              onPressed: () {
                final v = parseManual(type, text.text);
                if (v == null) {
                  set(() => bad = true);
                } else {
                  Navigator.pop(d, (type, day, v));
                }
              },
              child: const Text('Speichern'),
            ),
          ],
        ),
      ),
    );
    if (result == null) return;
    await repo.set(MoveHealth.key(moveDateKey(result.$2), result.$1, repo.device(), MoveHealth.manual), result.$3);
    await _changed();
  }

  Future<void> _showReport(HealthReport r) {
    final health = MoveHealth(repo.state);
    final goals = HealthGoals.of(repo.state);
    return showDialog<void>(
      context: context,
      useRootNavigator: false,
      builder: (d) => AlertDialog(
        key: const Key('report-dialog'),
        title: Text(r.title),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!r.lab) TrendChart(
                  title: 'Gewicht (kg)',
                  series: healthSeries(health, 'weight', _now),
                  target: goals.weight,
                  cheer: trendCheer(healthSeries(health, 'weight', _now), lowerIsBetter: true, target: goals.weight),
                ),
                if (!r.lab) TrendChart(
                  title: 'Blutdruck',
                  series: healthSeries(health, 'bp', _now, index: 0),
                  second: healthSeries(health, 'bp', _now, index: 1),
                  color: const Color(0xFFE03131),
                  cheer: trendCheer(healthSeries(health, 'bp', _now, index: 0), lowerIsBetter: true, target: goals.sys?.toDouble()),
                ),
                if (!r.lab) TrendChart(
                  title: 'Schritte, 30 Tage',
                  series: healthSeries(health, 'steps', _now, days: 30),
                  target: goals.steps?.toDouble(),
                  color: const Color(0xFF2F9E44),
                  cheer: trendCheer(healthSeries(health, 'steps', _now, days: 30), lowerIsBetter: false, target: goals.steps?.toDouble()),
                ),
                SelectableText('${r.text}\n\n${HealthCoach.note}'),
              ],
            ),
          ),
        ),
        actions: [
          reportPdfButton(d, '${r.title} ${moveDateKey(_now)}', (ai) async => r.verdict ? HealthReportPdf.verdict(r.title, r.text, _now, repo: repo, findings: await HealthFindings.list()) : HealthReportPdf.single(r.title, r.text, _now, health: r.lab ? null : health, summary: ai), kind: r.verdict ? null : (r.lab ? 'overview' : 'coach')),
          healthAskButton(d, () async => '${r.title}\n${r.text}\n\n${HealthCoach.overall(repo, await HealthFindings.list(), _now).join('\n')}'),
          TextButton(key: const Key('report-close'), onPressed: () => Navigator.pop(d), child: const Text('Schließen')),
        ],
      ),
    );
  }

  /// Der Gesamtbericht: auf Wunsch zuerst eine neue Einschätzung der KI, dann die PDF.
  Future<void> _full() async {
    // Zuerst die Ordner einlesen, damit gerade abgelegte Befunde dabei sind.
    setState(() {
      _busy = true;
      _note = 'Ich sehe zuerst in deine Ordner …';
    });
    try {
      await HealthFolders.scan();
    } on Object {
      // Der Bericht geht auch ohne neue Dateien.
    }
    // Geänderte Fälligkeiten aus der Aufgabenliste holen.
    await HealthDue.sync(repo);
    final lines = HealthCoach.overall(repo, await HealthFindings.list(), _now);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _note = HealthFolders.problems.value.isEmpty ? null : HealthFolders.problems.value.join('\n');
    });
    final fresh = await showDialog<bool>(
      context: context,
      useRootNavigator: false,
      builder: (d) => AlertDialog(
        key: const Key('coach-preview'),
        title: const Text('Neue Einschätzung der KI?'),
        content: SingleChildScrollView(child: Text(lines.isEmpty ? 'Noch keine Werte.' : 'Das geht an ${AiClient.provider.label}:\n\n${lines.join('\n')}')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('Abbrechen')),
          TextButton(key: const Key('coach-skip'), onPressed: () => Navigator.pop(d, false), child: const Text('Ohne neue')),
          FilledButton(key: const Key('coach-send'), onPressed: lines.isEmpty ? null : () => Navigator.pop(d, true), child: const Text('Senden')),
        ],
      ),
    );
    if (fresh == null || !mounted) return;
    if (fresh) {
      setState(() {
        _busy = true;
        _note = 'Die KI schreibt deine Einschätzung …';
      });
      String? failed;
      try {
        await withAiBusy(context, 'Die KI schreibt deine Einschätzung', HealthCoach.create(repo, lines, _now));
      } on AiException catch (e) {
        failed = e.toString();
      } on Object {
        failed = 'Die KI-Einschätzung ist fehlgeschlagen.';
      }
      if (!mounted) return;
      setState(() {
        _busy = false;
        _note = failed;
      });
      if (failed != null) return;
    }
    final note = await shareHealthPdf(context, 'Gesundheitsbericht ${moveDateKey(_now)}', (ai) async => HealthReportPdf.build(repo, await HealthFindings.list(), _now, originals: HealthFindings.pdf, summary: ai), kind: 'full');
    if (note != null && mounted) setState(() => _note = note);
  }

  Future<void> _archive() async {
    if (!HealthArchive.ready()) {
      setState(() => _note = 'Die Ablage ist noch nicht eingerichtet oder gesperrt (Einstellungen → Ablage).');
      return;
    }
    setState(() {
      _busy = true;
      _note = null;
    });
    String note;
    try {
      final n = await HealthArchive.run(repo, _now, force: true);
      note = n == 0 ? 'Nichts geschrieben.' : '$n ${n == 1 ? 'Jahresdatei liegt' : 'Jahresdateien liegen'} in der Ablage, Ordner „Gesundheit“.';
    } on Object {
      note = 'Die Gesundheitsakte konnte nicht gesichert werden.';
    }
    if (mounted) {
      setState(() {
        _busy = false;
        _note = note;
      });
    }
  }

  Future<void> _history() async {
    setState(() {
      _busy = true;
      _note = null;
    });
    var months = 0;
    try {
      months = await MoveHealthService.backfill(repo);
    } on Object {
      months = 0;
    }
    if (mounted) {
      setState(() {
        _busy = false;
        _note = months == 0 ? 'Nichts gelesen. Zugriff unter „Quellen“ prüfen.' : '$months Monate nachgelesen.';
      });
    }
  }

  Set<String> get _hidden => stows.homeHealthHidden.value.split(',').where((e) => e.isNotEmpty).toSet();

  /// Schalter, die man selten braucht.
  Future<void> _settings() => showDialog<void>(
    context: context,
    useRootNavigator: false,
    builder: (d) => AlertDialog(
      key: const Key('health-settings-dialog'),
      title: const Text('Einstellungen'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: ListenableBuilder(
            listenable: Listenable.merge([stows.homeHealthHidden, stows.healthAutoWeekly, stows.healthShow, stows.healthArchive]),
            builder: (context, _) => Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                    SwitchListTile(
                      key: const Key('health-show'),
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Gesundheitswerte anzeigen'),
                      subtitle: const Text('Aus: keine Werte in Kopfzeile und Dashboard. Gilt nur für dieses Gerät.'),
                      value: stows.healthShow.value,
                      onChanged: (v) => stows.healthShow.value = v,
                    ),
                    Wrap(
                      spacing: 6,
                      children: [
                        for (final e in HealthStrip.items.entries)
                          FilterChip(
                            key: Key('show-${e.key}'),
                            label: Text(e.value),
                            selected: !_hidden.contains(e.key),
                            onSelected: !stows.healthShow.value
                                ? null
                                : (on) {
                                    final next = _hidden;
                                    on ? next.remove(e.key) : next.add(e.key);
                                    stows.homeHealthHidden.value = next.join(',');
                                  },
                          ),
                      ],
                    ),
                SwitchListTile(
                  key: const Key('health-weekly'),
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Wochenplan und Resümee automatisch (KI)'),
                  subtitle: const Text('Einmal je Woche beim Öffnen von Feder. Schickt die Werte ohne Vorschau an die KI.'),
                  value: stows.healthAutoWeekly.value,
                  onChanged: (v) => stows.healthAutoWeekly.value = v,
                ),
                SwitchListTile(
                  key: const Key('health-archive'),
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Gesundheitsakte in der Ablage sichern'),
                  subtitle: const Text('Je Jahr eine PDF im Ordner „Gesundheit“, monatlich erneuert, verschlüsselt. Ohne KI.'),
                  value: stows.healthArchive.value,
                  onChanged: (v) => stows.healthArchive.value = v,
                ),
                TextButton.icon(
                  key: const Key('health-archive-now'),
                  icon: const Icon(Icons.save_outlined),
                  label: const Text('Gesundheitsakte jetzt aktualisieren'),
                  onPressed: () {
                    Navigator.pop(d);
                    unawaited(_archive());
                  },
                ),
                TextButton.icon(
                  key: const Key('health-history'),
                  icon: const Icon(Icons.history),
                  label: const Text('Ältere Werte nachladen (1 Jahr)'),
                  onPressed: () {
                    Navigator.pop(d);
                    unawaited(_history());
                  },
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [TextButton(key: const Key('health-settings-close'), onPressed: () => Navigator.pop(d), child: const Text('Schließen'))],
    ),
  );

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 4,
    initialIndex: widget.initialTab,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('Gesundheit'),
        actions: [
          IconButton(key: const Key('health-shelf'), tooltip: 'Pokalregal', icon: const Icon(Icons.emoji_events_outlined), onPressed: _shelf),
          IconButton(key: const Key('health-settings'), tooltip: 'Einstellungen', icon: const Icon(Icons.settings_outlined), onPressed: () => unawaited(_settings())),
        ],
        bottom: const TabBar(
          // Alle vier müssen auch auf schmalen Schirmen sichtbar sein.
          labelPadding: EdgeInsets.symmetric(horizontal: 2),
          tabs: [Tab(text: 'Eingaben'), Tab(text: 'Befunde'), Tab(text: 'Meine Akte'), Tab(text: 'Berichte')],
        ),
      ),
      body: ListenableBuilder(
        listenable: Listenable.merge([repo, stows.healthShow]),
        builder: (context, _) {
          final theme = Theme.of(context);
          final goals = HealthGoals.of(repo.state);
          final health = MoveHealth(repo.state);
          final plan = goals.plan;
          final weight = healthWeight(health, _now);
          String d(DateTime t) => '${t.day}.${t.month}.${t.year}';
          final lines = healthLines(repo.state, _now).where((l) => !l.startsWith('Ziel ')).toList();
          Widget tab(String id, List<Widget> children) => ListView(key: PageStorageKey(id), padding: const EdgeInsets.all(12), children: children);
          return Column(
            children: [
              if (_busy) const LinearProgressIndicator(),
              if (_note != null) Padding(padding: const EdgeInsets.fromLTRB(12, 8, 12, 0), child: Text(_note!)),
              Expanded(
                child: TabBarView(
                  children: [
                    tab('ueberblick', [
                      DueCard(repo: repo, now: _now),
                      Card(
                        child: ListTile(
                          key: const Key('health-steps-tile'),
                          leading: const Text('👣', style: TextStyle(fontSize: 28)),
                          title: const Text('Schritte'),
                          subtitle: Text(
                            health.stepsOn(_now) == null
                                ? 'Tag, Woche, Monat, Jahr und Jahresvergleich'
                                : 'Heute ${StepStats.number(health.stepsOn(_now)!)} · Verlauf und Jahresvergleich',
                          ),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => unawaited(Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => StepsPage(repo: repo, now: widget.now)))),
                        ),
                      ),
                      Card(
                        child: ListTile(
                          key: const Key('health-mood-tile'),
                          leading: const Text('😀', style: TextStyle(fontSize: 28)),
                          title: const Text('Wie geht es dir?'),
                          subtitle: const Text('Eintragen, Verlauf und Zeiten der Abfragen'),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => unawaited(Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => MoodPage(repo: repo)))),
                        ),
                      ),
                      Card(
                        child: ListTile(
                          key: const Key('health-shelf-tile'),
                          leading: const TrophyIcon(TrophyTier.gold, size: 36),
                          title: const Text('Pokalregal'),
                          subtitle: const Text('Alle Erfolge mit Datum und Ort'),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: _shelf,
                        ),
                      ),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Deine Ziele 🎯', style: theme.textTheme.titleMedium),
                    if (stows.healthShow.value)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Wrap(
                          spacing: 10,
                          runSpacing: 6,
                          children: [
                            for (final t in trophiesFor(repo.state, _now).where((t) => !t.quiet))
                              InkWell(
                                key: Key('trophy-${t.id}'),
                                onTap: () => showTrophy(context, t, _now),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    TrophyIcon(t.tier, shape: t.shape, size: 34),
                                    const SizedBox(width: 4),
                                    Text(t.title, style: const TextStyle(fontWeight: FontWeight.w700)),
                                    const SizedBox(width: 4),
                                    const Icon(Icons.share, size: 14),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ),
                    const SizedBox(height: 6),
                    for (final p in healthProgress(repo.state, _now))
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Row(
                          children: [
                            SizedBox(width: 90, child: Text(const {'steps': 'Schritte', 'bp': 'Blutdruck', 'weight': 'Gewicht'}[p.id]!)),
                            Expanded(
                              child: LinearProgressIndicator(
                                value: p.progress,
                                minHeight: 12,
                                borderRadius: BorderRadius.circular(6),
                                color: const {'steps': Color(0xFF2F9E44), 'bp': Color(0xFFE03131), 'weight': Color(0xFF7048E8)}[p.id],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(p.reached ? '🎉' : p.progress >= 0.75 ? '🔥' : p.progress >= 0.4 ? '💪' : '🌱'),
                          ],
                        ),
                      ),
                    if (plan != null)
                      Text(
                        'Gewichtsziel realistisch zwischen ${d(plan.earliest)} und ${d(plan.latest)}'
                        '${weight == null ? '' : ' · ${plan.status(weight, _now)}'}. '
                        'Grundlage: 5 bis 10 % in 6 bis 12 Monaten, allgemeine Empfehlung.',
                        key: const Key('health-corridor'),
                      ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        FilledButton.tonalIcon(key: const Key('health-goals'), icon: const Icon(Icons.flag_outlined), label: const Text('Ziele ändern'), onPressed: () => unawaited(_goals())),
                        FilledButton.tonalIcon(key: const Key('health-manual'), icon: const Icon(Icons.add), label: const Text('Nachtragen'), onPressed: () => unawaited(_manual())),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Werte', style: theme.textTheme.titleMedium),
                    const SizedBox(height: 6),
                    if (lines.isEmpty) const Text('Noch keine Werte. Zugriff unter Gesundheit → Quellen erlauben oder nachtragen.'),
                    for (final l in lines) Padding(padding: const EdgeInsets.only(bottom: 4), child: Text(l)),
                  ],
                ),
              ),
            ),
                    ]),
                    tab('befunde', [HealthFindingsCard(now: widget.now, repo: repo)]),
                    tab('akte', [PersonCard(repo: repo, now: _now), MedicationCard(repo: repo, now: _now), RecordsCard(repo: repo, now: _now)]),
                    tab('berichte', [
                      HealthFindingsCard(now: widget.now, repo: repo, reportsView: true),
                      HealthReportsCard(repo: repo, now: _now, full: _busy ? null : () => unawaited(_full()), note: (n) => setState(() => _note = n)),
                      if (HealthCoach.reports(repo).isNotEmpty)
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('Letzte Einschätzungen und Wochenresümees', style: theme.textTheme.titleMedium),
                                const Text(HealthCoach.note),
                                for (final r in HealthCoach.reports(repo).take(3))
                                  ListTile(
                                    key: Key('report-${r.id}'),
                                    contentPadding: EdgeInsets.zero,
                                    title: Text(r.title),
                                    onTap: () => unawaited(_showReport(r)),
                                    trailing: IconButton(tooltip: 'Löschen', icon: const Icon(Icons.delete_outline), onPressed: () => unawaited(HealthCoach.delete(repo, r.id))),
                                  ),
                              ],
                            ),
                          ),
                        ),
                    ]),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    ),
  );
}
