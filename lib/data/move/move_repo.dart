import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:saber/data/move/move_state.dart';

/// Lokaler Speicher des eigenen Standes (ganz oder gar nicht geschrieben).
/// `load` wirft, wenn etwas vorhanden, aber nicht lesbar ist: dann wird nichts überschrieben.
abstract class MoveStore {
  Future<String?> load();
  Future<void> save(String text);
}

/// Austauschdateien aller Geräte (`/_Bewegung/bewegung.<Gerät>.json`).
abstract class MoveExchange {
  /// Geräte mit Datei; Wert `null` = vorhanden, aber nicht lesbar.
  Future<Map<String, String?>> readAll();
  Future<void> write(String device, String text);
}

/// Stand eines anderen (oder des eigenen) Geräts, wie er in seiner Datei steht.
class MovePeer {
  const MovePeer(this.device, this.at, {this.error});

  final String device;

  /// Wann das Gerät zuletzt veröffentlicht hat (ms), 0 = unbekannt.
  final int at;
  final String? error;
}

/// Die Bewegungsdaten dieses Geräts samt Abgleich. Jedes Gerät schreibt nur seine eigene Datei und liest alle.
class MoveRepo extends ChangeNotifier {
  MoveRepo({required this.store, required this.exchange, required this.device, DateTime Function()? now, this.what = 'Die Bewegungsdaten sind'}) : _now = now ?? DateTime.now;

  /// Satzanfang für die Meldung, wenn der Stand nicht lesbar ist.
  final String what;

  final MoveStore store;
  final MoveExchange exchange;
  final String Function() device;
  final DateTime Function() _now;

  MoveState state = MoveState();
  bool loaded = false;

  /// Meldung in Klartext, wenn etwas nicht geklappt hat (ohne Inhalte).
  String? error;
  List<MovePeer> peers = const [];

  /// Wird nach jeder eigenen Änderung aufgerufen (gebündeltes Veröffentlichen).
  VoidCallback? onLocalChange;

  /// Wird aufgerufen, wenn die eigene Datei neu geschrieben wurde.
  Future<void> Function()? onPublished;

  Future<void>? _chain;

  /// Zugriffe nacheinander. Ist nichts in Arbeit, wird an kein altes (fertiges) Future angehängt.
  Future<T> _locked<T>(Future<T> Function() action) {
    final previous = _chain;
    final next = previous == null ? action() : previous.then((_) => action());
    late final Future<void> tail;
    tail = next.then((_) {}, onError: (_) {}).whenComplete(() {
      if (identical(_chain, tail)) _chain = null;
    });
    _chain = tail;
    return next;
  }

  Future<bool> _load() async {
    if (loaded) return true;
    try {
      final text = await store.load();
      if (text != null) state.merge(MoveState.decode(text).state);
      loaded = true;
      return true;
    } on MoveNewerFormat {
      error = 'Der Stand auf diesem Gerät stammt aus einer neueren Feder-Version. Bitte Feder aktualisieren.';
    } on Object {
      error = '$what gerade nicht lesbar (Feder gesperrt oder Datei beschädigt). Es wird nichts überschrieben.';
    }
    return false;
  }

  Future<void> load() => _locked(() async {
    await _load();
    notifyListeners();
  });

  /// Neue Kennung für Blöcke und Vorhaben.
  static String newId() {
    final r = Random.secure();
    return List.generate(10, (_) => r.nextInt(16).toRadixString(16)).join();
  }

  /// Schreibt mehrere Werte; `null` löscht. Gibt `false` zurück, wenn nicht gespeichert werden konnte.
  Future<bool> setAll(Map<String, Object?> values) => _locked(() async {
    if (!await _load()) {
      notifyListeners();
      return false;
    }
    var changed = false;
    for (final e in values.entries) {
      final v = e.value == null ? null : jsonDecode(jsonEncode(e.value));
      if (state.set(e.key, v, now: _now().millisecondsSinceEpoch, device: device())) changed = true;
    }
    if (!changed) return true;
    return _saveChange();
  });

  Future<bool> set(String key, Object? value) => setAll({key: value});

  /// Alle Bewegungsdaten löschen, auch auf den anderen Geräten (beim nächsten Abgleich).
  Future<bool> wipe() => _locked(() async {
    if (!await _load()) return false;
    state.wipe(now: _now().millisecondsSinceEpoch);
    return _saveChange();
  });

  Future<bool> _saveChange() async {
    try {
      await store.save(state.encode());
      error = null;
    } on Object {
      error = 'Speichern ist fehlgeschlagen.';
      notifyListeners();
      return false;
    }
    notifyListeners();
    onLocalChange?.call();
    return true;
  }

  /// Stände aller Geräte einlesen, zusammenführen und die eigene Datei schreiben, wenn sich etwas geändert hat.
  Future<void> sync() => _locked(() async {
    if (!await _load()) {
      notifyListeners();
      return;
    }
    final me = device();
    try {
      final files = await exchange.readAll();
      final found = <MovePeer>[];
      final problems = <String>[];
      var changed = false;
      var ownWritable = true;
      String? own;
      for (final id in files.keys.toList()..sort()) {
        final text = files[id];
        try {
          if (text == null) throw const FormatException('nicht lesbar');
          final other = MoveState.decode(text);
          if (state.merge(other.state)) changed = true;
          if (id == me) own = text;
          found.add(MovePeer(id, other.at));
        } on MoveNewerFormat {
          found.add(MovePeer(id, 0, error: 'neueres Format'));
          problems.add('Ein Gerät nutzt eine neuere Feder-Version. Bitte Feder hier aktualisieren.');
          if (id == me) ownWritable = false;
        } on Object {
          found.add(MovePeer(id, 0, error: 'nicht lesbar'));
          problems.add('Die Datei eines Geräts ist nicht lesbar. Sie wird beim nächsten Abgleich erneut geholt.');
        }
      }
      if (changed) await store.save(state.encode());
      peers = found;
      // Ohne eigene Daten und ohne „Alles gelöscht“ wird nichts angelegt.
      if (ownWritable && !state.isEmpty && !_sameContent(own, me)) {
        final at = _now().millisecondsSinceEpoch;
        await exchange.write(me, state.encode(device: me, at: at));
        peers = [for (final p in found) if (p.device != me) p, MovePeer(me, at)];
        await onPublished?.call();
      }
      error = problems.isEmpty ? null : problems.first;
    } on Object {
      error = 'Abgleich fehlgeschlagen. Feder versucht es erneut.';
    }
    notifyListeners();
  });

  bool _sameContent(String? text, String me) {
    if (text == null) return false;
    try {
      return MoveState.decode(text).state.encode() == MoveState.decode(state.encode(device: me)).state.encode();
    } on Object {
      return false;
    }
  }
}
