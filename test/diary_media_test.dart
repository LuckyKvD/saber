import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/crypto/local_crypto.dart';
import 'package:saber/data/diary.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/voice_notes.dart';

VoiceNote _voice(DateTime t, {String note = ''}) =>
    VoiceNote(path: '/Sprachnotizen/x.m4a', time: t, title: note.isEmpty ? 'Schnellaufnahme' : note, note: note);

void main() {
  group('Lokale Verschlüsselung erfasst Medien', () {
    test('Videos und Sprachnotizen sind verschlüsselbar', () {
      expect(LocalCrypto.isEncryptablePath('/Tagebuch/2026/12/2026-12-05.video1.mp4'), isTrue);
      expect(LocalCrypto.isEncryptablePath('/Sprachnotizen/2026-12-05 10.00.00 - Schnellaufnahme.m4a'), isTrue);
      expect(LocalCrypto.isMediaPath('/Tagebuch/2026/12/2026-12-05.video1.mp4'), isTrue);
      expect(LocalCrypto.isMediaPath('/Tagebuch/2026/12/2026-12-05.sbn2'), isFalse);
    });

    test('bisherige Dateitypen bleiben erfasst', () {
      for (final p in ['/a.sbn2', '/a.sbn2.0', '/a.sbn2.p', '/a.ort', '/a.fdoc']) {
        expect(LocalCrypto.isEncryptablePath(p), isTrue, reason: p);
      }
      expect(LocalCrypto.isEncryptablePath('/a.pdf'), isFalse);
    });
  });

  group('Tagebuch-Übersicht: Medien je Eintrag', () {
    late Directory tmp;

    setUp(() {
      tmp = Directory.systemTemp.createTempSync('feder-media');
      FileManager.documentsDirectory = tmp.path;
    });
    tearDown(() => tmp.deleteSync(recursive: true));

    test('Sprachnotizen und Videos stehen zeitlich sortiert unter ihrem Eintrag', () {
      const a = '/Tagebuch/2026/12/2026-12-05';
      const b = '/Tagebuch/2026/12/2026-12-05 Abend';
      Directory('${tmp.path}/Tagebuch/2026/12').createSync(recursive: true);
      final v = File('${tmp.path}$a.video1.mp4')..writeAsBytesSync([1, 2, 3]);
      v.setLastModifiedSync(DateTime(2026, 12, 5, 12, 30));

      final media = Diary.mediaFor(
        [a, b],
        [
          _voice(DateTime(2026, 12, 5, 9, 15), note: '2026-12-05 Abend'),
          _voice(DateTime(2026, 12, 5, 18, 0)), // Schnellaufnahme, gleicher Tag -> erster Eintrag
          _voice(DateTime(2026, 12, 6, 8, 0)), // anderer Tag, kein Eintrag -> fällt weg
        ],
      );

      expect([for (final m in media[a]!) m.isVideo], [true, false]);
      expect(media[a]!.first.time, DateTime(2026, 12, 5, 12, 30));
      expect(media[a]!.last.time, DateTime(2026, 12, 5, 18, 0));
      expect(media[b]!.length, 1);
      expect(media[b]!.single.time, DateTime(2026, 12, 5, 9, 15));
    });

    test('ohne Medien: leere Listen', () {
      final media = Diary.mediaFor(['/Tagebuch/2026/12/2026-12-05'], const []);
      expect(media['/Tagebuch/2026/12/2026-12-05'], isEmpty);
    });
  });
}
