import 'package:flutter/services.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:saber/data/ablage/ablage_store.dart';
import 'package:saber/data/archive/archive_text.dart';
import 'package:saber/data/archive/archive_vault.dart';

const _channel = MethodChannel('de.luckykvd.feder/archive');

/// Android-Schlüsselspeicher mit Fingerabdruck (nur starke Biometrie, keine
/// Geräte-PIN als Ersatz).
class AndroidArchiveKeystore implements ArchiveKeystore {
  const AndroidArchiveKeystore();

  Future<Uint8List> _call(String method, Uint8List data) async {
    try {
      return (await _channel.invokeMethod<Uint8List>(method, {'data': data}))!;
    } on PlatformException catch (e) {
      if (e.code == 'invalidated') throw const KeystoreInvalidated();
      throw KeystoreCancelled(e.message ?? 'Abgebrochen.');
    }
  }

  @override
  Future<Uint8List> seal(Uint8List plain) => _call('seal', plain);
  @override
  Future<Uint8List> open(Uint8List sealed) => _call('open', sealed);

  /// `null`, wenn ein starker Fingerabdruck nutzbar ist, sonst die Erklärung.
  static Future<String?> biometricProblem() async => switch (await _channel.invokeMethod<String>('status')) {
    'ok' => null,
    'none' => 'Auf diesem Gerät ist noch kein Fingerabdruck hinterlegt (Android-Einstellungen).',
    _ => 'Dieses Gerät bietet keinen ausreichend sicheren Fingerabdruck an.',
  };

  /// Freier Platz im gewählten Ordner in Byte, -1 = unbekannt.
  static Future<int> freeSpace(String tree) async {
    try {
      return (await _channel.invokeMethod<num>('freeSpace', {'uri': tree}))?.toInt() ?? -1;
    } on Object {
      return -1;
    }
  }

  static Future<List<({String uri, String name, int size, int modified})>> pickPdfs() async {
    final l = await _channel.invokeMethod<List<Object?>>('pickPdfs');
    return [
      for (final m in (l ?? const <Object?>[]).whereType<Map<Object?, Object?>>())
        (uri: m['uri']! as String, name: m['name']! as String, size: (m['size'] as num?)?.toInt() ?? -1, modified: (m['modified'] as num?)?.toInt() ?? 0),
    ];
  }
}

/// PDF direkt aus einer Quelle lesen (auch aus den verschlüsselten Blöcken).
Future<PdfDocument> openPdfSource(AblageSource source, {required String name}) => PdfDocument.openCustom(
  read: (buffer, position, size) async {
    final b = await source.read(position, size);
    buffer.setRange(0, b.length, b);
    return b.length;
  },
  fileSize: source.size,
  sourceName: name,
);

/// Holt in großen Stücken und merkt sich wenige davon: PDF-Lesen fragt sehr oft
/// kleine Bereiche ab, jede Abfrage wäre sonst ein eigener Dateizugriff.
class CachedSource implements AblageSource {
  CachedSource(this.inner);
  final AblageSource inner;
  static const chunk = 1 << 20;
  static const _keep = 8;
  final _cache = <int, Uint8List>{};

  @override
  int get size => inner.size;

  Future<Uint8List> _chunk(int i) async {
    final hit = _cache.remove(i);
    if (hit != null) return _cache[i] = hit;
    final from = i * chunk;
    final b = await inner.read(from, size - from > chunk ? chunk : size - from);
    _cache[i] = b;
    if (_cache.length > _keep) _cache.remove(_cache.keys.first);
    return b;
  }

  @override
  Future<Uint8List> read(int offset, int length) async {
    final end = offset + length > size ? size : offset + length;
    if (end <= offset) return Uint8List(0);
    final out = Uint8List(end - offset);
    for (var at = offset; at < end;) {
      final b = await _chunk(at ~/ chunk);
      final inside = at % chunk;
      final n = b.length - inside < end - at ? b.length - inside : end - at;
      if (n <= 0) throw const AblageException('Die Datei ist kürzer als angegeben.');
      out.setRange(at - offset, at - offset + n, b, inside);
      at += n;
    }
    return out;
  }
}

/// Eingebetteten Text je Seite lesen; Seiten ohne Text werden klein gezeichnet,
/// um leere Seiten zu erkennen.
Future<List<PageText>> extractPdfPages(AblageSource source) async {
  final doc = await openPdfSource(CachedSource(source), name: 'archiv-import-${DateTime.now().microsecondsSinceEpoch}');
  try {
    final out = <PageText>[];
    for (final page in doc.pages) {
      var text = '';
      try {
        text = (await page.loadText())?.fullText.trim() ?? '';
      } on Object {
        // Seite ohne lesbare Textebene
      }
      var blank = false;
      if (!ArchiveText.hasText(text)) {
        const w = 80;
        final h = (w * page.height / page.width).round().clamp(1, 400);
        final img = await page.render(width: w, height: h, fullWidth: w.toDouble(), fullHeight: h.toDouble());
        if (img != null) {
          final px = img.pixels;
          var dark = false;
          for (var i = 0; i + 3 < px.length && !dark; i += 4) {
            dark = px[i] < 235 || px[i + 1] < 235 || px[i + 2] < 235;
          }
          blank = !dark;
          img.dispose();
        }
      }
      out.add(PageText(text, blank: blank));
    }
    return out;
  } finally {
    await doc.dispose();
  }
}
