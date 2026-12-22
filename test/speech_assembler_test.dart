import 'package:flutter_test/flutter_test.dart';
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
}
