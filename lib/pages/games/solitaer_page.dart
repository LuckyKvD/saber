import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:saber/data/custom_images.dart';
import 'package:saber/data/games/cards.dart';
import 'package:saber/data/games/klondike.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/pages/games/card_widgets.dart';

/// Klondike-Solitär: Karte antippen, dann Ziel antippen. Langes Drücken schickt eine Karte in die Ablage.
class SolitaerPage extends StatefulWidget {
  const SolitaerPage({super.key, this.seed});

  /// Feste Mischung (Tests).
  final int? seed;

  @override
  State<SolitaerPage> createState() => _SolitaerPageState();
}

class _SolitaerPageState extends State<SolitaerPage> {
  late Klondike _g;
  KPos? _sel;
  var _wonShown = false;

  @override
  void initState() {
    super.initState();
    _new();
    CustomImages.instance.load();
    CustomImages.instance.addListener(_refresh);
  }

  @override
  void dispose() {
    CustomImages.instance.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  void _new() {
    _g = Klondike.deal(widget.seed == null ? Random() : Random(widget.seed), drawCount: stows.solitaerDraw.value == 3 ? 3 : 1);
    _sel = null;
    _wonShown = false;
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

  void _after() {
    if (_g.won && !_wonShown) {
      _wonShown = true;
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        final again = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: const Text('Gewonnen!'),
            content: Text('Geschafft in ${_g.moves} Zügen.'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Schließen')),
              FilledButton(key: const Key('solitaer-again'), onPressed: () => Navigator.pop(c, true), child: const Text('Neues Spiel')),
            ],
          ),
        );
        if (again == true && mounted) setState(_new);
      });
    }
  }

  void _tap(KPos p) {
    setState(() {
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
      _sel = _canPick(p) ? p : null;
    });
  }

  bool _canPick(KPos p) => switch (p) {
    KWaste() => _g.waste.isNotEmpty,
    KTableau(:final col, :final index) => index >= 0 && index < _g.tableau[col].length && _g.tableau[col][index].up,
    KFoundation(:final suit) => _g.foundation[suit]! > 0,
  };

  void _auto(KPos p) {
    setState(() {
      if (_g.autoToFoundation(p)) _after();
      _sel = null;
    });
  }

  void _draw() {
    setState(() {
      _g.draw();
      _sel = null;
    });
  }

  void _undo() {
    setState(() {
      _g.undo();
      _sel = null;
    });
  }

  Widget _card(KCard k, double w, KPos pos, {bool selected = false}) {
    final face = k.up ? CardFace(k.card, width: w, selected: selected) : CardBack(width: w);
    if (!k.up) return face;
    return GestureDetector(onTap: () => _tap(pos), onLongPress: () => _auto(pos), child: face);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF1B5E20),
      appBar: AppBar(
        title: Text('Solitär · ${_g.moves} Züge'),
        actions: [
          IconButton(key: const Key('solitaer-undo'), tooltip: 'Zug zurück', icon: const Icon(Icons.undo), onPressed: _g.canUndo ? _undo : null),
          PopupMenuButton<String>(
            key: const Key('solitaer-menu'),
            onSelected: (v) async {
              if (v == 'new') setState(_new);
              if (v == 'draw1' || v == 'draw3') {
                stows.solitaerDraw.value = v == 'draw3' ? 3 : 1;
                setState(_new);
              }
              if (v == 'back') {
                final m = await CustomImages.instance.pick(ImageSlot.cardBack);
                if (m != null && mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
              }
              if (v == 'backclear') await CustomImages.instance.clear(ImageSlot.cardBack);
            },
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'new', child: Text('Neues Spiel')),
              PopupMenuItem(value: 'draw1', child: Text('${stows.solitaerDraw.value == 3 ? '' : '✓ '}1 Karte ziehen (neues Spiel)')),
              PopupMenuItem(value: 'draw3', child: Text('${stows.solitaerDraw.value == 3 ? '✓ ' : ''}3 Karten ziehen (neues Spiel)')),
              const PopupMenuItem(value: 'back', child: Text('Kartenrücken hochladen …')),
              if (CustomImages.instance.has(ImageSlot.cardBack)) const PopupMenuItem(value: 'backclear', child: Text('Kartenrücken entfernen')),
            ],
          ),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, box) {
          const gap = 6.0;
          final w = (box.maxWidth - gap * 8) / 7;
          final h = w * 1.4;
          return SingleChildScrollView(
            padding: const EdgeInsets.all(gap),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    GestureDetector(
                      key: const Key('solitaer-stock'),
                      onTap: _draw,
                      child: _g.stock.isEmpty ? CardSlot(width: w, label: _g.waste.isEmpty ? null : '↻') : CardBack(width: w),
                    ),
                    const SizedBox(width: gap),
                    _g.waste.isEmpty
                        ? CardSlot(width: w)
                        : _card(_g.waste.last, w, const KWaste(), selected: _same(_sel, const KWaste())),
                    const Spacer(),
                    for (final s in Suit.values) ...[
                      Padding(
                        padding: const EdgeInsets.only(left: gap),
                        child: GestureDetector(
                          key: Key('solitaer-found-${s.name}'),
                          onTap: () => _tap(KFoundation(s)),
                          child: _g.foundation[s] == 0
                              ? CardSlot(width: w, label: s.symbol)
                              : CardFace(PlayingCard(s, _g.foundation[s]!), width: w, selected: _same(_sel, KFoundation(s))),
                        ),
                      ),
                    ],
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
          );
        },
      ),
    );
  }

  Widget _column(int c, double w, double h) {
    final pile = _g.tableau[c];
    if (pile.isEmpty) {
      return GestureDetector(key: Key('solitaer-col-$c'), onTap: () => _tap(KTableau(c)), child: CardSlot(width: w, label: 'K'));
    }
    final tops = <double>[];
    var y = 0.0;
    for (final k in pile) {
      tops.add(y);
      y += k.up ? h * 0.3 : h * 0.12;
    }
    final total = tops.last + h;
    return SizedBox(
      width: w,
      height: total,
      child: Stack(
        children: [
          for (var i = 0; i < pile.length; i++)
            Positioned(
              top: tops[i],
              child: KeyedSubtree(
                key: Key('solitaer-$c-$i'),
                child: _card(pile[i], w, KTableau(c, i), selected: _same(_sel, KTableau(c, i)) || (_sel is KTableau && (_sel as KTableau).col == c && i > (_sel as KTableau).index && (_sel as KTableau).index >= 0)),
              ),
            ),
        ],
      ),
    );
  }
}
