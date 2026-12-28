/// Zählerfotos: verkleinert, ohne Aufnahmedaten, als eigene verschlüsselte Dateien neben dem Stand.
library;

import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/move/move_repo.dart';
import 'package:saber/data/nextcloud/saber_syncer.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/usage/usage_data.dart';
import 'package:saber/data/usage/usage_service.dart';

/// Gerade gedreht, höchstens [edge] Pixel lang, ohne EXIF (Standort, Zeit, Gerät), Ziel unter 500 KB.
/// `null`, wenn die Datei kein lesbares Bild ist.
Uint8List? preparePhoto(Uint8List bytes, {int edge = 2000, int limit = 500 * 1024}) {
  img.Image? image;
  try {
    image = img.decodeImage(bytes);
  } on Object {
    return null;
  }
  if (image == null) return null;
  image = img.bakeOrientation(image);
  img.Image fit(img.Image i, int e) => max(i.width, i.height) <= e
      ? i
      : img.copyResize(i, width: i.width >= i.height ? e : null, height: i.width >= i.height ? null : e, interpolation: img.Interpolation.average);
  var size = edge;
  var scaled = fit(image, size);
  while (true) {
    for (final quality in const [85, 75, 65]) {
      scaled.exif = img.ExifData();
      scaled.iccProfile = null;
      scaled.textData = null;
      final out = img.encodeJpg(scaled, quality: quality);
      if (out.length <= limit || (size <= 1200 && quality == 65)) return out;
    }
    size = (size * 0.85).round();
    scaled = fit(image, size);
  }
}

abstract class UsagePhotos {
  static String pathFor(String name) => '/${FileUsageExchange.dirName}/$name.fatt';

  /// Verarbeitet und speichert; liefert den Namen oder `null` bei unlesbarem Bild.
  static Future<String?> add(Uint8List raw) async {
    final bytes = await compute(preparePhoto, raw);
    if (bytes == null) return null;
    final name = 'foto-${MoveRepo.newId()}';
    await FileManager.writeFile(pathFor(name), bytes, awaitWrite: true);
    return name;
  }

  /// Übernimmt eine Zwischendatei der Kamera und löscht sie in jedem Fall.
  static Future<String?> addFile(String path) async {
    final file = File(path);
    try {
      return await add(await file.readAsBytes());
    } finally {
      try {
        await file.delete();
      } on FileSystemException {
        // schon weg
      }
    }
  }

  /// `null`, wenn das Foto (noch) nicht auf diesem Gerät ist.
  static Future<Uint8List?> load(String name) async {
    try {
      final path = pathFor(name);
      if (!FileManager.getFile(path).existsSync() && stows.loggedIn) await SaberSyncInterface.pullFile(path);
      return await FileManager.readFile(path);
    } on Object {
      return null;
    }
  }

  static Future<void> delete(String name) async {
    final path = pathFor(name);
    if (FileManager.getFile(path).existsSync()) await FileManager.deleteFile(path);
  }

  /// Vorgemerkte Fotos endgültig löschen (Vormerkung `trash/<Name>` = Zeitpunkt in ms). Gelöscht wird nur,
  /// was älter als [after] ist und von keiner Ablesung mehr verwendet wird.
  static Future<void> sweep(MoveRepo repo, {Duration after = const Duration(minutes: 1), DateTime? now}) async {
    final used = {for (final r in repo.state.readings) ...r.photos};
    final limit = (now ?? DateTime.now()).subtract(after).millisecondsSinceEpoch;
    final done = <String, Object?>{};
    for (final e in repo.state.withPrefix('trash/').entries) {
      if (used.contains(e.key)) {
        done['trash/${e.key}'] = null;
      } else if (e.value is num && (e.value as num) <= limit) {
        await delete(e.key);
        done['trash/${e.key}'] = null;
      }
    }
    if (done.isNotEmpty) await repo.setAll(done);
  }
}
