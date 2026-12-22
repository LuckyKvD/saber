import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/speech.dart';
import 'package:saber/data/speech_assembler.dart';

void main() {
  test('Text nach „Dr.“ und „20.“ bleibt erhalten', () {
    final a = SpeechAssembler();
    a.partial('Dr.');
    expect(a.partial('Meier anrufen'), 'Dr. Meier anrufen');
    expect(a.finish('Dr.'), 'Dr. Meier anrufen');

    final b = SpeechAssembler();
    b.partial('Am 20. Januar 2027 Bericht abgeben');
    expect(b.finish('Am 20.'), 'Am 20. Januar 2027 Bericht abgeben');

    final c = SpeechAssembler();
    c.partial('Am 20.');
    c.partial('Januar Bericht abgeben');
    expect(c.finish('Januar Bericht abgeben'), 'Am 20. Januar Bericht abgeben');
  });

  test('Ein vollständiges Endergebnis gilt unverändert', () {
    final a = SpeechAssembler();
    a.partial('Zahnarzt am Freitag um 14');
    expect(a.finish('Zahnarzt am Freitag um 14 Uhr.'), 'Zahnarzt am Freitag um 14 Uhr.');
    expect(SpeechAssembler().finish('Milch kaufen'), 'Milch kaufen');
  });

  test('Titel bekommen ihren Punkt', () {
    expect(Speech.tidy('dr Meier anrufen'), 'Dr. Meier anrufen');
    expect(Speech.tidy('Termin bei prof dr meier'), 'Termin bei Prof. Dr. Meier');
    expect(Speech.tidy('Dr. Meier anrufen'), 'Dr. Meier anrufen');
    expect(Speech.tidy('Drucker und Profil prüfen'), 'Drucker und Profil prüfen');
  });

  test('Hauptwörter werden nach dem Wörterbuch großgeschrieben', () {
    const words = {'Bericht', 'Zahnarzt', 'am', 'abgeben', 'essen', 'Essen', 'Uhr', 'um', 'Info', 'Meier'};
    String fix(String t) => Speech.capitalizeNouns(t, words.contains);
    expect(fix('Bericht am zahnarzt abgeben um 14 uhr'), 'Bericht am Zahnarzt abgeben um 14 Uhr');
    expect(fix('essen'), 'essen');
    expect(fix('xyz #bericht info@meier.de'), 'xyz #bericht info@meier.de');
  });
}
