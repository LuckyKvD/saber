import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

/// Ein Bild für den Zuschnitt vorbereitet: Drehung eingerechnet, höchstens 1600 Pixel an der langen Seite.
class PreparedPhoto {
  const PreparedPhoto(this.bytes, this.width, this.height);
  final Uint8List bytes;
  final int width;
  final int height;
}

Future<PreparedPhoto?> preparePhotoForCrop(Uint8List raw) async {
  final r = await compute(_normalize, raw);
  return r == null ? null : PreparedPhoto(r.$1, r.$2, r.$3);
}

(Uint8List, int, int)? _normalize(Uint8List raw) {
  img.Image? im;
  try {
    im = img.decodeImage(raw);
  } on Object {
    return null;
  }
  if (im == null) return null;
  im = img.bakeOrientation(im);
  final longSide = im.width > im.height ? im.width : im.height;
  if (longSide > 1600) {
    im = im.width >= im.height ? img.copyResize(im, width: 1600) : img.copyResize(im, height: 1600);
  }
  final alpha = im.numChannels == 4 || im.hasPalette;
  return (Uint8List.fromList(alpha ? img.encodePng(im) : img.encodeJpg(im, quality: 92)), im.width, im.height);
}

/// Schneidet aus [src] das Quadrat ab ([left], [top], Kantenlänge [side], in Bildpixeln) und liefert ein
/// JPEG mit [out] Pixeln Kantenlänge. Liegt das Quadrat teilweise außerhalb des Bildes, wird der Rest weiß.
Future<Uint8List?> renderContactPhoto(Uint8List src, {required double left, required double top, required double side, int out = 400}) =>
    compute(_render, <Object>[src, left, top, side, out]);

Uint8List? _render(List<Object> a) {
  final bytes = a[0] as Uint8List;
  final left = a[1] as double, top = a[2] as double, side = a[3] as double;
  final out = a[4] as int;
  if (side <= 0) return null;
  img.Image? im;
  try {
    im = img.decodeImage(bytes);
  } on Object {
    return null;
  }
  if (im == null) return null;
  im = img.bakeOrientation(im);
  final canvas = img.Image(width: out, height: out, numChannels: 3)..clear(img.ColorRgb8(255, 255, 255));
  final k = out / side;
  final x0 = left.clamp(0.0, im.width.toDouble()).toDouble(), x1 = (left + side).clamp(0.0, im.width.toDouble()).toDouble();
  final y0 = top.clamp(0.0, im.height.toDouble()).toDouble(), y1 = (top + side).clamp(0.0, im.height.toDouble()).toDouble();
  if (x1 - x0 >= 1 && y1 - y0 >= 1) {
    final sx = x0.floor(), sy = y0.floor();
    final sw = (x1 - sx).ceil().clamp(1, im.width - sx).toInt(), sh = (y1 - sy).ceil().clamp(1, im.height - sy).toInt();
    final part = img.copyCrop(im, x: sx, y: sy, width: sw, height: sh);
    final dw = (sw * k).round().clamp(1, out * 4).toInt(), dh = (sh * k).round().clamp(1, out * 4).toInt();
    final scaled = img.copyResize(part, width: dw, height: dh, interpolation: img.Interpolation.cubic);
    final flat = img.Image(width: dw, height: dh, numChannels: 3)..clear(img.ColorRgb8(255, 255, 255));
    img.compositeImage(flat, scaled);
    img.compositeImage(canvas, flat, dstX: ((sx - left) * k).round(), dstY: ((sy - top) * k).round());
  }
  return Uint8List.fromList(img.encodeJpg(canvas, quality: 85));
}

/// Dialog zum Einpassen: mit zwei Fingern größer/kleiner und verschieben; der Kreis zeigt den
/// Ausschnitt, wie er im runden Avatar erscheint. Liefert das fertige Kontaktfoto oder `null`.
Future<Uint8List?> showContactPhotoCrop(BuildContext context, Uint8List source) async {
  final prepared = await preparePhotoForCrop(source);
  if (prepared == null || !context.mounted) return null;
  return showDialog<Uint8List>(useRootNavigator: false, 
    context: context,
    builder: (_) => _CropDialog(prepared),
  );
}

class _CropDialog extends StatefulWidget {
  const _CropDialog(this.photo);
  final PreparedPhoto photo;

  @override
  State<_CropDialog> createState() => _CropDialogState();
}

class _CropDialogState extends State<_CropDialog> {
  final _tc = TransformationController();
  late double _s;
  var _busy = false;

  PreparedPhoto get _p => widget.photo;

  double _viewport(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width - 96;
    return w.clamp(200.0, 320.0).toDouble();
  }

  /// Ausgangslage: Mitte füllt das Quadrat (wie bisher).
  void _fill() {
    final cover = (_p.width > _p.height ? _p.width / _p.height : _p.height / _p.width);
    _set(cover, _s * (1 - cover) / 2, _s * (1 - cover) / 2);
  }

  /// Ganzes Bild sichtbar, ringsum weiß.
  void _whole() => _set(1, 0, 0);

  void _set(double scale, double tx, double ty) {
    _tc.value = Matrix4.identity()
      ..setEntry(0, 0, scale)
      ..setEntry(1, 1, scale)
      ..setEntry(0, 3, tx)
      ..setEntry(1, 3, ty);
  }

  void _zoomTo(double ns) {
    final m = _tc.value;
    final s = m.storage[0];
    final c = _s / 2;
    final f = ns / s;
    _set(ns, c - (c - m.storage[12]) * f, c - (c - m.storage[13]) * f);
  }

  bool _init = false;

  Future<void> _apply() async {
    setState(() => _busy = true);
    final m = _tc.value;
    final s = m.storage[0], tx = m.storage[12], ty = m.storage[13];
    final b = _s / (_p.width > _p.height ? _p.width : _p.height);
    final ox = (_s - _p.width * b) / 2, oy = (_s - _p.height * b) / 2;
    final out = await renderContactPhoto(
      _p.bytes,
      left: ((-tx / s) - ox) / b,
      top: ((-ty / s) - oy) / b,
      side: _s / (s * b),
    );
    if (mounted) Navigator.of(context).pop(out);
  }

  @override
  void dispose() {
    _tc.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _s = _viewport(context);
    if (!_init) {
      _init = true;
      _fill();
    }
    return AlertDialog(
      title: const Text('Foto einpassen'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: _s,
              height: _s,
              child: Stack(
                children: [
                  Positioned.fill(
                    child: ColoredBox(
                      color: Colors.white,
                      child: InteractiveViewer(
                        key: const Key('photo-crop-viewer'),
                        transformationController: _tc,
                        minScale: 0.3,
                        maxScale: 8,
                        boundaryMargin: const EdgeInsets.all(double.infinity),
                        child: SizedBox(width: _s, height: _s, child: Image.memory(_p.bytes, fit: BoxFit.contain, gaplessPlayback: true)),
                      ),
                    ),
                  ),
                  Positioned.fill(child: IgnorePointer(child: CustomPaint(painter: _CirclePainter()))),
                ],
              ),
            ),
            ListenableBuilder(
              listenable: _tc,
              builder: (_, _) {
                final s = _tc.value.storage[0].clamp(0.3, 8.0).toDouble();
                return Row(
                  children: [
                    const Icon(Icons.photo_size_select_small, size: 18),
                    Expanded(child: Slider(key: const Key('photo-crop-zoom'), min: 0.3, max: 8, value: s, onChanged: (v) => _zoomTo(v))),
                    const Icon(Icons.photo_size_select_large, size: 18),
                  ],
                );
              },
            ),
            Wrap(
              spacing: 8,
              children: [
                TextButton(key: const Key('photo-crop-fill'), onPressed: _fill, child: const Text('Füllen')),
                TextButton(key: const Key('photo-crop-whole'), onPressed: _whole, child: const Text('Ganzes Bild')),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: _busy ? null : () => Navigator.of(context).pop(), child: const Text('Abbrechen')),
        FilledButton(key: const Key('photo-crop-apply'), onPressed: _busy ? null : _apply, child: Text(_busy ? 'Moment …' : 'Übernehmen')),
      ],
    );
  }
}

/// Dunkelt alles außerhalb des Kreises ab.
class _CirclePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final path = Path.combine(
      PathOperation.difference,
      Path()..addRect(Offset.zero & size),
      Path()..addOval(Offset.zero & size),
    );
    canvas.drawPath(path, Paint()..color = const Color(0x99000000));
    canvas.drawOval(Offset.zero & size, Paint()..style = PaintingStyle.stroke..strokeWidth = 1.5..color = const Color(0xFFFFFFFF));
  }

  @override
  bool shouldRepaint(_CirclePainter old) => false;
}
