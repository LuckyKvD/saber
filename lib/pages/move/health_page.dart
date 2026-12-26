import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:saber/components/day_line.dart';
import 'package:saber/data/day_log.dart';
import 'package:saber/data/move/achievements.dart';
import 'package:saber/data/ablage/ablage_feder.dart';
import 'package:saber/data/ablage/ablage_service.dart';
import 'package:saber/data/ai/ai_client.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/move/health_report_pdf.dart';
import 'package:saber/data/move/health_coach.dart';
import 'package:saber/data/move/health_findings.dart';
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
  const HealthPage({super.key, this.repo, this.now});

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
        actions: [TextButton(key: const Key('report-close'), onPressed: () => Navigator.pop(d), child: const Text('Schließen'))],
      ),
    );
  }

  Future<void> _coach() async {
    final lines = HealthCoach.overall(repo, await HealthFindings.list(), _now);
    if (!mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      useRootNavigator: false,
      builder: (d) => AlertDialog(
        key: const Key('coach-preview'),
        title: Text('Das geht an ${AiClient.provider.label}'),
        content: SingleChildScrollView(child: Text(lines.isEmpty ? 'Noch keine Werte.' : lines.join('\n'))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Abbrechen')),
          FilledButton(key: const Key('coach-send'), onPressed: lines.isEmpty ? null : () => Navigator.pop(d, true), child: const Text('Senden')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() {
      _busy = true;
      _note = null;
    });
    var done = false;
    try {
      await HealthCoach.create(repo, lines, _now);
      done = true;
    } on AiException catch (e) {
      _note = e.toString();
    } on Object {
      _note = 'Die KI-Einschätzung ist fehlgeschlagen.';
    }
    if (!mounted) return;
    setState(() => _busy = false);
    if (done) await _showReport(HealthCoach.reports(repo).first);
  }

  Future<void> _export() async {
    final way = await showDialog<String>(
      context: context,
      useRootNavigator: false,
      builder: (d) => AlertDialog(
        title: const Text('Bericht weitergeben?'),
        content: const Text('Die PDF enthält Geburtsdatum, Gesundheitsgeschichte, Medikamente, Werte und Befund-Einordnungen.\n\nIn der Ablage liegt sie verschlüsselt. Beim Teilen nach außen ist sie unverschlüsselt.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('Abbrechen')),
          TextButton(key: const Key('report-share'), onPressed: () => Navigator.pop(d, 'share'), child: const Text('Extern teilen')),
          FilledButton(key: const Key('report-ablage'), onPressed: () => Navigator.pop(d, 'ablage'), child: const Text('Verschlüsselt ablegen')),
        ],
      ),
    );
    if (way == null || !mounted) return;
    if (way == 'ablage' && (!AblageService.unlocked || !AblageService.hasLocation)) {
      setState(() => _note = 'Die Ablage ist noch nicht eingerichtet oder gesperrt (Einstellungen → Ablage).');
      return;
    }
    final name = 'Gesundheitsbericht ${moveDateKey(_now)}.pdf';
    try {
      final bytes = await HealthReportPdf.build(repo, await HealthFindings.list(), _now);
      if (way == 'share') {
        if (mounted) await FileManager.exportFile(name, bytes, context: context);
        return;
      }
      final store = await AblageService.open();
      final docs = (await store.scan(cloudOnlyOk: !stows.ablageKeepLocal.value)).docs;
      await AblageFeder.put(store, name: name, bytes: bytes, folder: 'Gesundheit', existing: docs);
      if (mounted) setState(() => _note = 'Verschlüsselt in der Ablage, Ordner „Gesundheit“.');
    } on Object {
      if (mounted) setState(() => _note = 'Der Bericht konnte nicht erstellt oder abgelegt werden.');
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

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Gesundheit')),
    body: ListenableBuilder(
      listenable: Listenable.merge([repo, stows.homeHealthHidden, stows.healthAutoWeekly, stows.healthShow]),
      builder: (context, _) {
        final theme = Theme.of(context);
        final goals = HealthGoals.of(repo.state);
        final health = MoveHealth(repo.state);
        final plan = goals.plan;
        final weight = healthWeight(health, _now);
        String d(DateTime t) => '${t.day}.${t.month}.${t.year}';
        final lines = healthLines(repo.state, _now).where((l) => !l.startsWith('Ziel ')).toList();
        return ListView(
          padding: const EdgeInsets.all(12),
          children: [
            if (_busy) const LinearProgressIndicator(),
            if (_note != null) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(_note!)),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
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
                    Text('Deine Ziele 🎯', style: theme.textTheme.titleMedium),
                    if (stows.healthShow.value)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Wrap(
                          spacing: 10,
                          runSpacing: 6,
                          children: [
                            for (final t in trophiesFor(repo.state, _now).where((t) => !t.quiet))
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [TrophyIcon(t.tier, size: 28), const SizedBox(width: 4), Text(t.title, style: const TextStyle(fontWeight: FontWeight.w700))],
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
                    if (lines.isEmpty) const Text('Noch keine Werte. Zugriff unter Bewegung → Quellen erlauben oder nachtragen.'),
                    for (final l in lines) Padding(padding: const EdgeInsets.only(bottom: 4), child: Text(l)),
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
                    Text('Coach', style: theme.textTheme.titleMedium),
                    const Text(HealthCoach.note),
                    const SizedBox(height: 6),
                    FilledButton.icon(
                      key: const Key('health-coach'),
                      icon: const Icon(Icons.auto_awesome),
                      label: const Text('Gesamtbeurteilung holen'),
                      onPressed: _busy ? null : () => unawaited(_coach()),
                    ),
                    SwitchListTile(
                      key: const Key('health-weekly'),
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Wochenresümee automatisch'),
                      subtitle: const Text('Einmal je Woche beim Öffnen von Feder. Schickt die Werte ohne Vorschau an die KI.'),
                      value: stows.healthAutoWeekly.value,
                      onChanged: (v) => stows.healthAutoWeekly.value = v,
                    ),
                    for (final r in HealthCoach.reports(repo))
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
            PersonCard(repo: repo, now: _now),
            MedicationCard(repo: repo, now: _now),
            HealthFindingsCard(now: widget.now, repo: repo),
            FilledButton.tonalIcon(
              key: const Key('health-export'),
              icon: const Icon(Icons.picture_as_pdf_outlined),
              label: const Text('Bericht als PDF weitergeben'),
              onPressed: _busy ? null : () => unawaited(_export()),
            ),
            TextButton.icon(
              key: const Key('health-history'),
              icon: const Icon(Icons.history),
              label: const Text('Ältere Werte nachladen (1 Jahr)'),
              onPressed: _busy ? null : () => unawaited(_history()),
            ),
          ],
        );
      },
    ),
  );
}
