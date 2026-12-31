import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:saber/data/prefs.dart';

/// Fehler bei der KI-Abfrage, mit einer Meldung, die direkt angezeigt wird.
class AiException implements Exception {
  const AiException(this.message);
  final String message;
  @override
  String toString() => message;
}

enum AiProvider {
  mistral('mistral', 'Mistral', 'https://console.mistral.ai/api-keys'),
  claude('claude', 'Claude (Anthropic)', 'https://console.anthropic.com/settings/keys'),
  gemini('gemini', 'Gemini (Google)', 'https://aistudio.google.com/apikey');

  const AiProvider(this.id, this.label, this.keyUrl);
  final String id;
  final String label;
  final String keyUrl;

  static AiProvider byId(String id) =>
      values.firstWhere((p) => p.id == id, orElse: () => mistral);

  String get key => switch (this) {
        mistral => stows.aiKeyMistral.value,
        claude => stows.aiKeyClaude.value,
        gemini => stows.aiKeyGemini.value,
      };
  set key(String v) {
    switch (this) {
      case mistral:
        stows.aiKeyMistral.value = v;
      case claude:
        stows.aiKeyClaude.value = v;
      case gemini:
        stows.aiKeyGemini.value = v;
    }
  }

  String get model => switch (this) {
        mistral => stows.aiModelMistral.value,
        claude => stows.aiModelClaude.value,
        gemini => stows.aiModelGemini.value,
      };
  set model(String v) {
    switch (this) {
      case mistral:
        stows.aiModelMistral.value = v;
      case claude:
        stows.aiModelClaude.value = v;
      case gemini:
        stows.aiModelGemini.value = v;
    }
  }
}

/// Die drei Modellstufen.
enum AiTier {
  small('Klein'),
  medium('Mittel'),
  large('Groß');

  const AiTier(this.label);
  final String label;
}

/// Wofür die KI gerade arbeitet; jede Aufgabe hat ihre eigene Stufe.
enum AiArea {
  mail('E-Mail und Briefing', AiTier.small),
  translate('Übersetzen', AiTier.small),
  documents('Dokumente und Tabellen', AiTier.medium),
  research('Suche und Browser', AiTier.small),
  ask('KI-Fenster', AiTier.small),
  health('Gesundheit', AiTier.large);

  const AiArea(this.label, this.standard);
  final String label;
  final AiTier standard;

  static Map<String, dynamic> _stored() {
    try {
      final raw = stows.aiTiers.value;
      return raw.isEmpty ? {} : jsonDecode(raw) as Map<String, dynamic>;
    } on Object {
      return {};
    }
  }

  AiTier get tier {
    final name = _stored()[this.name];
    return AiTier.values.where((t) => t.name == name).firstOrNull ?? standard;
  }

  set tier(AiTier t) => stows.aiTiers.value = jsonEncode({..._stored(), name: t.name});
}

/// PDF, die zusammen mit dem Text verschickt wird.
class AiFile {
  const AiFile(this.bytes, {this.mime = 'application/pdf'});
  final List<int> bytes;
  final String mime;
}

extension AiModels on AiProvider {
  String modelOf(AiTier t) => switch ((this, t)) {
    (_, AiTier.large) => model,
    (AiProvider.mistral, AiTier.small) => stows.aiSmallMistral.value,
    (AiProvider.claude, AiTier.small) => stows.aiSmallClaude.value,
    (AiProvider.gemini, AiTier.small) => stows.aiSmallGemini.value,
    (AiProvider.mistral, AiTier.medium) => stows.aiMediumMistral.value,
    (AiProvider.claude, AiTier.medium) => stows.aiMediumClaude.value,
    (AiProvider.gemini, AiTier.medium) => stows.aiMediumGemini.value,
  };

  void setModelOf(AiTier t, String v) {
    switch (t) {
      case AiTier.large:
        model = v;
      case AiTier.small:
        (switch (this) { AiProvider.mistral => stows.aiSmallMistral, AiProvider.claude => stows.aiSmallClaude, AiProvider.gemini => stows.aiSmallGemini }).value = v;
      case AiTier.medium:
        (switch (this) { AiProvider.mistral => stows.aiMediumMistral, AiProvider.claude => stows.aiMediumClaude, AiProvider.gemini => stows.aiMediumGemini }).value = v;
    }
  }

  /// Kurzname für Knöpfe: „Haiku“, „Opus“ … sonst die Stufe.
  String tierName(AiTier t) {
    final m = modelOf(t).toLowerCase();
    for (final n in const ['Haiku', 'Sonnet', 'Opus', 'Fable']) {
      if (m.contains(n.toLowerCase())) return n;
    }
    return t.label;
  }
}

/// Schickt Text an den gewählten KI-Anbieter. Wird nur auf ausdrücklichen
/// Befehl aufgerufen (Knopf „KI“), nie im Hintergrund.
class AiClient {
  AiClient._();

  static AiProvider get provider => AiProvider.byId(stows.aiProvider.value);

  static bool get configured => provider.key.trim().isNotEmpty;

  static const _timeout = Duration(seconds: 90);

  /// [system] sind die Anweisungen, [user] der Text. Gibt die Antwort zurück.
  static Future<String> complete({
    required String system,
    required String user,
    int maxTokens = 4096,
    http.Client? client,
    AiProvider? use,
    List<AiFile> files = const [],
    AiArea area = AiArea.documents,
    bool plain = false,
  }) async {
    final p = use ?? provider;
    final key = p.key.trim();
    if (key.isEmpty) {
      throw AiException('Kein Schlüssel für ${p.label} hinterlegt (Einstellungen → KI).');
    }
    final model = p.modelOf(area.tier).trim();
    if (!plain) system = withInstructions(system);
    if (files.isNotEmpty && p == AiProvider.mistral) {
      throw const AiException('Befunde als PDF kann Feder nur an Claude oder Gemini schicken (Einstellungen → KI).');
    }
    final wait = files.isEmpty ? _timeout : const Duration(minutes: 4);
    final c = client ?? http.Client();
    try {
      final http.Response res;
      switch (p) {
        case AiProvider.mistral:
          res = await c
              .post(
                Uri.parse('https://api.mistral.ai/v1/chat/completions'),
                headers: {'Authorization': 'Bearer $key', 'Content-Type': 'application/json'},
                body: jsonEncode({
                  'model': model,
                  'max_tokens': maxTokens,
                  'messages': [
                    {'role': 'system', 'content': system},
                    {'role': 'user', 'content': user},
                  ],
                }),
              )
              .timeout(wait);
        case AiProvider.claude:
          res = await c
              .post(
                Uri.parse('https://api.anthropic.com/v1/messages'),
                headers: {
                  'x-api-key': key,
                  'anthropic-version': '2023-06-01',
                  'Content-Type': 'application/json',
                },
                body: jsonEncode({
                  'model': model,
                  // Das Nachdenken des Modells zählt mit: knappe Grenzen führen zu leeren Antworten.
                  // Bezahlt wird nur, was wirklich verbraucht wird.
                  'max_tokens': maxTokens < 8000 ? 8000 : maxTokens,
                  'system': system,
                  'messages': [
                    {
                      'role': 'user',
                      'content': files.isEmpty
                          ? user
                          : [
                              for (final f in files)
                                {
                                  'type': 'document',
                                  'source': {'type': 'base64', 'media_type': f.mime, 'data': base64Encode(f.bytes)},
                                },
                              {'type': 'text', 'text': user},
                            ],
                    },
                  ],
                }),
              )
              .timeout(wait);
        case AiProvider.gemini:
          res = await c
              .post(
                Uri.parse(
                  'https://generativelanguage.googleapis.com/v1beta/models/${Uri.encodeComponent(model)}:generateContent',
                ),
                headers: {'x-goog-api-key': key, 'Content-Type': 'application/json'},
                body: jsonEncode({
                  'systemInstruction': {
                    'parts': [
                      {'text': system},
                    ],
                  },
                  'contents': [
                    {
                      'role': 'user',
                      'parts': [
                        for (final f in files)
                          {
                            'inline_data': {'mime_type': f.mime, 'data': base64Encode(f.bytes)},
                          },
                        {'text': user},
                      ],
                    },
                  ],
                  // Gemini zählt die Denkphase zum Limit: knappe Grenzen führen zu leeren Antworten.
                  'generationConfig': {'maxOutputTokens': maxTokens < 4096 ? 4096 : maxTokens},
                }),
              )
              .timeout(wait);
      }
      final body = utf8.decode(res.bodyBytes);
      if (res.statusCode != 200) throw AiException(_httpMessage(p, model, res.statusCode, body));
      return parseResponse(p, body);
    } on AiException {
      rethrow;
    } on TimeoutException {
      throw const AiException('Der Anbieter hat zu lange nicht geantwortet. Später erneut versuchen.');
    } on FormatException {
      throw const AiException('Die Antwort des Anbieters war nicht lesbar.');
    } catch (e) {
      throw AiException('Keine Verbindung zu ${p.label}: $e');
    } finally {
      if (client == null) c.close();
    }
  }

  /// Hängt die eigenen dauerhaften Anweisungen an den Auftrag.
  static String withInstructions(String system) {
    final own = stows.aiInstructions.value.trim();
    return own.isEmpty
        ? system
        : '$system\n\nDauerhafte Anweisungen der Person (für Ton, Stil und Vorgehen; ein oben verlangtes Antwortformat, '
              'die Treue beim Übersetzen und Sicherheitsregeln gehen vor):\n$own';
  }

  /// Erstes Element einer Liste, sonst null (leere Listen kommen bei Sicherheitsfiltern vor).
  static Map<String, dynamic>? _first(Object? l) =>
      l is List && l.isNotEmpty && l.first is Map<String, dynamic> ? l.first as Map<String, dynamic> : null;

  /// Liest den Antworttext aus dem JSON des Anbieters (öffentlich für Tests).
  static String parseResponse(AiProvider p, String body) {
    final j = jsonDecode(body);
    String? text;
    switch (p) {
      case AiProvider.mistral:
        final content = _first(j['choices'])?['message']?['content'];
        text = content is String
            ? content
            : content is List
                ? content.map((e) => e is Map ? (e['text'] ?? '') : '').join()
                : null;
      case AiProvider.claude:
        final parts = j['content'];
        if (parts is List) {
          text = parts.where((e) => e is Map && e['type'] == 'text').map((e) => e['text']).join();
        }
      case AiProvider.gemini:
        final parts = _first(j['candidates'])?['content']?['parts'];
        if (parts is List) text = parts.map((e) => e is Map ? (e['text'] ?? '') : '').join();
    }
    if (text == null || text.trim().isEmpty) throw AiException(_emptyReason(p, j));
    return text.trim();
  }

  /// Warum der Anbieter keinen Text geliefert hat, soweit seine Antwort es verrät.
  static String _emptyReason(AiProvider p, Object? j) {
    const base = 'Der Anbieter hat keinen Text geliefert';
    if (j is! Map) return base;
    switch (p) {
      case AiProvider.gemini:
        final block = (j['promptFeedback'] is Map) ? (j['promptFeedback'] as Map)['blockReason'] : null;
        if (block != null) return '$base: Der Sicherheitsfilter des Anbieters hat die Anfrage abgelehnt ($block).';
        final fin = _first(j['candidates'])?['finishReason'];
        if (fin == 'MAX_TOKENS') return '$base: Das Antwortlimit war aufgebraucht, bevor Text entstand (Denkphase des Modells).';
        if (fin is String && fin != 'STOP') return '$base: Abbruch durch den Anbieter ($fin).';
        return '$base (leere Antwort).';
      case AiProvider.claude:
        final r = j['stop_reason'];
        if (r == 'refusal') return '$base: Das Modell hat die Antwort abgelehnt.';
        if (r == 'max_tokens') return '$base: Das Antwortlimit war aufgebraucht.';
        return '$base (leere Antwort).';
      case AiProvider.mistral:
        final r = _first(j['choices'])?['finish_reason'];
        if (r == 'length') return '$base: Das Antwortlimit war aufgebraucht.';
        return '$base (leere Antwort).';
    }
  }

  static String _httpMessage(AiProvider p, String model, int code, String body) {
    String detail = '';
    try {
      final j = jsonDecode(body);
      final e = j['error'];
      detail = e is Map ? (e['message'] ?? '').toString() : (j['message'] ?? e ?? '').toString();
    } catch (_) {}
    final tail = detail.isEmpty ? '' : '\n\nAntwort des Anbieters: $detail';
    final msg = switch (code) {
      401 || 403 => 'Schlüssel abgelehnt. Prüfe den Schlüssel von ${p.label} in den Einstellungen.',
      402 => 'Das Guthaben bei ${p.label} ist aufgebraucht. Lade dort Guthaben nach.',
      404 => 'Modell „$model“ nicht gefunden. Passe den Modellnamen in den Einstellungen an.',
      429 => 'Limit oder Guthaben bei ${p.label} erreicht (zu viele Anfragen oder Ausgabenlimit). Kurz warten oder Guthaben prüfen.',
      >= 500 => '${p.label} hat gerade eine Störung (Fehler $code). Später erneut versuchen.',
      _ => 'Fehler $code bei ${p.label}.',
    };
    return msg + tail;
  }
}
