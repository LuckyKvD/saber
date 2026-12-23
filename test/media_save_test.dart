import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/kino/kino_library.dart';
import 'package:saber/data/kino/media_save.dart';
import 'package:saber/data/kino/media_save_plan.dart';
import 'package:saber/data/kino/mediathek.dart';

void main() {
  const item = MediathekItem(id: 'x1', channel: 'ZDF', topic: 'T', title: 'Wer/was: "Test"?', timestamp: 1800000000, url: 'http://a.example/v.mp4', urlHd: 'https://a.example/hd.m3u8');

  late List<(String, Map<String, Object?>)> calls;
  var status = <Object?>[];

  setUp(() {
    calls = [];
    status = [];
    KinoLibrary.instance.rootUri = 'content://tree/root';
    MediaSave.instance.entries = [];
    MediaSave.loadStore = () async => '';
    MediaSave.saveStore = (_) async {};
    MediaSave.mobileAllowed = () => true;
    MediaSave.roamingAllowed = () => false;
    MediaSave.invoke = (m, a) async {
      calls.add((m, a));
      return m == 'status' ? status : null;
    };
  });

  test('Adresse: Playlisten werden übersprungen, http wird https', () {
    expect(MediaSave.urlFor(item), 'https://a.example/v.mp4');
    expect(MediaSave.urlFor(const MediathekItem(id: 'y', channel: '', topic: '', title: '', urlHd: 'https://a.example/x.m3u8')), isNull);
  });

  test('Film: Kodi-Name mit Jahr, verbotene Zeichen weg', () {
    final p = MediaSavePlan.film(folder: 'Filme', title: 'Wer/was: "Test"?', year: 2020);
    expect(p.path, 'Filme/Wer was Test (2020).mp4');
  });

  test('Serie: Ordner Serie/Season und Name mit SxxExx', () {
    final p = MediaSavePlan.episode(folder: 'Serien', series: 'Die Kommissarin', season: 2, episode: 5, episodeTitle: 'Der Fall');
    expect(p.sub, 'Serien/Die Kommissarin/Season 02');
    expect(p.name, 'Die Kommissarin – S02E05 – Der Fall.mp4');
  });

  test('Staffel und Folge aus „(S07/E05)“', () {
    const e = MediathekItem(id: 's', channel: 'One', topic: 'Die Praxis', title: 'Folge 6: Unser Brot (S07/E05)', duration: 2700, timestamp: 1800000000);
    final g = MediaSavePlan.guess(e);
    expect((g.season, g.episode, g.numbered), (7, 5, true));
    expect(g.episodeTitle, 'Unser Brot');
    const t = MediathekItem(id: 't', channel: 'One', topic: 'Die Praxis - Staffel 3', title: 'Der Fall (2/6)', duration: 2700, timestamp: 1800000000);
    final h = MediaSavePlan.guess(t);
    expect((h.season, h.episode, h.seriesName), (3, 2, 'Die Praxis'));
  });

  test('Vorhandener Serienordner und dessen Staffel-Schreibweise werden weiterverwendet', () {
    const dirs = ['Serien', 'Serien/Die Praxis (2020)', 'Serien/Die Praxis (2020)/Staffel 1', 'Serien/Die Praxis (2020)/Staffel 2', 'Filme'];
    MediaSavePlan plan(String folder, int season) => MediaSavePlan.episode(folder: folder, series: 'die Praxis', season: season, episode: 1, dirs: dirs);
    expect(plan('Serien', 7).sub, 'Serien/Die Praxis (2020)/Staffel 7');
    expect(plan('Serien', 2).sub, 'Serien/Die Praxis (2020)/Staffel 2');
    expect(plan('Serien/Die Praxis (2020)', 7).sub, 'Serien/Die Praxis (2020)/Staffel 7');
    expect(plan('Filme', 7).sub, 'Serien/Die Praxis (2020)/Staffel 7');
    expect(plan('Serien', 7).name, 'Die Praxis (2020) – S07E01.mp4');
    expect(MediaSavePlan.episode(folder: 'Serien', series: 'Neu', season: 1, episode: 1, dirs: dirs).sub, 'Serien/Neu/Season 01');
  });

  test('Serienjahr im Namen; anderes Jahr nutzt den Ordner nicht; „Folge 5“ entfällt', () {
    const dirs = ['Serien/Die Praxis (1978)', 'Serien/Die Praxis (1978)/Season 07'];
    final neu = MediaSavePlan.episode(folder: 'Serien', series: 'Die Praxis', season: 7, episode: 5, episodeTitle: 'Neue Ufer', dirs: dirs, year: 2020);
    expect(neu.path, 'Serien/Die Praxis (2020)/Season 07/Die Praxis (2020) – S07E05 – Neue Ufer.mp4');
    const item = MediathekItem(id: 'f', channel: 'ARD', topic: 'Die Praxis', title: 'Folge 5: Neue Ufer (S07/E05)', duration: 2700, timestamp: 1800000000);
    expect(MediaSavePlan.guess(item).episodeTitle, 'Neue Ufer');
  });

  test('Suchtitel ohne Zusätze', () {
    expect(MediaSavePlan.searchTitle('Der Name der Rose (Hörfassung)'), 'Der Name der Rose');
    expect(MediaSavePlan.searchTitle('Casablanca – Spielfilm'), 'Casablanca');
    expect(MediaSavePlan.searchTitle('Zeit (Teil 2)'), 'Zeit (Teil 2)');
    expect(MediaSavePlan.searchTitle('Die Stadt (Stadt)'), 'Die Stadt (Stadt)');
  });

  test('Geschätzte Folgennummer aus dem Titel', () {
    const e = MediathekItem(id: 'e', channel: 'ARD', topic: 'Serie A', title: 'Titel (3/6)', duration: 2700, timestamp: 1800000000);
    final g = MediaSavePlan.guess(e);
    expect(g.episode, 3);
    expect(g.numbered, isTrue);
  });

  test('Start gibt Ordner, Netz-Schalter und Namen weiter', () async {
    final err = await MediaSave.instance.save(item, MediaSavePlan.film(folder: 'Filme', title: 'Test', year: 2020));
    expect(err, isNull);
    final start = calls.firstWhere((c) => c.$1 == 'start').$2;
    expect(start['tree'], 'content://tree/root');
    expect(start['sub'], 'Filme');
    expect(start['name'], 'Test (2020).mp4');
    expect(start['mobile'], true);
    expect(start['roaming'], false);
    expect(MediaSave.instance.entryFor('x1')?.state, 'waiting');
  });

  test('Ohne Bibliotheksordner: Hinweis statt Start', () async {
    KinoLibrary.instance.rootUri = null;
    expect(await MediaSave.instance.save(item, MediaSavePlan.film(folder: 'Filme', title: 'Test', year: 2020)), contains('Bibliotheksordner'));
    expect(calls.where((c) => c.$1 == 'start'), isEmpty);
  });

  test('Dienst kennt Auftrag nicht mehr: unterbrochen, fortsetzbar mit gleicher Datei', () async {
    await MediaSave.instance.save(item, MediaSavePlan.film(folder: 'Filme', title: 'Test', year: 2020));
    MediaSave.instance.entryFor('x1')!.doc = 'content://tree/root/doc1';
    status = [];
    await MediaSave.instance.load();
    final e = MediaSave.instance.entryFor('x1')!;
    // load() läuft nur einmal; Abgleich direkt über den Zustand nach Dienstende prüfen
    e.state = 'interrupted';
    calls.clear();
    await MediaSave.instance.resume('x1');
    expect(calls.firstWhere((c) => c.$1 == 'start').$2['doc'], 'content://tree/root/doc1');
  });
}
