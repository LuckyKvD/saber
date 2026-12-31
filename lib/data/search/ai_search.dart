import 'package:saber/data/ai/ai_client.dart';
import 'package:saber/data/calendar/cal_model.dart';
import 'package:saber/data/move/ai_calendar_guard.dart';
import 'package:saber/data/search/global_search.dart';
import 'package:saber/data/text_find.dart';

/// KI-Suche (nur auf Knopfdruck, mit Nachfrage): Feder wählt die Treffer selbst und lokal aus, zeigt dir, was gesendet würde, und schickt erst nach deinem Ja
/// kurze Ausschnitte an den eingestellten KI-Anbieter. Nie der ganze Bestand, nie ohne Knopfdruck.
class AiSearch {
  AiSearch._();

  static const maxCandidates = 12;
  static const maxExcerpt = 600;
  static const maxTotalChars = 6000;

  static const _stop = {
    'der', 'die', 'das', 'den', 'dem', 'des', 'ein', 'eine', 'einen', 'einem', 'einer', 'und', 'oder', 'aber', 'ist', 'sind', 'war', 'waren',
    'wie', 'was', 'wer', 'wo', 'wann', 'wieso', 'warum', 'welche', 'welcher', 'welches', 'wieviel', 'viel', 'mit', 'von', 'vom', 'zu', 'zum',
    'zur', 'im', 'in', 'am', 'an', 'auf', 'aus', 'bei', 'für', 'fuer', 'über', 'ueber', 'nach', 'um', 'es', 'ich', 'mir', 'mich', 'mein',
    'meine', 'meinen', 'meiner', 'hat', 'haben', 'hatte', 'habe', 'gibt', 'kann', 'bitte', 'finde', 'such', 'suche', 'zeig', 'zeige', 'nicht',
    'auch', 'noch', 'nur', 'dass', 'wird', 'wurde', 'wurden', 'the', 'and', 'for', 'with',
  };

  /// Suchwörter aus einer Frage: Füllwörter fallen weg, Reste bleiben in der Reihenfolge der Frage.
  static List<String> keywords(String question) {
    final out = <String>[];
    for (final w in question.split(RegExp(r'[^\p{L}\p{N}]+', unicode: true))) {
      final t = w.trim();
      if (t.length < 3) continue;
      if (_stop.contains(t.toLowerCase())) continue;
      if (!out.any((o) => TextFind.same(o, t))) out.add(t);
    }
    return out;
  }

  /// Ein Kandidat samt dem Text, der gesendet würde.
  /// Termine laufen immer über die Prüfstelle; ohne [guard] bleibt alles gesperrt.
  static String excerptOf(GlobalHit h, [AiCalendarGuard? guard]) {
    if (h.kind == GlobalKind.termin) {
      final o = h.ref;
      return o is CalOccurrence ? (guard ?? AiCalendarGuard()).occurrenceText(o) : 'Termin – ${h.subtitle}';
    }
    final parts = [h.title, if (h.subtitle.isNotEmpty) h.subtitle, if (h.snippet.isNotEmpty) h.snippet];
    final t = parts.join(' – ');
    return t.length > maxExcerpt ? '${t.substring(0, maxExcerpt)}…' : t;
  }

  /// Wählt die besten Treffer lokal aus: erst alle Wörter der Frage zusammen, dann reihum einzeln, bis [maxCandidates] voll sind.
  /// Nichts davon verlässt das Gerät.
  static Future<List<GlobalHit>> candidates(GlobalSearch search, String question) async {
    final words = keywords(question);
    if (words.isEmpty) return const [];
    final picked = <GlobalHit>[];
    final seen = <String>{};
    void add(Iterable<GlobalHit> l) {
      for (final h in l) {
        if (picked.length >= maxCandidates) return;
        if (seen.add('${h.kind.name}|${h.title}|${h.subtitle}')) picked.add(h);
      }
    }

    add((await search.run(words.join(' '), perKind: 6)));
    // Sonst mit weniger Wörtern: jedes Wort einzeln, Treffer mit Textausschnitt zuerst.
    if (picked.length < maxCandidates) {
      for (final w in words) {
        final l = await search.run(w, perKind: 4);
        add([...l.where((h) => h.snippet.isNotEmpty), ...l.where((h) => h.snippet.isEmpty)]);
      }
    }
    return picked;
  }

  static const system =
      'Du beantwortest eine Frage ausschließlich anhand nummerierter Ausschnitte aus den privaten Unterlagen des Nutzers '
      '(Dokumente, Mails, Termine, Aufgaben, Kontakte). Antworte kurz auf Deutsch und nenne die Nummern der Ausschnitte, auf die du '
      'dich stützt, z. B. [2]. Steht die Antwort nicht in den Ausschnitten, sag das offen und rate nicht. Erfinde keine Fakten, Zahlen, Namen oder Daten. Stelle am Ende keine Rückfrage; sag stattdessen kurz, welche Angabe die Suche eingrenzen würde.';

  /// Der Text, der an die KI geht (für die Anzeige vor dem Senden und für den Aufruf identisch).
  static String prompt(String question, List<GlobalHit> hits, {String? previous, AiCalendarGuard? guard}) {
    final b = StringBuffer('Frage: ${question.trim()}\n\n');
    if (previous != null && previous.trim().isNotEmpty) {
      final p = previous.trim();
      b.write('Deine bisherige Antwort (zur Orientierung, die Nachfrage steht in der Frage):\n${p.length > 1500 ? p.substring(0, 1500) : p}\n\n');
    }
    b.writeln('Ausschnitte:');
    var total = 0;
    for (var i = 0; i < hits.length; i++) {
      final e = excerptOf(hits[i], guard);
      if (total + e.length > maxTotalChars) break;
      total += e.length;
      b.writeln('[${i + 1}] (${hits[i].kind.label}) $e');
    }
    return b.toString();
  }

  /// Fragt die KI (nur nach Bestätigung aufrufen). [complete] ist für Tests austauschbar.
  static Future<String> ask(
    String question,
    List<GlobalHit> hits, {
    String? previous,
    AiCalendarGuard? guard,
    Future<String> Function({required String system, required String user, int maxTokens})? complete,
  }) {
    final c = complete ?? ({required system, required user, maxTokens = 1024}) => AiClient.complete(system: system, user: user, maxTokens: maxTokens, area: AiArea.research);
    return c(system: system, user: prompt(question, hits, previous: previous, guard: guard), maxTokens: 1024);
  }
}
