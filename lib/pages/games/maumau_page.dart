import 'package:saber/components/theming/feder_context_menu.dart';
import 'package:saber/components/scroll_actions.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:saber/components/image_library_sheet.dart';
import 'package:saber/data/games/cards.dart';
import 'package:saber/data/games/game_stats.dart';
import 'package:saber/data/games/game_sound.dart';
import 'package:saber/data/games/maumau.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/pages/games/card_widgets.dart';
import 'package:saber/pages/games/win_celebration.dart';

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
  const MauMauPage({super.key, this.seed, this.aiDelay = const Duration(milliseconds: 2600)});

  /// Feste Mischung (Tests).
  final int? seed;

  /// Wartezeit zwischen Zügen der Computerspieler.
  final Duration aiDelay;

  @override
  State<MauMauPage> createState() => _MauMauPageState();
}

class _MauMauPageState extends State<MauMauPage> with WidgetsBindingObserver {
  late MauMau _g;
  var _running = false;
  var _ended = false;
  var _disposed = false;
  var _turns = 0;
  var _counted = false;

  String get _myName {
    final n = stows.maumauName.value.trim();
    return n.isEmpty ? 'Du' : n;
  }

  Timer? _saveTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final resumed = widget.seed == null && _restore();
    if (!resumed) _new();
    if (stows.maumauName.value.trim().isEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _askName());
    }
    // Fortgesetzte Partie: ist der Computer dran, spielt er weiter.
    if (resumed) WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_runAi()));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _saveTimer?.cancel();
    _persist();
    _disposed = true;
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _persist();
  }

  /// Jede Änderung merkt die Partie kurz darauf (und beim Verlassen oder Unterbrechen sofort).
  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 400), _persist);
  }

  void _persist() {
    if (widget.seed != null) return;
    if (_g.over) {
      stows.maumauSave.value = '';
      return;
    }
    stows.maumauSave.value = jsonEncode({'g': _g.toJson(), 'turns': _turns, 'c': _counted});
  }

  bool _restore() {
    try {
      final raw = stows.maumauSave.value;
      if (raw.isEmpty) return false;
      final j = jsonDecode(raw) as Map<String, dynamic>;
      final g = MauMau.fromJson(Map<String, dynamic>.from(j['g'] as Map), Random());
      if (g == null || g.over) return false;
      _g = g;
      _ended = false;
      _turns = (j['turns'] as int?) ?? 0;
      _counted = j['c'] == true;
      return true;
    } on Object {
      return false;
    }
  }

  void _new() {
    final rnd = widget.seed == null ? Random() : Random(widget.seed);
    final pool = List.of(maumauFantasyNames)..shuffle(rnd);
    _g = MauMau.deal(rnd, [_myName, ...pool.take(3)]);
    _ended = false;
    _turns = 0;
    _counted = false;
  }

  /// Eine Handlung des Menschen: zählt das Spiel beim ersten Mal als begonnen.
  void _humanAction() {
    _turns++;
    if (_counted) return;
    _counted = true;
    final g = GameStats.parse(stows.gameStats.value)..mauStarted();
    stows.gameStats.value = g.toJson();
  }

  Future<void> _askName() async {
    final ctrl = TextEditingController(text: stows.maumauName.value);
    final name = await showDialog<String>(useRootNavigator: false, 
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Dein Name bei Mau-Mau'),
        content: TextField(contextMenuBuilder: federContextMenu, key: const Key('maumau-name'), controller: ctrl, autofocus: true, maxLength: 20, decoration: const InputDecoration(labelText: 'Name')),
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
        GameSound.play('card');
      }
    } finally {
      _running = false;
    }
    _checkEnd();
  }

  void _checkEnd() {
    if (_disposed || !_g.over || _ended) return;
    _ended = true;
    final won = _g.winner == 0;
    final stats = GameStats.parse(stows.gameStats.value);
    var best = false;
    if (_counted) {
      if (won) {
        best = stats.mauWon(_turns);
      } else {
        stats.mauLost();
      }
      stows.gameStats.value = stats.toJson();
    }
    final m = stats.mau;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final again = await showWinCelebration(
        context,
        title: won ? 'Du hast gewonnen!' : '${_g.names[_g.winner!]} gewinnt',
        badge: won && best ? 'Schnellster Sieg bisher!' : (won && m.streak >= 2 ? '${m.streak} Siege in Folge!' : null),
        lines: [
          if (won) 'Geschafft in $_turns Zügen.' else 'Diesmal nicht – die Serie startet neu.',
          'Gewonnen: ${m.won} von ${m.played} · längste Serie: ${m.bestStreak}',
        ],
        againKey: const Key('maumau-again'),
      );
      if (again == true && mounted) {
        setState(_new);
      }
    });
  }

  Future<Suit?> _askSuit() => showDialog<Suit>(useRootNavigator: false, 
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
    setState(() {
      _g.play(c, wishSuit: wish);
      GameSound.play('card');
      _humanAction();
    });
    _checkEnd();
    unawaited(_runAi());
  }

  void _tapStock() {
    if (_g.over || _g.current != 0) return;
    if (_g.drew && _g.pendingDraw == 0) return; // schon gezogen: legen oder passen
    setState(() {
      _g.draw();
      GameSound.play('card');
      _humanAction();
    });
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
    setState(() {
      _g.pass();
      _humanAction();
    });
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
        actions: [ScrollActions(children: [
          IconButton(
            key: const Key('maumau-rules-btn'),
            tooltip: 'Regeln',
            icon: const Icon(Icons.help_outline),
            onPressed: () => showDialog<void>(useRootNavigator: false, 
              context: context,
              builder: (c) => AlertDialog(
                content: const SingleChildScrollView(child: _Rules()),
                actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Schließen'))],
              ),
            ),
          ),
          PopupMenuButton<String>(
            key: const Key('maumau-menu'),
            onSelected: (v) async {
              if (v == 'new') {
                setState(_new);
              } else if (v == 'stats') {
                await showGameStats(context);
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
              PopupMenuItem(value: 'stats', child: Text('Bestenliste …')),
            ],
          ),
        ])],
      ),
      body: LayoutBuilder(
        builder: (context, outer) {
          final wide = outer.maxWidth >= 720;
          final game = _gameArea(myTurn, hand, status, compactRules: !wide && outer.maxWidth >= 520);
          if (!wide) return game;
          return Row(
            children: [
              Expanded(child: game),
              Container(
                key: const Key('maumau-rules-panel'),
                width: 300,
                margin: const EdgeInsets.all(12),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(color: Colors.black26, borderRadius: BorderRadius.circular(12)),
                child: const SingleChildScrollView(child: _Rules(light: true)),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _gameArea(bool myTurn, List<PlayingCard> hand, String status, {required bool compactRules}) {
    return LayoutBuilder(
        builder: (context, box) {
          final sideW = compactRules ? max(150.0, box.maxWidth * 0.36) : 0.0;
          final phone = box.maxWidth < 520;
          final cw = min(phone ? 74.0 : 112.0, (box.maxWidth - sideW - 24) / 2.5);
          final hw = min(phone ? 70.0 : 104.0, (box.maxWidth - 24) / (phone ? 4.6 : 3.6));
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
                              const SizedBox(height: 4),
                              SizedBox(
                                key: Key('maumau-last-$p'),
                                height: 34 * 1.4 + 2,
                                child: _g.lastPlayed[p] == null
                                    ? const SizedBox.shrink()
                                    : Row(
                                        mainAxisAlignment: MainAxisAlignment.center,
                                        children: [
                                          CardFace(_g.lastPlayed[p]!, width: 34),
                                          const SizedBox(width: 4),
                                          Flexible(child: Text(_g.lastNote[p] ?? '', style: const TextStyle(color: Colors.white70, fontSize: 11), maxLines: 2, overflow: TextOverflow.ellipsis)),
                                        ],
                                      ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              Expanded(
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              GestureDetector(key: const Key('maumau-stock'), onTap: _tapStock, child: CardBack(width: cw)),
                              SizedBox(width: cw * 0.35),
                              Stack(
                                clipBehavior: Clip.none,
                                children: [
                                  CardFace(_g.top, width: cw),
                                  if (_g.wish != null)
                                    Positioned(
                                      top: -8,
                                      right: -8,
                                      child: Container(
                                        key: const Key('maumau-wish'),
                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: Colors.amber, width: 2)),
                                        child: Text('Wunsch ${_g.wish!.symbol}', style: TextStyle(color: _g.wish!.red ? Colors.red.shade800 : Colors.black, fontWeight: FontWeight.bold, fontSize: 13)),
                                      ),
                                    ),
                                  if (_g.pendingDraw > 0)
                                    Positioned(
                                      bottom: -8,
                                      right: -8,
                                      child: Container(
                                        key: const Key('maumau-pending'),
                                        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                                        decoration: BoxDecoration(color: Colors.amber, borderRadius: BorderRadius.circular(14)),
                                        child: Text('+${_g.pendingDraw}', style: const TextStyle(color: Colors.black, fontWeight: FontWeight.bold, fontSize: 16)),
                                      ),
                                    ),
                                ],
                              ),
                            ],
                          ),
                          const SizedBox(height: 14),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            child: Text(_g.log.isEmpty ? '' : _g.log.join(' '), textAlign: TextAlign.center, maxLines: 3, style: const TextStyle(color: Colors.white70)),
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            child: Text(status, key: const Key('maumau-status'), textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                          ),
                        ],
                      ),
                    ),
                    if (compactRules)
                      Container(
                        key: const Key('maumau-rules-compact'),
                        width: sideW,
                        margin: const EdgeInsets.only(right: 8, bottom: 4),
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(color: Colors.black26, borderRadius: BorderRadius.circular(10)),
                        child: const SingleChildScrollView(child: _CompactRules()),
                      ),
                  ],
                ),
              ),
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
    );
  }
}

/// Kurzregeln im freien Feld rechts neben dem Ablagestapel.
class _CompactRules extends StatelessWidget {
  const _CompactRules();

  @override
  Widget build(BuildContext context) {
    const h = TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 12);
    const t = TextStyle(color: Colors.white70, fontSize: 11.5, height: 1.25);
    Widget r(String head, String text) => Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text.rich(TextSpan(children: [TextSpan(text: '$head ', style: h), TextSpan(text: text, style: t)])),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Regeln', style: h),
        const SizedBox(height: 4),
        r('Legen:', 'gleiche Farbe oder gleicher Wert. Passt nichts: ziehen, passt sie, legen, sonst passen.'),
        r('7:', 'der Nächste zieht 2. Er kann eine 7 darauflegen, dann 4, 6 …'),
        r('8:', 'der Nächste setzt aus.'),
        r('Bube:', 'passt immer. Du wünschst eine Farbe.'),
        r('Sieg:', 'wer zuerst keine Karte hat.'),
      ],
    );
  }
}

/// Spielregeln (rechts auf breiten Bildschirmen, sonst über das Fragezeichen oben).
class _Rules extends StatelessWidget {
  const _Rules({this.light = false});

  final bool light;

  @override
  Widget build(BuildContext context) {
    final c = light ? Colors.white : null;
    final head = TextStyle(color: c, fontWeight: FontWeight.bold, fontSize: 16);
    final body = TextStyle(color: c, fontSize: 14, height: 1.35);
    Widget item(String title, String text) => Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [Text(title, style: head), Text(text, style: body)],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Regeln', style: head.copyWith(fontSize: 20)),
        const SizedBox(height: 8),
        item('Legen', 'Du legst eine Karte mit gleicher Farbe oder gleichem Wert wie die oben liegende. Passt keine, ziehst du eine Karte. Passt sie, darfst du sie legen, sonst tippst du auf „Passen“.'),
        item('7 – Doppelt ziehen', 'Der Nächste muss 2 Karten ziehen. Er kann stattdessen selbst eine 7 legen, dann muss der Übernächste 4 ziehen, dann 6 und so weiter. Solange eine 7 offen ist, darf nur eine 7 darauf.'),
        item('8 – Aussetzen', 'Der Nächste setzt aus und ist nicht dran.'),
        item('Bube – Wünschen', 'Der Bube passt auf jede Karte (außer wenn du wegen einer 7 ziehen müsstest). Du wünschst dir eine Farbe, die der Nächste bedienen muss. Rechts neben dem Ablagestapel siehst du den Wunsch.'),
        item('Gewinnen', 'Wer zuerst keine Karte mehr hat, gewinnt. Bei der vorletzten Karte kommt automatisch „Mau!“.'),
        item('Karten', 'Gespielt wird mit 32 Karten: Ass, 7, 8, 9, 10, Bube, Dame und König in je vier Farben.'),
      ],
    );
  }
}
