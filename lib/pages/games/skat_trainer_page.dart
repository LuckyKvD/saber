import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:saber/data/games/skat.dart';
import 'package:saber/data/games/skat_trainer.dart';
import 'package:saber/pages/games/card_widgets.dart';

/// Alle Stiche eines beendeten Skatspiels mit Manöverkritik zu den eigenen Karten.
class SkatTrainerPage extends StatefulWidget {
  const SkatTrainerPage({super.key, required this.game, this.samples = 48});

  final SkatGame game;

  /// Probespiele je eigener Karte (mehr = genauer, aber langsamer).
  final int samples;

  @override
  State<SkatTrainerPage> createState() => _SkatTrainerPageState();
}

class _SkatTrainerPageState extends State<SkatTrainerPage> {
  TrainerReport? _report;
  var _progress = 0.0;
  var _failed = false;
  var _disposed = false;

  @override
  void initState() {
    super.initState();
    unawaited(_run());
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  Future<void> _run() async {
    try {
      final r = await SkatTrainer.analyse(
        widget.game,
        samples: widget.samples,
        onProgress: (p) {
          if (!_disposed && mounted) setState(() => _progress = p);
        },
      );
      if (_disposed || !mounted) return;
      setState(() {
        _report = r;
        _failed = r == null;
      });
    } on Object {
      if (!_disposed && mounted) setState(() => _failed = true);
    }
  }

  Color _color(TrainerGrade g) => switch (g) {
    TrainerGrade.forced => Colors.blueGrey,
    TrainerGrade.best => const Color(0xFF2E7D32),
    TrainerGrade.good => const Color(0xFF7CB342),
    TrainerGrade.inaccurate => const Color(0xFFEF6C00),
    TrainerGrade.mistake => const Color(0xFFC62828),
  };

  String _name(int p) => p == 0 ? 'Du' : widget.game.names[p];

  Widget _gradeChip(TrainerGrade g) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
    decoration: BoxDecoration(color: _color(g), borderRadius: BorderRadius.circular(8)),
    child: Text(g.label, style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold)),
  );

  Widget _trick(TrainerTrick t) {
    return Card(
      key: Key('skat-trainer-trick-${t.number}'),
      margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Stich ${t.number} · geht an ${_name(t.winner)} · ${t.augen} Augen', style: const TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final m in t.moves)
                  Expanded(
                    child: Column(
                      children: [
                        CardFace(m.card, width: 44),
                        const SizedBox(height: 2),
                        Text(_name(m.player), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, fontWeight: m.player == t.winner ? FontWeight.bold : FontWeight.normal)),
                        if (m.grade != null) _gradeChip(m.grade!),
                      ],
                    ),
                  ),
              ],
            ),
            for (final m in t.moves)
              if (m.grade != null && m.text.isNotEmpty)
                Padding(
                  key: Key('skat-trainer-move-${t.number}'),
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(m.text, style: const TextStyle(fontSize: 13)),
                ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final r = _report;
    return Scaffold(
      key: const Key('skat-trainer-page'),
      appBar: AppBar(title: const Text('Stiche & Trainer')),
      body: _failed
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text('Für dieses Spiel gibt es keinen Verlauf zum Nachspielen (zum Beispiel wenn eingepasst wurde).', textAlign: TextAlign.center),
              ),
            )
          : r == null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('Der Computer rechnet deine Karten durch …'),
                    const SizedBox(height: 12),
                    LinearProgressIndicator(value: _progress == 0 ? null : _progress),
                  ],
                ),
              ),
            )
          : ListView(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
                  child: Text(r.summary, key: const Key('skat-trainer-summary'), style: const TextStyle(fontWeight: FontWeight.bold)),
                ),
                for (final n in r.notes)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 3),
                    child: Text(n, style: const TextStyle(fontSize: 13)),
                  ),
                for (final t in r.tricks) _trick(t),
                const Padding(
                  padding: EdgeInsets.fromLTRB(14, 8, 14, 20),
                  child: Text(
                    'So bewertet der Computer: Für jede deiner Karten spielt er das Spiel viele Male mit zufällig verteilten, für dich unbekannten Karten zu Ende und nimmt den Durchschnitt der Wertungspunkte. Das ist eine Schätzung. Bei knappen Unterschieden kann sie schwanken.',
                    style: TextStyle(fontSize: 12, color: Colors.black54),
                  ),
                ),
              ],
            ),
    );
  }
}
