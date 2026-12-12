import 'dart:convert';

import 'package:flutter/foundation.dart';

/// Eine neue Nachricht einer vom Nutzer gewählten App (Absender und Text aus der Benachrichtigung).
@immutable
class MessageAlert {
  const MessageAlert({required this.package, required this.title, required this.text});

  final String package;
  final String title;
  final String text;

  factory MessageAlert.fromMap(Map<Object?, Object?> m) => MessageAlert(
    package: (m['package'] as String?) ?? '',
    title: ((m['title'] as String?) ?? '').trim(),
    text: ((m['text'] as String?) ?? '').trim(),
  );

  bool get isEmpty => package.isEmpty || (title.isEmpty && text.isEmpty);

  @override
  bool operator ==(Object other) => other is MessageAlert && other.package == package && other.title == title && other.text == text;

  @override
  int get hashCode => Object.hash(package, title, text);
}

/// Gewählte Apps: Speicherformat und Auswahl.
abstract class MessageApps {
  static List<String> parse(String raw) {
    if (raw.trim().isEmpty) return const [];
    try {
      final v = jsonDecode(raw);
      if (v is List) return [for (final e in v) if (e is String && e.isNotEmpty) e];
    } on FormatException {
      // kaputt: wie leer behandeln (Fenster aus)
    }
    return const [];
  }

  static String encode(List<String> packages) => jsonEncode(packages);

  static List<String> toggled(List<String> packages, String package) =>
      packages.contains(package) ? [for (final p in packages) if (p != package) p] : [...packages, package];
}

/// Verhindert, dass dieselbe Meldung kurz hintereinander mehrfach als Fenster erscheint.
class MessageDedupe {
  MessageDedupe({this.window = const Duration(seconds: 8)});

  final Duration window;
  final _last = <MessageAlert, DateTime>{};

  bool accept(MessageAlert m, DateTime now) {
    _last.removeWhere((_, t) => now.difference(t) > window);
    if (m.isEmpty || _last.containsKey(m)) return false;
    _last[m] = now;
    return true;
  }
}

/// Eine aktuell sichtbare Meldung einer gewählten App (Übersicht in Erinnerungen). Nur im Arbeitsspeicher.
@immutable
class ActiveMessage {
  const ActiveMessage({required this.key, required this.package, required this.title, required this.text, required this.time});

  final String key, package, title, text;
  final DateTime time;

  static ActiveMessage? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final pkg = raw['package'];
    if (pkg is! String || pkg.isEmpty) return null;
    final title = ((raw['title'] as String?) ?? '').trim();
    final text = ((raw['text'] as String?) ?? '').trim();
    if (title.isEmpty && text.isEmpty) return null;
    final t = raw['time'];
    return ActiveMessage(
      key: (raw['key'] as String?) ?? '$pkg|$title|$text',
      package: pkg,
      title: title,
      text: text,
      time: t is num ? DateTime.fromMillisecondsSinceEpoch(t.toInt()) : DateTime.fromMillisecondsSinceEpoch(0),
    );
  }

  /// Neueste zuerst; doppelte Schlüssel nur einmal.
  static List<ActiveMessage> sortedUnique(Iterable<ActiveMessage> list) {
    final seen = <String>{};
    final out = [for (final m in list) if (seen.add(m.key)) m]..sort((a, b) => b.time.compareTo(a.time));
    return out;
  }
}
