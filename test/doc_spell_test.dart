import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/doc_layout.dart';
import 'package:saber/data/documents.dart';
import 'package:saber/data/spell_check.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(UserDictionary.words.clear);

  test('Rechtschreibfehler samt Position im Text finden', () async {
    final r = await SpellCheck.checkChunked('Dies ist ein Fehlren im Satz.\nUnd Qwertzuiop.');
    expect(r, isNotNull);
    final words = {for (final i in r!) i.word: i.start};
    expect(words['Fehlren'], 13);
    expect(words['Qwertzuiop'], 34);
    expect(words.containsKey('Satz'), isFalse);
  });

  test('Wörter aus dem Benutzerwörterbuch gelten als richtig (auch klein geschrieben)', () async {
    UserDictionary.words.addAll(['Fehlren', 'qwertzuiop']);
    final r = await SpellCheck.checkChunked('Fehlren und Qwertzuiop und Tehst');
    expect([for (final i in r!) i.word], ['Tehst']);
  });

  test('lange Texte werden in Häppchen mit richtigen Positionen geprüft', () async {
    final line = '${'Das ist ein Satz. ' * 40}Fehlren\n';
    final text = line * 80; // > 20000 Zeichen
    final r = await SpellCheck.checkChunked(text);
    expect(r, hasLength(80));
    for (final i in r!) {
      expect(text.substring(i.start, i.start + i.length), 'Fehlren');
    }
  });

  test('Abbruch liefert null', () async {
    final r = await SpellCheck.checkChunked('Hallo Welt', cancelled: () => true);
    expect(r, isNull);
  });

  test('Wellenlinien zeichnen ohne Fehler', () {
    final doc = FederDoc(
      delta: [
        {'insert': 'Dies ist ein Fehlren im Satz.\n'},
      ],
    );
    final lay = DocLayout.build(doc);
    final rec = PictureRecorder();
    lay.paintPage(Canvas(rec), 0, spell: [(13, 20)]);
    rec.endRecording();
    expect(lay.selectionRects(0, 13, 20), isNotEmpty);
  });
}
