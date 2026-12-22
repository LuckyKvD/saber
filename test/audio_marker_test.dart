import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/canvas/text_box_widget.dart';
import 'package:saber/data/audio_marker.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/data/voice_notes.dart';

void main() {
  final time = DateTime(2026, 3, 10, 9, 30, 5);

  test('Symbol findet seine Aufnahme auch nach dem Umbenennen', () {
    final box = FreeTextBox(rect: const Rect.fromLTWH(10, 10, 190, 64), linkPath: AudioMarker.linkFor(time));
    final renamed = VoiceNotes.parse(VoiceNotes.fileName(time, noteName: 'Alt', custom: 'Neu'))!;
    expect(AudioMarker.isMarker(box), isTrue);
    expect(AudioMarker.find(box, [renamed])?.title, 'Neu');
    expect(AudioMarker.find(box, const []), isNull);
    expect(AudioMarker.isMarker(FreeTextBox(rect: Rect.zero, linkPath: '/Notiz')), isFalse);
  });

  testWidgets('Symbol ist antippbar und verschiebbar', (tester) async {
    final box = FreeTextBox(rect: const Rect.fromLTWH(50, 50, 190, 64), linkPath: AudioMarker.linkFor(time));
    var taps = 0;
    Rect? moved;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Stack(
            children: [
              TextBoxWidget(
                box: box,
                pageIndex: 0,
                pageSize: const Size(800, 600),
                lineHeight: 40,
                invert: false,
                secondary: Colors.grey,
                textEditing: false,
                readOnly: false,
                actions: TextBoxActions(
                  onRectChanged: (_, _, after) => moved = after,
                  onDelete: (_) {},
                  onBackgroundChanged: (_, _, _) {},
                  onOpenLink: (_) => taps++,
                  neighborPage: (_, _) => null,
                  onTransfer: (_, _, _, _, _) {},
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('audio-marker')));
    expect(taps, 1);
    await tester.drag(find.byKey(const Key('audio-marker')), const Offset(100, 80));
    await tester.pump();
    expect(moved, isNotNull);
    expect(box.rect.left, greaterThan(50));
    expect(tester.takeException(), isNull);
  });
}
