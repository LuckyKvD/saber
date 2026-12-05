import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meta/meta.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:saber/components/canvas/_asset_cache.dart';
import 'package:saber/components/canvas/canvas_image.dart';
import 'package:saber/components/canvas/image/image_clip.dart';
import 'package:saber/components/canvas/invert_widget.dart';
import 'package:saber/data/file_manager/decrypted_file_image.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/pages/editor/editor.dart';

part 'pdf_editor_image.dart';
part 'png_editor_image.dart';
part 'svg_editor_image.dart';

/// The data for an image in the editor.
/// This is listenable for changes to the image's position ([dstRect]).
sealed class EditorImage extends ChangeNotifier {
  /// id for this image, unique within a note
  int id;

  /// The image's file extension, e.g. [".jpg"].
  /// This is used when "downloading" the image to the user's photo gallery.
  final String extension;

  final AssetCache assetCache;

  var _isThumbnail = false;
  bool get isThumbnail => _isThumbnail;
  @mustCallSuper
  set isThumbnail(bool isThumbnail) {
    _isThumbnail = isThumbnail;
  }

  int pageIndex;

  /// Schnittebenen (Lasso-Ausschnitt); leer = ganzes Foto sichtbar.
  List<ImageClip> clip = const [];
  final clipCache = ImageClipCache();

  /// Sichtbarer Ausschnitt als Anteil des ganzen Fotos (0..1). [dstRect] ist
  /// der Rahmen dieses Ausschnitts; so passt sich der Rahmen dem Zuschnitt an.
  Rect crop = const Rect.fromLTWH(0, 0, 1, 1);
  bool get isCropped =>
      crop.left != 0 || crop.top != 0 || crop.width != 1 || crop.height != 1;

  /// Drehung des Fotos um seine Mitte (Bogenmaß).
  double angle = 0;

  /// Wunschmitte für ein neu eingefügtes Bild (Seitenkoordinaten).
  Offset? centerHint;

  /// Vom Editor gesetzt: Bild wurde losgelassen, ggf. auf eine andere Seite.
  /// Gibt true zurück, wenn der Editor die Bewegung selbst verbucht hat.
  static bool Function(EditorImage image, Rect startRect)? dropHandler;

  /// Vom Editor gesetzt: Ziel für dieses Bild per Antippen wählen.
  static void Function(EditorImage image)? targetHandler;

  /// Feder-Tagebuch: Das Bild gehört zur Fotoleiste am unteren Seitenrand
  /// (wird gespeichert, ordnet sich selbst neu an).
  bool inStrip = false;

  /// Nur für die erste Platzierung: Platz (ab 0) in der Leiste.
  int? rowSlot;

  static const rowColumns = 5;
  static const rowMargin = 24.0;
  static const rowGap = 8.0;
  static const rowHeightFactor = 1.3;

  static double rowSlotWidth(Size ps) =>
      (ps.width - 2 * rowMargin - rowGap * (rowColumns - 1)) / rowColumns;

  /// Rechteck für Platz [slot] einer Bildgröße [size] (Seitenverhältnis).
  static Rect stripRect(int slot, Size ps, Size size) {
    final slotW = rowSlotWidth(ps);
    final maxH = slotW * rowHeightFactor;
    final ratio = size.width / size.height;
    final w = min(slotW, maxH * ratio).toDouble();
    final h = w / ratio;
    final col = slot % rowColumns;
    final row = slot ~/ rowColumns;
    final left = rowMargin + col * (slotW + rowGap) + (slotW - w) / 2;
    final bottom = ps.height - rowMargin - row * (maxH + rowGap);
    return Rect.fromLTWH(left, bottom - h, w, h);
  }

  /// Ordnet alle Leistenbilder der Seite lückenlos neu an.
  static void layoutStrip(Iterable<EditorImage> pageImages, Size ps) {
    if (!ps.isFinite) return;
    final strip = pageImages.where((i) => i.inStrip).toList()
      ..sort((a, b) => a.id.compareTo(b.id));
    for (var i = 0; i < strip.length; i++) {
      final image = strip[i];
      final r = image.dstRect;
      if (r.width <= 0 || r.height <= 0) continue;
      image.dstRect = stripRect(i, ps, r.size);
    }
  }

  /// Verschiebt ein Leistenbild von [oldIndex] nach [newIndex] (beide in der Reihenfolge
  /// nach `id`). Die vorhandenen IDs werden in der neuen Reihenfolge neu verteilt, so
  /// dass sie eindeutig bleiben und die Reihenfolge gespeichert wird.
  static void reorderStrip(Iterable<EditorImage> all, int oldIndex, int newIndex) {
    final strip = all.where((i) => i.inStrip).toList()..sort((a, b) => a.id.compareTo(b.id));
    if (oldIndex < 0 || oldIndex >= strip.length || newIndex < 0 || newIndex >= strip.length) return;
    final ids = [for (final im in strip) im.id];
    strip.insert(newIndex, strip.removeAt(oldIndex));
    for (var i = 0; i < strip.length; i++) {
      strip[i].id = ids[i];
    }
  }

  /// Rechteck für die erste Platzierung: um [centerHint] herum, sonst oben links.
  Rect placeRect(Size size) {
    final slot = rowSlot;
    final psRow = pageSize;
    if (slot != null && psRow != null && psRow.isFinite) {
      return stripRect(slot, psRow, size);
    }
    final hint = centerHint;
    if (hint == null) return dstRect.topLeft & size;
    var left = hint.dx - size.width / 2;
    var top = hint.dy - size.height / 2;
    final ps = pageSize;
    if (ps != null && ps.isFinite) {
      left = left.clamp(0, max(0, ps.width - size.width)).toDouble();
      top = top.clamp(0, max(0, ps.height - size.height)).toDouble();
    }
    return Rect.fromLTWH(left, top, size.width, size.height);
  }

  void Function(EditorImage, Rect)? onMoveImage;
  void Function(EditorImage)? onDeleteImage;
  void Function()? onMiscChange;
  final VoidCallback? onLoad;

  Rect srcRect = .zero;

  late var _dstRect = Rect.fromLTWH(
    0,
    0,
    CanvasImage.minImageSize,
    CanvasImage.minImageSize,
  );
  Rect get dstRect => _dstRect;
  set dstRect(Rect dstRect) {
    _dstRect = dstRect;
    if (_dstRect.width < CanvasImage.minImageSize ||
        _dstRect.height < CanvasImage.minImageSize) {
      final scale = max(
        CanvasImage.minImageSize / _dstRect.width,
        CanvasImage.minImageSize / _dstRect.height,
      );
      _dstRect = .fromLTWH(
        _dstRect.left,
        _dstRect.top,
        _dstRect.width * scale,
        _dstRect.height * scale,
      );
    }
    notifyListeners();
  }

  /// Defines the aspect ratio of the image.
  Size naturalSize;

  /// The size of the page this image is on,
  /// used to make sure the image isn't too big.
  Size? pageSize;

  /// If the image is new, it will be [active] (draggable) when loaded
  var newImage = false;

  /// Feder: Bild nochmals aktivieren (z. B. Text-Stempel nach dem Dialog).
  bool reactivate = false;

  /// Feder: Text-Stempel. Bleibt aktiv (verschiebbar, auch mit dem Finger),
  /// bis man woanders hintippt. Wird nicht gespeichert.
  bool stamp = false;

  /// Whether this image is inverted if Prefs.editorAutoInvert.value
  bool invertible;

  /// The BoxFit used if this is a page's background image
  BoxFit backgroundFit;

  @protected
  new({
    required this.id,
    required this.assetCache,
    required this.extension,
    required this.pageIndex,
    required this.pageSize,
    this.naturalSize = .zero,
    this.invertible = true,
    this.backgroundFit = .contain,
    required this.onMoveImage,
    required this.onDeleteImage,
    required this.onMiscChange,
    this.onLoad,
    this.newImage = true,
    this._dstRect = .zero,
    this.srcRect = .zero,
    this._isThumbnail = false,
  }) : assert(extension.startsWith('.'));

  factory fromJson(
    Map<String, dynamic> json, {
    required List<Uint8List>? inlineAssets,
    bool isThumbnail = false,
    required String sbnPath,
    required AssetCache assetCache,
  }) {
    final image = _fromJsonInner(
      json,
      inlineAssets: inlineAssets,
      isThumbnail: isThumbnail,
      sbnPath: sbnPath,
      assetCache: assetCache,
    );
    image.clip = ImageClip.listFromJson(json['cl']);
    final cr = json['cr'];
    if (cr is List && cr.length == 4) {
      image.crop = Rect.fromLTWH(
        (cr[0] as num).toDouble(),
        (cr[1] as num).toDouble(),
        (cr[2] as num).toDouble(),
        (cr[3] as num).toDouble(),
      );
    }
    image.angle = (json['r'] as num?)?.toDouble() ?? 0;
    image.inStrip = json['sr'] == 1;
    return image;
  }

  static EditorImage _fromJsonInner(
    Map<String, dynamic> json, {
    required List<Uint8List>? inlineAssets,
    bool isThumbnail = false,
    required String sbnPath,
    required AssetCache assetCache,
  }) {
    final extension = json['e'] as String?;
    if (extension == '.svg') {
      return SvgEditorImage.fromJson(
        json,
        inlineAssets: inlineAssets,
        isThumbnail: isThumbnail,
        sbnPath: sbnPath,
        assetCache: assetCache,
      );
    } else if (extension == '.pdf') {
      return PdfEditorImage.fromJson(
        json,
        inlineAssets: inlineAssets,
        isThumbnail: isThumbnail,
        sbnPath: sbnPath,
        assetCache: assetCache,
      );
    } else {
      return PngEditorImage.fromJson(
        json,
        inlineAssets: inlineAssets,
        isThumbnail: isThumbnail,
        sbnPath: sbnPath,
        assetCache: assetCache,
      );
    }
  }

  @mustBeOverridden
  @mustCallSuper
  Map<String, dynamic> toJson(OrderedAssetCache assets) => {
    'id': id,
    'e': extension,
    'i': pageIndex,
    if (inStrip) 'sr': 1,
    'v': invertible,
    'f': backgroundFit.index,
    'x': dstRect.left,
    'y': dstRect.top,
    'w': dstRect.width,
    'h': dstRect.height,
    if (clip.isNotEmpty) 'cl': [for (final c in clip) c.toJson()],
    if (isCropped) 'cr': [crop.left, crop.top, crop.width, crop.height],
    if (angle != 0) 'r': angle,
    if (srcRect.left != 0) 'sx': srcRect.left,
    if (srcRect.top != 0) 'sy': srcRect.top,
    if (srcRect.width != 0) 'sw': srcRect.width,
    if (srcRect.height != 0) 'sh': srcRect.height,
    if (naturalSize.width != 0) 'nw': naturalSize.width,
    if (naturalSize.height != 0) 'nh': naturalSize.height,
  };

  /// Images are loaded out after 5 seconds of not being visible.
  ///
  /// Set this to true to load out immediately.
  ///
  /// This is useful for tests that can't have pending timers.
  @visibleForTesting
  static var shouldLoadOutImmediately = false;

  Completer? _firstLoadCompleter;
  Completer<bool>? _shouldLoadOut;
  var _loadedIn = false;
  bool get loadedIn => _loadedIn;

  Future<void> firstLoad();

  /// Called when the image becomes visible,
  /// and often involves loading the image from disk.
  ///
  /// The [firstLoad] method is called the first time this is called.
  /// Subsequent calls will wait for the first load to complete.
  ///
  /// See also:
  /// * [loadOut], which unloads the image from memory
  /// * [precache], which adds the image to Flutter's image cache
  /// * [loadedIn], which is true after [loadIn] and false after [loadOut]
  @mustBeOverridden
  @mustCallSuper
  Future<void> loadIn() async {
    if (_shouldLoadOut?.isCompleted == false) _shouldLoadOut?.complete(false);

    if (_firstLoadCompleter == null) {
      _firstLoadCompleter = Completer();
      firstLoad().then(
        _firstLoadCompleter!.complete,
        onError: _firstLoadCompleter!.completeError,
      );
    } else if (!_firstLoadCompleter!.isCompleted) {
      await _firstLoadCompleter!.future;
    }

    _loadedIn = true;
  }

  /// Free up resources when the image is no longer visible.
  ///
  /// See also:
  /// * [loadIn], which will be called again when the image is visible again.
  /// * [loadedIn], which is true after [loadIn] and false after [loadOut]
  @mustBeOverridden
  @mustCallSuper
  Future<bool> loadOut() async {
    if (_shouldLoadOut == null) {
      _shouldLoadOut = Completer();
      if (shouldLoadOutImmediately) {
        _shouldLoadOut!.complete(true);
      } else {
        Future.delayed(const Duration(seconds: 5)).then((_) {
          // load out if [loadIn] isn't called again in 5 seconds
          if (_shouldLoadOut == null) return;
          if (_shouldLoadOut!.isCompleted) return;
          _shouldLoadOut!.complete(true);
        });
      }
    }

    final shouldLoadOut = await _shouldLoadOut!.future;
    _shouldLoadOut = null;
    if (shouldLoadOut) {
      _loadedIn = false;
    }
    return shouldLoadOut;
  }

  /// Adds the image to Flutter's image cache.
  Future<void> precache(BuildContext context);

  Widget buildImageWidget({
    required BuildContext context,
    required BoxFit? overrideBoxFit,
    required bool isBackground,
    required bool invert,
  });

  EditorImage copy();

  /// Wie [copy], aber mit Schnittebenen.
  EditorImage clone() => copy()
    ..clip = List.of(clip)
    ..crop = crop
    ..angle = angle;

  /// Resizes [before] to fit inside [max] while maintaining aspect ratio.
  ///
  /// The image is allowed to be 1px over [max] for rounding tolerance.
  @visibleForTesting
  static Size resize(Size before, Size max) {
    double width = before.width,
        height = before.height,
        aspectRatio = width / height;

    if (width > max.width + 1) {
      width = max.width;
      height = width / aspectRatio;
    }
    if (height > max.height + 1) {
      height = max.height;
      width = height * aspectRatio;
    }

    return Size(width, height);
  }
}
