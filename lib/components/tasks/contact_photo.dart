import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/tasks/contact_photo_crop.dart';
import 'package:saber/data/photo_sources.dart';

/// Macht aus einem beliebigen Bild ein quadratisches Kontaktfoto (Mitte ausgeschnitten,
/// [size] Pixel, JPEG). `null`, wenn das Bild nicht lesbar ist.
Future<Uint8List?> prepareContactPhoto(Uint8List bytes, {int size = 400}) => compute(_prepare, <Object>[bytes, size]);

Uint8List? _prepare(List<Object> args) {
  final bytes = args[0] as Uint8List;
  final size = args[1] as int;
  img.Image? im;
  try {
    im = img.decodeImage(bytes);
  } on Object {
    return null; // kaputte oder unbekannte Bilddaten: die Bibliothek wirft statt null zu liefern
  }
  if (im == null) return null;
  im = img.bakeOrientation(im);
  final side = im.width < im.height ? im.width : im.height;
  im = img.copyCrop(im, x: (im.width - side) ~/ 2, y: (im.height - side) ~/ 2, width: side, height: side);
  if (side > size) im = img.copyResize(im, width: size, height: size);
  // Transparenz würde im JPEG schwarz: auf Weiß setzen.
  if (im.numChannels == 4 || im.hasPalette) {
    final bg = img.Image(width: im.width, height: im.height, numChannels: 3)..clear(img.ColorRgb8(255, 255, 255));
    img.compositeImage(bg, im);
    im = bg;
  }
  return Uint8List.fromList(img.encodeJpg(im, quality: 85));
}

/// Fragt nach der Bildquelle (Galerie, Kamera, Dateien …) und liefert das fertige Kontaktfoto.
/// `null` bei Abbruch oder wenn das Bild nicht lesbar ist (dann mit Hinweis).
Future<Uint8List?> pickContactPhoto(BuildContext context) async => (await pickContactPhotoWithSource(context))?.photo;

/// Wie [pickContactPhoto], liefert aber zusätzlich das Original, damit das Foto später
/// ohne Qualitätsverlust neu eingepasst werden kann. Nach der Auswahl öffnet sich der Einpass-Dialog.
Future<({Uint8List photo, Uint8List original})?> pickContactPhotoWithSource(BuildContext context) async {
  final source = await showModalBottomSheet<PhotoSource>(useRootNavigator: false, 
    context: context,
    builder: (ctx) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const ListTile(title: Text('Foto wählen aus …')),
          for (final s in PhotoSource.values)
            ListTile(
              key: Key('contact-photo-${s.id}'),
              leading: Icon(switch (s) {
                PhotoSource.gallery => Icons.photo_library,
                PhotoSource.camera => Icons.photo_camera,
                PhotoSource.googlePhotos => Icons.cloud,
                PhotoSource.ente => Icons.lock,
                PhotoSource.files => Icons.folder_open,
              }),
              title: Text(s.label),
              onTap: () => Navigator.of(ctx).pop(s),
            ),
        ],
      ),
    ),
  );
  if (source == null) return null;
  final messenger = ScaffoldMessenger.maybeOf(context);
  Uint8List? raw;
  try {
    if (source == PhotoSource.files) {
      final file = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: ['jpg', 'jpeg', 'png', 'gif', 'bmp', 'webp']);
      if (file == null) return null;
      raw = await file.readAsBytes();
    } else {
      final picked = await PhotoSources.pick(source, maxSize: 1200);
      if (picked.isEmpty) return null;
      raw = picked.first.bytes;
    }
  } on PhotoSourceUnavailable {
    messenger?.showSnackBar(SnackBar(content: Text('${source.label} ist nicht installiert oder bietet keine Bildauswahl. Nimm „Galerie (System)“ oder „Dateien durchsuchen“.')));
    return null;
  }
  if (!context.mounted) return null;
  final out = await showContactPhotoCrop(context, raw);
  if (out == null) {
    // Abbruch im Dialog oder nicht lesbar: nur im zweiten Fall melden.
    if (await prepareContactPhoto(raw) == null) messenger?.showSnackBar(const SnackBar(content: Text('Das Bild konnte nicht gelesen werden.')));
    return null;
  }
  return (photo: out, original: raw);
}
