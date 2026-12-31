import 'package:saber/data/ai/ai_client.dart';
import 'package:saber/data/move/mood.dart';
import 'package:saber/data/move/health_due.dart';
import 'package:saber/data/move/health_findings.dart';
import 'package:saber/data/move/lab_overview.dart';
import 'package:saber/data/move/medication.dart';
import 'package:saber/data/move/move_health.dart';
import 'package:saber/data/move/health_person.dart';
import 'package:saber/data/move/health_goals.dart';
import 'package:saber/data/move/health_records.dart';
import 'package:saber/data/move/health_rest.dart';
import 'package:saber/data/move/move_config.dart';
import 'package:saber/data/move/move_repo.dart';
import 'package:saber/data/prefs.dart';

/// Eine gespeicherte Einschätzung.
class HealthReport {
  /// Gesamtbild der Blutwerte.
  bool get lab => id.startsWith('lab-');
  /// Verknüpfte Gesamtbeurteilung aller Befunde.
  bool get verdict => id.startsWith('verdict-');
  String get title => '${verdict ? 'Gesamtbeurteilung' : lab ? 'Gesamtbild Blutwerte' : (weekly ? 'Wochenresümee' : 'Einschätzung')} vom ${at.day}.${at.month}.${at.year}';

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
      '${HealthFindings.plainLanguage}'
      'Du bist ein herzlicher, fröhlicher Gesundheitscoach und sprichst die Person mit „du“ an. Du bekommst alles, was erfasst ist: Angaben zur Person, Gesundheitsgeschichte, '
      'Medikamente, Messwerte, Bewegung, Blutwerte, EKG-Einordnungen und Berichte (Arzt, Klinik, Messgeräte). Bewerte alles zusammen und stelle Zusammenhänge her. Gleiche die Aktivitäten ausdrücklich mit den Empfehlungen aus den Arztberichten, der Gesundheitsgeschichte und den üblichen Bewegungsempfehlungen ab: was passt schon, was fehlt, was eher nicht. '
      'Schreibe auf Deutsch, höchstens 900 Wörter, höflich, warm, fröhlich und motivierend, mit passenden Emojis in jedem Abschnitt und gern etwas Augenzwinkern, nie auf Kosten ernster Befunde. Es soll Spaß machen, das zu lesen. '
      'Beginne mit dem, was gut läuft, und lobe ehrlich. Danach diese Abschnitte: „Dein Gesamtbild“, „Deine Blutwerte“, „Dein Herz“, „Deine Bewegung“, '
      '„Was deine Berichte sagen“, „Tipps und Anregungen“ (fünf bis acht konkrete Ideen zu Essen, Trinken, Bewegung, Schlaf, Entspannung und Alltag, dazu eine Sache, die einfach Freude macht; passend zu Geschichte, Medikamenten und Berichten), „Dein Plan für die Woche“ (höchstens drei kleine, machbare Schritte), „Im Blick behalten“, „Mit dem Arzt besprechen“. Lass Abschnitte ohne Daten weg und sag kurz, was fehlt. '
      'Schließe mit einem Satz, der Mut macht. Beschönige nichts: Liegt ein Wert außerhalb üblicher Bereiche, sag es klar und ruhig und rate zum Arzt. '
      'Stelle keine Diagnose und ändere keine Medikamente; mögliche Einflüsse von Erkrankungen oder Medikamenten nenne nur als Frage für den Arzt oder die Apotheke. '
      'Zu Terminen gilt nur die Zeile „Termine“; nenne keine anderen als überfällig oder offen. '
      'Ruhe gehört zum Training: Urteile selbst aus den Erholungswerten gegen den eigenen Schnitt, den aktiven Tagen und dem Befinden, ob ein Ruhetag sinnvoll ist. '
      'Wenn ja, empfiehl ihn ausdrücklich statt eines weiteren Spaziergangs und sage, woran du das festmachst. Viele aktive Tage allein sind noch kein Grund. '
      'Hinweise und Wünsche der Person arbeitest du ein, soweit sie der Gesundheit nicht schaden. '
      'Erfinde keine Werte. Fehlen Alter oder Größe, weise freundlich darauf hin, dass man sie unter „Über dich“ eintragen kann.';

  /// Alles, was in die Gesamtbeurteilung geht.
  static List<String> overall(MoveRepo repo, List<Finding> findings, DateTime now) {
    String cut(String t, int max) => t.length > max ? t.substring(0, max) : t;
    final lab = findings.where((f) => f.kind == FindingKind.labor && f.text.isNotEmpty).toList()..sort((a, b) => b.date.compareTo(a.date));
    final ekg = findings.where((f) => f.kind == FindingKind.ekg && f.text.isNotEmpty).toList()..sort((a, b) => b.date.compareTo(a.date));
    final docs = findings.where((f) => f.kind == FindingKind.arzt && f.text.isNotEmpty).toList()..sort((a, b) => b.date.compareTo(a.date));
    final table = labTable(findings);
    return [
      ..._about(repo, now),
      ...restAndWishLines(repo.state, now),
      ...HealthRecords.lines(repo.state, now),
      if (HealthDue.report(repo.state, findings, now) case final due when due.isNotEmpty)
        'Termine (verbindlicher Stand): ${due.map((d) => '${d.title}: ${d.status(now)}').join('; ')}',
      ...healthLines(repo.state, now),
      ...MoodLog.lines(repo.state, now),
      ...activityLines(MoveHealth(repo.state), now),
      if (table.isNotEmpty) 'Blutwerte über die Zeit:',
      ...table,
      if (lab.isNotEmpty) 'Letzte Einordnung der Blutwerte (${lab.first.stamp}): ${cut(lab.first.text, 1200)}',
      for (final f in ekg.take(2)) 'EKG vom ${f.stamp}, Einordnung: ${cut(f.text, 1200)}',
      // Getrennt gezählt, damit viele Geräteberichte die Arztberichte nicht verdrängen.
      for (final f in docs.where((f) => !f.fromDevice).take(5)) 'Arztbericht vom ${moveDateKey(f.date)}, Zusammenfassung: ${cut(f.text, 1500)}',
      for (final f in docs.where((f) => f.fromDevice).take(4)) 'Gerätebericht vom ${moveDateKey(f.date)}, Zusammenfassung: ${cut(f.text, 1000)}',
    ];
  }

  static const verdictSystem =
      '${HealthFindings.plainLanguage}'
      'Du erstellst eine verknüpfte Gesamtbeurteilung der Gesundheit und sprichst die Person mit „du“ an. Du bekommst alle Berichte von Arzt, Klinik und Messgeräten, EKG-Einordnungen, Blutwerte über die Jahre, '
      'Messwerte, Medikamente und die Gesundheitsgeschichte. Fasse die Berichte NICHT einzeln nacheinander zusammen und bestätige nicht, was du erhalten hast. Verbinde die Befunde: '
      'Was stützt sich gegenseitig, was widerspricht sich, was hat sich über die Jahre verändert, welche Zusammenhänge zu Medikamenten, Gewicht, Blutdruck oder Bewegung sind denkbar. '
      'Nenne nur, was auffällig ist oder beobachtet werden sollte; Unauffälliges in höchstens zwei Sätzen. Höchstens 550 Wörter, sachlich, klar, ohne Emojis und ohne Floskeln. Schreibe in kurzen Stichpunkten statt Fließtext, je Punkt höchstens zwei Zeilen; nur „Kurz gesagt“ darf aus Sätzen bestehen. '
      'Gliederung, jede Überschrift in einer eigenen Zeile mit „## “: „## Kurz gesagt“ (drei bis fünf Sätze), „## Auffälligkeiten“ (nach Wichtigkeit, je Punkt eine Zeile mit „- “: Befund, Werte mit Datum, Quelle), '
      '„## Zusammenhänge“, „## Verlauf über die Jahre“, „## Fragen an den Arzt“ (höchstens zehn, je Zeile mit „[ ] “), „## Was fehlt oder veraltet ist“, „## Begriffe einfach erklärt“ (JEDES Fachwort, jede Abkürzung und jeder Laborwert, der oben vorkommt, je Zeile mit „- “: Wort, dann in einem Satz, wofür es da ist; dieser Abschnitt zählt nicht zur Wortgrenze). '
      'Kennzeichne Vermutungen ausdrücklich als „möglich“. Stelle keine Diagnose, ändere keine Medikamente, erfinde keine Werte und keine Befunde.';

  /// Alles für die Gesamtbeurteilung: kein Bericht fällt weg, lange werden gleichmäßig gekürzt.
  static List<String> verdictLines(MoveRepo repo, List<Finding> findings, DateTime now) {
    final docs = findings.where((f) => f.kind != FindingKind.labor && f.text.isNotEmpty).toList()..sort((a, b) => a.date.compareTo(b.date));
    final lab = findings.where((f) => f.kind == FindingKind.labor && f.text.isNotEmpty).toList()..sort((a, b) => b.date.compareTo(a.date));
    final max = docs.isEmpty ? 0 : (80000 ~/ docs.length).clamp(600, 6000);
    String cut(String t, int n) => t.length > n ? t.substring(0, n) : t;
    final table = labTable(findings);
    return [
      'Heute: ${moveDateKey(now)}',
      ..._about(repo, now),
      ...HealthRecords.lines(repo.state, now),
      ...healthLines(repo.state, now),
      ...MoodLog.lines(repo.state, now),
      ...activityLines(MoveHealth(repo.state), now),
      if (table.isNotEmpty) 'Blutwerte über die Zeit:',
      ...table,
      for (final f in lab.take(3)) 'Einordnung der Blutwerte vom ${f.stamp}: ${cut(f.text, 1500)}',
      for (final f in docs) '${f.kind.label} vom ${f.stamp}: ${cut(f.text, max)}',
    ];
  }

  /// Fragt die KI und speichert die Gesamtbeurteilung.
  static Future<String> verdict(MoveRepo repo, List<Finding> findings, DateTime now) async {
    final text = (await ask(verdictSystem, verdictLines(repo, findings, now).join('\n'))).trim();
    await repo.set('${prefix}verdict-${now.millisecondsSinceEpoch}', {'at': now.toIso8601String(), 'text': text});
    return text;
  }

  /// Zusatz für das Wochenresümee: vorige Woche, Vorhaben, freie Zeitfenster.
  static Future<List<String>> Function(MoveRepo repo, DateTime now)? weekContext;

  static const weekSystem =
      ' Dies ist der Wochenplan zum Wochenbeginn. Schau zuerst freundlich auf die vorige Woche, ohne Vorwurf für Ausgelassenes. '
      'Der Abschnitt „Dein Plan für die Woche“ nennt je Tag, was wann gut passt: Nimm dafür nur Zeiten aus „Freie Zeitfenster diese Woche“, erfinde keine, '
      'berücksichtige Erholung, Schlaf und die übrigen Werte und lass Tage frei, wenn das besser ist. '
      'Sei dabei einfallsreich und abwechslungsreich: Gib jedem Termin eine eigene kleine Idee (zum Beispiel Fotorunde, Hörbuchrunde, neue Richtung, Tempowechsel, Geräterunde mit einem Schwerpunkt), '
      'schließe den Plan mit einer „Idee der Woche“ und erfinde keine Orte und keinen Trainingsplan mit Sätzen und Gewichten.';

  /// In Tests ersetzbar.
  static Future<String> Function(String system, String user) ask = (s, u) => AiClient.complete(system: s, user: u, maxTokens: 8000, area: AiArea.health);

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
    final text = (await ask(weekly ? '$system$weekSystem' : system, lines.join('\n'))).trim();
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
      '${HealthFindings.plainLanguage}'
      'Du bist ein herzlicher Gesundheitscoach und sprichst die Person mit „du“ an. Du bekommst alle Blutwerte über die Zeit. Antworte auf Deutsch, höchstens 600 Wörter, '
      'fröhlich und motivierend mit passenden Emojis, am Ende drei bis fünf alltagstaugliche Tipps, mit den Abschnitten: „Die große Richtung“, „Besser geworden“, „Im Blick behalten“, „Zum Arzt“. Beschönige nichts, stelle keine Diagnose, '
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
    if (healthLines(repo.state, now).length < 2 && repo.state.goals.isEmpty) return false;
    _running = true;
    try {
      final extra = await weekContext?.call(repo, now) ?? const <String>[];
      await create(repo, [...overall(repo, await HealthFindings.list(), now), ...extra], now, weekly: true);
      return true;
    } on Object {
      return false;
    } finally {
      _running = false;
    }
  }
}
