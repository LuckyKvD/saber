import 'package:saber/data/ai/ai_client.dart';
import 'package:saber/data/move/health_findings.dart';
import 'package:saber/data/move/lab_overview.dart';
import 'package:saber/data/move/medication.dart';
import 'package:saber/data/move/move_health.dart';
import 'package:saber/data/move/health_person.dart';
import 'package:saber/data/move/health_goals.dart';
import 'package:saber/data/move/move_config.dart';
import 'package:saber/data/move/move_repo.dart';
import 'package:saber/data/prefs.dart';

/// Eine gespeicherte Einschätzung.
class HealthReport {
  /// Gesamtbild der Blutwerte.
  bool get lab => id.startsWith('lab-');
  String get title => '${lab ? 'Gesamtbild Blutwerte' : (weekly ? 'Wochenresümee' : 'Einschätzung')} vom ${at.day}.${at.month}.${at.year}';

  const HealthReport(this.id, this.at, this.text, {this.weekly = false});
  final String id, text;
  final DateTime at;
  final bool weekly;
}

/// KI-Coach zu den Gesundheitswerten. Gesendet werden nur die Zeilen aus [healthLines].
abstract class HealthCoach {
  static const prefix = 'health/report/';
  static const note = 'KI-Einschätzung, kann falsch sein und ersetzt keine ärztliche Untersuchung.';

  static const system =
      'Du bist ein herzlicher, fröhlicher Fitness- und Gesundheitscoach und sprichst die Person mit „du“ an. Du bekommst Mittelwerte und Ziele. '
      'Schreibe auf Deutsch, höchstens 280 Wörter, höflich, warm und motivierend, gern mit ein paar passenden Emojis. Es soll Spaß machen, das zu lesen. '
      'Beginne mit dem, was gut läuft, und lobe ehrlich. Danach diese Abschnitte: „Dein Stand“ (zu den Zielen), '
      '„Dein Plan für die Woche“ (höchstens drei kleine, machbare Schritte), „Lieber weniger“ (höchstens zwei Punkte), „Im Blick behalten“. '
      'Schließe mit einem Satz, der Mut macht. Beschönige nichts: Liegt ein Wert außerhalb üblicher Bereiche, sag es klar und ruhig und rate zum Arzt. '
      'Stelle keine Diagnose und ändere keine Medikamente. Erfinde keine Werte; fehlt etwas, sag es. Fehlen Alter oder Größe, weise freundlich darauf hin, dass man sie unter „Über dich“ eintragen kann.';

  /// In Tests ersetzbar.
  static Future<String> Function(String system, String user) ask = (s, u) => AiClient.complete(system: s, user: u, maxTokens: 8000);

  static DateTime monday(DateTime now) => DateTime(now.year, now.month, now.day - now.weekday + 1);

  static String weekId(DateTime now) => 'week-${moveDateKey(monday(now))}';

  static List<HealthReport> reports(MoveRepo repo) {
    final out = <HealthReport>[];
    for (final e in repo.state.withPrefix(prefix).entries) {
      final v = e.value;
      if (v is! Map) continue;
      final at = DateTime.tryParse('${v['at']}');
      if (at == null) continue;
      out.add(HealthReport(e.key, at, '${v['text']}', weekly: e.key.startsWith('week-')));
    }
    return out..sort((a, b) => b.at.compareTo(a.at));
  }

  /// Fragt die KI und speichert die Antwort.
  static Future<String> create(MoveRepo repo, List<String> lines, DateTime now, {bool weekly = false}) async {
    final all = [...lines, ..._about(repo, now)];
    final text = (await ask(system, all.join('\n'))).trim();
    final id = weekly ? weekId(now) : 'now-${now.millisecondsSinceEpoch}';
    await repo.set('$prefix$id', {'at': now.toIso8601String(), 'text': text});
    return text;
  }

  /// Angaben zur Person und Medikamente.
  static List<String> _about(MoveRepo repo, DateTime now) => [
    ...HealthPerson.of(repo.state).lines(now, healthWeight(MoveHealth(repo.state), now)),
    ...Medication.lines(Medication.of(repo.state)),
  ];

  static const labOverviewSystem =
      'Du bist ein herzlicher Gesundheitscoach und sprichst die Person mit „du“ an. Du bekommst alle Blutwerte über die Zeit. Antworte auf Deutsch, höchstens 350 Wörter, '
      'freundlich und motivierend, mit den Abschnitten: „Die große Richtung“, „Besser geworden“, „Im Blick behalten“, „Zum Arzt“. Beschönige nichts, stelle keine Diagnose, '
      'ändere keine Medikamente und erfinde keine Werte.';

  /// Gesamtbild über alle Laborwerte; wird als eigene Einschätzung gespeichert.
  static Future<bool> labOverview(MoveRepo repo, List<Finding> findings, DateTime now) async {
    final table = labTable(findings);
    if (table.isEmpty) return false;
    final text = (await ask(labOverviewSystem, [...table, ..._about(repo, now)].join('\n'))).trim();
    await repo.set('${prefix}lab-${now.millisecondsSinceEpoch}', {'at': now.toIso8601String(), 'text': text});
    return true;
  }

  static Future<void> delete(MoveRepo repo, String id) => repo.set('$prefix$id', null);

  static var _running = false;

  /// Wochenresümee beim Öffnen: nur wenn eingeschaltet, höchstens eines je Kalenderwoche.
  static Future<bool> maybeWeekly(MoveRepo repo, DateTime now) async {
    if (_running || !stows.healthAutoWeekly.value || !AiClient.configured) return false;
    if (!repo.loaded || repo.state.value('$prefix${weekId(now)}') != null) return false;
    final lines = healthLines(repo.state, now);
    if (lines.length < 2) return false;
    _running = true;
    try {
      lines.addAll(HealthFindings.lines(await HealthFindings.list()));
      await create(repo, lines, now, weekly: true);
      return true;
    } on Object {
      return false;
    } finally {
      _running = false;
    }
  }
}
