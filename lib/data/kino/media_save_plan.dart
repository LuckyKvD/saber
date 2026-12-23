import 'package:saber/data/kino/mediathek.dart';
import 'package:saber/data/kino/mediathek_kind.dart';

/// Zielordner und Dateiname im Namensschema der Bibliothek (Kodi), damit Film bzw. Serie sofort erkannt wird.
/// Film:  `Ordner/Titel (Jahr).mp4`
/// Serie: `Ordner/Serie/Season 01/Serie – S01E02 – Folgentitel.mp4`
/// Vorhandene Serien- und Staffelordner werden weiterverwendet.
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

  static final _seasonDir = RegExp(r'^(season|staffel)([ ._-]*)(\d{1,2})$', caseSensitive: false);

  /// Vergleichsform eines Seriennamens: ohne Jahr, Satzzeichen und Großschreibung.
  static String seriesKey(String s) => s.toLowerCase().replaceAll(RegExp(r'[\(\[]\s*\d{4}\s*[\)\]]\s*$'), '').replaceAll(RegExp(r'[^a-z0-9äöüß]+'), '');

  /// Jahr in Klammern am Ende eines Namens.
  static int? yearOf(String s) => int.tryParse(RegExp(r'[\(\[]\s*((?:19|20)\d{2})\s*[\)\]]\s*$').firstMatch(s)?[1] ?? '');

  /// [dirs] sind die vorhandenen Ordner der Bibliothek (relativ zur Wurzel).
  static MediaSavePlan episode({required String folder, required String series, required int season, required int episode, String episodeTitle = '', List<String> dirs = const [], int? year}) {
    var s = clean(series).isEmpty ? 'Serie' : clean(series);
    final wanted = year ?? yearOf(s);
    if (wanted != null && yearOf(s) == null) s = '$s ($wanted)';
    final et = clean(episodeTitle);
    final f = clean(folder);
    String last(String d) => d.substring(d.lastIndexOf('/') + 1);

    // Gibt es die Serie schon? Zuerst der gewählte Ordner selbst und darunter,
    // sonst irgendwo in der Bibliothek.
    final want = seriesKey(s);
    // Ein Ordner mit anderem Jahr ist eine andere Verfilmung.
    bool fits(String d) => wanted == null || yearOf(last(d)) == null || yearOf(last(d)) == wanted;
    final matches = [for (final d in dirs) if (want.isNotEmpty && seriesKey(last(d)) == want && fits(d)) d]
      ..sort((a, b) {
        int rank(String d) => (wanted != null && yearOf(last(d)) == wanted ? 0 : 3) + (d == f ? 0 : (d.startsWith('$f/') ? 1 : 2));
        return rank(a) != rank(b) ? rank(a) - rank(b) : a.length - b.length;
      });
    var home = [if (f.isNotEmpty) f, s].join('/');
    var seasonName = 'Season ${_two(season)}';
    if (matches.isNotEmpty) {
      home = matches.first;
      // Der Ordnername zählt; fehlt ihm das Jahr, bekommt es wenigstens die Datei.
      s = wanted != null && yearOf(last(home)) == null ? '${last(home)} ($wanted)' : last(home);
      // Vorhandene Staffel weiterverwenden, sonst so benennen wie die anderen.
      final seasons = [
        for (final d in dirs)
          if (d.startsWith('$home/') && !d.substring(home.length + 1).contains('/')) ?_seasonDir.firstMatch(last(d)),
      ];
      final same = seasons.where((m) => int.parse(m[3]!) == season);
      if (same.isNotEmpty) {
        seasonName = same.first[0]!;
      } else if (seasons.isNotEmpty) {
        final m = seasons.first;
        final padded = seasons.any((m) => m[3]!.startsWith('0'));
        seasonName = '${m[1]}${m[2]}${padded ? _two(season) : season}';
      }
    }
    return MediaSavePlan(
      sub: '$home/$seasonName',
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
    // „(S07/E05)“, „S7 E5“ o. Ä. ist die genaueste Angabe.
    final code = RegExp(r'\bS(\d{1,2})\s*[/ ._|-]?\s*E(\d{1,3})\b', caseSensitive: false);
    final cm = code.firstMatch(i.title);
    final sm = RegExp(r'staffel\s*(\d{1,2})', caseSensitive: false).firstMatch('${i.title} | ${i.topic}');
    if (cm != null) {
      season = int.parse(cm[1]!);
      ep = int.parse(cm[2]!);
    } else if (sm != null) {
      season = int.parse(sm[1]!);
    }
    final fm = RegExp(r'folge\s*(\d{1,3})', caseSensitive: false).firstMatch(i.title) ?? RegExp(r'\((\d{1,3})\s*/\s*\d{1,3}\)').firstMatch(i.title);
    if (fm != null) ep ??= int.parse(fm[1]!);
    // Ohne Nummern: Sendedatum (Jahr als Staffel, MMTT als Folge) – eindeutig und in Sendereihenfolge.
    season ??= ep != null ? 1 : (d?.year ?? 1);
    ep ??= d == null ? 1 : d.month * 100 + d.day;
    var tail = i.title
        .replaceAll(RegExp(r'\s*[\(\[]\s*S\d{1,2}\s*[/ ._|-]?\s*E\d{1,3}\s*[\)\]]', caseSensitive: false), '')
        .replaceAll(RegExp(r'\s*\((\d{1,3}\s*/\s*\d{1,3}|\d{1,3})\)\s*$'), '')
        .trim();
    // „Folge 5: Titel“ → „Titel“; die Nummer steht schon in SxxExx.
    if (cm != null || fm != null) tail = tail.replaceFirst(RegExp(r'^folge\s*\d{1,3}(\s*[:–-]\s*|\s+)(?=\S)', caseSensitive: false), '');
    // „Serie – Staffel 7“ als Thema ergibt den Seriennamen ohne Staffel.
    final topic = i.topic.replaceAll(RegExp(r'\s*[-–:|(]?\s*staffel\s*\d{1,2}\)?\s*$', caseSensitive: false), '').trim();
    return MediaSaveGuess(
      series: isSeries,
      seriesName: topic.isNotEmpty ? topic : i.title,
      title: i.title,
      episodeTitle: i.topic.isNotEmpty && i.topic != i.title ? tail : '',
      season: season,
      episode: ep,
      numbered: fm != null || cm != null,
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
