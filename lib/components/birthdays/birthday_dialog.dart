import 'dart:math';

import 'package:material_ui/material_ui.dart';

/// Geburtstagsfenster mit viel Konfetti.
Future<void> showBirthdayDialog(BuildContext context, List<String> names) => showDialog<void>(
  context: context,
  useRootNavigator: false,
  builder: (_) => BirthdayDialog(names: names),
);

class BirthdayDialog extends StatefulWidget {
  const BirthdayDialog({super.key, required this.names});
  final List<String> names;

  @override
  State<BirthdayDialog> createState() => _BirthdayDialogState();
}

class _BirthdayDialogState extends State<BirthdayDialog> with SingleTickerProviderStateMixin {
  late final _anim = AnimationController(vsync: this, duration: const Duration(seconds: 6))..repeat();

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      Center(
        child: AlertDialog(
          key: const Key('birthday-dialog'),
          title: const Text('🎉 🎂 🎈', textAlign: TextAlign.center),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Heute hat Geburtstag', style: Theme.of(context).textTheme.labelLarge),
                for (final n in widget.names)
                  Padding(padding: const EdgeInsets.only(top: 8), child: Text(n, textAlign: TextAlign.center, style: Theme.of(context).textTheme.headlineSmall)),
              ],
            ),
          ),
          actions: [FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Schön!'))],
        ),
      ),
      // Konfetti liegt vor dem Fenster und lässt Antippen durch.
      Positioned.fill(
        child: IgnorePointer(child: CustomPaint(painter: ConfettiPainter(_anim))),
      ),
    ],
  );
}

class ConfettiPainter extends CustomPainter {
  ConfettiPainter(this.time) : super(repaint: time);
  final Animation<double> time;

  static const _colors = [Color(0xFFFF6B6B), Color(0xFFFFD43B), Color(0xFF51CF66), Color(0xFF4DABF7), Color(0xFFCC5DE8), Color(0xFFFF922B)];

  @override
  void paint(Canvas canvas, Size size) {
    final r = Random(7);
    final paint = Paint();
    for (var i = 0; i < 220; i++) {
      final x = r.nextDouble() * size.width, start = r.nextDouble();
      // Jedes Stück fällt ein- oder zweimal je Durchlauf, damit der Übergang unsichtbar bleibt.
      final y = ((start + time.value * (1 + r.nextInt(2))) % 1) * (size.height + 40) - 20;
      final turn = r.nextDouble() * 2 * pi + time.value * 2 * pi * (1 + r.nextInt(4));
      canvas
        ..save()
        ..translate(x + sin(turn) * 14, y)
        ..rotate(turn)
        ..drawRect(Rect.fromCenter(center: Offset.zero, width: 8, height: 14 * (0.35 + 0.65 * cos(turn * 2).abs())), paint..color = _colors[i % _colors.length])
        ..restore();
    }
  }

  @override
  bool shouldRepaint(ConfettiPainter oldDelegate) => false;
}
