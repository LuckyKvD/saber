import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:saber/data/prefs.dart';

/// Ein beobachtetes Wertpapier.
class Security {
  const Security({required this.isin, required this.symbol, required this.name});

  final String isin, symbol, name;

  Map<String, Object?> toJson() => {'isin': isin, 'symbol': symbol, 'name': name};

  static Security? fromJson(Object? j) {
    if (j is! Map) return null;
    final isin = j['isin'], symbol = j['symbol'];
    if (isin is! String || symbol is! String || symbol.isEmpty) return null;
    return Security(isin: isin, symbol: symbol, name: '${j['name'] ?? isin}');
  }
}

/// Kurs und Schlusskurse des letzten Monats.
class Quote {
  const Quote({required this.price, required this.currency, required this.closes, this.time});

  final double price;
  final String currency;

  /// Tagesschlusskurse, ältester zuerst; der letzte ist der aktuelle Stand.
  final List<double> closes;
  final DateTime? time;

  double? get dayChange => closes.length < 2 ? null : (price / closes[closes.length - 2] - 1) * 100;
  double? get monthChange => closes.length < 2 ? null : (price / closes.first - 1) * 100;
}

/// Kurse von Yahoo Finance (ohne Anmeldung, inoffiziell, verzögert). Übertragen wird nur die ISIN bzw. das Börsenkürzel.
abstract final class Quotes {
  static const max = 3;

  /// Speicher und Abruf; in Tests ersetzbar.
  static String Function() read = () => stows.quotes.value;
  static void Function(String) write = (v) => stows.quotes.value = v;
  static Future<String> Function(Uri) get = _get;

  static Future<String> _get(Uri uri) async {
    final r = await http.get(uri, headers: const {'User-Agent': 'Mozilla/5.0'}).timeout(const Duration(seconds: 15));
    if (r.statusCode != 200) throw Exception('Status ${r.statusCode}');
    return utf8.decode(r.bodyBytes);
  }

  static List<Security> all() {
    try {
      return [for (final e in jsonDecode(read()) as List) ?Security.fromJson(e)];
    } on Object {
      return [];
    }
  }

  static void save(List<Security> list) => write(jsonEncode([for (final s in list.take(max)) s.toJson()]));

  /// Aufbau und Prüfziffer einer ISIN.
  static bool validIsin(String isin) {
    if (!RegExp(r'^[A-Z]{2}[A-Z0-9]{9}[0-9]$').hasMatch(isin)) return false;
    final digits = [for (final c in isin.split('')) int.parse(c, radix: 36).toString()].join();
    var sum = 0;
    for (var i = 0; i < digits.length; i++) {
      var d = int.parse(digits[digits.length - 1 - i]);
      if (i.isOdd) d = d * 2 > 9 ? d * 2 - 9 : d * 2;
      sum += d;
    }
    return sum % 10 == 0;
  }

  /// Bester Treffer der Suche: deutsche Börsenplätze zuerst (Kurs in Euro), sonst der erste.
  static Security? parseSearch(String isin, String body) {
    final hits = (jsonDecode(body) as Map)['quotes'];
    if (hits is! List) return null;
    final found = [for (final h in hits) if (h is Map && h['symbol'] is String) h];
    if (found.isEmpty) return null;
    int rank(Map h) {
      final s = h['symbol'] as String;
      return s.endsWith('.DE') ? 0 : (s.endsWith('.F') ? 1 : 2);
    }

    var best = found.first;
    for (final h in found) {
      if (rank(h) < rank(best)) best = h;
    }
    return Security(isin: isin, symbol: best['symbol'] as String, name: '${best['longname'] ?? best['shortname'] ?? isin}');
  }

  static Quote? parseChart(String body) {
    final results = ((jsonDecode(body) as Map)['chart'] as Map?)?['result'];
    if (results is! List || results.isEmpty) return null;
    final result = results.first as Map;
    final meta = result['meta'] as Map;
    final series = (result['indicators'] as Map?)?['quote'];
    final raw = series is List && series.isNotEmpty ? (series.first as Map)['close'] : null;
    final closes = [if (raw is List) for (final c in raw) if (c is num && c > 0) c.toDouble()];
    final price = (meta['regularMarketPrice'] as num?)?.toDouble() ?? (closes.isEmpty ? null : closes.last);
    if (price == null) return null;
    if (closes.isNotEmpty) closes[closes.length - 1] = price;
    final t = meta['regularMarketTime'];
    return Quote(price: price, currency: '${meta['currency'] ?? ''}', closes: closes, time: t is int ? DateTime.fromMillisecondsSinceEpoch(t * 1000) : null);
  }

  static Future<Security?> find(String isin) async =>
      parseSearch(isin, await get(Uri.https('query2.finance.yahoo.com', '/v1/finance/search', {'q': isin, 'quotesCount': '10', 'newsCount': '0'})));

  static Future<Quote?> quote(String symbol) async =>
      parseChart(await get(Uri.https('query1.finance.yahoo.com', '/v8/finance/chart/$symbol', {'range': '1mo', 'interval': '1d'})));
}
