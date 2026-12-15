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

  test('Umbenannte Aufnahme behält Zeit und Notiz, trägt aber den eigenen Namen', () {
    final t = DateTime(2026, 12, 3, 14, 5, 7);
    final name = VoiceNotes.fileName(t, noteName: 'Einkauf', custom: 'Milch & Eier');
    expect(name, '2026-12-03 14.05.07 - Einkauf ~ Milch & Eier.m4a');
    final v = VoiceNotes.parse(name)!;
    expect(v.time, t);
    expect(v.note, 'Einkauf');
    expect(v.custom, 'Milch & Eier');
    expect(v.title, 'Milch & Eier');
    // leerer eigener Name = zurück zum Ausgangsnamen
    expect(VoiceNotes.fileName(t, noteName: 'Einkauf', custom: '  '), '2026-12-03 14.05.07 - Einkauf.m4a');
  });

  test('Tilde im Notiznamen trennt nicht den eigenen Namen ab', () {
    final t = DateTime(2026, 1, 2, 3, 4, 5);
    final name = VoiceNotes.fileName(t, noteName: 'a ~ b');
    final v = VoiceNotes.parse(name)!;
    expect(v.note, 'a _ b');
    expect(v.custom, '');
  });

  test('Schnellaufnahme mit eigenem Namen bleibt Schnellaufnahme (keine Notiz)', () {
    final v = VoiceNotes.parse('2026-12-03 14.05.07 - Schnellaufnahme ~ Idee.m4a')!;
    expect(v.note, '');
    expect(v.title, 'Idee');
  });

  test('Pfad enthält den Unterordner', () {
    final v = VoiceNotes.parse('2026-12-03 14.05.07 - Einkauf.m4a', folder: 'Archiv')!;
    expect(v.path, '/Sprachnotizen/Archiv/2026-12-03 14.05.07 - Einkauf.m4a');
    expect(v.folder, 'Archiv');
  });

  test('Ordnernamen werden bereinigt', () {
    expect(VoiceNotes.cleanFolderName('  Projekt/2026 '), 'Projekt_2026');
    expect(VoiceNotes.cleanFolderName('a.b'), 'a_b');
    expect(VoiceNotes.cleanFolderName('   '), isNull);
  });

  test('Abschrift liegt als .ftxt neben der Aufnahme', () {
    expect(VoiceNotes.transcriptPath('/Sprachnotizen/Archiv/2026-12-03 14.05.07 - Einkauf.m4a'), '/Sprachnotizen/Archiv/2026-12-03 14.05.07 - Einkauf.ftxt');
  });
}
