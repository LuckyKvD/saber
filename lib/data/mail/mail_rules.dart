import 'dart:convert';

import 'package:saber/data/mail/mail_db.dart';
import 'package:saber/data/mail/mail_sync.dart';

/// Wonach eine Sortierregel sucht.
enum RuleField {
  from('Absender'),
  subject('Betreff'),
  to('Empfänger');

  const RuleField(this.label);
  final String label;
}

/// Eine Sortierregel: Enthält [field] den [text], kommt die Mail in [targetPath].
/// Regeln gelten je Konto und für neu eintreffende Mails im Posteingang.
class MailRule {
  const MailRule({required this.id, required this.acc, required this.field, required this.text, required this.targetPath});

  final String id;
  final String acc;
  final RuleField field;
  final String text;
  final String targetPath;

  bool matches(MailHeader h) {
    final t = text.trim().toLowerCase();
    if (t.isEmpty || h.acc != acc) return false;
    final hay = switch (field) {
      RuleField.from => '${h.fromName} ${h.fromAddr}',
      RuleField.subject => h.subject,
      RuleField.to => h.to,
    };
    return hay.toLowerCase().contains(t);
  }

  Map<String, dynamic> toJson() => {'id': id, 'acc': acc, 'field': field.name, 'text': text, 'target': targetPath};

  static MailRule? fromJson(Object? j) {
    if (j is! Map) return null;
    final text = j['text'], target = j['target'], acc = j['acc'];
    if (text is! String || target is! String || acc is! String) return null;
    return MailRule(
      id: (j['id'] as String?) ?? '$acc|$text|$target',
      acc: acc,
      field: RuleField.values.firstWhere((f) => f.name == j['field'], orElse: () => RuleField.from),
      text: text,
      targetPath: target,
    );
  }
}

/// Regelliste im lokalen Merkspeicher der Mail-Datenbank.
class MailRules {
  MailRules._();

  static const _key = 'rules';

  static List<MailRule> load(MailDb db) => decode(db.getValue(_key) ?? '');

  static List<MailRule> decode(String raw) {
    try {
      final list = jsonDecode(raw.isEmpty ? '[]' : raw) as List;
      return [for (final e in list) ?MailRule.fromJson(e)];
    } catch (_) {
      return const [];
    }
  }

  static String encode(List<MailRule> rules) => jsonEncode([for (final r in rules) r.toJson()]);

  static void save(MailDb db, List<MailRule> rules) => db.setValue(_key, encode(rules));

  /// Legt je Absenderadresse eine Regel „Absender enthält Adresse → Spam-Ordner“ an (ohne Doppelte).
  /// Gibt die Zahl der neuen Regeln zurück.
  static int addSpamRules(MailDb db, String acc, Iterable<String> addrs, String junkPath) {
    final rules = load(db);
    var added = 0;
    for (final raw in addrs) {
      final a = raw.trim().toLowerCase();
      if (a.isEmpty) continue;
      final exists = rules.any((r) => r.acc == acc && r.field == RuleField.from && r.text.trim().toLowerCase() == a && r.targetPath == junkPath);
      if (exists) continue;
      rules.add(MailRule(id: '${DateTime.now().microsecondsSinceEpoch}-$added', acc: acc, field: RuleField.from, text: a, targetPath: junkPath));
      added++;
    }
    if (added > 0) save(db, rules);
    return added;
  }

  /// „Kein Spam“: entfernt die Spam-Regeln dieser Absender, sonst würde die nächste Mail wieder im Spam landen.
  static int removeSpamRules(MailDb db, String acc, Iterable<String> addrs, String junkPath) {
    final set = {for (final a in addrs) a.trim().toLowerCase()};
    final rules = load(db);
    final keep = [for (final r in rules) if (!(r.acc == acc && r.field == RuleField.from && r.targetPath == junkPath && set.contains(r.text.trim().toLowerCase()))) r];
    final removed = rules.length - keep.length;
    if (removed > 0) save(db, keep);
    return removed;
  }

  /// Erste passende Regel (Reihenfolge der Liste).
  static MailRule? firstMatch(List<MailRule> rules, MailHeader h) {
    for (final r in rules) {
      if (r.matches(h)) return r;
    }
    return null;
  }

  /// Wendet die Regeln auf [list] (Mails des Posteingangs) an und verschiebt auf dem Server.
  /// Ordner, die es nicht mehr gibt, werden übersprungen. Fehler lassen die Mail im Posteingang.
  /// Gibt die Zahl der verschobenen Mails zurück.
  static Future<int> applyTo(MailSync sync, List<MailHeader> list) async {
    final rules = load(sync.db).where((r) => r.acc == sync.account.id).toList();
    if (rules.isEmpty || list.isEmpty) return 0;
    final existing = sync.db.folders(sync.account.id).map((f) => f.path).toSet();
    final groups = <(String, String), List<int>>{};
    for (final h in list) {
      final r = firstMatch(rules, h);
      if (r == null || r.targetPath == h.path || !existing.contains(r.targetPath)) continue;
      groups.putIfAbsent((h.path, r.targetPath), () => []).add(h.uid);
    }
    var moved = 0;
    for (final e in groups.entries) {
      try {
        await sync.move(e.key.$1, e.value, e.key.$2);
        moved += e.value.length;
      } catch (_) {}
    }
    return moved;
  }
}
