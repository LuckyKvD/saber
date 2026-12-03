import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/voice_notes.dart';

void main() {
  test('Dateiname enthält Zeit und Notizname', () {
    final t = DateTime(2026, 12, 3, 14, 5, 7);
    expect(VoiceNotes.fileName(t, noteName: 'Einkauf'), '2026-12-03 14.05.07 - Einkauf.m4a');
    expect(VoiceNotes.fileName(t), '2026-12-03 14.05.07 - Schnellaufnahme.m4a');
    expect(VoiceNotes.fileName(t, noteName: '  '), '2026-12-03 14.05.07 - Schnellaufnahme.m4a');
  });

  test('Unzulässige Zeichen im Notiznamen werden ersetzt', () {
    final t = DateTime(2026, 1, 2, 3, 4, 5);
    expect(VoiceNotes.fileName(t, noteName: 'a/b:c*d'), '2026-01-02 03.04.05 - a_b_c_d.m4a');
  });

  test('Dateiname wird wieder gelesen', () {
    final v = VoiceNotes.parse('2026-12-03 14.05.07 - Einkauf & mehr.m4a')!;
    expect(v.time, DateTime(2026, 12, 3, 14, 5, 7));
    expect(v.note, 'Einkauf & mehr');
    expect(v.path, '/Sprachnotizen/2026-12-03 14.05.07 - Einkauf & mehr.m4a');
    final q = VoiceNotes.parse('2026-12-03 14.05.07 - Schnellaufnahme.m4a')!;
    expect(q.note, '');
    expect(q.title, 'Schnellaufnahme');
  });

  test('Fremde Dateinamen werden ignoriert', () {
    expect(VoiceNotes.parse('foto.m4a'), isNull);
    expect(VoiceNotes.parse('2026-12-03 14.05.07 - x.mp3'), isNull);
  });
}
