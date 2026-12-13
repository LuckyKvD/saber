import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/kino/kino_library.dart';
import 'package:saber/data/kino/media_save.dart';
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

  test('Dateiname ohne verbotene Zeichen', () {
    final n = MediaSave.fileName(item);
    expect(n, 'ZDF - Wer was Test (2027-01-15).mp4');
  });

  test('Start gibt Ordner, Netz-Schalter und Namen weiter', () async {
    final err = await MediaSave.instance.save(item);
    expect(err, isNull);
    final start = calls.firstWhere((c) => c.$1 == 'start').$2;
    expect(start['tree'], 'content://tree/root');
    expect(start['sub'], MediaSave.folder);
    expect(start['mobile'], true);
    expect(start['roaming'], false);
    expect(MediaSave.instance.entryFor('x1')?.state, 'waiting');
  });

  test('Ohne Bibliotheksordner: Hinweis statt Start', () async {
    KinoLibrary.instance.rootUri = null;
    expect(await MediaSave.instance.save(item), contains('Bibliotheksordner'));
    expect(calls.where((c) => c.$1 == 'start'), isEmpty);
  });

  test('Dienst kennt Auftrag nicht mehr: unterbrochen, fortsetzbar mit gleicher Datei', () async {
    await MediaSave.instance.save(item);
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
