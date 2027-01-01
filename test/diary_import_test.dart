import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:archive/archive_io.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/diary.dart';
import 'package:saber/data/diary_import.dart';
import 'package:saber/data/editor/editor_core_info.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/map_cluster.dart';
import 'package:saber/data/voice_notes.dart';

/// 1×1 PNG.
final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
);

Map<String, dynamic> _entry(
  String date, {
  String heading = '',
  String html = '<p>Text</p>',
  List<double>? location,
  List<String> attachments = const [],
}) => {
  'date': date,
  'heading': heading,
  'html': html,
  'location': location ?? const <double>[],
  'weather': '11 / 8 °C',
  'sun': 'Sonne 08:00 16:00',
  'lunar': 'Mond',
  'tags': const <String>['x'],
  'attachments': attachments,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;
  late DiaryImportLog log;

  setUpAll(FlavorConfig.setupFromEnvironment);

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('feder-import');
    FileManager.documentsDirectory = '${tmp.path}/docs';
    Directory(FileManager.documentsDirectory).createSync();
    log = DiaryImportLog(File('${tmp.path}/import.log'));
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  Future<DiariumArchive> build(List<Map<String, dynamic>> entries, [Map<String, List<int>> media = const {}]) {
    final archive = Archive();
    final json = utf8.encode(jsonEncode(entries));
    archive.addFile(ArchiveFile('Diarium_test.json', json.length, json));
    for (final m in media.entries) {
      archive.addFile(ArchiveFile(m.key, m.value.length, m.value));
    }
    final zip = File('${tmp.path}/export.zip')..writeAsBytesSync(ZipEncoder().encode(archive));
    return DiariumArchive.open(zip.path);
  }

  List<String> textsOf(List<List<Map<String, dynamic>>> pages) => [
    for (final p in pages) p.map((o) => o['insert'] as String).join(),
  ];

  test('Datum mit sieben Nachkommastellen, Ort und Temperaturen', () {
    final e = DiariumEntry.fromJson(_entry('2027-01-01T14:54:16.6515651', location: [10.5, 20.25]))!;
    expect(e.date.year, 2027);
    expect(e.date.minute, 54);
    expect((e.lat, e.lon), (10.5, 20.25));
    expect((e.tmin, e.tmax), (8.0, 11.0));
    expect(DiariumEntry.fromJson({'date': 'kaputt'}), isNull);
  });

  test('HTML wird zu Text mit Überschrift, Liste und Fettdruck', () {
    final pages = DiariumText.pages('Titel', '<p>Ein <b>fettes</b> Wort</p><ul><li>eins</li></ul><p></p>', const []);
    expect(textsOf(pages).single, 'Titel\nEin fettes Wort\neins\n');
    final ops = pages.single;
    expect(ops.any((o) => (o['attributes'] as Map?)?['bold'] == true), isTrue);
    expect(ops.any((o) => (o['attributes'] as Map?)?['list'] == 'bullet'), isTrue);
    expect(ops.any((o) => (o['attributes'] as Map?)?['header'] == 2), isTrue);
  });

  test('langer Text wird ohne Verlust auf mehrere Seiten verteilt', () {
    final words = List.generate(2000, (i) => 'wort$i').join(' ');
    final pages = DiariumText.pages('', '<p>$words</p>', const []);
    expect(pages.length, greaterThan(3));
    expect(textsOf(pages).join().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).join(' '), words);
  });

  test('Import legt Notiz, Fotos, Ort, Video und Sprachnotiz an, ohne Vorhandenes zu überschreiben', () async {
    final day = DateTime(2020, 5, 17);
    final own = '${Diary.pathFor(day)}.sbn2';
    await FileManager.writeFile(own, [1, 2, 3], awaitWrite: true, alsoUpload: false, recent: false);

    final archive = await build(
      [
        _entry(
          '2020-05-17T10:00:00.0000000',
          heading: 'Reise',
          location: [10, 20],
          attachments: ['media/a/1.png', 'media/a/2.mp4', 'media/a/3.m4a', 'media/a/4.pdf', 'media/a/fehlt.jpg'],
        ),
      ],
      {
        'media/a/1.png': _png,
        'media/a/2.mp4': [4, 5, 6],
        'media/a/3.m4a': [7, 8],
        'media/a/4.pdf': [9],
      },
    );
    final summary = DiariumSummary.of(archive, archive.entries);
    expect((summary.photos, summary.videos, summary.audios, summary.skipped, summary.missing), (1, 1, 1, 1, 1));

    final result = await DiaryImport.run(archive, log);
    expect((result.imported, result.failed), (1, 0));
    expect(await FileManager.readFile(own), Uint8List.fromList([1, 2, 3]));

    final path = '${Diary.pathFor(day)} 2';
    expect(FileManager.doesFileExist('$path.sbn2'), isTrue);
    expect(await FileManager.readFile('$path.sbn2.0'), _png);
    expect(Diary.videosOf(path).length, 1);
    expect(VoiceNotes.listAll().single.note, Diary.baseName(path));
    final loc = (await Diary.readLocation(path))!;
    expect((loc.lat, loc.lon, loc.weather!.tmax), (10.0, 20.0, 11.0));

    final core = await EditorCoreInfo.loadFromFilePath(path);
    expect(core.pages.first.images.single.inStrip, isTrue);
    expect(core.pages.first.quill.controller.document.toPlainText(), startsWith('Reise\nText\n'));
    core.dispose();

    // Zweiter Lauf: nichts doppelt.
    final again = await DiaryImport.run(archive, log);
    expect((again.imported, again.already), (0, 1));
    expect(await Diary.entriesInMonth(2020, 5), hasLength(2));
    await archive.close();
  });

  test('Lasttest: 3300 Einträge, Monat und Karte bleiben schnell', () async {
    final random = Random(1);
    final first = DateTime(2017, 12, 22);
    String two(int n) => n.toString().padLeft(2, '0');
    final entries = [
      for (var i = 0; i < 3300; i++)
        () {
          final d = DateTime(first.year, first.month, first.day + i);
          return _entry(
            '${d.year}-${two(d.month)}-${two(d.day)}T12:00:00.0000000',
            html: '<p>${'Tag $i ' * 40}</p>',
            location: [random.nextDouble() * 140 - 70, random.nextDouble() * 360 - 180],
            attachments: i % 10 == 0 ? ['media/$i/1.png'] : const [],
          );
        }(),
    ];
    final archive = await build(entries, {for (var i = 0; i < 3300; i += 10) 'media/$i/1.png': _png});

    // Mittendrin anhalten und fortsetzen.
    var count = 0;
    final part = await DiaryImport.run(archive, log, cancelled: () => count++ >= 100);
    expect((part.imported, part.cancelled), (100, true));
    final watch = Stopwatch()..start();
    final rest = await DiaryImport.run(archive, log);
    expect((rest.imported, rest.already, rest.failed), (3200, 100, 0));
    // ignore: avoid_print
    print('Import: ${watch.elapsed}');

    watch.reset();
    expect(await Diary.entriesInMonth(2020, 3), hasLength(31));
    expect(watch.elapsed, lessThan(const Duration(seconds: 2)));

    watch.reset();
    final places = await Diary.allPlaces();
    // ignore: avoid_print
    print('Alle Orte: ${watch.elapsed}');
    expect(places, hasLength(3300));

    final points = [for (final p in places) (p.location.lat, p.location.lon)];
    watch.reset();
    final world = clusterPoints(points, 2);
    expect(watch.elapsed, lessThan(const Duration(seconds: 1)));
    expect(world.length, lessThan(300));
    expect(world.fold(0, (n, c) => n + c.count), 3300);
    await archive.close();
  }, timeout: const Timeout(Duration(minutes: 5)));
}
