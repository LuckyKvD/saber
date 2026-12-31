import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/ai/ai_client.dart';

void main() {
  setUpAll(FlavorConfig.setupFromEnvironment);
  test('Antworten der drei Anbieter werden gelesen', () {
    expect(
      AiClient.parseResponse(
        AiProvider.mistral,
        jsonEncode({
          'choices': [
            {
              'message': {'content': ' Hallo '},
            },
          ],
        }),
      ),
      'Hallo',
    );
    expect(
      AiClient.parseResponse(
        AiProvider.claude,
        jsonEncode({
          'content': [
            {'type': 'text', 'text': 'A'},
            {'type': 'text', 'text': 'B'},
          ],
        }),
      ),
      'AB',
    );
    expect(
      AiClient.parseResponse(
        AiProvider.gemini,
        jsonEncode({
          'candidates': [
            {
              'content': {
                'parts': [
                  {'text': 'Guten Tag'},
                ],
              },
            },
          ],
        }),
      ),
      'Guten Tag',
    );
  });

  test('Leere Antwort ergibt eine Fehlermeldung', () {
    expect(
      () => AiClient.parseResponse(AiProvider.gemini, jsonEncode({'candidates': []})),
      throwsA(isA<AiException>()),
    );
  });

  test('Leere Antwort nennt den Grund, soweit der Anbieter ihn liefert', () {
    String msg(AiProvider p, Map<String, Object?> j) {
      try {
        AiClient.parseResponse(p, jsonEncode(j));
      } on AiException catch (e) {
        return e.toString();
      }
      return '';
    }

    expect(msg(AiProvider.gemini, {'promptFeedback': {'blockReason': 'SAFETY'}}), contains('Sicherheitsfilter'));
    expect(
      msg(AiProvider.gemini, {'candidates': [{'finishReason': 'MAX_TOKENS', 'content': {'role': 'model'}}]}),
      contains('Antwortlimit'),
    );
    expect(msg(AiProvider.claude, {'content': [], 'stop_reason': 'refusal'}), contains('abgelehnt'));
  });

  test('Anbieter-IDs', () {
    expect(AiProvider.byId('claude'), AiProvider.claude);
    expect(AiProvider.byId('unbekannt'), AiProvider.mistral);
  });

  test('Je Aufgabe eine Modellstufe, eigene Anweisungen hängen am Auftrag', () {
    stows.aiTiers.value = '';
    stows.aiInstructions.value = '';
    expect(AiArea.mail.tier, AiTier.small);
    expect(AiArea.health.tier, AiTier.large);
    expect(AiProvider.claude.tierName(AiArea.mail.tier), 'Haiku');
    AiArea.mail.tier = AiTier.medium;
    expect(AiArea.mail.tier, AiTier.medium);
    expect(AiArea.translate.tier, AiTier.small);
    expect(AiClient.withInstructions('Auftrag'), 'Auftrag');
    stows.aiInstructions.value = 'Kurz schreiben.';
    expect(AiClient.withInstructions('Auftrag'), allOf(startsWith('Auftrag'), endsWith('Kurz schreiben.')));
    stows.aiInstructions.value = '';
    stows.aiTiers.value = '';
  });
}
