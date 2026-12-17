import 'dart:async';
import 'dart:collection';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/photo_sources.dart';

/// Einstellungen der Bildbearbeitung (alle Werte in Bruchteilen bzw. Pixeln).
class MailImageOps {
  const MailImageOps({this.left = 0, this.right = 0, this.top = 0, this.bottom = 0, this.rotate = 0, this.cutout = 0, this.width});
  final double left, right, top, bottom;
  final int rotate; // 0, 90, 180, 270
  final double cutout; // 0 = aus, 1..100 = Toleranz
  final int? width; // Zielbreite in Pixeln (null = Original)

  MailImageOps copyWith({double? left, double? right, double? top, double? bottom, int? rotate, double? cutout, int? width}) => MailImageOps(
    left: left ?? this.left,
    right: right ?? this.right,
    top: top ?? this.top,
    bottom: bottom ?? this.bottom,
    rotate: rotate ?? this.rotate,
    cutout: cutout ?? this.cutout,
    width: width ?? this.width,
  );
}

/// Ergebnis der Bearbeitung.
class EditedImage {
  const EditedImage(this.bytes, this.mime, this.ext, this.width, this.height);
  final Uint8List bytes;
  final String mime;
  final String ext;
  final int width, height;
}

/// Entfernt zusammenhängenden Hintergrund, der vom Rand aus erreichbar ist und
/// der Farbe der Bildecken ähnelt (Toleranz [tol] 1–100). Kanten werden leicht weichgezeichnet.
/// Fakt: Das ist ein Farbabgleich, keine KI – es funktioniert gut bei einfarbigem
/// Hintergrund (Logo, Wappen, Scan), nicht bei Fotos mit verlaufendem Hintergrund.
img.Image removeBackground(img.Image src, double tol) {
  final im = src.numChannels == 4 ? src.clone() : src.convert(numChannels: 4);
  final w = im.width, h = im.height;
  num sr = 0, sg = 0, sb = 0;
  for (final p in [im.getPixel(0, 0), im.getPixel(w - 1, 0), im.getPixel(0, h - 1), im.getPixel(w - 1, h - 1)]) {
    sr += p.r;
    sg += p.g;
    sb += p.b;
  }
  final br = sr / 4, bg = sg / 4, bb = sb / 4;
  final maxD = tol / 100 * 220;
  final maxD2 = maxD * maxD;
  bool similar(int x, int y) {
    final p = im.getPixel(x, y);
    if (p.a == 0) return true;
    final dr = p.r - br, dg = p.g - bg, db = p.b - bb;
    return dr * dr + dg * dg + db * db <= maxD2;
  }

  final bgMask = Uint8List(w * h);
  final q = Queue<int>();
  void seed(int x, int y) {
    final i = y * w + x;
    if (bgMask[i] == 0 && similar(x, y)) {
      bgMask[i] = 1;
      q.add(i);
    }
  }

  for (var x = 0; x < w; x++) {
    seed(x, 0);
    seed(x, h - 1);
  }
  for (var y = 0; y < h; y++) {
    seed(0, y);
    seed(w - 1, y);
  }
  while (q.isNotEmpty) {
    final i = q.removeFirst();
    final x = i % w, y = i ~/ w;
    if (x > 0) seed(x - 1, y);
    if (x < w - 1) seed(x + 1, y);
    if (y > 0) seed(x, y - 1);
    if (y < h - 1) seed(x, y + 1);
  }
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final i = y * w + x;
      if (bgMask[i] == 1) {
        im.setPixelRgba(x, y, 0, 0, 0, 0);
      } else {
        final edge = (x > 0 && bgMask[i - 1] == 1) || (x < w - 1 && bgMask[i + 1] == 1) || (y > 0 && bgMask[i - w] == 1) || (y < h - 1 && bgMask[i + w] == 1);
        if (edge) {
          final p = im.getPixel(x, y);
          im.setPixelRgba(x, y, p.r, p.g, p.b, 140);
        }
      }
    }
  }
  return im;
}

img.Image applyOps(img.Image src, MailImageOps o) {
  var im = src;
  if (o.left + o.right + o.top + o.bottom > 0) {
    final x = (im.width * o.left).round(), y = (im.height * o.top).round();
    final cw = (im.width * (1 - o.left - o.right)).round().clamp(1, im.width - x);
    final ch = (im.height * (1 - o.top - o.bottom)).round().clamp(1, im.height - y);
    im = img.copyCrop(im, x: x, y: y, width: cw, height: ch);
  }
  if (o.rotate != 0) im = img.copyRotate(im, angle: o.rotate);
  if (o.cutout > 0) im = removeBackground(im, o.cutout);
  final tw = o.width;
  if (tw != null && tw > 0 && tw < im.width) im = img.copyResize(im, width: tw, interpolation: img.Interpolation.average);
  return im;
}

/// PNG, wenn Transparenz im Spiel ist, sonst JPEG. Mit [maxBytes] wird so lange verkleinert, bis es passt.
EditedImage encodeEdited(img.Image im, {int? maxBytes}) {
  var cur = im;
  final alpha = cur.hasAlpha && _usesAlpha(cur);
  for (var i = 0; i < 8; i++) {
    final data = Uint8List.fromList(alpha ? img.encodePng(cur) : img.encodeJpg(cur, quality: 88));
    if (maxBytes == null || data.length <= maxBytes || cur.width <= 40) {
      return EditedImage(data, alpha ? 'image/png' : 'image/jpeg', alpha ? 'png' : 'jpg', cur.width, cur.height);
    }
    cur = img.copyResize(cur, width: (cur.width * 0.8).round(), interpolation: img.Interpolation.average);
  }
  final data = Uint8List.fromList(img.encodePng(cur));
  return EditedImage(data, 'image/png', 'png', cur.width, cur.height);
}

bool _usesAlpha(img.Image im) {
  for (final p in im) {
    if (p.a < 255) return true;
  }
  return false;
}

(Uint8List, int, int)? _prepare(Uint8List raw) {
  img.Image? im;
  try {
    im = img.decodeImage(raw);
  } on Object {
    return null;
  }
  if (im == null) return null;
  im = img.bakeOrientation(im);
  final long = im.width > im.height ? im.width : im.height;
  if (long > 1600) im = im.width >= im.height ? img.copyResize(im, width: 1600) : img.copyResize(im, height: 1600);
  return (Uint8List.fromList(img.encodePng(im)), im.width, im.height);
}

Uint8List? _previewJob(List<Object> a) {
  final src = img.decodePng(a[0] as Uint8List);
  if (src == null) return null;
  final small = src.width > 500 ? img.copyResize(src, width: 500) : src;
  final o = a[1] as MailImageOps;
  final scaled = o.width == null ? o : o.copyWith(width: (o.width! * small.width / src.width).round());
  return Uint8List.fromList(img.encodePng(applyOps(small, scaled)));
}

EditedImage? _finalJob(List<Object?> a) {
  final src = img.decodePng(a[0]! as Uint8List);
  if (src == null) return null;
  return encodeEdited(applyOps(src, a[1]! as MailImageOps), maxBytes: a[2] as int?);
}

/// Bildquelle wählen (Galerie, Kamera, Google Fotos, Ente, Dateien) wie überall in Feder.
Future<Uint8List?> pickMailImageBytes(BuildContext context) async {
  final source = await showModalBottomSheet<PhotoSource>(useRootNavigator: false, 
    context: context,
    builder: (ctx) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const ListTile(title: Text('Bild wählen aus …')),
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
              onTap: () => Navigator.of(ctx).pop(s),
            ),
        ],
      ),
    ),
  );
  if (source == null) return null;
  try {
    if (source == PhotoSource.files) {
      final f = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: ['jpg', 'jpeg', 'png', 'gif', 'bmp', 'webp']);
      return f == null ? null : await f.readAsBytes();
    }
    final picked = await PhotoSources.pick(source, maxSize: 2000);
    return picked.isEmpty ? null : picked.first.bytes;
  } on PhotoSourceUnavailable {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${source.label} ist nicht installiert oder bietet keine Bildauswahl an. Nimm „Galerie (System)“ oder „Dateien durchsuchen“.')));
    }
    return null;
  }
}

/// Wählen und bearbeiten: Quelle → Editor (Zuschneiden, Drehen, Freistellen, Größe). Null bei Abbruch.
Future<EditedImage?> pickAndEditMailImage(BuildContext context, {int? maxBytes, int defaultWidth = 600}) async {
  final raw = await pickMailImageBytes(context);
  if (raw == null || !context.mounted) return null;
  final prep = await compute(_prepare, raw);
  if (prep == null) {
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Das Bild konnte nicht gelesen werden.')));
    return null;
  }
  if (!context.mounted) return null;
  return Navigator.of(context).push<EditedImage>(MaterialPageRoute(builder: (_) => MailImageEditorPage(png: prep.$1, width: prep.$2, height: prep.$3, maxBytes: maxBytes, defaultWidth: defaultWidth)));
}

class MailImageEditorPage extends StatefulWidget {
  const MailImageEditorPage({super.key, required this.png, required this.width, required this.height, this.maxBytes, this.defaultWidth = 600});
  final Uint8List png;
  final int width, height;
  final int? maxBytes;
  final int defaultWidth;

  @override
  State<MailImageEditorPage> createState() => _MailImageEditorPageState();
}

class _MailImageEditorPageState extends State<MailImageEditorPage> {
  late MailImageOps _ops = MailImageOps(width: widget.width < widget.defaultWidth ? widget.width : widget.defaultWidth);
  Uint8List? _preview;
  Timer? _debounce;
  bool _busy = false;
  int _gen = 0;

  @override
  void initState() {
    super.initState();
    _render();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  void _set(MailImageOps o) {
    setState(() => _ops = o);
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 200), _render);
  }

  Future<void> _render() async {
    final gen = ++_gen;
    final r = await compute(_previewJob, <Object>[widget.png, _ops]);
    if (!mounted || gen != _gen) return;
    setState(() => _preview = r);
  }

  Future<void> _done() async {
    setState(() => _busy = true);
    final r = await compute(_finalJob, <Object?>[widget.png, _ops, widget.maxBytes]);
    if (!mounted) return;
    if (r == null) {
      setState(() => _busy = false);
      return;
    }
    Navigator.pop(context, r);
  }

  Widget _slider(String label, double v, double max, ValueChanged<double> onChanged, {String? suffix}) => Row(
    children: [
      SizedBox(width: 84, child: Text(label)),
      Expanded(child: Slider(min: 0, max: max, value: v.clamp(0, max), onChanged: onChanged)),
      SizedBox(width: 56, child: Text(suffix ?? '${(v * 100).round()} %', textAlign: TextAlign.end)),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final maxW = widget.width.toDouble();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Bild bearbeiten'),
        actions: [
          IconButton(tooltip: 'Drehen', icon: const Icon(Icons.rotate_right), onPressed: _busy ? null : () => _set(_ops.copyWith(rotate: (_ops.rotate + 90) % 360))),
          IconButton(key: const Key('image-done'), tooltip: 'Übernehmen', icon: const Icon(Icons.check), onPressed: _busy ? null : _done),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: Container(
              width: double.infinity,
              color: Colors.blueGrey.shade100,
              padding: const EdgeInsets.all(8),
              child: _preview == null ? const Center(child: CircularProgressIndicator()) : Image.memory(_preview!, fit: BoxFit.contain, gaplessPlayback: true),
            ),
          ),
          SafeArea(
            child: SizedBox(
              height: 300,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                children: [
                  _slider('Freistellen', _ops.cutout / 100, 0.6, (v) => _set(_ops.copyWith(cutout: (v * 100).roundToDouble())), suffix: _ops.cutout == 0 ? 'aus' : '${_ops.cutout.round()}'),
                  const Padding(
                    padding: EdgeInsets.only(left: 4, bottom: 4),
                    child: Text('Entfernt einfarbigen Hintergrund vom Rand her (Farbabgleich, keine KI). Höhere Werte entfernen mehr.', style: TextStyle(fontSize: 12)),
                  ),
                  _slider('Links', _ops.left, 0.45, (v) => _set(_ops.copyWith(left: v))),
                  _slider('Rechts', _ops.right, 0.45, (v) => _set(_ops.copyWith(right: v))),
                  _slider('Oben', _ops.top, 0.45, (v) => _set(_ops.copyWith(top: v))),
                  _slider('Unten', _ops.bottom, 0.45, (v) => _set(_ops.copyWith(bottom: v))),
                  Row(
                    children: [
                      const SizedBox(width: 84, child: Text('Breite')),
                      Expanded(
                        child: Slider(
                          min: 40,
                          max: maxW < 41 ? 41 : maxW,
                          value: (_ops.width ?? widget.width).toDouble().clamp(40, maxW < 41 ? 41 : maxW),
                          onChanged: (v) => _set(_ops.copyWith(width: v.round())),
                        ),
                      ),
                      SizedBox(width: 56, child: Text('${_ops.width ?? widget.width} px', textAlign: TextAlign.end)),
                    ],
                  ),
                  if (widget.maxBytes != null) Text('Wird bei Bedarf auf höchstens ${(widget.maxBytes! / 1024).round()} KB verkleinert.', style: const TextStyle(fontSize: 12)),
                  if (_busy) const LinearProgressIndicator(),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
