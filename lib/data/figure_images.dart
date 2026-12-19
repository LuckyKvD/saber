import 'dart:async';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:saber/data/card_images.dart';
import 'package:saber/data/file_manager/file_manager.dart';

/// Ergebnis des Einlesens eines Figurensatzes.
typedef FigureImport = ({int ludo, int schach, int dame, int backgammon, int skipped});

/// Bildfiguren für Ludo, Schach, Dame und Backgammon: Einzelbilder aus einem ZIP, abgelegt in `/_Figuren` (Nextcloud-Abgleich wie bei den Karten).
///
/// Namen: `sperr_stein` (Sperrstein), `ludo_<rot|gelb|gruen|blau>_<1-4>`, `schach_<w|s>_<k|d|t|l|s|b>`, `dame_<w|s>_<1|2|3|dame>`, `bg_<w|s>_<1-6>`.
class FigureImages extends ChangeNotifier {
  FigureImages({CardStore store = const FileManagerCardStore(folder)}) : _store = store;

  static final instance = FigureImages();

  static const folder = '/_Figuren';
  static const _suffix = '.img';

  static const ludoColors = ['rot', 'gelb', 'gruen', 'blau'];
  static const chessTypes = ['k', 'd', 't', 'l', 's', 'b'];

  static final _name = RegExp(r'^(?:ludo_(?:rot|gelb|gruen|blau)_[1-4]|schach_[ws]_[kdtlsb]|dame_[ws]_(?:[123]|dame)|bg_[ws]_[1-6]|hand_(?:oben|rechts|links|unten)|brett_(?:ludo|backgammon|schach|dame|sperrstein)|sperr_stein)$');

  /// Anzahl der Figuren je Spiel, wenn der Satz vollständig ist.
  static const ludoCount = 16;
  static const schachCount = 12;
  static const dameCount = 8;
  static const bgCount = 12;

  CardStore _store;
  var _loaded = false;
  var _version = 0;
  StreamSubscription<FileOperation>? _sub;
  final Set<String> _files = {};
  final Map<String, Uint8List> _bytes = {};
  final Set<String> _fetching = {};

  int get version => _version;

  @visibleForTesting
  void useStore(CardStore s) {
    _store = s;
    _loaded = false;
    _files.clear();
    _bytes.clear();
  }

  /// Ludo-Figur: Sitz 0 Rot, 1 Blau, 2 Gelb, 3 Grün; [piece] 0 bis 3.
  static String ludoName(int seat, int piece) {
    const byseat = ['rot', 'blau', 'gelb', 'gruen'];
    return 'ludo_${byseat[seat.clamp(0, 3).toInt()]}_${piece.clamp(0, 3).toInt() + 1}';
  }

  /// Schachfigur: [type] 1 Bauer, 2 Springer, 3 Läufer, 4 Turm, 5 Dame, 6 König.
  static String chessName(bool white, int type) {
    const l = [' ', 'b', 's', 'l', 't', 'd', 'k'];
    return 'schach_${white ? 'w' : 's'}_${l[type.clamp(1, 6).toInt()]}';
  }

  /// Backgammon-Figur: [kind] 1 bis 6 (Weiß: Dauerläufer, Einzelgänger, Bar, Turm, Pasch-Jubler, Heimkehrer;
  /// Schwarz: Rausschmeißer, Türsteher, Bar, Würfel-Flüsterer, Panik-Flüchter, Abtrager).
  static String bgName(bool white, int kind) => 'bg_${white ? 'w' : 's'}_${kind.clamp(1, 6).toInt()}';

  /// Damestein: [variant] 0 bis 2 für Männer; [king] = gekrönt.
  static String dameName(bool white, {bool king = false, int variant = 0}) => 'dame_${white ? 'w' : 's'}_${king ? 'dame' : '${variant.abs() % 3 + 1}'}';

  Future<void> load({bool force = false}) async {
    if (_loaded && !force) return;
    _loaded = true;
    await _scan();
    if (_store is FileManagerCardStore) {
      _sub ??= FileManager.fileWriteStream.stream.listen((op) {
        if (op.filePath.startsWith('$folder/')) unawaited(_scan());
      });
    }
  }

  Future<void> _scan() async {
    try {
      final names = await _store.list();
      _files
        ..clear()
        ..addAll([for (final f in names) if (f.endsWith(_suffix) && _name.hasMatch(f.substring(0, f.length - _suffix.length))) f.substring(0, f.length - _suffix.length)]);
      _bytes.removeWhere((k, _) => !_files.contains(k));
      _bump();
    } catch (_) {
      // Ordner noch nicht da: kein Satz.
    }
  }

  void _bump() {
    _version++;
    notifyListeners();
  }

  int _count(String prefix) => _files.where((n) => n.startsWith(prefix)).length;

  int get ludo => _count('ludo_');
  int get schach => _count('schach_');
  int get dame => _count('dame_');
  int get backgammon => _count('bg_');
  int get hands => _count('hand_');
  int get boards => _count('brett_');
  int get sperr => _count('sperr_');

  /// Liegt dieses Bild (z. B. `brett_ludo`) vor?
  bool hasFile(String name) => _files.contains(name);

  bool get hasLudo => ludo >= ludoCount;
  bool get hasSchach => schach >= schachCount;
  bool get hasDame => dame >= dameCount;
  bool get hasBg => backgammon >= bgCount;
  bool get hasHands => hands >= 4;

  /// Mindestens ein Spiel hat einen vollständigen Satz.
  bool get any => hasLudo || hasSchach || hasDame || hasBg;

  ImageProvider? get(String name, {int? width}) {
    if (!_loaded) unawaited(load());
    if (!_files.contains(name)) return null;
    final b = _bytes[name];
    if (b == null) {
      unawaited(_fetch(name));
      return null;
    }
    final p = MemoryImage(b);
    return width == null ? p : ResizeImage(p, width: width);
  }

  Future<void> _fetch(String name) async {
    if (!_fetching.add(name)) return;
    try {
      final b = await _store.read('$name$_suffix');
      if (b != null && b.isNotEmpty) {
        _bytes[name] = b;
        _bump();
      }
    } finally {
      _fetching.remove(name);
    }
  }

  /// Dateiname im ZIP → Figurenname oder null.
  static String? nameFromEntry(String path) {
    final file = path.split('/').last.split(r'\').last.toLowerCase();
    final m = RegExp(r'^([a-z0-9_]+)\.(webp|png|jpg|jpeg)$').firstMatch(file);
    if (m == null) return null;
    return _name.hasMatch(m.group(1)!) ? m.group(1) : null;
  }

  /// Liest einen ZIP-Satz ein und ersetzt den bisherigen. Mindestens ein Spiel muss vollständig sein.
  Future<FigureImport> importZip(Uint8List zipBytes) async {
    final Archive zip;
    try {
      zip = ZipDecoder().decodeBytes(zipBytes);
    } catch (_) {
      throw const FormatException('Das ist keine ZIP-Datei.');
    }
    final found = <String, Uint8List>{};
    var skipped = 0;
    for (final e in zip.files) {
      if (!e.isFile) continue;
      final n = nameFromEntry(e.name);
      final c = e.content;
      final data = c is List<int> ? Uint8List.fromList(c) : null;
      if (n == null || data == null || data.isEmpty || data.length > 2 * 1024 * 1024) {
        skipped++;
        continue;
      }
      found[n] = data;
    }
    int cnt(String p) => found.keys.where((n) => n.startsWith(p)).length;
    final l = cnt('ludo_'), s = cnt('schach_'), d = cnt('dame_'), g = cnt('bg_'), h = cnt('hand_'), bo = cnt('brett_'), sp = cnt('sperr_');
    if (l < ludoCount && s < schachCount && d < dameCount && g < bgCount && h < 4 && bo < 1 && sp < 1) {
      throw FormatException('Im ZIP ist kein vollständiger Satz: Ludo $l von $ludoCount, Schach $s von $schachCount, Dame $d von $dameCount, Backgammon $g von $bgCount, Hände $h von 4, Bretter $bo von 5. Erwartet werden Dateien wie ludo_rot_1.webp, schach_w_k.webp, dame_s_dame.webp oder bg_w_1.webp.');
    }
    await load();
    // Mehrere ZIPs nacheinander ergänzen sich: nur vollständige Gruppen aus diesem ZIP ersetzen die gleichnamigen Bilder, alles andere bleibt.
    final ok = {'ludo_': l >= ludoCount, 'schach_': s >= schachCount, 'dame_': d >= dameCount, 'bg_': g >= bgCount, 'hand_': h >= 4, 'brett_': bo >= 1, 'sperr_': sp >= 1};
    for (final e in found.entries) {
      if (ok.entries.any((g) => g.value && e.key.startsWith(g.key))) {
        await _store.write('${e.key}$_suffix', e.value);
        _bytes[e.key] = e.value;
        _files.add(e.key);
      }
    }
    _bump();
    return (ludo: l, schach: s, dame: d, backgammon: g, skipped: skipped);
  }

  Future<void> removeAll() async {
    await _store.deleteAll();
    _files.clear();
    _bytes.clear();
    _bump();
  }
}
