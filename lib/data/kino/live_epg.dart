import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// Die gerade laufende Sendung eines Live-Senders.
class NowShow {
  const NowShow({required this.title, required this.start, required this.end, this.subtitle = '', this.description = ''});
  final String title, subtitle, description;
  final DateTime start, end;

  /// Anteil der Sendung, der schon gelaufen ist (0 bis 1); 0, wenn Start und Ende nicht stimmen.
  double progress(DateTime now) {
    final total = end.difference(start).inSeconds;
    if (total <= 0) return 0;
    return (now.difference(start).inSeconds / total).clamp(0.0, 1.0);
  }

  bool runningAt(DateTime now) => !now.isBefore(start) && now.isBefore(end);

  /// „20:15–21:45“ in Ortszeit.
  String get span {
    String t(DateTime d) {
      final l = d.toLocal();
      return '${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
    }

    return '${t(start)}–${t(end)}';
  }
}

/// Programminfos („Was läuft gerade?“) über die Zapp-Schnittstelle von MediathekView
/// (`/v1/shows/<Sender>`). Kein offizielles Angebot der Sender; fällt sie aus, bleibt die Zeile einfach leer.
abstract class LiveEpg {
  static const base = 'https://api.zapp.mediathekview.de/v1/shows/';

  /// Sender-Kennungen der Schnittstelle, nach dem Namen in der Startliste. Eigene Sender mit anderem Namen
  /// bekommen keine Programminfo.
  static const ids = {
    'das erste': 'das_erste',
    'zdf': 'zdf',
    'zdfneo': 'zdf_neo',
    'zdfinfo': 'zdf_info',
    'neo': 'zdf_neo',
    'info': 'zdf_info',
    'phoenix': 'phoenix',
    '3sat': 'dreisat',
    'arte': 'arte',
    'tagesschau24': 'tagesschau24',
    'ndr niedersachsen': 'ndr_nds',
    'ndr hamburg': 'ndr_hh',
    'swr rp': 'swr_rp',
    'hr': 'hr',
    'wdr köln': 'wdr',
    'wdr': 'wdr',
    'mdr sachsen': 'mdr_sachsen',
    'mdr sachsen-anhalt': 'mdr_sachsen_anhalt',
    'mdr thüringen': 'mdr_thueringen',
  };

  static String? idFor(String channelName) => ids[channelName.trim().toLowerCase()];

  /// Antwort lesen: `{"shows":[{title, subtitle, startTime, endTime}]}`. Nimmt die Sendung, die zu [now] läuft,
  /// sonst die erste. Ohne brauchbaren Titel `null`.
  static NowShow? parse(String body, DateTime now) {
    final Object? j;
    try {
      j = jsonDecode(body);
    } on FormatException {
      return null;
    }
    if (j is! Map) return null;
    final list = j['shows'];
    if (list is! List) return null;
    final shows = <NowShow>[];
    for (final e in list) {
      if (e is! Map) continue;
      final title = (e['title'] as String?)?.trim() ?? '';
      final s = DateTime.tryParse((e['startTime'] as String?) ?? '');
      final en = DateTime.tryParse((e['endTime'] as String?) ?? '');
      if (title.isEmpty || s == null || en == null) continue;
      shows.add(NowShow(title: title, subtitle: _sub(e['subtitle']), description: _text(e['description']), start: s, end: en));
    }
    if (shows.isEmpty) return null;
    return shows.where((x) => x.runningAt(now)).firstOrNull ?? shows.first;
  }

  /// Beschreibung als Text (die Schnittstelle liefert sie meist als einen Block).
  static String _text(Object? v) => v is String ? v.trim() : '';

  static String _sub(Object? v) {
    final s = v is String ? v.trim() : '';
    return s.length > 120 ? '${s.substring(0, 117)}…' : s;
  }

  static Future<NowShow?> fetch(String id, {http.Client? client, DateTime? now}) async {
    final c = client ?? http.Client();
    try {
      final res = await c.get(Uri.parse('$base$id')).timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) return null;
      return parse(utf8.decode(res.bodyBytes), now ?? DateTime.now());
    } on Object {
      return null;
    } finally {
      if (client == null) c.close();
    }
  }
}

/// Hält die laufenden Sendungen für die Senderliste und frischt sie regelmäßig auf.
class LiveEpgFeed extends ChangeNotifier {
  LiveEpgFeed({Future<NowShow?> Function(String id)? fetcher, this.every = const Duration(minutes: 1)}) : _fetch = fetcher ?? defaultFetcher ?? ((id) => LiveEpg.fetch(id));

  /// Für Tests: ersetzt die Netzabfrage überall, wo kein eigener Abrufer übergeben wird.
  static Future<NowShow?> Function(String id)? defaultFetcher;

  final Future<NowShow?> Function(String id) _fetch;
  final Duration every;
  final Map<String, NowShow> _now = {};
  Timer? _timer;
  var _busy = false;

  NowShow? of(String channelName) {
    final id = LiveEpg.idFor(channelName);
    return id == null ? null : _now[id];
  }

  /// Ruft für alle [names] ab (parallel) und wiederholt das im Takt, bis [stop]. [names] wird jedes Mal neu gelesen.
  void start(List<String> Function() names) {
    stop();
    unawaited(refresh(names()));
    _timer = Timer.periodic(every, (_) => unawaited(refresh(names())));
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
  }

  Future<void> refresh(List<String> names) async {
    if (_busy) return;
    _busy = true;
    try {
      final ids = {for (final n in names) ?LiveEpg.idFor(n)};
      await Future.wait([
        for (final id in ids)
          _fetch(id).then((s) {
            if (s != null) _now[id] = s;
          }),
      ]);
      notifyListeners();
    } finally {
      _busy = false;
    }
  }

  @override
  void dispose() {
    stop();
    super.dispose();
  }
}
