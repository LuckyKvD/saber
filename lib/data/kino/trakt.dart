import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

/// Ergebnis von `oauth/device/code`: Der Code wird dem Nutzer angezeigt, `device_code` zum Abfragen.
class TraktDeviceCode {
  const TraktDeviceCode({required this.deviceCode, required this.userCode, required this.verificationUrl, required this.expiresIn, required this.interval});

  final String deviceCode;
  final String userCode;
  final String verificationUrl;
  final int expiresIn;
  final int interval;
}

class TraktTokens {
  const TraktTokens({required this.access, required this.refresh, required this.expiresAt});

  final String access;
  final String refresh;

  /// Unix-Sekunden, ab denen der Zugriffstoken erneuert werden muss.
  final int expiresAt;
}

/// Ein Eintrag im Trakt-Verlauf.
class TraktSeen {
  const TraktSeen(this.title, this.at, {this.tmdbId, this.season, this.episode});
  final String title;
  final DateTime at;

  /// TMDB-Nummer des Films bzw. der Serie.
  final int? tmdbId;
  final int? season, episode;

  /// Zum Vergleich mit dem, was in Feder selbst gesehen wurde.
  String? get key => tmdbId == null ? null : (episode == null ? 'm:$tmdbId' : 'e:$tmdbId:$season:$episode');

  static List<TraktSeen> parse(Object? json) {
    final out = <TraktSeen>[];
    for (final item in json is List ? json : const []) {
      if (item is! Map) continue;
      final at = DateTime.tryParse('${item['watched_at']}')?.toLocal();
      final episode = item['episode'], work = item['type'] == 'episode' ? item['show'] : item['movie'];
      if (at == null || work is! Map || work['title'] == null) continue;
      final ids = work['ids'];
      final season = episode is Map ? (episode['season'] as num?)?.toInt() : null;
      final number = episode is Map ? (episode['number'] as num?)?.toInt() : null;
      out.add(TraktSeen(
        number == null ? '${work['title']}' : '${work['title']} $season×$number',
        at,
        tmdbId: ids is Map ? (ids['tmdb'] as num?)?.toInt() : null,
        season: season,
        episode: number,
      ));
    }
    return out;
  }
}

class TraktException implements Exception {
  const TraktException(this.message, {this.status});
  final String message;
  final int? status;
  @override
  String toString() => message;
}

/// Schmaler Trakt-Client (API v2): Anmeldung per Geräte-Code und „gesehen“-Verlauf.
class Trakt {
  /// [clientSecret] ist optional: Neue Trakt-Apps (seit 2026-10-01) bekommen keins und melden sich mit PKCE an.
  Trakt(this.clientId, this.clientSecret, {http.Client? client}) : _client = client ?? http.Client();

  final String clientId;
  final String clientSecret;
  final http.Client _client;

  static const _base = 'https://api.trakt.tv';
  static const _auth = 'https://auth.trakt.tv';
  static const redirect = 'urn:ietf:wg:oauth:2.0:oob';

  /// Zufälliger PKCE-Verifier (43 bis 128 Zeichen aus A–Z a–z 0–9 - . _ ~).
  static String newVerifier([Random? rnd]) {
    const chars = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~';
    final r = rnd ?? Random.secure();
    return List.generate(64, (_) => chars[r.nextInt(chars.length)]).join();
  }

  /// S256: SHA-256 des Verifiers, base64url ohne Auffüllung.
  static String challenge(String verifier) => base64Url.encode(sha256.convert(ascii.encode(verifier)).bytes).replaceAll('=', '');

  Map<String, Object?> _secretPart() => clientSecret.isEmpty ? const {} : {'client_secret': clientSecret};

  Map<String, String> _headers([String? token]) => {
    'Content-Type': 'application/json',
    'trakt-api-version': '2',
    'trakt-api-key': clientId,
    if (token != null) 'Authorization': 'Bearer $token',
  };

  Future<TraktDeviceCode> deviceCode({String? verifier}) async {
    final r = await _client
        .post(
          Uri.parse('$_auth/oauth/device/code'),
          headers: _headers(),
          body: jsonEncode({'client_id': clientId, if (verifier != null) 'code_challenge': challenge(verifier), if (verifier != null) 'code_challenge_method': 'S256'}),
        )
        .timeout(const Duration(seconds: 20));
    if (r.statusCode != 200) throw TraktException('Trakt: Anmeldung nicht möglich (${r.statusCode}). Client-ID prüfen.', status: r.statusCode);
    final j = (jsonDecode(r.body) as Map).cast<String, Object?>();
    return TraktDeviceCode(
      deviceCode: j['device_code']! as String,
      userCode: j['user_code']! as String,
      verificationUrl: (j['verification_url'] as String?) ?? 'https://trakt.tv/activate',
      expiresIn: (j['expires_in']! as num).toInt(),
      interval: ((j['interval'] as num?) ?? 5).toInt(),
    );
  }

  static TraktTokens _tokens(String body) {
    final j = (jsonDecode(body) as Map).cast<String, Object?>();
    final created = ((j['created_at'] as num?) ?? DateTime.now().millisecondsSinceEpoch ~/ 1000).toInt();
    final ttl = ((j['expires_in'] as num?) ?? 7200).toInt();
    return TraktTokens(access: j['access_token']! as String, refresh: j['refresh_token']! as String, expiresAt: created + ttl);
  }

  /// Ein Abfrageschritt: `null` = noch nicht freigegeben (weiter abfragen),
  /// Tokens = fertig; sonst [TraktException] mit Grund (abgelaufen, abgelehnt, …).
  Future<TraktTokens?> pollToken(String deviceCode, {String? verifier}) async {
    final r = await _client
        .post(
          Uri.parse('$_auth/oauth/device/token'),
          headers: _headers(),
          body: jsonEncode({'code': deviceCode, 'client_id': clientId, ..._secretPart(), if (verifier != null) 'code_verifier': verifier}),
        )
        .timeout(const Duration(seconds: 20));
    switch (r.statusCode) {
      case 200:
        return _tokens(r.body);
      case 400 || 429:
        return null;
      case 404:
        throw const TraktException('Trakt: Code ungültig.', status: 404);
      case 409:
        throw const TraktException('Trakt: Code wurde schon verwendet.', status: 409);
      case 410:
        throw const TraktException('Trakt: Code abgelaufen. Neu verbinden.', status: 410);
      case 418:
        throw const TraktException('Trakt: Freigabe abgelehnt.', status: 418);
      default:
        throw TraktException('Trakt: Fehler ${r.statusCode}.', status: r.statusCode);
    }
  }

  Future<TraktTokens> refresh(String refreshToken) async {
    final r = await _client
        .post(
          Uri.parse('$_auth/oauth/token'),
          headers: _headers(),
          body: jsonEncode({'refresh_token': refreshToken, 'client_id': clientId, ..._secretPart(), 'redirect_uri': redirect, 'grant_type': 'refresh_token'}),
        )
        .timeout(const Duration(seconds: 20));
    if (r.statusCode != 200) throw TraktException('Trakt: Anmeldung abgelaufen (${r.statusCode}). Neu verbinden.', status: r.statusCode);
    return _tokens(r.body);
  }

  static String _at(DateTime t) => t.toUtc().toIso8601String();

  /// JSON für `sync/history`: ein Film oder eine Folge (über die TMDB-Nummern).
  static Map<String, Object?> movieBody(int tmdbId, DateTime at) => {
    'movies': [
      {'watched_at': _at(at), 'ids': {'tmdb': tmdbId}},
    ],
  };

  static Map<String, Object?> episodeBody(int showTmdbId, int season, int episode, DateTime at) => {
    'shows': [
      {
        'ids': {'tmdb': showTmdbId},
        'seasons': [
          {
            'number': season,
            'episodes': [
              {'number': episode, 'watched_at': _at(at)},
            ],
          },
        ],
      },
    ],
  };

  /// Was zwischen [from] und [to] als gesehen eingetragen ist.
  Future<List<TraktSeen>> history(String accessToken, DateTime from, DateTime to) async {
    final uri = Uri.parse('$_base/sync/history').replace(queryParameters: {'start_at': _at(from), 'end_at': _at(to), 'limit': '100'});
    final r = await _client.get(uri, headers: _headers(accessToken)).timeout(const Duration(seconds: 20));
    if (r.statusCode != 200) throw TraktException('Trakt: Fehler ${r.statusCode}.', status: r.statusCode);
    return TraktSeen.parse(jsonDecode(r.body));
  }

  /// Sendet den Verlauf. Gibt `true` zurück, wenn Trakt etwas hinzugefügt hat, `false`,
  /// wenn Trakt den Eintrag nicht kennt (`not_found`). Wirft bei 401 [TraktException] mit Status 401.
  Future<bool> addHistory(String accessToken, Map<String, Object?> body) async {
    final r = await _client.post(Uri.parse('$_base/sync/history'), headers: _headers(accessToken), body: jsonEncode(body)).timeout(const Duration(seconds: 20));
    if (r.statusCode == 401) throw const TraktException('Trakt: Token abgelaufen.', status: 401);
    if (r.statusCode == 429) throw const TraktException('Trakt: zu viele Anfragen, später erneut.', status: 429);
    if (r.statusCode != 201 && r.statusCode != 200) throw TraktException('Trakt: Fehler ${r.statusCode}.', status: r.statusCode);
    final j = (jsonDecode(r.body) as Map).cast<String, Object?>();
    final added = (j['added'] as Map?)?.cast<String, Object?>() ?? const {};
    final n = ((added['movies'] as num?) ?? 0).toInt() + ((added['episodes'] as num?) ?? 0).toInt();
    return n > 0;
  }
}
