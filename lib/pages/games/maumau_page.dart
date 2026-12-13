import 'dart:async';
import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:saber/components/image_library_sheet.dart';
import 'package:saber/data/games/cards.dart';
import 'package:saber/data/games/maumau.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/pages/games/card_widgets.dart';

/// Fantasienamen der Computerspieler; pro Spiel werden drei zufällig gezogen.
const maumauFantasyNames = [
  'Nudelmeister Gorgonzola',
  'Fräulein Wirbelwind',
  'Baron Knisterbart',
  'Zita Zapfenzieher',
  'Onkel Quarkkeule',
  'Lady Löwenzahn',
  'Graf Grummel',
  'Pixelpirat Piet',
  'Madame Mondschein',
  'Sir Schnurrbart',
  'Professor Plüsch',
  'Käpt’n Krümel',
];

/// Mau-Mau: du gegen drei Computerspieler.
class MauMauPage extends StatefulWidget {
  const MauMauPage({super.key, this.seed, this.aiDelay = const Duration(milliseconds: 1600)});

  /// Feste Mischung (Tests).
  final int? seed;

  /// Wartezeit zwischen Zügen der Computerspieler.
  final Duration aiDelay;

  @override
  State<MauMauPage> createState() => _MauMauPageState();
}

class _MauMauPageState extends State<MauMauPage> {
  late MauMau _g;
  var _running = false;
  var _ended = false;
  var _disposed = false;

  String get _myName {
    final n = stows.maumauName.value.trim();
    return n.isEmpty ? 'Du' : n;
  }

  @override
  void initState() {
    super.initState();
    _new();
    if (stows.maumauName.value.trim().isEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _askName());
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  void _new() {
    final rnd = widget.seed == null ? Random() : Random(widget.seed);
    final pool = List.of(maumauFantasyNames)..shuffle(rnd);
    _g = MauMau.deal(rnd, [_myName, ...pool.take(3)]);
    _ended = false;
  }

  Future<void> _askName() async {
    final ctrl = TextEditingController(text: stows.maumauName.value);
    final name = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Dein Name bei Mau-Mau'),
        content: TextField(key: const Key('maumau-name'), controller: ctrl, autofocus: true, maxLength: 20, decoration: const InputDecoration(labelText: 'Name')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Abbrechen')),
          FilledButton(key: const Key('maumau-name-ok'), onPressed: () => Navigator.pop(c, ctrl.text), child: const Text('OK')),
        ],
      ),
    );
    if (name != null && name.trim().isNotEmpty) {
      stows.maumauName.value = name.trim();
      if (mounted) setState(_new);
    }
  }

  Future<void> _runAi() async {
    if (_running) return;
    _running = true;
    try {
      while (!_disposed && !_g.over && _g.current != 0) {
        await Future<void>.delayed(widget.aiDelay);
        if (_disposed) return;
        setState(_g.aiTurn);
      }
    } finally {
      _running = false;
    }
    _checkEnd();
  }

  void _checkEnd() {
    if (_disposed || !_g.over || _ended) return;
    _ended = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final again = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(_g.winner == 0 ? 'Du hast gewonnen!' : '${_g.names[_g.winner!]} gewinnt'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Schließen')),
            FilledButton(key: const Key('maumau-again'), onPressed: () => Navigator.pop(c, true), child: const Text('Neues Spiel')),
          ],
        ),
      );
      if (again == true && mounted) {
        setState(_new);
      }
    });
  }

  Future<Suit?> _askSuit() => showDialog<Suit>(
    context: context,
    builder: (c) => SimpleDialog(
      title: const Text('Welche Farbe wünschst du dir?'),
      children: [
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 12,
          children: [
            for (final s in Suit.values)
              IconButton(
                key: Key('wish-${s.name}'),
                iconSize: 40,
                icon: Text(s.symbol, style: TextStyle(fontSize: 40, color: s.red ? Colors.red : null)),
                onPressed: () => Navigator.pop(c, s),
              ),
          ],
        ),
      ],
    ),
  );

  Future<void> _tapCard(PlayingCard c) async {
    if (_g.over || _g.current != 0 || !_g.canPlay(c)) return;
    Suit? wish;
    if (c.rank == 11) {
      wish = await _askSuit();
      if (wish == null || !mounted) return;
    }
    setState(() => _g.play(c, wishSuit: wish));
    _checkEnd();
    unawaited(_runAi());
  }

  void _tapStock() {
    if (_g.over || _g.current != 0) return;
    if (_g.drew && _g.pendingDraw == 0) return; // schon gezogen: legen oder passen
    setState(_g.draw);
    if (_g.current != 0) {
      unawaited(_runAi());
    } else if (_g.drew && _g.playable(0).isEmpty) {
      // Gezogene Karte passt nicht: kurz zeigen, dann weiter.
      Timer(const Duration(milliseconds: 700), () {
        if (_disposed || _g.over || _g.current != 0 || !_g.drew) return;
        setState(_g.pass);
        unawaited(_runAi());
      });
    }
  }

  void _pass() {
    if (_g.current != 0 || !_g.drew) return;
    setState(_g.pass);
    unawaited(_runAi());
  }

  @override
  Widget build(BuildContext context) {
    final myTurn = _g.current == 0 && !_g.over;
    final hand = _g.hands[0];
    final status = _g.over
        ? (_g.winner == 0 ? 'Du hast gewonnen!' : '${_g.names[_g.winner!]} hat gewonnen.')
        : myTurn
        ? (_g.pendingDraw > 0 ? 'Du bist dran: eine 7 legen oder ${_g.pendingDraw} Karten ziehen.' : (_g.drew ? 'Passt die Karte, leg sie, sonst passen.' : 'Du bist dran.'))
        : '${_g.names[_g.current]} überlegt …';
    return Scaffold(
      backgroundColor: const Color(0xFF1B5E20),
      appBar: AppBar(
        title: const Text('Mau-Mau'),
        actions: [
          PopupMenuButton<String>(
            key: const Key('maumau-menu'),
            onSelected: (v) async {
              if (v == 'new') {
                setState(_new);
              } else if (v == 'name') {
                await _askName();
              } else if (v == 'back') {
                final id = await showImageLibrary(context, current: stows.cardBackImage.value);
                if (id != null) stows.cardBackImage.value = id;
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'new', child: Text('Neues Spiel')),
              PopupMenuItem(value: 'name', child: Text('Meinen Namen ändern …')),
              PopupMenuItem(value: 'back', child: Text('Kartenrücken wählen …')),
            ],
          ),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, box) {
          final cw = min(120.0, (box.maxWidth - 24) / 3.9);
          final hw = min(104.0, (box.maxWidth - 24) / 3.6);
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.all(8),
                child: Row(
                  children: [
                    for (var p = 1; p < 4; p++)
                      Expanded(
                        child: Container(
                          key: Key('maumau-opp-$p'),
                          margin: const EdgeInsets.symmetric(horizontal: 3),
                          padding: const EdgeInsets.all(6),
                          decoration: BoxDecoration(
                            color: Colors.black26,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: _g.current == p && !_g.over ? Colors.amber : Colors.transparent, width: 2),
                          ),
                          child: Column(
                            children: [
                              Text(_g.names[p], textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 12)),
                              const SizedBox(height: 4),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  CardBack(width: 34),
                                  const SizedBox(width: 6),
                                  Text('× ${_g.hands[p].length}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const Spacer(),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  GestureDetector(key: const Key('maumau-stock'), onTap: _tapStock, child: CardBack(width: cw)),
                  SizedBox(width: cw * 0.4),
                  CardFace(_g.top, width: cw),
                  SizedBox(width: cw * 0.4),
                  SizedBox(
                    width: cw,
                    child: Column(
                      children: [
                        if (_g.wish != null) Text('Wunsch\n${_g.wish!.symbol}', textAlign: TextAlign.center, style: TextStyle(color: _g.wish!.red ? Colors.redAccent.shade100 : Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
                        if (_g.pendingDraw > 0) Text('+${_g.pendingDraw}', key: const Key('maumau-pending'), style: const TextStyle(color: Colors.amber, fontSize: 22, fontWeight: FontWeight.bold)),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Text(_g.log.isEmpty ? '' : _g.log.join(' '), textAlign: TextAlign.center, maxLines: 3, style: const TextStyle(color: Colors.white70)),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Text(status, key: const Key('maumau-status'), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
              ),
              const Spacer(),
              if (myTurn && _g.drew)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: FilledButton(key: const Key('maumau-pass'), onPressed: _pass, child: const Text('Passen')),
                ),
              Text('${_g.names[0]} · ${hand.length} Karten', style: const TextStyle(color: Colors.white70, fontSize: 12)),
              SizedBox(
                height: hw * 1.4 + 26,
                child: ListView.builder(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  itemCount: hand.length,
                  itemBuilder: (_, i) {
                    final c = hand[i];
                    final ok = myTurn && _g.canPlay(c);
                    // Fächer: Karten überlappen, die letzte ist ganz zu sehen.
                    return Align(
                      alignment: Alignment.centerLeft,
                      widthFactor: i == hand.length - 1 ? 1.0 : 0.66,
                      child: GestureDetector(
                        key: Key('maumau-card-${c.suit.name}-${c.rank}'),
                        onTap: () => _tapCard(c),
                        child: Opacity(opacity: !myTurn || ok ? 1 : 0.5, child: Transform.translate(offset: Offset(0, ok ? -10 : 0), child: CardFace(c, width: hw))),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 8),
            ],
          );
        },
      ),
    );
  }
}
