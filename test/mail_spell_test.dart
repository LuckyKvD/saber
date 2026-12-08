import 'package:flutter/painting.dart' show TextSelection;
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/spell_check.dart';
import 'package:saber/pages/mail/mail_spell.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(UserDictionary.words.clear);

  Future<MailSpell> run(QuillController c) async {
    final s = MailSpell(c);
    // Wörterbuch lädt asynchron: bis zu 15 s auf den ersten Fund warten.
    for (var i = 0; i < 150 && s.issues.isEmpty; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    return s;
  }

  test('Mail-Editor: Fehlerwort, Benutzerwörterbuch und Ignorieren', () async {
    final c = QuillController.basic();
    c.replaceText(0, 0, 'Dies ist ein Fehlren.', const TextSelection.collapsed(offset: 0));
    final s = await run(c);
    expect(s.issues.map((i) => i.word), ['Fehlren']);
    expect(s.issues.single.start, 13);
    s.ignore(s.issues.single);
    await Future<void>.delayed(const Duration(milliseconds: 1200));
    expect(s.issues, isEmpty);
    s.dispose();
    c.dispose();
  });

  test('Mail-Editor: Vorschlag ersetzt das Wort im Text', () async {
    final c = QuillController.basic();
    c.replaceText(0, 0, 'Dies ist ein Fehlren.', const TextSelection.collapsed(offset: 0));
    final s = await run(c);
    await s.replace(s.issues.single, 'Fehler');
    expect(c.document.toPlainText(), 'Dies ist ein Fehler.\n');
    s.dispose();
    c.dispose();
  });

  test('Mail-Editor: Ausschalten entfernt alle Fehler', () async {
    final c = QuillController.basic();
    c.replaceText(0, 0, 'Fehlren', const TextSelection.collapsed(offset: 0));
    final s = await run(c);
    expect(s.issues, isNotEmpty);
    s.enabled = false;
    expect(s.issues, isEmpty);
    s.dispose();
    c.dispose();
  });
}
