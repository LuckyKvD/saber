/// Eingetippte, noch nicht gespeicherte Werte. Sie bleiben (nur auf diesem Gerät) erhalten,
/// auch wenn Android Feder währenddessen beendet.
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:saber/data/move/move_repo.dart';
import 'package:saber/data/move/move_service.dart';

abstract class UsageDrafts {
  static MoveStore? _store;
  static MoveStore get store => _store ??= FileMoveStore(name: 'usage_draft.fdl');

  /// Nur für Tests.
  @visibleForTesting
  static set store(MoveStore s) => _store = s;

  static Map<String, dynamic>? _all;
  static Future<void>? _writing;

  static Future<Map<String, dynamic>> _load() async {
    if (_all != null) return _all!;
    try {
      final text = await store.load();
      final j = text == null ? null : jsonDecode(text);
      return _all = j is Map ? {for (final e in j.entries) '${e.key}': e.value} : <String, dynamic>{};
    } on Object {
      return _all = <String, dynamic>{};
    }
  }

  static Future<Map<String, dynamic>> read(String key) async {
    final v = (await _load())[key];
    return v is Map ? {for (final e in v.entries) '${e.key}': e.value} : <String, dynamic>{};
  }

  /// `null` oder leer entfernt den Entwurf.
  static Future<void> write(String key, Map<String, Object?>? value) async {
    final all = await _load();
    if (value == null || value.isEmpty) {
      all.remove(key);
    } else {
      all[key] = value;
    }
    final previous = _writing;
    return _writing = () async {
      await previous;
      try {
        await store.save(jsonEncode(all));
      } on Object {
        // Entwurf ist nur eine Hilfe: ohne weiter.
      }
    }();
  }
}
