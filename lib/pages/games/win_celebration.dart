import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:saber/data/games/game_sound.dart';
import 'package:saber/data/games/game_stats.dart';
import 'package:saber/data/prefs.dart';

/// Bestenliste und Zähler beider Spiele.
Future<void> showGameStats(BuildContext context) {
  final g = GameStats.parse(stows.gameStats.value);
  Widget block(String title, List<String> lines) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
        for (final l in lines) Text(l),
      ],
    ),
  );
  List<String> sol(SolRecord r) => [
    'Gewonnen: ${r.won} von ${r.played} gestarteten Spielen',
    'Beste Zeit: ${r.bestSeconds == null ? '–' : GameStats.formatSeconds(r.bestSeconds!)}',
    'Wenigste Züge: ${r.bestMoves ?? '–'}',
  ];
  return showDialog<void>(
    context: context,
    builder: (c) => AlertDialog(
      key: const Key('game-stats-dialog'),
      title: const Row(children: [Icon(Icons.emoji_events, color: Color(0xFFC9A227)), SizedBox(width: 8), Flexible(child: Text('Bestenliste', overflow: TextOverflow.ellipsis))]),
      content: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            block('Solitär, 1 Karte ziehen', sol(g.sol1)),
            block('Solitär, 3 Karten ziehen', sol(g.sol3)),
            block('Mau-Mau', [
              'Gewonnen: ${g.mau.won} von ${g.mau.played} gestarteten Spielen',
              'Aktuelle Siegesserie: ${g.mau.streak}',
              'Längste Siegesserie: ${g.mau.bestStreak}',
              'Schnellster Sieg: ${g.mau.fewestTurns == null ? '–' : '${g.mau.fewestTurns} Züge'}',
            ]),
            for (final game in const [('schach', 'Schach'), ('dame', 'Dame')])
              block(game.$2, [
                for (var l = 1; l <= 3; l++)
                  '${const ['Leicht', 'Mittel', 'Schwer'][l - 1]}: ${g.duel('${game.$1}$l').won} Siege · ${g.duel('${game.$1}$l').drawn} Remis · ${g.duel('${game.$1}$l').lost} Niederlagen (Serie ${g.duel('${game.$1}$l').bestStreak})',
              ]),
            const Text('Die Werte gelten nur für dieses Gerät.', style: TextStyle(fontSize: 12)),
          ],
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Schließen')), TextButton(key: const Key('game-stats-reset'), onPressed: () => _confirmReset(c), child: const Text('Zurücksetzen'))],
    ),
  );
}

Future<void> _confirmReset(BuildContext context) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('Bestenliste zurücksetzen?'),
      content: const Text('Alle Bestwerte und Serien gehen verloren.'),
      actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Abbrechen')), FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Zurücksetzen'))],
    ),
  );
  if (ok == true) {
    stows.gameStats.value = '';
    if (context.mounted) Navigator.pop(context);
  }
}

/// Gewinn-Bildschirm mit Konfetti. Liefert true bei „Neues Spiel“.
Future<bool?> showWinCelebration(BuildContext context, {required String title, required List<String> lines, String? badge, Key? againKey}) {
  return showGeneralDialog<bool>(
    context: context,
    barrierDismissible: false,
    barrierColor: Colors.black54,
    transitionDuration: const Duration(milliseconds: 250),
    pageBuilder: (ctx, _, _) => _WinOverlay(title: title, lines: lines, badge: badge, againKey: againKey),
  );
}

class _WinOverlay extends StatefulWidget {
  const _WinOverlay({required this.title, required this.lines, this.badge, this.againKey});

  final String title;
  final List<String> lines;
  final String? badge;
  final Key? againKey;

  @override
  State<_WinOverlay> createState() => _WinOverlayState();
}

class _WinOverlayState extends State<_WinOverlay> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 4500))..forward();

  @override
  void initState() {
    super.initState();
    GameSound.play('win', volume: 0.5);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scale = CurvedAnimation(parent: _c, curve: const Interval(0, 0.25, curve: Curves.elasticOut));
    return Material(
      type: MaterialType.transparency,
      child: Stack(
        children: [
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedBuilder(animation: _c, builder: (_, _) => CustomPaint(key: const Key('win-confetti'), painter: ConfettiPainter(_c.value))),
            ),
          ),
          Center(
            child: ScaleTransition(
              scale: scale,
              child: Card(
                margin: const EdgeInsets.all(24),
                child: Padding(
                  padding: const EdgeInsets.all(22),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 340),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.emoji_events, size: 84, color: Color(0xFFC9A227)),
                        Text(widget.title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.bold)),
                        if (widget.badge != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Chip(avatar: const Icon(Icons.star, color: Color(0xFFC9A227), size: 18), label: Text(widget.badge!)),
                          ),
                        const SizedBox(height: 8),
                        for (final l in widget.lines) Text(l, textAlign: TextAlign.center),
                        const SizedBox(height: 16),
                        Wrap(
                          alignment: WrapAlignment.center,
                          spacing: 8,
                          runSpacing: 4,
                          children: [
                            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Schließen')),
                            FilledButton(key: widget.againKey, onPressed: () => Navigator.pop(context, true), child: const Text('Neues Spiel')),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Fallendes Konfetti; [t] läuft von 0 bis 1, danach ist alles unten verschwunden.
class ConfettiPainter extends CustomPainter {
  ConfettiPainter(this.t);

  final double t;

  static const _colors = [Color(0xFFE53935), Color(0xFFFFB300), Color(0xFF43A047), Color(0xFF1E88E5), Color(0xFF8E24AA), Color(0xFFFF7043)];
  static final _parts = () {
    final r = Random(7);
    return [
      for (var i = 0; i < 90; i++)
        (x: r.nextDouble(), delay: r.nextDouble() * 0.45, speed: 0.55 + r.nextDouble() * 0.45, size: 6.0 + r.nextDouble() * 8, spin: r.nextDouble() * 12, sway: r.nextDouble() * 0.05, color: _colors[r.nextInt(_colors.length)]),
    ];
  }();

  @override
  void paint(Canvas canvas, Size size) {
    for (final p in _parts) {
      final local = ((t - p.delay) / (1 - p.delay)).clamp(0.0, 1.0);
      if (local <= 0 || local >= 1) continue;
      final y = -20 + local * p.speed * (size.height + 60) * 1.6;
      if (y > size.height + 20) continue;
      final x = (p.x + sin(local * 9 + p.spin) * p.sway) * size.width;
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(local * p.spin);
      canvas.drawRect(Rect.fromCenter(center: Offset.zero, width: p.size, height: p.size * 0.55), Paint()..color = p.color);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(ConfettiPainter old) => old.t != t;
}
