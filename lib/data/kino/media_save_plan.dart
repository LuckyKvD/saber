import 'package:saber/data/kino/mediathek.dart';
import 'package:saber/data/kino/mediathek_kind.dart';

/// Zielordner und Dateiname im Namensschema der Bibliothek (Kodi), damit Film bzw. Serie sofort erkannt wird.
/// Film:  `Ordner/Titel (Jahr).mp4`
/// Serie: `Ordner/Serie/Season 01/Serie – S01E02 – Folgentitel.mp4`
class MediaSavePlan {
  const MediaSavePlan({required this.sub, required this.name});

  /// Unterordner relativ zur Bibliothekswurzel (mit `/`).
  final String sub;
  final String name;

  String get path => sub.isEmpty ? name : '$sub/$name';

  static String clean(String s) => s.replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1F]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();

  /// Suchtitel für die Filmdatenbank: ohne Zusätze wie „(Hörfassung)“, „(Audiodeskription)“, „– Spielfilm“ am Ende.
  static String searchTitle(String t) {
    var s = t.trim();
    s = s.replaceAll(RegExp(r'\s*[\(\[][^\)\]]*\b(hörfassung|audiodeskription|untertitel|ad|ut|gebärden\w*|ov|omu|fsk)\b[^\)\]]*[\)\]]', caseSensitive: false), '');
    s = s.replaceAll(RegExp(r'\s+[–—-]\s+(spielfilm|film|komödie|drama|krimi|thriller|dokumentation)\s*$', caseSensitive: false), '');
    return s.trim();
  }

  static String _two(int n) => n.toString().padLeft(2, '0');

  static MediaSavePlan film({required String folder, required String title, int? year}) {
    final t = clean(title);
    return MediaSavePlan(sub: clean(folder), name: '${t.isEmpty ? 'Beitrag' : t}${year == null ? '' : ' ($year)'}.mp4');
  }

  static MediaSavePlan episode({required String folder, required String series, required int season, required int episode, String episodeTitle = ''}) {
    final s = clean(series).isEmpty ? 'Serie' : clean(series);
    final et = clean(episodeTitle);
    final f = clean(folder);
    return MediaSavePlan(
      sub: [if (f.isNotEmpty) f, s, 'Season ${_two(season)}'].join('/'),
      name: '$s – S${_two(season)}E${_two(episode)}${et.isEmpty ? '' : ' – $et'}.mp4',
    );
  }

  /// Vorschlag für Art, Namen und Zahlen aus den Mediathek-Angaben (Schätzung, im Dialog änderbar).
  static MediaSaveGuess guess(MediathekItem i) {
    final isSeries = switch (MediathekKind.of(i)) {
      MediathekKind.series => true,
      MediathekKind.film => false,
      _ => false,
    };
    final d = i.timestamp > 0 ? DateTime.fromMillisecondsSinceEpoch(i.timestamp * 1000, isUtc: true) : null;
    int? season;
    int? ep;
    final sm = RegExp(r'staffel\s*(\d{1,2})', caseSensitive: false).firstMatch(i.title);
    if (sm != null) season = int.parse(sm[1]!);
    final fm = RegExp(r'folge\s*(\d{1,3})', caseSensitive: false).firstMatch(i.title) ?? RegExp(r'\((\d{1,3})\s*/\s*\d{1,3}\)').firstMatch(i.title);
    if (fm != null) ep = int.parse(fm[1]!);
    // Ohne Nummern: Sendedatum (Jahr als Staffel, MMTT als Folge) – eindeutig und in Sendereihenfolge.
    season ??= ep != null ? 1 : (d?.year ?? 1);
    ep ??= d == null ? 1 : d.month * 100 + d.day;
    final tail = i.title.replaceAll(RegExp(r'\s*\((\d{1,3}\s*/\s*\d{1,3}|\d{1,3})\)\s*$'), '');
    return MediaSaveGuess(
      series: isSeries,
      seriesName: i.topic.isNotEmpty ? i.topic : i.title,
      title: i.title,
      episodeTitle: i.topic.isNotEmpty && i.topic != i.title ? tail : '',
      season: season,
      episode: ep,
      numbered: fm != null,
    );
  }
}

class MediaSaveGuess {
  const MediaSaveGuess({required this.series, required this.seriesName, required this.title, required this.episodeTitle, required this.season, required this.episode, required this.numbered});

  final bool series;
  final String seriesName, title, episodeTitle;
  final int season, episode;

  /// Folgennummer stand im Titel (sonst aus dem Sendedatum gebildet).
  final bool numbered;
}
