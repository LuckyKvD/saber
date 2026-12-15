import 'package:saber/components/theming/feder_context_menu.dart';
import 'dart:typed_data';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/images/safe_render.dart';

/// Vorlagen für Text-Stempel.
const textStampPresets = [
  'VERTRAULICH',
  'ACHTUNG',
  'BEACHTEN',
  'WICHTIG',
  'DRINGEND',
  'ERLEDIGT',
  'GEPRÜFT',
  'ENTWURF',
];

const textStampColors = <(String, Color)>[
  ('Rot', Color(0xFFC62828)),
  ('Blau', Color(0xFF1565C0)),
  ('Grün', Color(0xFF2E7D32)),
  ('Schwarz', Color(0xFF212121)),
];

/// Zeichnet einen eingerahmten Stempel (wie ein Gummistempel) als PNG
/// mit transparentem Hintergrund. Als Bild lässt er sich verschieben,
/// drehen und in der Größe ändern.
///
/// Mit [plain] entsteht stattdessen ein schlichter Zeitstempel ohne Rahmen
/// (Schrift nicht in Großbuchstaben, dünnerer Schnitt).
Future<Uint8List> renderTextStamp(String text, Color color, {bool plain = false, bool diary = false}) async {
  const fontSize = 96.0;
  if (diary) {
    // Tagebuch-Stil: Serife kursiv, einfarbig (renderInkPng prüft eine Farbe),
    // darunter ein feiner Schmuckstrich mit Mittelraute.
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: color,
          fontSize: 36,
          fontStyle: FontStyle.italic,
          fontWeight: FontWeight.w500,
          fontFamily: 'serif',
          letterSpacing: 0.8,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    const gold = Color(0xFFC9A227);
    const m = 8.0;
    final w = tp.width + 2 * m;
    final h = tp.height + 2 * m + 16;
    return renderInkPng(
      (canvas) {
        tp.paint(canvas, const Offset(m, m));
        final y = m + tp.height + 8;
        final line = Paint()
          ..color = gold
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..strokeCap = StrokeCap.round;
        final cx = w / 2;
        canvas.drawLine(Offset(m + 20, y), Offset(cx - 10, y), line);
        canvas.drawLine(Offset(cx + 10, y), Offset(w - m - 20, y), line);
        final d = Path()
          ..moveTo(cx, y - 5)
          ..lineTo(cx + 5, y)
          ..lineTo(cx, y + 5)
          ..lineTo(cx - 5, y)
          ..close();
        canvas.drawPath(d, Paint()..color = gold);
      },
      w.ceil(),
      h.ceil(),
      color,
      gold,
    );
  }
  if (plain) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(color: color, fontSize: fontSize, fontWeight: FontWeight.w600, letterSpacing: 1),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    const m = 12.0;
    return renderInkPng(
      (canvas) => tp.paint(canvas, const Offset(m, m)),
      (tp.width + 2 * m).ceil(),
      (tp.height + 2 * m).ceil(),
      color,
    );
  }
  final painter = TextPainter(
    text: TextSpan(
      text: text.toUpperCase(),
      style: TextStyle(
        color: color,
        fontSize: fontSize,
        fontWeight: FontWeight.w900,
        letterSpacing: 6,
      ),
    ),
    textDirection: TextDirection.ltr,
    maxLines: 1,
  )..layout();

  const pad = 36.0;
  const border = 10.0;
  final width = painter.width + pad * 2 + border * 2;
  final height = painter.height + pad * 1.2 + border * 2;

  return renderInkPng(
    (canvas) {
      final stroke = Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = border;
      final outer = RRect.fromRectAndRadius(
        Rect.fromLTWH(border / 2, border / 2, width - border, height - border),
        const Radius.circular(24),
      );
      canvas.drawRRect(outer, stroke);
      canvas.drawRRect(
        outer.deflate(border * 1.8),
        stroke..strokeWidth = border * 0.35,
      );
      painter.paint(
        canvas,
        Offset(border + pad, (height - painter.height) / 2),
      );
    },
    width.ceil(),
    height.ceil(),
    color,
  );
}

String _two(int n) => n.toString().padLeft(2, '0');

/// Aktuelle Uhrzeit `HH:MM`.
String timeStampTime(DateTime t) => '${_two(t.hour)}:${_two(t.minute)}';

/// Aktuelles Datum `TT.MM.JJJJ`.
String timeStampDate(DateTime t) => '${_two(t.day)}.${_two(t.month)}.${t.year}';

const _weekdays = ['Montag', 'Dienstag', 'Mittwoch', 'Donnerstag', 'Freitag', 'Samstag', 'Sonntag'];
const _months = [
  'Januar', 'Februar', 'März', 'April', 'Mai', 'Juni',
  'Juli', 'August', 'September', 'Oktober', 'November', 'Dezember',
];

/// Tagebuch-Zeitstempel, z. B. `Dienstag, 1. Dezember 2026 · 15:42 Uhr`.
String diaryStampText(DateTime t) =>
    '${_weekdays[t.weekday - 1]}, ${t.day}. ${_months[t.month - 1]} ${t.year} · ${timeStampTime(t)} Uhr';

/// Fragt Text und Farbe ab (dritter Wert: schlichter Zeitstempel statt Rahmenstempel,
/// vierter: Tagebuch-Stil, oben auf der Seite). Gibt null zurück, wenn abgebrochen wurde.
Future<(String, Color, bool, bool)?> showTextStampDialog(BuildContext context) {
  return showDialog<(String, Color, bool, bool)>(
    context: context,
    builder: (_) => const _TextStampDialog(),
  );
}

class _TextStampDialog extends StatefulWidget {
  const _TextStampDialog();

  @override
  State<_TextStampDialog> createState() => _TextStampDialogState();
}

class _TextStampDialogState extends State<_TextStampDialog> {
  final controller = TextEditingController(text: textStampPresets.first);
  var color = textStampColors.first.$2;
  var colorTouched = false;

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final stamps = [timeStampTime(now), timeStampDate(now), '${timeStampDate(now)} ${timeStampTime(now)}'];
    return AlertDialog(
      title: const Text('Text-Stempel'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Zeitstempel (jetzt, schlicht ohne Rahmen)'),
            const SizedBox(height: 4),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final s in stamps)
                  ActionChip(
                    key: Key('time-stamp-$s'),
                    avatar: const Icon(Icons.schedule, size: 18),
                    label: Text(s),
                    // Ohne eigene Farbwahl: Schwarz, nicht das rote Stempel-Rot
                    onPressed: () => Navigator.of(context).pop((s, colorTouched ? color : textStampColors[3].$2, true, false)),
                  ),
                ActionChip(
                  key: const Key('time-stamp-diary'),
                  avatar: const Icon(Icons.auto_stories, size: 18),
                  label: Text(diaryStampText(now)),
                  onPressed: () => Navigator.of(context).pop((diaryStampText(now), colorTouched ? color : const Color(0xFF1F3A5F), true, true)),
                ),
              ],
            ),
            const Divider(height: 20),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final preset in textStampPresets)
                  ActionChip(
                    label: Text(preset),
                    onPressed: () =>
                        setState(() => controller.text = preset),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(contextMenuBuilder: federContextMenu, 
              controller: controller,
              decoration: const InputDecoration(
                labelText: 'Eigener Text',
                border: OutlineInputBorder(),
              ),
              textCapitalization: TextCapitalization.characters,
              maxLength: 24,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                for (final (name, c) in textStampColors)
                  ChoiceChip(
                    label: Text(name),
                    selected: color == c,
                    avatar: CircleAvatar(backgroundColor: c, radius: 8),
                    onSelected: (_) => setState(() {
                      color = c;
                      colorTouched = true;
                    }),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            const Text(
              'Der Stempel erscheint in der Bildmitte. Danach kannst du ihn '
              'verschieben und in der Größe ändern.',
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Abbrechen'),
        ),
        FilledButton(
          onPressed: () {
            final text = controller.text.trim();
            if (text.isEmpty) return;
            Navigator.of(context).pop((text, color, false, false));
          },
          child: const Text('Stempeln'),
        ),
      ],
    );
  }
}
