import 'dart:convert';

import 'package:saber/data/kino/live_tv.dart';
import 'package:saber/data/prefs.dart';

/// `hls` läuft im Kino-Player, `web` als Seite im Feder-Browser.
enum ParliamentKind { hls, web }

class Parliament {
  const Parliament(this.group, this.name, this.kind, this.url, {this.alt});

  final String group, name;
  final ParliamentKind kind;
  final String url;

  /// Ausweichadresse, immer eine Webseite.
  final String? alt;

  /// Schlüssel im Player: eigener Vorsatz, damit Wischen nie zwischen Parlament und Sender springt.
  static const relPrefix = 'live:parl:';
}

abstract class Parliaments {
  static const bund = 'Bundestag';
  static const land = 'Landesparlamente';
  static const usa = 'USA';
  static const groups = [bund, land, usa];

  static const _bundestag = 'https://cldf-hlsgw.r53.cdn.tv1.eu/1000153copo';
  static const _media = 'https://www.bundestag.de/mediathek';

  /// Stand Dezember 2026; die Häuser ändern ihre Adressen gelegentlich. Jede ist in der App änderbar.
  static const all = <Parliament>[
    Parliament(bund, 'Bundestag Kanal 1', ParliamentKind.hls, '$_bundestag/hk1.m3u8', alt: _media),
    Parliament(bund, 'Bundestag Kanal 2', ParliamentKind.hls, '$_bundestag/hk2.m3u8', alt: _media),
    Parliament(bund, 'Bundestag Kanal 3', ParliamentKind.hls, '$_bundestag/hk3.m3u8', alt: _media),
    Parliament(land, 'Baden-Württemberg', ParliamentKind.web, 'https://www.landtag-bw.de/de/mediathek/landtag-live', alt: 'https://www.youtube.com/user/BWLandtag'),
    Parliament(land, 'Bayern', ParliamentKind.web, 'https://www.bayern.landtag.de/aktuelles/sitzungen/livestreams/', alt: 'https://www.youtube.com/user/BayernLandtag'),
    Parliament(land, 'Berlin', ParliamentKind.web, 'https://parlament-berlin.de/mediathek/parlament-live/livestream-plenum', alt: 'https://www.youtube.com/channel/UCxQc6GwaiSanFM7v5DypbTA'),
    Parliament(land, 'Brandenburg', ParliamentKind.web, 'https://www.landtag.brandenburg.de/de/aktuelles/neuigkeiten/livestreams/25211', alt: 'https://www.youtube.com/channel/UCDL3gs0tZwRi6oVDfC0YOGw'),
    Parliament(land, 'Bremen', ParliamentKind.web, 'https://static.bremische-buergerschaft.de/index99e9.html?id=live&no_cache=1', alt: 'https://www.bremische-buergerschaft.de'),
    Parliament(land, 'Hamburg', ParliamentKind.web, 'https://www.hamburgische-buergerschaft.de/buergerschaft-live', alt: 'https://www.hamburgische-buergerschaft.de/mediathek'),
    Parliament(land, 'Hessen', ParliamentKind.web, 'https://hessischer-landtag.de/livestream', alt: 'https://www.youtube.com/channel/UCXSXIdD3uUFCfU3Eb1ZxLQA'),
    Parliament(land, 'Mecklenburg-Vorpommern', ParliamentKind.web, 'https://www.landtag-mv.de/services/livestream', alt: 'https://www.youtube.com/@MVLandtag'),
    Parliament(land, 'Niedersachsen', ParliamentKind.web, 'https://www.landtag-niedersachsen.de/plenum-aktuell/', alt: 'https://www.youtube.com/@LT_Nds'),
    Parliament(land, 'Nordrhein-Westfalen', ParliamentKind.web, 'https://www.landtag.nrw.de/home.html', alt: 'https://www.youtube.com/user/NRWLandtag'),
    Parliament(land, 'Rheinland-Pfalz', ParliamentKind.web, 'https://landtag-rheinland-pfalz.media.video.taxi/', alt: 'https://www.landtag-rlp.de/de/mediathek/video-plattform.htm'),
    Parliament(land, 'Saarland', ParliamentKind.web, 'https://www.youtube.com/channel/UC6jprv6etIRFhVhyExnWavA', alt: 'https://www.landtag-saar.de/'),
    Parliament(land, 'Sachsen', ParliamentKind.web, 'https://www.landtag.sachsen.de/de/mediathek-und-publikationen/videos/liveuebertragung/index.cshtml', alt: 'https://www.youtube.com/c/S%C3%A4chsischerLandtag01/videos'),
    Parliament(land, 'Sachsen-Anhalt', ParliamentKind.web, 'https://www.landtag.sachsen-anhalt.de/', alt: 'https://www.youtube.com/user/LSALandtag/featured'),
    Parliament(land, 'Schleswig-Holstein', ParliamentKind.web, 'https://landtag.ltsh.de/parlament/parla-media.html'),
    Parliament(land, 'Thüringen', ParliamentKind.web, 'https://www.thueringer-landtag.de/landtag-live/', alt: 'https://www.youtube.com/channel/UCCAO9JctC_kraxU_vFb-Ibw'),
    Parliament(usa, 'US-Repräsentantenhaus', ParliamentKind.web, 'https://live.house.gov/', alt: 'https://www.youtube.com/USHouseClerk/live'),
    Parliament(usa, 'US-Senat', ParliamentKind.web, 'https://www.senate.gov/floor/index.htm'),
  ];

  /// Nur Änderungen werden gespeichert (Name → Adresse); in Tests austauschbar.
  static String Function() read = () => stows.parliamentUrls.value;
  static void Function(String) write = (v) => stows.parliamentUrls.value = v;

  static Map<String, String> _changes() {
    final raw = read();
    if (raw.isEmpty) return {};
    try {
      return {for (final e in (jsonDecode(raw) as Map).entries) '${e.key}': '${e.value}'};
    } on Object {
      return {};
    }
  }

  static String urlOf(Parliament p) => _changes()[p.name] ?? p.url;
  static bool changed(Parliament p) => _changes().containsKey(p.name);

  /// Leer oder die ursprüngliche Adresse setzt zurück. Falsch, wenn die Adresse nicht taugt.
  static bool setUrl(Parliament p, String url) {
    final u = LiveChannel.cleanUrl(url);
    final m = _changes();
    if (u.isEmpty || u == p.url) {
      m.remove(p.name);
    } else {
      if (!LiveChannel(p.name, u).valid) return false;
      m[p.name] = u;
    }
    write(m.isEmpty ? '' : jsonEncode(m));
    return true;
  }

  static LiveChannel channel(Parliament p) => LiveChannel(p.name, urlOf(p));

  /// Nachbar beim Wischen: nur die Streams untereinander.
  static LiveChannel? neighbor(String name, int step) => LiveTv.neighbor(name, step, [for (final p in all) if (p.kind == ParliamentKind.hls) channel(p)]);

  static Parliament? byRel(String rel) =>
      rel.startsWith(Parliament.relPrefix) ? all.where((p) => p.name == rel.substring(Parliament.relPrefix.length)).firstOrNull : null;
}
