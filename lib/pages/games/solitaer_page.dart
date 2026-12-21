import 'dart:async';
import 'package:saber/components/scroll_actions.dart';
import 'dart:convert';
import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:saber/components/image_library_sheet.dart';
import 'package:saber/data/games/cards.dart';
import 'package:saber/data/games/game_sound.dart';
import 'package:saber/data/games/game_stats.dart';
import 'package:saber/data/games/klondike.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/pages/games/card_widgets.dart';
import 'package:saber/pages/games/win_celebration.dart';

/// Klondike-Solitär: Karte antippen, dann Ziel antippen. Langes Drücken schickt eine Karte in die Ablage.
class SolitaerPage extends StatefulWidget {
  const SolitaerPage({super.key, this.seed});

  /// Feste Mischung (Tests).
  final int? seed;

  @override
  State<SolitaerPage> createState() => _SolitaerPageState();
}

class _SolitaerPageState extends State<SolitaerPage> with WidgetsBindingObserver {
  late Klondike _g;
  KPos? _sel;
  KHint? _hint;
  KPos? _dragging;
  var _wonShown = false;
  var _counted = false;
  var _startedAt = DateTime.now();

  Timer? _saveTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Ohne feste Mischung (also im echten Betrieb) die unterbrochene Partie fortsetzen.
    if (widget.seed != null || !_restore()) _new();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _saveTimer?.cancel();
    _persist();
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
    if (_g.won) {
      stows.solitaerSave.value = '';
      return;
    }
    stows.solitaerSave.value = jsonEncode({'g': _g.toJson(), 'sec': DateTime.now().difference(_startedAt).inSeconds, 'c': _counted});
  }

  bool _restore() {
    try {
      final raw = stows.solitaerSave.value;
      if (raw.isEmpty) return false;
      final j = jsonDecode(raw) as Map<String, dynamic>;
      final g = Klondike.fromJson(Map<String, dynamic>.from(j['g'] as Map));
      if (g == null || g.won) return false;
      _g = g;
      _sel = null;
      _hint = null;
      _dragging = null;
      _wonShown = false;
      _counted = j['c'] == true;
      _startedAt = DateTime.now().subtract(Duration(seconds: (j['sec'] as int?) ?? 0));
      return true;
    } on Object {
      return false;
    }
  }

  void _new() {
    _g = Klondike.deal(widget.seed == null ? Random() : Random(widget.seed), drawCount: stows.solitaerDraw.value == 3 ? 3 : 1);
    _sel = null;
    _hint = null;
    _dragging = null;
    _wonShown = false;
    _counted = false;
    _startedAt = DateTime.now();
  }

  bool _same(KPos? a, KPos b) {
    if (a == null) return false;
    return switch ((a, b)) {
      (KWaste(), KWaste()) => true,
      (KTableau x, KTableau y) => x.col == y.col && x.index == y.index,
      (KFoundation x, KFoundation y) => x.suit == y.suit,
      _ => false,
    };
  }

  /// Zählt das Spiel beim ersten Zug als begonnen.
  void _markPlayed() {
    if (_counted) return;
    _counted = true;
    final g = GameStats.parse(stows.gameStats.value)..solStarted(_g.drawCount);
    stows.gameStats.value = g.toJson();
  }

  void _after() {
    GameSound.play('card');
    _markPlayed();
    if (_g.won && !_wonShown) {
      _wonShown = true;
      final seconds = DateTime.now().difference(_startedAt).inSeconds;
      final stats = GameStats.parse(stows.gameStats.value);
      final r = stats.solWon(_g.drawCount, seconds: seconds, moves: _g.moves);
      stows.gameStats.value = stats.toJson();
      final rec = stats.solFor(_g.drawCount);
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        final again = await showWinCelebration(
          context,
          title: 'Gewonnen!',
          badge: r.newBestTime && r.newBestMoves
              ? 'Neue Bestzeit und wenigste Züge!'
              : r.newBestTime
              ? 'Neue Bestzeit!'
              : r.newBestMoves
              ? 'Neuer Rekord bei den Zügen!'
              : null,
          lines: [
            'Geschafft in ${_g.moves} Zügen und ${GameStats.formatSeconds(seconds)}.',
            'Bestzeit: ${GameStats.formatSeconds(rec.bestSeconds ?? seconds)} · wenigste Züge: ${rec.bestMoves ?? _g.moves}',
            'Gewonnen: ${rec.won} von ${rec.played}',
          ],
          againKey: const Key('solitaer-again'),
        );
        if (again == true && mounted) setState(_new);
      });
    }
  }

  void _tap(KPos p) {
    setState(() {
      _hint = null;
      final s = _sel;
      if (s != null) {
        if (_same(s, p)) {
          _sel = null;
          return;
        }
        final to = switch (p) {
          KTableau(:final col) => KTableau(col),
          _ => p,
        };
        if (_g.move(s, to)) {
          _sel = null;
          _after();
          return;
        }
      }
      if (_canPick(p) && _smartMove(p)) {
        _sel = null;
        _after();
        return;
      }
      _sel = _canPick(p) ? p : null;
    });
  }

  /// Ein Tipp genügt: Die Karte geht selbst dorthin, wo sie hingehört
  /// (zuerst in die Ablage, dann auf eine passende Spalte). Liefert, ob etwas bewegt wurde.
  bool _smartMove(KPos p) {
    if (p is KFoundation) return false;
    if (_g.autoToFoundation(p)) return true;
    final cards = _g.cardsAt(p);
    if (cards == null || cards.isEmpty) return false;
    for (var c = 0; c < _g.tableau.length; c++) {
      if (p is KTableau && p.col == c) continue;
      if (_g.tableau[c].isEmpty) continue; // leere Spalten nur per Hand: sonst wandern Könige sinnlos hin und her
      if (!_g.canMove(p, KTableau(c))) continue;
      if (p is KTableau) {
        // Nur sinnvolle Umzüge: Es muss eine verdeckte Karte frei werden.
        final idx = p.index < 0 ? _g.tableau[p.col].length - 1 : p.index;
        if (idx == 0 || _g.tableau[p.col][idx - 1].up) continue;
      }
      return _g.move(p, KTableau(c));
    }
    return false;
  }

  bool _canPick(KPos p) => switch (p) {
    KWaste() => _g.waste.isNotEmpty,
    KTableau(:final col, :final index) => index >= 0 && index < _g.tableau[col].length && _g.tableau[col][index].up,
    KFoundation(:final suit) => _g.foundation[suit]! > 0,
  };

  void _auto(KPos p) {
    setState(() {
      _hint = null;
      if (_g.autoToFoundation(p)) _after();
      _sel = null;
    });
  }

  void _draw() {
    setState(() {
      _hint = null;
      _g.draw();
      GameSound.play('card', volume: 0.45);
      _markPlayed();
      _sel = null;
    });
  }

  void _undo() {
    setState(() {
      _hint = null;
      _g.undo();
      _sel = null;
    });
  }

  /// Karte(n) loslassen auf [to].
  void _drop(KPos from, KPos to) {
    setState(() {
      _hint = null;
      _sel = null;
      _dragging = null;
      if (_g.move(from, to)) _after();
    });
  }

  String _hintText(KHint h) {
    if (h.isDraw) return 'Tipp: Zieh vom Stapel.';
    final c = _g.cardsAt(h.from!)!.first.card;
    final to = h.to!;
    if (to is KFoundation) return 'Tipp: $c in die Ablage legen.';
    final col = (to as KTableau).col;
    final top = _g.tableau[col].isEmpty ? null : _g.tableau[col].last.card;
    return top == null ? 'Tipp: $c in die leere Spalte legen.' : 'Tipp: $c auf $top legen.';
  }

  void _showHint() {
    final h = _g.hint();
    final m = ScaffoldMessenger.of(context)..clearSnackBars();
    setState(() {
      _sel = null;
      _hint = h;
    });
    m.showSnackBar(SnackBar(content: Text(h == null ? 'Kein sinnvoller Zug mehr. Nimm einen Zug zurück oder starte neu.' : _hintText(h)), duration: const Duration(seconds: 4)));
  }

  bool _isHintFrom(KPos p) {
    final h = _hint;
    if (h == null || h.isDraw) return false;
    final f = h.from!;
    if (p is KTableau && f is KTableau) return p.col == f.col && p.index == f.index;
    return _same(f, p);
  }

  /// Karte mit Tippen, langem Drücken (Ablage) und Ziehen.
  Widget _card(KCard k, double w, KPos pos, {bool selected = false, bool hidden = false, Widget? dragGroup}) {
    if (!k.up) return CardBack(width: w);
    final face = CardFace(k.card, width: w, selected: selected, hinted: _isHintFrom(pos));
    final tapper = GestureDetector(onTap: () => _tap(pos), onLongPress: () => _auto(pos), child: face);
    return Opacity(
      opacity: hidden ? 0 : 1,
      child: Draggable<KPos>(
        data: pos,
        feedback: Material(type: MaterialType.transparency, child: dragGroup ?? face),
        childWhenDragging: const SizedBox.shrink(),
        onDragStarted: () => setState(() {
          _sel = null;
          _hint = null;
          _dragging = pos;
        }),
        onDragEnd: (_) => setState(() => _dragging = null),
        child: tapper,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF1B5E20),
      appBar: AppBar(
        title: Text('Solitär · ${_g.moves} Züge'),
        actions: [ScrollActions(children: [
          IconButton(key: const Key('solitaer-hint'), tooltip: 'Tipp', icon: const Icon(Icons.lightbulb_outline), onPressed: _g.won ? null : _showHint),
          IconButton(key: const Key('solitaer-undo'), tooltip: 'Zug zurück', icon: const Icon(Icons.undo), onPressed: _g.canUndo ? _undo : null),
          PopupMenuButton<String>(
            key: const Key('solitaer-menu'),
            onSelected: (v) async {
              if (v == 'new') setState(_new);
              if (v == 'stats') await showGameStats(context);
              if (v == 'draw1' || v == 'draw3') {
                stows.solitaerDraw.value = v == 'draw3' ? 3 : 1;
                setState(_new);
              }
              if (v == 'back') {
                final id = await showImageLibrary(context, current: stows.cardBackImage.value);
                if (id != null) stows.cardBackImage.value = id;
              }
            },
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'new', child: Text('Neues Spiel')),
              PopupMenuItem(value: 'draw1', child: Text('${stows.solitaerDraw.value == 3 ? '' : '✓ '}1 Karte ziehen (neues Spiel)')),
              PopupMenuItem(value: 'draw3', child: Text('${stows.solitaerDraw.value == 3 ? '✓ ' : ''}3 Karten ziehen (neues Spiel)')),
              const PopupMenuItem(value: 'back', child: Text('Kartenrücken wählen …')),
              const PopupMenuItem(value: 'stats', child: Text('Bestenliste …')),
            ],
          ),
        ])],
      ),
      body: LayoutBuilder(
        builder: (context, box) {
          const gap = 6.0;
          final w = solitaerCardWidth(box.maxWidth, box.maxHeight);
          final h = w * 1.4;
          final tableW = w * 7 + gap * 8;
          return SingleChildScrollView(
            padding: const EdgeInsets.all(gap),
            child: Align(
              alignment: Alignment.topCenter,
              child: SizedBox(
                width: tableW - gap * 2,
                child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    GestureDetector(
                      key: const Key('solitaer-stock'),
                      onTap: _draw,
                      child: DecoratedBox(
                        decoration: BoxDecoration(borderRadius: BorderRadius.circular(8), border: _hint?.isDraw == true ? Border.all(color: Colors.lightBlueAccent, width: 3) : null),
                        child: _g.stock.isEmpty ? CardSlot(width: w, label: _g.waste.isEmpty ? null : '↻') : CardBack(width: w),
                      ),
                    ),
                    const SizedBox(width: gap),
                    _g.waste.isEmpty
                        ? CardSlot(width: w)
                        : _card(_g.waste.last, w, const KWaste(), selected: _same(_sel, const KWaste())),
                    const Spacer(),
                    DragTarget<KPos>(
                      onWillAcceptWithDetails: (d) => _foundationFor(d.data) != null,
                      onAcceptWithDetails: (d) {
                        final to = _foundationFor(d.data);
                        if (to != null) _drop(d.data, to);
                      },
                      builder: (context, cand, _) => Container(
                        decoration: cand.isEmpty ? null : BoxDecoration(border: Border.all(color: Colors.amber, width: 2), borderRadius: BorderRadius.circular(8)),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            for (final s in Suit.values)
                              Padding(
                                padding: const EdgeInsets.only(left: gap),
                                child: GestureDetector(
                                  key: Key('solitaer-found-${s.name}'),
                                  onTap: () => _tap(KFoundation(s)),
                                  child: _g.foundation[s] == 0
                                      ? CardSlot(width: w, label: s.symbol)
                                      : _card(KCard(PlayingCard(s, _g.foundation[s]!), up: true), w, KFoundation(s), selected: _same(_sel, KFoundation(s))),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: gap * 2),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (var c = 0; c < 7; c++) ...[
                      if (c > 0) const SizedBox(width: gap),
                      _column(c, w, h),
                    ],
                  ],
                ),
                SizedBox(height: h),
              ],
            ),
              ),
            ),
          );
        },
      ),
    );
  }

  KFoundation? _foundationFor(KPos from) {
    final cards = _g.cardsAt(from);
    if (cards == null || cards.length != 1) return null;
    final to = KFoundation(cards.first.card.suit);
    return _g.canMove(from, to) ? to : null;
  }

  Widget _column(int c, double w, double h) {
    final pile = _g.tableau[c];
    final tops = <double>[];
    var y = 0.0;
    for (final k in pile) {
      tops.add(y);
      y += k.up ? h * 0.3 : h * 0.12;
    }
    final total = pile.isEmpty ? h : tops.last + h;
    final hintTarget = _hint != null && !_hint!.isDraw && _hint!.to is KTableau && (_hint!.to as KTableau).col == c;
    final dragFrom = _dragging is KTableau && (_dragging as KTableau).col == c ? (_dragging as KTableau).index : null;
    final selFrom = _sel is KTableau && (_sel as KTableau).col == c ? (_sel as KTableau).index : null;

    Widget group(int i) => SizedBox(
      width: w,
      height: (pile.length - 1 - i) * h * 0.3 + h,
      child: Stack(
        children: [
          for (var j = i; j < pile.length; j++) Positioned(top: (j - i) * h * 0.3, child: CardFace(pile[j].card, width: w)),
        ],
      ),
    );

    return DragTarget<KPos>(
      onWillAcceptWithDetails: (d) => _g.canMove(d.data, KTableau(c)),
      onAcceptWithDetails: (d) => _drop(d.data, KTableau(c)),
      builder: (context, cand, _) => Container(
        width: w,
        height: total + h * 0.6,
        alignment: Alignment.topLeft,
        decoration: cand.isEmpty && !hintTarget ? null : BoxDecoration(border: Border.all(color: hintTarget ? Colors.lightBlueAccent : Colors.amber, width: 2), borderRadius: BorderRadius.circular(8)),
        child: pile.isEmpty
            ? GestureDetector(key: Key('solitaer-col-$c'), onTap: () => _tap(KTableau(c)), child: CardSlot(width: w, label: 'K'))
            : Stack(
                children: [
                  for (var i = 0; i < pile.length; i++)
                    Positioned(
                      top: tops[i],
                      child: KeyedSubtree(
                        key: Key('solitaer-$c-$i'),
                        child: _card(
                          pile[i],
                          w,
                          KTableau(c, i),
                          selected: selFrom != null && selFrom >= 0 && i >= selFrom,
                          hidden: dragFrom != null && i > dragFrom,
                          dragGroup: pile[i].up ? group(i) : null,
                        ),
                      ),
                    ),
                ],
              ),
      ),
    );
  }
}

/// Kartenbreite: im Hochformat bestimmt die Breite (7 Spalten), im Querformat begrenzt die Höhe,
/// damit Ablage-Reihe und der Anfang der Spalten ohne Scrollen auf den Bildschirm passen.
double solitaerCardWidth(double maxWidth, double maxHeight, {double gap = 6}) {
  final byWidth = (maxWidth - gap * 8) / 7;
  if (!maxHeight.isFinite || maxHeight <= 0) return byWidth;
  final byHeight = maxHeight * 0.24 / 1.4;
  return byWidth < byHeight ? byWidth : byHeight;
}
