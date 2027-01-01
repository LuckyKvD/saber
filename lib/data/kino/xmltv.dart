import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:saber/data/kino/mediathek.dart';
import 'package:xml/xml.dart';
import 'package:xml/xml_events.dart';

/// Eine Sendung aus einer Programmdatei im XMLTV-Format.
class TvShow {
  const TvShow({required this.channel, required this.start, required this.end, required this.title, this.subtitle = '', this.description = '', this.category = ''});

  /// Kennung des Senders in der Datei.
  final String channel;
  final DateTime start, end;
  final String title, subtitle, description, category;

  static final _filmWords = RegExp(r'spielfilm|fernsehfilm|\bfilm\b|\bmovie\b|kinofilm|tv-film', caseSensitive: false);
  static final _noFilm = RegExp(r'doku|serie|series|magazin|reportage', caseSensitive: false);

  /// Nach den Angaben der Datei ein Spielfilm.
  bool get isFilm => end.difference(start).inMinutes >= 60 && _filmWords.hasMatch('$category $subtitle') && !_noFilm.hasMatch(category);

  /// Als Beitrag, damit Wertungen und Empfehlungen wie bei der Mediathek arbeiten.
  MediathekItem toItem(String channelName) => MediathekItem(
    id: 'tv-$channel-${start.millisecondsSinceEpoch ~/ 1000}',
    channel: channelName,
    topic: 'Spielfilm',
    title: title,
    description: description,
    timestamp: start.millisecondsSinceEpoch ~/ 1000,
    duration: end.difference(start).inSeconds,
  );
}

/// Inhalt der Programmdateien, auf die gewählten Sender und den Zeitraum beschränkt.
class TvProgram {
  const TvProgram({this.channels = const {}, this.shows = const [], this.chosen = const {}});

  /// Alle Sender der Dateien: Kennung → Name.
  final Map<String, String> channels;

  /// Nach Beginn geordnet.
  final List<TvShow> shows;
  final Set<String> chosen;

  String nameOf(String id) => channels[id] ?? id;
}

/// Liest XMLTV. Alles läuft auf dem Gerät; eine Quelle ist nicht eingebaut.
abstract class Xmltv {
  static final _time = RegExp(r'^(\d{4})(\d{2})(\d{2})(\d{2})(\d{2})(\d{2})?\s*(?:([+-])(\d{2}):?(\d{2})|Z|UTC)?');

  /// „20270101201500 +0100“; ohne Zeitzone gilt die Ortszeit.
  static DateTime? time(String? s) {
    final m = _time.firstMatch((s ?? '').trim());
    if (m == null) return null;
    int n(int g) => int.parse(m[g] ?? '0');
    if (m[7] == null && !s!.contains('Z') && !s.contains('UTC')) return DateTime(n(1), n(2), n(3), n(4), n(5), n(6));
    var t = DateTime.utc(n(1), n(2), n(3), n(4), n(5), n(6));
    if (m[7] != null) {
      final off = Duration(hours: n(8), minutes: n(9));
      t = m[7] == '+' ? t.subtract(off) : t.add(off);
    }
    return t.toLocal();
  }

  /// Vorauswahl: die freien deutschsprachigen Hauptsender, an ihrem Namen erkannt.
  static const defaultNames = {
    'daserste', 'ard', 'zdf', 'zdfneo', 'neo', 'zdfinfo', 'arte', '3sat', 'phoenix', 'one', 'kika', 'ardalpha', 'tagesschau24',
    'ndr', 'ndrfernsehen', 'swr', 'swrfernsehen', 'hr', 'hrfernsehen', 'wdr', 'wdrfernsehen', 'mdr', 'mdrfernsehen', 'br', 'brfernsehen',
    'rbb', 'sr', 'srfernsehen', 'dw',
  };

  static String norm(String name) => name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9äöü]+'), '').replaceFirst(RegExp(r'(?<=.)(hd|de)$'), '');

  static String _text(XmlElement e, String tag) {
    final all = e.findElements(tag);
    if (all.isEmpty) return '';
    final de = all.where((x) => x.getAttribute('lang') == 'de').firstOrNull;
    return (de ?? all.first).innerText.trim();
  }

  static Stream<String> _open(File file) async* {
    final head = await file.openRead(0, 200).fold<List<int>>([], (a, b) => a..addAll(b));
    final gz = head.length > 1 && head[0] == 0x1f && head[1] == 0x8b;
    var bytes = file.openRead().cast<List<int>>();
    if (gz) bytes = bytes.transform(gzip.decoder);
    final latin = !gz && latin1.decode(head).toLowerCase().contains('iso-8859');
    yield* bytes.transform<String>(latin ? latin1.decoder : const Utf8Decoder(allowMalformed: true));
  }

  /// [chosen] leer: Vorauswahl nach Namen. Behalten werden Sendungen, die zwischen [from] und [to] laufen.
  static Future<TvProgram> parse(List<File> files, {Set<String> chosen = const {}, required DateTime from, required DateTime to}) async {
    final channels = <String, String>{};
    final shows = <String, TvShow>{};
    final picked = {...chosen};
    bool wanted(String id) => chosen.isNotEmpty ? chosen.contains(id) : defaultNames.contains(norm(channels[id] ?? '')) || defaultNames.contains(norm(id));
    for (final file in files) {
      final nodes = _open(file)
          .toXmlEvents()
          .selectSubtreeEvents((e) => e.name == 'programme' || e.name == 'channel')
          .toXmlNodes()
          .expand((n) => n);
      await for (final node in nodes) {
        if (node is! XmlElement) continue;
        if (node.name.local == 'channel') {
          final id = node.getAttribute('id') ?? '';
          if (id.isEmpty) continue;
          final name = _text(node, 'display-name');
          channels[id] = name.isEmpty ? id : name;
          continue;
        }
        final id = node.getAttribute('channel') ?? '';
        channels.putIfAbsent(id, () => id);
        if (id.isEmpty || !wanted(id)) continue;
        final start = time(node.getAttribute('start'));
        if (start == null) continue;
        final end = time(node.getAttribute('stop')) ?? start;
        if (start.isAfter(to) || (end.isBefore(from) && end != start)) continue;
        final title = _text(node, 'title');
        if (title.isEmpty) continue;
        picked.add(id);
        shows['$id|${start.millisecondsSinceEpoch}'] = TvShow(
          channel: id,
          start: start,
          end: end,
          title: title,
          subtitle: _text(node, 'sub-title'),
          description: _text(node, 'desc'),
          category: node.findElements('category').map((c) => c.innerText.trim()).join(', '),
        );
      }
    }
    final list = shows.values.toList()..sort((a, b) => a.start.compareTo(b.start));
    return TvProgram(channels: channels, shows: list, chosen: picked);
  }

  /// Wie [parse], aber neben der Oberfläche (große Dateien).
  static Future<TvProgram> parseInBackground(List<String> paths, {required Set<String> chosen, required DateTime from, required DateTime to}) =>
      Isolate.run(() => parse([for (final p in paths) File(p)], chosen: chosen, from: from, to: to));
}
