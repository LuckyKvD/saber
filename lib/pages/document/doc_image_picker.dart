import 'dart:math' as math;
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/doc_images.dart';
import 'package:saber/data/documents.dart';
import 'package:saber/data/photo_sources.dart';

/// Neue eindeutige Bild-ID.
String newDocImageId() => 'i${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}';

/// Fragt nach der Bildquelle (Galerie, Kamera, Dateien …), verkleinert das Bild
/// und liefert es als [DocImage] (zunächst „im Text“). Gibt null zurück, wenn
/// abgebrochen wurde oder das Bild nicht lesbar ist.
Future<DocImage?> pickDocImage(BuildContext context, {required double maxWidthPt}) async {
  final source = await showModalBottomSheet<PhotoSource>(useRootNavigator: false, 
    context: context,
    builder: (context) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const ListTile(title: Text('Bild einfügen aus …')),
          for (final s in PhotoSource.values)
            ListTile(
              leading: Icon(switch (s) {
                PhotoSource.gallery => Icons.photo_library,
                PhotoSource.camera => Icons.photo_camera,
                PhotoSource.googlePhotos => Icons.cloud,
                PhotoSource.ente => Icons.lock,
                PhotoSource.files => Icons.folder_open,
              }),
              title: Text(s.label),
              onTap: () => Navigator.of(context).pop(s),
            ),
        ],
      ),
    ),
  );
  if (source == null) return null;

  Uint8List? bytes;
  try {
    if (source == PhotoSource.files) {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['jpg', 'jpeg', 'png', 'gif', 'bmp', 'webp'],
      );
      if (file == null) return null;
      bytes = await file.readAsBytes();
    } else {
      final picked = await PhotoSources.pick(source, maxSize: 2000);
      if (picked.isEmpty) return null;
      bytes = picked.first.bytes;
    }
  } on PhotoSourceUnavailable {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${source.label} ist nicht installiert oder bietet keine Bildauswahl '
            'für andere Apps an. Nimm "Galerie (System)" oder "Dateien durchsuchen".',
          ),
        ),
      );
    }
    return null;
  }

  final prepared = await prepareDocImage(bytes);
  if (prepared == null) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Das Bild konnte nicht gelesen werden.')),
      );
    }
    return null;
  }
  const maxDefault = 9 * 28.3465;
  final w = math.min(maxWidthPt, maxDefault);
  return DocImage(
    data: prepared.data,
    ext: prepared.ext,
    wPt: w,
    hPt: w * prepared.height / prepared.width,
  );
}
