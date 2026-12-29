import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:saber/pages/mail/share_or_mail.dart';
import 'package:saber/components/day_line.dart';
import 'package:saber/components/trophy_painter.dart';
import 'package:saber/data/games/game_trophies.dart';
import 'package:saber/data/move/achievements.dart';
import 'package:saver_gallery/saver_gallery.dart';
import 'package:share_plus/share_plus.dart';

/// Das Bild zum Teilen: 1080 × 1350 (4:5) passt ungeschnitten in Chats und Fotodienste.
/// Es zeigt nur Pokal, Titel, Spruch und Datum, keine Messwerte.
Future<List<int>> trophyImage(Trophy t, DateTime? day, {String? fontFamily}) async {
  const w = 1080.0, h = 1350.0;
  final color = trophyColors[t.tier]!;
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  const all = ui.Rect.fromLTWH(0, 0, w, h);
  canvas.drawRect(
    all,
    ui.Paint()..shader = ui.Gradient.linear(ui.Offset.zero, const ui.Offset(w, h), const [Color(0xFF1B2340), Color(0xFF0B0F1F)]),
  );
  canvas.drawRect(all, ui.Paint()..shader = ui.Gradient.radial(const ui.Offset(w / 2, 520), 620, [color.withValues(alpha: 0.55), color.withValues(alpha: 0)]));
  // Konfetti an festen Stellen, damit jedes Bild gleich sauber aussieht.
  const dots = [Color(0xFFFF6B6B), Color(0xFFFFD43B), Color(0xFF51CF66), Color(0xFF4DABF7), Color(0xFFCC5DE8)];
  for (var i = 0; i < 70; i++) {
    final x = (i * 397 + 61) % 1040 + 20.0, y = (i * 211 + 37) % 1060 + 20.0;
    // Die Mitte bleibt frei für den Pokal.
    if ((x - w / 2).abs() < 360 && y > 130) continue;
    canvas
      ..save()
      ..translate(x, y)
      ..rotate(i * 0.7)
      ..drawRRect(ui.RRect.fromLTRBR(-8, -16, 8, 16, const ui.Radius.circular(5)), ui.Paint()..color = dots[i % dots.length].withValues(alpha: 0.85))
      ..restore();
  }
  canvas.drawCircle(const ui.Offset(w / 2, 520), 360, ui.Paint()..color = const Color(0xF2FFFFFF));
  canvas
    ..save()
    ..translate(w / 2 - 290, 230);
  TrophyPainter(t.tier, t.shape).paint(canvas, const ui.Size(580, 580));
  canvas.restore();

  var y = 940.0;
  void line(String text, double size, Color c, {FontWeight weight = FontWeight.w400, double gap = 18}) {
    final p = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(fontFamily: fontFamily, fontSize: size, color: c, fontWeight: weight, height: 1.25),
      ),
      textAlign: TextAlign.center,
      textDirection: TextDirection.ltr,
    )..layout(minWidth: 940, maxWidth: 940);
    p.paint(canvas, ui.Offset(70, y));
    y += p.height + gap;
    p.dispose();
  }

  final game = gameNameOf(t.id);
  if (game != null) line(game, 48, color, weight: FontWeight.w700, gap: 4);
  line(t.title, 92, Colors.white, weight: FontWeight.w800);
  line(t.cheer, 46, const Color(0xFFDCE3F5), gap: 34);
  if (day != null) line('${day.day}.${day.month}.${day.year}', 36, const Color(0xFF9AA6C4));

  final picture = recorder.endRecording();
  final image = await picture.toImage(w.round(), h.round());
  final png = await image.toByteData(format: ui.ImageByteFormat.png);
  picture.dispose();
  image.dispose();
  return png!.buffer.asUint8List();
}

/// Teilt das Bild; ein Fehler wird gezeigt statt verschluckt.
Future<void> shareTrophy(BuildContext context, Trophy t, DateTime? day) async {
  try {
    final dir = Directory('${(await getTemporaryDirectory()).path}/trophy');
    // Alte Bilder wegräumen, es bleibt höchstens eines liegen.
    if (dir.existsSync()) dir.deleteSync(recursive: true);
    dir.createSync(recursive: true);
    final file = File('${dir.path}/Pokal-${t.id}.png')..writeAsBytesSync(await trophyImage(t, day));
    await shareOrMail(context, ShareParams(files: [XFile(file.path, mimeType: 'image/png')]));
  } on Object catch (e) {
    if (context.mounted) await _tell(context, 'Teilen hat nicht geklappt (${e.runtimeType}). „In Galerie speichern“ geht als Ausweg.');
  }
}

/// Legt das Bild direkt in der Galerie ab (Album „Feder“).
Future<void> saveTrophy(BuildContext context, Trophy t, DateTime? day) async {
  var ok = false;
  try {
    final at = day ?? DateTime.now();
    final result = await SaverGallery.saveImage(
      Uint8List.fromList(await trophyImage(t, day)),
      fileName: 'Pokal-${t.id}-${at.year}-${at.month}-${at.day}.png',
      albumPath: 'Feder',
      skipIfExists: false,
    );
    ok = result.isSuccess;
  } on Object {
    ok = false;
  }
  if (context.mounted) await _tell(context, ok ? 'Gespeichert: in der Galerie im Album „Feder“.' : 'Speichern hat nicht geklappt.');
}

Future<void> _tell(BuildContext context, String text) => showDialog<void>(
  context: context,
  builder: (d) => AlertDialog(
    content: Text(text),
    actions: [TextButton(onPressed: () => Navigator.pop(d), child: const Text('OK'))],
  ),
);

/// Großer Pokal für die Feier.
class TrophyIconOf extends StatelessWidget {
  const TrophyIconOf(this.trophy, {super.key, this.size = 96});
  final Trophy trophy;
  final double size;

  @override
  Widget build(BuildContext context) => TrophyIcon(trophy.tier, shape: trophy.shape, size: size);
}

/// Die beiden Knöpfe unter einem Pokal.
class TrophyButtons extends StatelessWidget {
  const TrophyButtons(this.trophy, this.day, {super.key});
  final Trophy trophy;
  final DateTime? day;

  @override
  Widget build(BuildContext context) => Wrap(
    alignment: WrapAlignment.center,
    spacing: 4,
    children: [
      TextButton.icon(key: const Key('trophy-share'), onPressed: () => shareTrophy(context, trophy, day), icon: const Icon(Icons.share, size: 18), label: const Text('Teilen')),
      TextButton.icon(key: const Key('trophy-save'), onPressed: () => saveTrophy(context, trophy, day), icon: const Icon(Icons.download, size: 18), label: const Text('In Galerie speichern')),
    ],
  );
}

/// Ein Pokal groß, mit Teilen und Speichern.
Future<void> showTrophy(BuildContext context, Trophy t, DateTime? day) => showDialog<void>(
  context: context,
  builder: (d) => AlertDialog(
    key: const Key('trophy-detail'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TrophyIcon(t.tier, shape: t.shape, size: 120),
        if (gameNameOf(t.id) case final game?) Text(game, style: Theme.of(d).textTheme.labelLarge),
        Text(t.title, style: Theme.of(d).textTheme.titleMedium),
        Text(t.cheer, textAlign: TextAlign.center),
        TrophyButtons(t, day),
      ],
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(d), child: const Text('Schließen')),
    ],
  ),
);
