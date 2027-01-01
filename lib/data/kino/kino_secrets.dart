import 'dart:convert';

/// Feder: Zugangsdaten der Filmbibliothek. Sie liegen nur im sicheren Speicher des Geräts,
/// nicht in `library.json`.
class KinoSecrets {
  const KinoSecrets({this.tmdbKey = '', this.traktSecret = '', this.traktAccess = '', this.traktRefresh = ''});

  final String tmdbKey, traktSecret, traktAccess, traktRefresh;

  bool get isEmpty => tmdbKey.isEmpty && traktSecret.isEmpty && traktAccess.isEmpty && traktRefresh.isEmpty;

  /// Werte aus einer älteren `library.json`, die sie noch im Klartext enthält.
  factory KinoSecrets.fromLegacy(Map<String, Object?> j) {
    final t = j['trakt'] is Map ? j['trakt']! as Map : const {};
    String s(Object? v) => v is String ? v : '';
    return KinoSecrets(tmdbKey: s(j['tmdbKey']), traktSecret: s(t['secret']), traktAccess: s(t['access']), traktRefresh: s(t['refresh']));
  }

  factory KinoSecrets.decode(String text) {
    if (text.isEmpty) return const KinoSecrets();
    try {
      final j = (jsonDecode(text) as Map).cast<String, Object?>();
      String s(Object? v) => v is String ? v : '';
      return KinoSecrets(tmdbKey: s(j['tmdb']), traktSecret: s(j['secret']), traktAccess: s(j['access']), traktRefresh: s(j['refresh']));
    } on Object {
      return const KinoSecrets();
    }
  }

  String encode() => isEmpty ? '' : jsonEncode({'tmdb': tmdbKey, 'secret': traktSecret, 'access': traktAccess, 'refresh': traktRefresh});
}
