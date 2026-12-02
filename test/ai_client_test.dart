import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/ai/ai_client.dart';

void main() {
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

  test('Anbieter-IDs', () {
    expect(AiProvider.byId('claude'), AiProvider.claude);
    expect(AiProvider.byId('unbekannt'), AiProvider.mistral);
  });
}
