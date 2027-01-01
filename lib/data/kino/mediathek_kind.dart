import 'package:saber/data/kino/mediathek.dart';

/// Grobe Einordnung eines Mediathek-Beitrags. Die Quelle liefert keine Gattung; das hier ist eine Schätzung aus
/// Länge, Sender, Sendungs- und Titelwörtern und kann danebenliegen.
enum MediathekKind {
  film('Spielfilm'),
  series('Serie'),
  doku('Doku'),
  news('Nachrichten'),
  kids('Kinder'),
  other('Sonstiges');

  const MediathekKind(this.label);
  final String label;

  static final _news = RegExp(
    r'tagesschau|tagesthemen|heute[- ]?journal|^heute\b|nachrichten|\baktuell\b|brennpunkt|morgenmagazin|mittagsmagazin|rundschau|nachtmagazin|\bjournal\b|politbarometer|berlin direkt|bericht aus|presseclub',
    caseSensitive: false,
  );
  static final _doku = RegExp(
    r'doku|reportage|\breport\b|terra x|planet e|die story|37\s?°|\bwissen\b|geschichte|weltspiegel|\bnatur\b|expedition|dokumentation|länder[- ]menschen|y-kollektiv|frontal|monitor|panorama|plusminus|wiso',
    caseSensitive: false,
  );
  static final _seriesTitle = RegExp(r'folge\s*\d+|staffel|\bs\d{1,2}\s?e\d{1,2}\b|\(\d{1,3}\s*/\s*\d{1,3}\)|\(\d{1,3}\)\s*$', caseSensitive: false);
  static final _seriesTopic = RegExp(
    r'tatort|polizeiruf|soko|in aller freundschaft|rote rosen|sturm der liebe|um himmels willen|der bergdoktor|die rosenheim|notruf|großstadtrevier|wilsberg|ein fall für|alarm für|lindenstraße|krimi|serie|reihe',
    caseSensitive: false,
  );

  /// Wörter, die in Sendung oder Titel auf einen Film hindeuten.
  static final _filmHead = RegExp(r'spielfilm|fernsehfilm|\bfilme?\b|film(mittwoch|reihe|sommer|zeit|nacht|im)|kino|\bkrimi|tatort|polizeiruf|komödie|thriller|western|melodram|märchen', caseSensitive: false);

  /// In der Beschreibung zählen nur eindeutige Wörter („Der Film zeigt …“ steht auch unter Dokus).
  static final _filmText = RegExp(r'spielfilm|fernsehfilm|komödie|thriller|\bdrama\b|western|\bkrimi|verfilmung|liebesfilm|kinofilm', caseSensitive: false);
  static final _noFilm = RegExp(
    r'talk|show|quiz|konzert|sport|fußball|biathlon|olympia|gottesdienst|landtag|bundestag|magazin|karneval|fasching|fastnacht|kabarett|festival|\boper\b|ballett|\bgala\b|livestream|\blive\b|gespräch|diskussion|interview|kochen',
    caseSensitive: false,
  );

  /// Lang allein reicht nicht: Es braucht auch einen Hinweis auf einen Film.
  static bool _isFilm(MediathekItem i) {
    final head = '${i.topic} ${i.title}';
    if (_noFilm.hasMatch(head)) return false;
    return _filmHead.hasMatch(head) || _filmText.hasMatch(i.description);
  }

  /// Schätzung für [i]. Reihenfolge: Kinder, Nachrichten, Doku, Serie, Serie (Folge/Staffel im Titel), Spielfilm (ab 70 Minuten mit Film-Hinweis), Serie (Thema, 20–69 Minuten), sonst „Sonstiges“.
  static MediathekKind of(MediathekItem i) {
    final ch = i.channel.toLowerCase();
    final topic = i.topic;
    final title = i.title;
    final minutes = i.duration / 60;
    if (ch.contains('kika') || RegExp(r'kinder|sandmännchen|sendung mit der maus|logo!|pumuckl|tigerente', caseSensitive: false).hasMatch(topic)) return kids;
    if (_news.hasMatch(topic) || (_news.hasMatch(title) && minutes < 70)) return news;
    if (_doku.hasMatch(topic) || (_doku.hasMatch(title) && minutes >= 20)) return doku;
    if (_seriesTitle.hasMatch(title)) return series;
    // Ab 70 Minuten mit Film-Hinweis, auch bei Reihen wie „Tatort“ (Fernsehfilm-Länge).
    if (minutes >= 70) return _isFilm(i) ? film : other;
    if (_seriesTopic.hasMatch(topic)) return series;
    if (minutes >= 20 && topic.isNotEmpty && topic != title) return series;
    return other;
  }
}

/// Wie die Liste geordnet wird.
enum MediathekGroup {
  date('Nach Datum'),
  channel('Nach Sender'),
  topic('Nach Sendung');

  const MediathekGroup(this.label);
  final String label;
}

/// Ein Eintrag der gruppierten Liste: entweder eine Überschrift oder ein Beitrag.
class MediathekRow {
  const MediathekRow.header(String this.header) : item = null;
  const MediathekRow.item(MediathekItem this.item) : header = null;
  final String? header;
  final MediathekItem? item;
}

abstract class MediathekLayout {
  static String dayLabel(int ts, DateTime now) {
    if (ts <= 0) return 'Ohne Datum';
    final d = DateTime.fromMillisecondsSinceEpoch(ts * 1000);
    final a = DateTime(d.year, d.month, d.day);
    final t = DateTime(now.year, now.month, now.day);
    final diff = t.difference(a).inDays;
    if (diff == 0) return 'Heute';
    if (diff == 1) return 'Gestern';
    return '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}.${d.year}';
  }

  /// Filtert nach [kind] (null = alle) und ordnet in Gruppen mit Überschriften. Innerhalb einer Gruppe: neueste zuerst.
  static List<MediathekRow> build(List<MediathekItem> items, {MediathekKind? kind, MediathekGroup group = MediathekGroup.date, DateTime? now}) {
    final today = now ?? DateTime.now();
    final list = [for (final i in items) if (kind == null || MediathekKind.of(i) == kind) i];
    String key(MediathekItem i) => switch (group) {
      MediathekGroup.date => dayLabel(i.timestamp, today),
      MediathekGroup.channel => i.channel.isEmpty ? 'Ohne Sender' : i.channel,
      MediathekGroup.topic => i.topic.isEmpty ? i.title : i.topic,
    };
    final groups = <String, List<MediathekItem>>{};
    for (final i in list) {
      (groups[key(i)] ??= []).add(i);
    }
    for (final g in groups.values) {
      g.sort((a, b) => b.timestamp.compareTo(a.timestamp));
    }
    final keys = groups.keys.toList();
    if (group == MediathekGroup.date) {
      // Reihenfolge der neuesten Beiträge beibehalten.
      keys.sort((a, b) => groups[b]!.first.timestamp.compareTo(groups[a]!.first.timestamp));
    } else {
      keys.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    }
    return [
      for (final k in keys) ...[MediathekRow.header('$k (${groups[k]!.length})'), for (final i in groups[k]!) MediathekRow.item(i)],
    ];
  }
}
