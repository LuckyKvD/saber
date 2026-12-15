import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/voice_notes.dart';

void main() {
  test('Länge der Aufnahme als m:ss bzw. h:mm:ss', () {
    expect(VoiceNotes.formatLength(0), '0:00');
    expect(VoiceNotes.formatLength(42), '0:42');
    expect(VoiceNotes.formatLength(125), '2:05');
    expect(VoiceNotes.formatLength(3725), '1:02:05');
  });
}
