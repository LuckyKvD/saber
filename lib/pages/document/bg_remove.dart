import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:saber/data/doc_images.dart';
import 'package:saber/data/documents.dart';

/// Dialog „Hintergrund entfernen“ mit Vorschau. Ersetzt bei OK die Bilddaten
/// von [meta] (als PNG mit Transparenz) und gibt true zurück.
Future<bool> showBackgroundRemoval(BuildContext context, DocImage meta) async {
  final result = await showDialog<PreparedImage>(useRootNavigator: false, 
    context: context,
    builder: (c) => _BgDialog(meta: meta),
  );
  if (result == null) return false;
  meta.data = result.data;
  meta.ext = result.ext;
  return true;
}

class _BgDialog extends StatefulWidget {
  const new({required this.meta});
  final DocImage meta;

  @override
  State<_BgDialog> createState() => _BgDialogState();
}

class _BgDialogState extends State<_BgDialog> {
  var tolerance = 28.0;
  var everywhere = false;
  var busy = false;
  Uint8List? preview;
  var _gen = 0;

  @override
  void initState() {
    super.initState();
    _preview();
  }

  Future<void> _preview() async {
    final gen = ++_gen;
    final r = await removeImageBackground(
      widget.meta.data,
      tolerance: tolerance.round(),
      everywhere: everywhere,
      maxSide: 480,
    );
    if (!mounted || gen != _gen) return;
    setState(() => preview = r?.data);
  }

  Future<void> _apply() async {
    setState(() => busy = true);
    final r = await removeImageBackground(
      widget.meta.data,
      tolerance: tolerance.round(),
      everywhere: everywhere,
    );
    if (!mounted) return;
    Navigator.of(context).pop(r);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Hintergrund entfernen'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              height: 220,
              width: double.infinity,
              color: const Color(0xFF8FD3A8),
              child: preview == null
                  ? const Center(child: CircularProgressIndicator())
                  : Image.memory(preview!, fit: BoxFit.contain),
            ),
            const SizedBox(height: 8),
            const Text('Die Hintergrundfarben werden aus den Bildecken erkannt (einfarbig oder Schachbrett).'),
            const SizedBox(height: 8),
            Text('Toleranz: ${tolerance.round()}'),
            Slider(
              value: tolerance,
              min: 4,
              max: 90,
              onChanged: (v) => setState(() => tolerance = v),
              onChangeEnd: (_) => _preview(),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Auch Flächen im Inneren'),
              subtitle: const Text('Entfernt die Farben im ganzen Bild, nicht nur vom Rand aus'),
              value: everywhere,
              onChanged: (v) {
                setState(() => everywhere = v);
                _preview();
              },
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: busy ? null : () => Navigator.of(context).pop(), child: const Text('Abbrechen')),
        TextButton(onPressed: busy ? null : _apply, child: Text(busy ? 'Bitte warten …' : 'Anwenden')),
      ],
    );
  }
}
