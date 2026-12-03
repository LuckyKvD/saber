/// Feder-Kino: erkennt Filme und Serienfolgen an Kodi-Namen.
///
/// Film:  `Name (2020).mp4`, auch `Ordner/Name (2020).mp4`.
/// Serie: `Serie (2016)/Season 01/Serie (2016) – S01E02 – Titel.mp4`
///        (Trenner ` – `, ` - ` oder `.`; `Season`/`Staffel`-Ordner optional).
enum KinoKind { movie, episode, unknown }

class KinoName {
  const KinoName({
    required this.kind,
    required this.title,
    this.year,
    this.season,
    this.episode,
    this.episodeTitle = '',
  });

  final KinoKind kind;

  /// Film- bzw. Serientitel ohne Jahr.
  final String title;
  final int? year;
  final int? season;
  final int? episode;
  final String episodeTitle;

  /// Schlüssel für Zuordnung und Zwischenspeicher: Kleinbuchstaben, Titel + Jahr.
  String get key => '${title.toLowerCase()}|${year ?? 0}';
}

final _ext = RegExp(r'\.(mp4|m4v|mkv|mov|avi|webm|ts)$', caseSensitive: false);
final _yearTail = RegExp(r'^(.*?)\s*\((\d{4})\)\s*$');
final _ep = RegExp(r'[Ss](\d{1,2})[ ._-]*[Ee](\d{1,3})');

String _stripExt(String s) => s.replaceFirst(_ext, '');

/// Zerlegt `Titel (Jahr)`; ohne Jahr bleibt [year] leer.
({String title, int? year}) splitTitleYear(String raw) {
  final m = _yearTail.firstMatch(raw.trim());
  if (m == null) return (title: raw.trim(), year: null);
  return (title: m[1]!.trim(), year: int.parse(m[2]!));
}

/// [rel] = Pfad relativ zur gewählten Wurzel mit `/`, z. B. `Serien/Victoria (2016)/Season 01/….mp4`.
KinoName parseKinoPath(String rel) {
  final parts = rel.split('/');
  final file = _stripExt(parts.last);
  final em = _ep.firstMatch(file);
  if (em != null) {
    final season = int.parse(em[1]!);
    final episode = int.parse(em[2]!);
    // Serienname: Text vor SxxExx (ohne Trenner), sonst der Ordner über „Season“.
    var head = file.substring(0, em.start).replaceFirst(RegExp(r'[\s._–—-]+$'), '').trim();
    var tail = file.substring(em.end).replaceFirst(RegExp(r'^[\s._–—-]+'), '').trim();
    if (head.isEmpty) {
      final dirs = parts.sublist(0, parts.length - 1).reversed.where((d) => !RegExp(r'^(season|staffel)\s*\d+$', caseSensitive: false).hasMatch(d.trim()));
      head = dirs.isEmpty ? '' : dirs.first;
    }
    final ty = splitTitleYear(head);
    return KinoName(
      kind: KinoKind.episode,
      title: ty.title,
      year: ty.year,
      season: season,
      episode: episode,
      episodeTitle: tail,
    );
  }
  final ty = splitTitleYear(file);
  if (ty.year != null) {
    return KinoName(kind: KinoKind.movie, title: ty.title, year: ty.year);
  }
  return KinoName(kind: KinoKind.unknown, title: ty.title);
}
