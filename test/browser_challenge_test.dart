import 'package:flutter_test/flutter_test.dart';
import 'package:saber/pages/browser/feder_browser.dart';

void main() {
  test('Prüfseiten werden am Titel erkannt', () {
    expect(federIsChallengeTitle('Nur einen Moment…'), isTrue);
    expect(federIsChallengeTitle('Just a moment...'), isTrue);
    expect(federIsChallengeTitle('Dr. Windows'), isFalse);
    expect(federIsChallengeTitle(null), isFalse);
  });
}
