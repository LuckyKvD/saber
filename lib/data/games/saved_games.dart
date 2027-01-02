import 'dart:convert';

import 'package:saber/data/prefs.dart';

/// Eine gemerkte Partie. Schach und Dame speichern die Züge (und werden daraus wieder aufgebaut),
/// Ludo und Sperrstein speichern den kompletten Stand in [extra].
class SavedGame {
  SavedGame({
    required this.id,
    required this.game,
    required this.name,
    this.mode = 'ai',
    this.level = 2,
    this.humanWhite = true,
    this.p1 = 'Weiß',
    this.p2 = 'Schwarz',
    List<String>? moves,
    this.result,
    DateTime? updated,
    this.extra,
  }) : moves = moves ?? [],
       updated = updated ?? DateTime.now();

  final String id;

  /// `schach`, `dame`, `backgammon`, `ludo`, `schebulon`, `sperrstein` oder `offskat`.
  final String game;
  String name;

  /// `ai` (gegen den Computer), `table` (zwei Spieler, Tablet liegt dazwischen), `pass` (zwei Spieler, Brett dreht sich).
  String mode;
  int level;
  bool humanWhite;
  String p1;
  String p2;
  List<String> moves;

  /// Ausgang der beendeten Partie als Text, null = läuft noch.
  String? result;
  DateTime updated;
  Map<String, dynamic>? extra;

  bool get finished => result != null;

  Map<String, dynamic> toJson() => {
    'id': id,
    'g': game,
    'n': name,
    'm': mode,
    'l': level,
    'w': humanWhite,
    'p1': p1,
    'p2': p2,
    'mv': moves,
    if (result != null) 'r': result,
    'u': updated.millisecondsSinceEpoch,
    if (extra != null) 'x': extra,
  };

  static SavedGame? fromJson(Object? o) {
    if (o is! Map) return null;
    final id = o['id'];
    final game = o['g'];
    if (id is! String || game is! String) return null;
    final mv = o['mv'];
    final x = o['x'];
    return SavedGame(
      id: id,
      game: game,
      name: o['n'] is String ? o['n'] as String : 'Partie',
      mode: o['m'] is String ? o['m'] as String : 'ai',
      level: o['l'] is int ? o['l'] as int : 2,
      humanWhite: o['w'] is bool ? o['w'] as bool : true,
      p1: o['p1'] is String ? o['p1'] as String : 'Weiß',
      p2: o['p2'] is String ? o['p2'] as String : 'Schwarz',
      moves: mv is List ? [for (final e in mv) e.toString()] : null,
      result: o['r'] is String ? o['r'] as String : null,
      updated: o['u'] is int ? DateTime.fromMillisecondsSinceEpoch(o['u'] as int) : null,
      extra: x is Map ? Map<String, dynamic>.from(x) : null,
    );
  }
}

/// Liste der gemerkten Partien (nur auf diesem Gerät) und die zuletzt geöffnete je Spiel.
class SavedGames {
  SavedGames._();

  static const maxGames = 40;

  static Map<String, dynamic> _read() {
    try {
      final v = jsonDecode(stows.savedGames.value);
      if (v is Map<String, dynamic>) return v;
    } on FormatException {
      // leer oder kaputt
    }
    return {};
  }

  static List<SavedGame> all({String? game}) {
    final list = _read()['list'];
    final out = <SavedGame>[];
    if (list is List) {
      for (final e in list) {
        final g = SavedGame.fromJson(e);
        if (g != null && (game == null || g.game == game)) out.add(g);
      }
    }
    return out;
  }

  static SavedGame? byId(String id) {
    for (final g in all()) {
      if (g.id == id) return g;
    }
    return null;
  }

  /// Die Partie, die dieses Spiel zuletzt offen hatte (damit sie nach der Home-Taste wieder da ist).
  static SavedGame? last(String game) {
    final last = _read()['last'];
    final id = last is Map ? last[game] : null;
    return id is String ? byId(id) : null;
  }

  /// Wird nach jeder Änderung aufgerufen (der Abgleich zwischen Geräten hängt sich hier ein).
  static void Function()? onChanged;

  /// Gelöschte Partien mit Zeitpunkt (ms), damit sie auf anderen Geräten nicht wieder auftauchen.
  static Map<String, int> tombstones() {
    final d = _read()['del'];
    return d is Map ? {for (final e in d.entries) if (e.key is String && e.value is int) e.key as String: e.value as int} : {};
  }

  /// Ersetzt die Liste durch einen abgeglichenen Stand (ohne die Zeitstempel zu ändern).
  static void replaceAll(List<SavedGame> list, Map<String, int> del) {
    final data = _read();
    final last = data['last'] is Map ? Map<String, dynamic>.from(data['last'] as Map) : <String, dynamic>{};
    final ids = {for (final g in list) g.id};
    last.removeWhere((_, v) => !ids.contains(v));
    stows.savedGames.value = jsonEncode({'list': [for (final e in list) e.toJson()], 'last': last, 'del': del});
  }

  static void upsert(SavedGame g) {
    g.updated = DateTime.now();
    final data = _read();
    final list = all()..removeWhere((e) => e.id == g.id);
    list.insert(0, g);
    if (list.length > maxGames) list.removeRange(maxGames, list.length);
    final last = data['last'] is Map ? Map<String, dynamic>.from(data['last'] as Map) : <String, dynamic>{};
    last[g.game] = g.id;
    final del = tombstones()..remove(g.id);
    stows.savedGames.value = jsonEncode({'list': [for (final e in list) e.toJson()], 'last': last, if (del.isNotEmpty) 'del': del});
    onChanged?.call();
  }

  static void remove(String id) {
    final data = _read();
    final list = all()..removeWhere((e) => e.id == id);
    final last = data['last'] is Map ? Map<String, dynamic>.from(data['last'] as Map) : <String, dynamic>{};
    last.removeWhere((_, v) => v == id);
    final del = tombstones()..[id] = DateTime.now().millisecondsSinceEpoch;
    stows.savedGames.value = jsonEncode({'list': [for (final e in list) e.toJson()], 'last': last, 'del': del});
    onChanged?.call();
  }

  static String newId() => DateTime.now().microsecondsSinceEpoch.toRadixString(36);
}
