import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/kino/kino_secrets.dart';

void main() {
  test('Alte Bibliotheksdatei wird übernommen und wieder gelesen', () {
    final s = KinoSecrets.fromLegacy({
      'tmdbKey': 'k',
      'trakt': {'id': 'i', 'secret': 's', 'access': 'a', 'refresh': 'r'},
    });
    final back = KinoSecrets.decode(s.encode());
    expect([back.tmdbKey, back.traktSecret, back.traktAccess, back.traktRefresh], ['k', 's', 'a', 'r']);
  });

  test('Nichts gespeichert oder Unsinn: leer', () {
    expect(KinoSecrets.fromLegacy({'rootUri': 'x'}).isEmpty, isTrue);
    expect(const KinoSecrets().encode(), '');
    expect(KinoSecrets.decode('kaputt').isEmpty, isTrue);
  });
}
