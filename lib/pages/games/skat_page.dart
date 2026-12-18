import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:saber/components/image_library_sheet.dart';
import 'package:saber/components/scroll_actions.dart';
import 'package:saber/data/games/cards.dart';
import 'package:saber/data/games/game_sound.dart';
import 'package:saber/data/games/game_stats.dart';
import 'package:saber/data/games/skat.dart';
import 'package:saber/data/games/skat_ai.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/pages/games/card_widgets.dart';
import 'package:saber/pages/games/game_rules.dart';
import 'package:saber/pages/games/maumau_page.dart';
import 'package:saber/pages/games/win_celebration.dart';

/// Skat am Dreiertisch nach der Internationalen Skatordnung (Turnierwertung): du gegen zwei Computerspieler.
class SkatPage extends StatefulWidget {
  const SkatPage({super.key, this.seed, this.aiDelay = const Duration(milliseconds: 1400)});

  /// Feste Mischung (Tests).
  final int? seed;

  /// Wartezeit zwischen Handlungen der Computerspieler.
  final Duration aiDelay;

  @override
  State<SkatPage> createState() => _SkatPageState();
}

class _SkatPageState extends State<SkatPage> with WidgetsBindingObserver {
  late SkatGame _g;
  var _series = SkatSeries();
  late List<String> _names;
  final _rnd = Random();
  late Random _dealRnd;
  var _running = false;
  var _ended = false;
  var _disposed = false;
  SkatKind? _aiKind;
  final Set<PlayingCard> _sel = {};
  var _schneider = false;
  var _schwarz = false;
  Timer? _saveTimer;

  String get _myName {
    final n = stows.maumauName.value.trim();
    return n.isEmpty ? 'Du' : n;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _dealRnd = widget.seed == null ? _rnd : Random(widget.seed);
    final resumed = widget.seed == null && _restore();
    if (!resumed) _newNames();
    if (!resumed || _ended) {
      _deal();
    }
    // Der Computer fängt an, wenn er dran ist (neues oder fortgesetztes Spiel).
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_runAi()));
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

  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 400), _persist);
  }

  void _persist() {
    if (widget.seed != null) return;
    stows.skatSave.value = jsonEncode({'s': _series.toJson(), 'n': _names, if (!_g.over) 'g': _g.toJson()});
  }

  bool _restore() {
    try {
      final raw = stows.skatSave.value;
      if (raw.isEmpty) return false;
      final j = jsonDecode(raw) as Map<String, dynamic>;
      _series = SkatSeries.fromJson(j['s']);
      final n = j['n'];
      if (n is List && n.length == 3) {
        _names = [for (final e in n) e.toString()];
      } else {
        _newNames();
      }
      _names[0] = _myName;
      final gj = j['g'];
      if (gj is Map) {
        final g = SkatGame.fromJson(Map<String, dynamic>.from(gj));
        if (g != null && !g.over) {
          _g = g;
          _names[0] = g.names[0];
          _ended = false;
          return true;
        }
      }
      _ended = true; // keine laufende Partie: neu geben
      return true;
    } on Object {
      return false;
    }
  }

  void _newNames() {
    final pool = List.of(maumauFantasyNames)..shuffle(_dealRnd);
    _names = [_myName, pool[0], pool[1]];
  }

  void _deal() {
    _names[0] = _myName;
    _g = SkatGame.deal(_dealRnd, List.of(_names), dealer: _series.dealer);
    _ended = false;
    _aiKind = null;
    _sel.clear();
    _schneider = false;
    _schwarz = false;
  }

  void _nextGame() {
    setState(_deal);
    unawaited(_runAi());
  }

  Future<void> _newSeries() async {
    final ok = await showDialog<bool>(
      useRootNavigator: false,
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Neue Serie beginnen?'),
        content: const Text('Die Spielliste wird geleert. Der Punktestand dieser Serie wird in der Bestenliste als beste Serie gemerkt, falls er der höchste ist.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Abbrechen')),
          FilledButton(key: const Key('skat-new-series-ok'), onPressed: () => Navigator.pop(c, true), child: const Text('Neue Serie')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    if (_series.games >= 3) {
      final s = GameStats.parse(stows.gameStats.value)..skatSeriesDone(_series.points[0]);
      stows.gameStats.value = s.toJson();
    }
    setState(() {
      _series = SkatSeries();
      _newNames();
      _deal();
    });
    unawaited(_runAi());
  }

  // ---------------------------------------------------------------- Computer

  SkatKind _kindForAi(SkatGame g) {
    if (_aiKind != null && g.canAnnounce(_aiKind!)) return _aiKind!;
    final cards = [...g.hands[g.declarer], ...g.discarded];
    final k = SkatAi.chooseGame(cards, g.bid).kind;
    if (g.canAnnounce(k)) return k;
    return SkatKind.clubs;
  }

  void _aiStep(SkatGame g, int a) {
    switch (g.phase) {
      case SkatPhase.bidding:
        SkatAi.bidStep(g, g.hands[a]);
      case SkatPhase.skatChoice:
        g.takeSkat();
      case SkatPhase.discard:
        final pick = SkatAi.chooseGame(g.hands[a], g.bid);
        _aiKind = pick.kind;
        g.discard(pick.discard);
      case SkatPhase.announce:
        g.announce(_kindForAi(g));
      case SkatPhase.play:
        final c = SkatAi.chooseCard(g, a);
        g.play(a, c);
        GameSound.play('card');
      case SkatPhase.finished:
        break;
    }
  }

  Future<void> _runAi() async {
    if (_running) return;
    _running = true;
    try {
      while (!_disposed && !_g.over && _g.actor != 0) {
        final g = _g;
        final a = g.actor;
        await Future<void>.delayed(widget.aiDelay);
        if (_disposed || !identical(g, _g)) return;
        setState(() => _aiStep(g, a));
      }
    } finally {
      _running = false;
    }
    _checkEnd();
  }

  void _after() {
    _checkEnd();
    unawaited(_runAi());
  }

  // ---------------------------------------------------------------- Ende

  void _checkEnd() {
    if (_disposed || !_g.over || _ended) return;
    _ended = true;
    final g = _g;
    _series.add(g);
    final role = g.passedOut ? 2 : (g.declarer == 0 ? 0 : 1);
    final r = g.result;
    final won = role == 0 ? (r?.won ?? false) : (role == 1 ? !(r?.won ?? true) : false);
    final pts = g.scores()[0];
    final stats = GameStats.parse(stows.gameStats.value)
      ..skatDone(kind: g.kind?.index ?? -1, value: r?.value ?? 0, role: role, won: won, points: pts);
    stows.gameStats.value = stats.toJson();
    _persist();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      await _showResult(g, role, won, pts);
    });
  }

  Future<void> _showResult(SkatGame g, int role, bool won, int pts) async {
    final r = g.result;
    final lines = <String>[];
    String title;
    if (g.passedOut) {
      title = 'Eingepasst';
      lines.add('Niemand wollte spielen. Das Spiel zählt, aber ohne Punkte.');
    } else {
      final decl = g.names[g.declarer];
      final kindText = '${r!.kind.label}${r.hand ? ' Hand' : ''}';
      if (role == 0) {
        title = r.won ? 'Du gewinnst: $kindText' : 'Verloren: $kindText';
      } else {
        title = r.won ? '$decl gewinnt: $kindText' : '$decl verliert: $kindText';
      }
      lines
        ..add(r.kind == SkatKind.nullGame ? 'Stiche des Alleinspielers: ${r.declarerTricks}' : 'Augen des Alleinspielers: ${r.declarerAugen}')
        ..addAll(r.notes)
        ..add('Spielwert ${r.value}${r.won ? '' : ' (verloren)'} · Alleinspieler ${r.declarerScore > 0 ? '+' : ''}${r.declarerScore}${r.opponentScore > 0 ? ' · Gegenspieler je +${r.opponentScore}' : ''}')
        ..add(g.tookSkat ? 'Gedrückt: ${g.discarded.join(' ')}' : 'Skat: ${g.skat.join(' ')}');
    }
    lines.add('Du: ${pts > 0 ? '+' : ''}$pts Punkte');
    final table = [
      for (var i = 0; i < 3; i++) '${g.names[i]}: ${_series.points[i]}',
    ];
    final big = (role == 0 && (r?.won ?? false)) || (role == 1 && !(r?.won ?? true));
    if (big && !g.passedOut) {
      final again = await showWinCelebration(
        context,
        title: title,
        lines: [...lines, '', 'Spielliste (${_series.games} Spiele):', ...table],
        againKey: const Key('skat-again'),
      );
      if (again == true && mounted) _nextGame();
      return;
    }
    final again = await showDialog<bool>(
      useRootNavigator: false,
      context: context,
      builder: (c) => AlertDialog(
        key: const Key('skat-result'),
        title: Text(title),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final l in lines) Text(l),
              const SizedBox(height: 10),
              Text('Spielliste nach ${_series.games} Spielen', style: const TextStyle(fontWeight: FontWeight.bold)),
              for (final t in table) Text(t),
            ],
          ),
        ),
        actions: [
          TextButton(key: const Key('skat-result-close'), onPressed: () => Navigator.pop(c, false), child: const Text('Schließen')),
          FilledButton(key: const Key('skat-result-next'), onPressed: () => Navigator.pop(c, true), child: const Text('Nächstes Spiel')),
        ],
      ),
    );
    if (again == true && mounted) _nextGame();
  }

  // ---------------------------------------------------------------- Menschliche Handlungen

  void _humanBid() {
    setState(_g.call);
    _after();
  }

  void _humanPassCall() {
    setState(_g.passCall);
    _after();
  }

  void _humanHold() {
    setState(_g.hold);
    _after();
  }

  void _humanPassHear() {
    setState(_g.passHear);
    _after();
  }

  void _forcedPlay() {
    setState(_g.forcedPlay);
    _after();
  }

  void _forcedPass() {
    setState(_g.forcedPass);
    _after();
  }

  void _take() {
    setState(_g.takeSkat);
  }

  void _hand() {
    setState(() {
      _g.playHand();
      _schneider = false;
      _schwarz = false;
    });
  }

  void _discard() {
    if (_sel.length != 2) return;
    setState(() {
      _g.discard(_sel.toList());
      _sel.clear();
    });
  }

  void _announce(SkatKind k) {
    setState(() {
      _g.announce(k, schneider: _schneider || _schwarz, schwarz: _schwarz);
      GameSound.play('card');
    });
    _after();
  }

  void _tapCard(PlayingCard c) {
    if (_g.over) return;
    if (_g.phase == SkatPhase.discard && _g.declarer == 0) {
      setState(() {
        if (!_sel.remove(c) && _sel.length < 2) _sel.add(c);
      });
      return;
    }
    if (_g.phase != SkatPhase.play || _g.current != 0) return;
    if (!_g.legalCards(0).contains(c)) return;
    setState(() {
      _g.play(0, c);
      GameSound.play('card');
    });
    _after();
  }

  // ---------------------------------------------------------------- Anzeige

  String _seat(int p) {
    if (p == _g.forehand) return 'Vorhand';
    if (p == _g.middlehand) return 'Mittelhand';
    return 'Hinterhand';
  }

  String get _status {
    final g = _g;
    final n = g.names;
    switch (g.phase) {
      case SkatPhase.bidding:
        if (g.forced) {
          return g.actor == 0 ? 'Alle haben gepasst. Spielst du mit 18 oder passt du ein?' : '${n[g.actor]} überlegt …';
        }
        if (g.actor != 0) return '${n[g.actor]} reizt …';
        return g.awaitingHear ? '${n[g.caller]} sagt ${g.bid}. Hältst du?' : 'Du bist dran mit Reizen.';
      case SkatPhase.skatChoice:
        return g.declarer == 0 ? 'Du spielst (Reizwert ${g.bid}). Skat aufnehmen oder aus der Hand spielen?' : '${n[g.declarer]} spielt mit ${g.bid} …';
      case SkatPhase.discard:
        return g.declarer == 0 ? 'Tippe zwei Karten zum Drücken an (blau = Skat).' : '${n[g.declarer]} drückt …';
      case SkatPhase.announce:
        return g.declarer == 0 ? 'Sag dein Spiel an${g.hand ? ' (Schneider oder Schwarz nur bei Hand)' : ''}.' : '${n[g.declarer]} sagt an …';
      case SkatPhase.play:
        return g.current == 0 ? 'Du bist dran.' : '${n[g.current]} spielt …';
      case SkatPhase.finished:
        return g.passedOut ? 'Eingepasst.' : 'Spiel beendet.';
    }
  }

  List<PlayingCard> _sorted(List<PlayingCard> cards) {
    final k = _g.kind ?? SkatKind.grand;
    return List.of(cards)
      ..sort((a, b) {
        final ga = Skat.group(a, k), gb = Skat.group(b, k);
        if (ga != gb) return gb.compareTo(ga);
        return Skat.power(b, k).compareTo(Skat.power(a, k));
      });
  }

  Widget _opponent(int p) {
    final g = _g;
    final active = !g.over && g.actor == p;
    final isDecl = g.declarer == p && g.phase != SkatPhase.bidding;
    return Expanded(
      child: Container(
        key: Key('skat-opp-$p'),
        margin: const EdgeInsets.symmetric(horizontal: 4),
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(
          color: Colors.black26,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: active ? Colors.amber : Colors.transparent, width: 2),
        ),
        child: Column(
          children: [
            Text(g.names[p], textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 12)),
            Text('${_seat(p)}${g.dealer == p ? ' · Geber' : ''}', style: const TextStyle(color: Colors.white60, fontSize: 11)),
            const SizedBox(height: 2),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const CardBack(width: 30),
                const SizedBox(width: 6),
                Text('× ${g.hands[p].length}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
              ],
            ),
            if (isDecl) const Text('Alleinspieler', style: TextStyle(color: Colors.amber, fontSize: 12, fontWeight: FontWeight.bold)),
            if (g.phase == SkatPhase.play || g.over) Text('Stiche: ${g.tricksWon[p]}', style: const TextStyle(color: Colors.white70, fontSize: 11)),
          ],
        ),
      ),
    );
  }

  Widget _trickArea(double cw) {
    final g = _g;
    final cards = g.trick.isNotEmpty ? g.trick : g.lastTrick;
    final players = g.trick.isNotEmpty ? g.trickPlayers : g.lastTrickPlayers;
    if (cards.isEmpty) return SizedBox(height: cw * 1.4 + 20);
    return Opacity(
      opacity: g.trick.isNotEmpty ? 1 : 0.55,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            key: const Key('skat-trick'),
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var i = 0; i < cards.length; i++)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Column(
                    children: [
                      CardFace(cards[i], width: cw),
                      Text(players[i] == 0 ? 'Du' : g.names[players[i]].split(' ').first, style: const TextStyle(color: Colors.white70, fontSize: 11)),
                    ],
                  ),
                ),
            ],
          ),
          if (g.trick.isEmpty && g.lastTrickWinner >= 0) Text('Letzter Stich: ${g.lastTrickWinner == 0 ? 'du' : g.names[g.lastTrickWinner]}', style: const TextStyle(color: Colors.white70, fontSize: 11)),
        ],
      ),
    );
  }

  Widget _controls() {
    final g = _g;
    final children = <Widget>[];
    if (g.over) {
      children.add(FilledButton(key: const Key('skat-next'), onPressed: _nextGame, child: const Text('Nächstes Spiel')));
    } else if (g.actor == 0) {
      switch (g.phase) {
        case SkatPhase.bidding:
          if (g.forced) {
            children
              ..add(FilledButton(key: const Key('skat-forced-play'), onPressed: _forcedPlay, child: const Text('Spielen (18)')))
              ..add(OutlinedButton(key: const Key('skat-forced-pass'), onPressed: _forcedPass, style: _light, child: const Text('Einpassen')));
          } else if (g.awaitingHear) {
            children
              ..add(FilledButton(key: const Key('skat-hold'), onPressed: _humanHold, child: Text('Ja, ${g.bid}')))
              ..add(OutlinedButton(key: const Key('skat-pass'), onPressed: _humanPassHear, style: _light, child: const Text('Weg')));
          } else {
            final next = g.nextCall;
            if (next != null) children.add(FilledButton(key: const Key('skat-call'), onPressed: _humanBid, child: Text('Sage $next')));
            children.add(OutlinedButton(key: const Key('skat-pass'), onPressed: _humanPassCall, style: _light, child: const Text('Weg')));
          }
        case SkatPhase.skatChoice:
          children
            ..add(FilledButton(key: const Key('skat-take'), onPressed: _take, child: const Text('Skat aufnehmen')))
            ..add(OutlinedButton(key: const Key('skat-hand'), onPressed: _hand, style: _light, child: const Text('Hand spielen')));
        case SkatPhase.discard:
          children.add(FilledButton(key: const Key('skat-discard'), onPressed: _sel.length == 2 ? _discard : null, child: Text('Drücken (${_sel.length}/2)')));
        case SkatPhase.announce:
          for (final k in SkatKind.values) {
            final ok = g.canAnnounce(k);
            children.add(FilledButton.tonal(key: Key('skat-kind-${k.name}'), onPressed: ok ? () => _announce(k) : null, child: Text(k.label)));
          }
          if (g.hand) {
            children
              ..add(
                FilterChip(
                  key: const Key('skat-schneider'),
                  label: const Text('Schneider'),
                  selected: _schneider || _schwarz,
                  onSelected: (v) => setState(() {
                    _schneider = v;
                    if (!v) _schwarz = false;
                  }),
                ),
              )
              ..add(
                FilterChip(
                  key: const Key('skat-schwarz'),
                  label: const Text('Schwarz'),
                  selected: _schwarz,
                  onSelected: (v) => setState(() {
                    _schwarz = v;
                    if (v) _schneider = true;
                  }),
                ),
              );
          }
        case SkatPhase.play || SkatPhase.finished:
          break;
      }
    }
    if (children.isEmpty) return const SizedBox(height: 8);
    return Wrap(alignment: WrapAlignment.center, spacing: 8, runSpacing: 6, children: children);
  }

  static final _light = OutlinedButton.styleFrom(foregroundColor: Colors.white, side: const BorderSide(color: Colors.white70));

  @override
  Widget build(BuildContext context) {
    final g = _g;
    final myHand = _sorted(g.hands[0]);
    return Scaffold(
      backgroundColor: const Color(0xFF1B5E20),
      appBar: AppBar(
        title: const Text('Skat'),
        actions: [
          ScrollActions(
            children: [
              IconButton(key: const Key('skat-rules-btn'), tooltip: 'Regeln', icon: const Icon(Icons.help_outline), onPressed: () => showGameRules(context, 'skat', 'Skat')),
              PopupMenuButton<String>(
                key: const Key('skat-menu'),
                onSelected: (v) async {
                  if (v == 'series') {
                    await _newSeries();
                  } else if (v == 'stats') {
                    await showGameStats(context);
                  } else if (v == 'back') {
                    final id = await showImageLibrary(context, current: stows.cardBackImage.value);
                    if (id != null) stows.cardBackImage.value = id;
                  }
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'series', child: Text('Neue Serie …')),
                  PopupMenuItem(value: 'back', child: Text('Kartenrücken wählen …')),
                  PopupMenuItem(value: 'stats', child: Text('Bestenliste …')),
                ],
              ),
            ],
          ),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, box) {
          final phone = box.maxWidth < 520;
          final cw = min(phone ? 62.0 : 96.0, (box.maxWidth - 40) / 4);
          const f = 0.5;
          final n = myHand.length;
          final hw = min(phone ? 78.0 : 110.0, (box.maxWidth - 24) / (f * (n - 1) + 1));
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 6, 4, 4),
                child: Row(children: [_opponent(1), _opponent(2)]),
              ),
              Container(
                key: const Key('skat-series'),
                margin: const EdgeInsets.symmetric(horizontal: 8),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(color: Colors.black26, borderRadius: BorderRadius.circular(8)),
                child: Text(
                  'Spiel ${_series.games + (g.over ? 0 : 1)} · ${[for (var i = 0; i < 3; i++) '${i == 0 ? 'Du' : g.names[i].split(' ').first} ${_series.points[i]}'].join(' · ')}',
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontSize: 12),
                ),
              ),
              Expanded(
                child: Center(
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (g.phase == SkatPhase.play || g.phase == SkatPhase.finished && !g.passedOut) _trickArea(cw),
                        if (g.phase == SkatPhase.play || g.phase == SkatPhase.finished && !g.passedOut)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(
                              '${g.kind!.label}${g.hand ? ' Hand' : ''}${g.schwarzAnn ? ', Schwarz angesagt' : g.schneiderAnn ? ', Schneider angesagt' : ''} · Alleinspieler: ${g.names[g.declarer]}',
                              key: const Key('skat-game-info'),
                              style: const TextStyle(color: Colors.amber, fontSize: 12),
                              textAlign: TextAlign.center,
                            ),
                          ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                          child: Text(
                            g.log.isEmpty ? '' : g.log.skip(max(0, g.log.length - 3)).join('\n'),
                            key: const Key('skat-log'),
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: Colors.white70, fontSize: 12),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                          child: Text(_status, key: const Key('skat-status'), textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                        ),
                        Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: _controls()),
                      ],
                    ),
                  ),
                ),
              ),
              Text('${g.names[0]} · ${_seat(0)}${g.dealer == 0 ? ' · Geber' : ''}${g.declarer == 0 && g.phase != SkatPhase.bidding ? ' · Alleinspieler' : ''}${g.phase == SkatPhase.play || g.over ? ' · Stiche: ${g.tricksWon[0]}' : ''}', style: const TextStyle(color: Colors.white70, fontSize: 12)),
              SizedBox(
                height: hw * 1.4 + 28,
                child: Center(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    child: Row(
                      children: [
                        for (var i = 0; i < n; i++)
                          Align(
                            alignment: Alignment.centerLeft,
                            widthFactor: i == n - 1 ? 1.0 : f,
                            child: GestureDetector(
                              key: Key('skat-card-${myHand[i].suit.name}-${myHand[i].rank}'),
                              onTap: () => _tapCard(myHand[i]),
                              child: _handCard(myHand[i], hw),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 6),
            ],
          );
        },
      ),
    );
  }

  Widget _handCard(PlayingCard c, double hw) {
    final g = _g;
    final inDiscard = g.phase == SkatPhase.discard && g.declarer == 0;
    final selected = _sel.contains(c);
    var dim = false;
    if (g.phase == SkatPhase.play && g.current == 0) dim = !g.legalCards(0).contains(c);
    final lift = selected ? -14.0 : (g.phase == SkatPhase.play && g.current == 0 && !dim ? -8.0 : 0.0);
    return Opacity(
      opacity: dim ? 0.5 : 1,
      child: Transform.translate(
        offset: Offset(0, lift),
        child: CardFace(c, width: hw, selected: selected, hinted: inDiscard && g.skat.contains(c) && !selected),
      ),
    );
  }
}
