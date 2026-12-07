import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/mail/server_check.dart';

void main() {
  test('Ergebnistext enthält weder Server noch Benutzer', () {
    final r = ServerCheckReport(['imap.beispiel-post.de', 'smtp.beispiel-post.de', 'max@beispiel-post.de']);
    r.section('IMAP')
      ..add('Begrüßung', '* OK imap.beispiel-post.de ready for max@beispiel-post.de')
      ..add('IDLE', 'vorhanden', ok: true);
    r.section('TLS').add('Inhaber', 'CN=*.Beispiel-Post.de');
    final t = r.asText();
    expect(t.toLowerCase(), isNot(contains('beispiel-post')));
    expect(t, isNot(contains('max')));
    expect(t, contains('[ja]   IDLE: vorhanden'));
    expect(t, contains('<verborgen>'));
  });

  test('Bewertung der IMAP-Erweiterungen', () {
    final m = rateImapCaps(['IMAP4rev1', 'idle', 'MOVE', 'AUTH=PLAIN']);
    expect(m['IDLE'], isTrue);
    expect(m['MOVE'], isTrue);
    expect(m['QRESYNC'], isFalse);
  });

  test('Kurze Teile werden nicht ersetzt', () {
    expect(redactSecrets('OK an', ['an']), 'OK an');
  });
}
