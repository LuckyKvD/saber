import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/shelf/shelf_files.dart';
import 'package:saber/data/note_cover.dart';
import 'package:saber/data/phone.dart';

void main() {
  test('Motiv „Besprechung“ bleibt Motiv 6, „Eigenes Bild“ Motiv 7, „Telefon“ kommt dahinter', () {
    expect(NoteCover.motifNames[6], 'Besprechung');
    expect(NoteCover.motifNames[NoteCover.customMotif], 'Eigenes Bild');
    expect(NoteCover.motifNames[NoteCover.phoneMotif], 'Telefon');
    expect(NoteCover.motifNames.last, 'Telefon');
    expect(NoteCover.motifNames.length, 9);
  });

  test('Fertiger Einband „Anrufnotizen“ nutzt den Telefonhörer', () {
    final p = NoteCover.presets.firstWhere((e) => e.$1 == 'Anrufnotizen');
    expect(p.$2.motif, NoteCover.phoneMotif);
  });

  testWidgets('Buchrücken zeichnet jedes Motiv (normal und kompakt) ohne Fehler', (tester) async {
    for (var m = 0; m < NoteCover.motifNames.length; m++) {
      for (final compact in [false, true]) {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Center(
                child: NoteSpineArt(
                  cover: NoteCover(color: 0xFF0F5560, material: 1, motif: m),
                  title: 'Besprechung Montag',
                  height: compact ? 126 : 220,
                  compact: compact,
                ),
              ),
            ),
          ),
        );
        expect(find.byType(NoteSpineArt), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    }
  });

  test('tel:-Nummern behalten * und kodieren #', () {
    expect(Phone.telNumber('+49 (6701) 12-34'), '+4967011234');
    expect(Phone.telNumber('*100#'), '*100%23');
  });
}
