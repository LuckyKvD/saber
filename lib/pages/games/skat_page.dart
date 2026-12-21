import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:saber/components/image_library_sheet.dart';
import 'package:saber/components/scroll_actions.dart';
import 'package:saber/data/games/cards.dart';
import 'package:saber/data/games/game_sound.dart';
import 'package:saber/data/games/game_voice.dart';
import 'package:saber/data/games/game_stats.dart';
import 'package:saber/data/image_library.dart';
import 'package:saber/data/games/skat.dart';
import 'package:saber/data/games/skat_ai.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/pages/games/card_widgets.dart';
import 'package:saber/pages/games/game_rules.dart';
import 'package:saber/pages/games/maumau_page.dart';
import 'package:saber/pages/games/skat_trainer_page.dart';
import 'package:saber/pages/games/win_celebration.dart';
import 'package:saber/components/theming/feder_context_menu.dart';

/// Skat am Dreiertisch nach der Internationalen Skatordnung (Turnierwertung): du gegen zwei Computerspieler.
class SkatPage extends StatefulWidget {
  const SkatPage({super.key, this.seed, this.aiDelay = const Duration(milliseconds: 1400), this.ai, this.trainerSamples = 48});

  /// Feste Mischung (Tests).
  final int? seed;

  /// Rechentiefe der Computerspieler. Ohne Angabe: stark im echten Spiel, nur Faustregeln mit fester Mischung (Tests).
  final SkatAiConfig? ai;

  /// Probespiele je Karte im Trainer.
  final int trainerSamples;

  /// Wartezeit zwischen Handlungen der Computerspieler.
  final Duration aiDelay;

  @override
  State<SkatPage> createState() => _SkatPageState();
}

class _SkatPageState extends State<SkatPage> with WidgetsBindingObserver {
  late SkatGame _g;
  var _series = SkatSeries();
  late List<String> _names;
  var _imgs = <int>[0, 0, 0];
  SkatGame? _last;
  final _rnd = Random();
  late Random _dealRnd;
  var _running = false;
  var _ended = false;
  var _disposed = false;
  SkatKind? _aiKind;
  final Set<PlayingCard> _sel = {};
  var _schneider = false;
  var _schwarz = false;
  var _ouvert = false;
  Timer? _saveTimer;

  SkatAiConfig get _cfg => widget.ai ?? (widget.seed != null ? SkatAiConfig.fast : SkatAiConfig.strong);

  String get _myName {
    final n = stows.maumauName.value.trim();
    return n.isEmpty ? 'Du' : n;
  }

  /// Namen und Bilder aus den Einstellungen. false, wenn der Spieler sie noch nie festgelegt hat.
  bool _loadPlayers() {
    try {
      final raw = stows.skatPlayers.value;
      if (raw.isEmpty) return false;
      final j = jsonDecode(raw) as Map<String, dynamic>;
      final n = j['n'], i = j['i'];
      if (n is! List || n.length != 3) return false;
      for (var k = 0; k < 3; k++) {
        final t = n[k].toString().trim();
        if (t.isNotEmpty) _names[k] = t;
      }
      if (i is List && i.length == 3) _imgs = [for (final e in i) e is int ? e : 0];
      return true;
    } on Object {
      return false;
    }
  }

  void _savePlayers() {
    stows.skatPlayers.value = jsonEncode({'n': _names, 'i': _imgs});
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _dealRnd = widget.seed == null ? _rnd : Random(widget.seed);
    _names = [_myName, '', ''];
    final havePlayers = _loadPlayers();
    _fillNames();
    final resumed = widget.seed == null && _restore();
    if (havePlayers) {
      for (var i = 0; i < 3; i++) {
        if (resumed && !_ended) _g.names[i] = _names[i];
      }
    }
    if (!resumed || _ended) {
      _deal();
    }
    if (!havePlayers && widget.seed == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_editPlayers(first: true));
      });
    }
    // Der Computer fängt an, wenn er dran ist (neues oder fortgesetztes Spiel).
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_runAi()));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _saveTimer?.cancel();
    _persist();
    unawaited(GameVoice.stop());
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
    _voiceSync();
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 400), _persist);
  }

  SkatGame? _voiceGame;
  int _voiceCount = 0;
  final Random _quipRnd = Random();

  /// Spricht neue Protokollzeilen (Reizen, Spielansage) und gelegentlich einen kleinen Spruch.
  void _voiceSync() {
    final g = _g;
    if (!identical(g, _voiceGame)) {
      _voiceGame = g;
      _voiceCount = g.log.length;
      return;
    }
    if (!stows.skatVoice.value) {
      _voiceCount = g.log.length;
      return;
    }
    while (_voiceCount < g.log.length) {
      final line = g.log[_voiceCount++];
      final seat = GameVoice.skatSeat(line, g.names);
      final t = GameVoice.skatLine(line, g.names);
      if (t != null) unawaited(GameVoice.speak(t, seat: seat));
      if (stows.skatQuips.value) {
        final ev = line.contains('Schneider angesagt')
            ? 'schneider'
            : line.contains('Schwarz angesagt')
            ? 'schwarz'
            : line.contains('spielt Grand')
            ? 'grand'
            : line.contains('spielt Null')
            ? 'null'
            : line.contains('Ramsch') && line.startsWith('Alle')
            ? 'ramsch'
            : line.endsWith('Kontra!')
            ? 'kontra'
            : line == 'Eingepasst'
            ? 'passedOut'
            : null;
        final q = ev == null ? null : GameVoice.skatQuip(ev, _quipRnd);
        if (q != null) unawaited(GameVoice.speak(q, seat: seat));
      }
    }
  }

  void _persist() {
    if (widget.seed != null) return;
    stows.skatSave.value = jsonEncode({'s': _series.toJson(), 'n': _names, if (!_g.over) 'g': _g.toJson(), if (_last != null) 'l': _last!.toJson()});
  }

  bool _restore() {
    try {
      final raw = stows.skatSave.value;
      if (raw.isEmpty) return false;
      final j = jsonDecode(raw) as Map<String, dynamic>;
      _series = SkatSeries.fromJson(j['s']);
      final lj = j['l'];
      if (lj is Map) _last = SkatGame.fromJson(Map<String, dynamic>.from(lj), check: false);
      final gj = j['g'];
      if (gj is Map) {
        final g = SkatGame.fromJson(Map<String, dynamic>.from(gj));
        if (g != null && !g.over) {
          _g = g;
          // Ohne festgelegte Spieler gelten die Namen des laufenden Spiels.
          if (stows.skatPlayers.value.isEmpty) {
            for (var i = 0; i < 3; i++) {
              _names[i] = g.names[i];
            }
          }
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

  /// Leere Namen der Mitspieler mit Fantasienamen füllen.
  void _fillNames() {
    final pool = List.of(maumauFantasyNames)..shuffle(_dealRnd);
    for (var i = 1; i < 3; i++) {
      if (_names[i].trim().isEmpty) _names[i] = pool[i - 1];
    }
  }

  void _deal() {
    _g = SkatGame.deal(_dealRnd, List.of(_names), dealer: _series.dealer, ramschEnabled: stows.skatRamsch.value)
      ..kontraEnabled = stows.skatKontra.value
      ..bockEnabled = stows.skatBock.value
      ..bock = stows.skatBock.value && _series.bockLeft > 0;
    _ended = false;
    _aiKind = null;
    _sel.clear();
    _schneider = false;
    _schwarz = false;
    _ouvert = false;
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
      _deal();
    });
    unawaited(_runAi());
  }

  // ---------------------------------------------------------------- Computer

  SkatKind _kindForAi(SkatGame g) {
    if (_aiKind != null && g.canAnnounce(_aiKind!)) return _aiKind!;
    if (g.hand && _cfg.bid > 0) {
      final k = SkatAi.chooseHandGame(g, cfg: _cfg, rnd: _rnd);
      if (g.canAnnounce(k)) return k;
    }
    final cards = [...g.hands[g.declarer], ...g.discarded];
    final k = SkatAi.chooseGame(cards, g.bid).kind;
    if (g.canAnnounce(k)) return k;
    return SkatKind.clubs;
  }

  void _aiStep(SkatGame g, int a) {
    switch (g.phase) {
      case SkatPhase.bidding:
        final mb = SkatAi.maxBidAt(g.hands[a], seat: a, dealer: g.dealer, cfg: _cfg, rnd: _rnd);
        SkatAi.bidStep(g, g.hands[a], maxBidValue: mb);
      case SkatPhase.skatChoice:
        if (SkatAi.wantsHand(g, cfg: _cfg, rnd: _rnd)) {
          g.playHand();
        } else {
          g.takeSkat();
        }
      case SkatPhase.discard:
        final pick = SkatAi.chooseGameMc(g, cfg: _cfg, rnd: _rnd);
        _aiKind = pick.kind;
        g.discard(pick.discard);
      case SkatPhase.announce:
        final k = _kindForAi(g);
        final ou = SkatAi.wantsOuvert(g, k, cfg: _cfg, rnd: _rnd);
        if (!g.announce(k, ouvert: ou)) g.announce(k);
      case SkatPhase.play:
        if (g.kontraOpen) {
          if (g.declarerMayRe) {
            if (SkatAi.wantsRe(g, cfg: _cfg, rnd: _rnd)) {
              g.sayRe();
            } else {
              g.kontraDecline();
            }
          } else if (SkatAi.wantsKontra(g, a, cfg: _cfg, rnd: _rnd)) {
            g.sayKontra();
          } else {
            g.kontraDecline();
          }
          break;
        }
        final c = SkatAi.chooseCardAt(g, a, cfg: _cfg, rnd: _rnd);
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
    final role = g.ramsch ? 3 : (g.passedOut ? 2 : (g.declarer == 0 ? 0 : 1));
    final r = g.result;
    final pts = g.scores()[0];
    final won = role == 0 ? (r?.won ?? false) : (role == 1 ? !(r?.won ?? true) : (role == 3 ? pts >= 0 : false));
    if (!g.passedOut && g.playStart != null) _last = g;
    final stats = GameStats.parse(stows.gameStats.value)
      ..skatDone(kind: g.ramsch ? 6 : (g.kind?.index ?? -1), value: r?.value ?? 0, role: role, won: won, points: pts);
    stows.gameStats.value = stats.toJson();
    _persist();
    if (stows.skatVoice.value && stows.skatQuips.value && role == 0) {
      final q = GameVoice.skatQuip(won ? 'won' : 'lost', _quipRnd, chance: 0.6);
      if (q != null) unawaited(GameVoice.speak(q));
    }
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      await _showResult(g, role, won, pts);
    });
  }

  Future<void> _showResult(SkatGame g, int role, bool won, int pts) async {
    final r = g.result;
    final lines = <String>[];
    String title;
    if (g.ramsch) {
      final through = g.tricksWon.indexOf(10);
      title = through >= 0 ? 'Durchmarsch: ${g.names[through]}' : 'Ramsch beendet';
      for (var i = 0; i < 3; i++) {
        lines.add('${g.names[i]}: ${g.ramschAugen[i]} Augen · ${g.ramschScores[i] > 0 ? '+' : ''}${g.ramschScores[i]} Punkte');
      }
      lines.add('Der Skat (${g.skat.join(' ')}) zählt für den letzten Stich.');
    } else if (g.passedOut) {
      title = 'Eingepasst';
      lines.add('Niemand wollte spielen. Das Spiel zählt, aber ohne Punkte.');
    } else {
      final decl = g.names[g.declarer];
      final kindText = '${r!.kind.label}${r.ouvert ? ' ouvert' : ''}${r.hand ? ' Hand' : ''}';
      if (role == 0) {
        title = r.won ? 'Du gewinnst: $kindText' : 'Verloren: $kindText';
      } else {
        title = r.won ? '$decl gewinnt: $kindText' : '$decl verliert: $kindText';
      }
      lines
        ..add(r.kind == SkatKind.nullGame ? 'Stiche des Alleinspielers: ${r.declarerTricks}' : 'Augen des Alleinspielers: ${r.declarerAugen}')
        ..addAll(r.notes)
        ..add('Spielwert ${r.value}${r.factor > 1 ? ' ×${r.factor}' : ''}${r.won ? '' : ' (verloren)'} · Alleinspieler ${r.declarerScore > 0 ? '+' : ''}${r.declarerScore}${r.opponentScore > 0 ? ' · Gegenspieler je +${r.opponentScore}' : ''}')
        ..add(g.tookSkat ? 'Gedrückt: ${g.discarded.join(' ')}' : 'Skat: ${g.skat.join(' ')}');
    }
    lines.add('Du: ${pts > 0 ? '+' : ''}$pts Punkte');
    final table = [
      for (var i = 0; i < 3; i++) '${g.names[i]}: ${_series.points[i]}',
    ];
    final big = (role == 0 && (r?.won ?? false)) || (role == 1 && !(r?.won ?? true));
    if (big && !g.passedOut && !g.ramsch) {
      final again = await showWinCelebration(
        context,
        title: title,
        lines: [...lines, '', 'Spielliste (${_series.games} Spiele):', ...table],
        againKey: const Key('skat-again'),
      );
      if (again == true && mounted) _nextGame();
      return;
    }
    final answer = await showDialog<String>(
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
          TextButton(key: const Key('skat-result-close'), onPressed: () => Navigator.pop(c, 'close'), child: const Text('Schließen')),
          if (!g.passedOut) TextButton(key: const Key('skat-result-trainer'), onPressed: () => Navigator.pop(c, 'trainer'), child: const Text('Stiche & Trainer')),
          FilledButton(key: const Key('skat-result-next'), onPressed: () => Navigator.pop(c, 'next'), child: const Text('Nächstes Spiel')),
        ],
      ),
    );
    if (!mounted) return;
    if (answer == 'next') {
      _nextGame();
    } else if (answer == 'trainer') {
      _openTrainer();
    }
  }

  void _openTrainer() {
    final g = _last ?? (_g.over && !_g.passedOut ? _g : null);
    if (g == null) return;
    unawaited(Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => SkatTrainerPage(game: g, samples: widget.trainerSamples))));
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

  void _kontra() {
    setState(_g.sayKontra);
    _after();
  }

  void _kontraPass() {
    setState(_g.kontraDecline);
    _after();
  }

  void _re() {
    setState(_g.sayRe);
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
      _ouvert = false;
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
      _g.announce(k, schneider: _schneider || _schwarz, schwarz: _schwarz, ouvert: _ouvert);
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
    if (_g.phase != SkatPhase.play || _g.current != 0 || _g.kontraOpen) return;
    if (!_g.legalCards(0).contains(c)) return;
    setState(() {
      _g.play(0, c);
      GameSound.play('card');
    });
    _after();
  }

  // ---------------------------------------------------------------- Spieler

  /// Spielerbilder in doppelter Größe; auf niedrigen Bildschirmen (Handy quer) begrenzt, damit der Tisch Platz behält.
  double _bigAvatar(double base) {
    final h = MediaQuery.sizeOf(context).height;
    return base * (1 + ((h - 700) / 160).clamp(0.0, 1.0));
  }

  Widget _avatarFor(int id, double size) {
    return ListenableBuilder(
      listenable: ImageLibrary.instance,
      builder: (context, _) {
        final prov = ImageLibrary.instance.provider(id, width: (size * 3).round());
        return CircleAvatar(
          radius: size / 2,
          backgroundColor: Colors.white24,
          backgroundImage: prov,
          child: prov == null ? Icon(Icons.person, size: size * 0.6, color: Colors.white70) : null,
        );
      },
    );
  }

  /// Namen und Bilder der drei Spieler festlegen. Der Mensch ist immer Spieler 1 (der Mann).
  Future<void> _editPlayers({bool first = false}) async {
    final ctrls = [for (final n in _names) TextEditingController(text: n)];
    final imgs = List.of(_imgs);
    final ok = await showDialog<bool>(
      useRootNavigator: false,
      context: context,
      barrierDismissible: !first,
      builder: (c) => StatefulBuilder(
        builder: (c, setD) => AlertDialog(
          key: const Key('skat-players'),
          title: const Text('Spieler festlegen'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < 3; i++)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      children: [
                        GestureDetector(
                          key: Key('skat-player-img-$i'),
                          onTap: () async {
                            final id = await showImageLibrary(c, current: imgs[i]);
                            if (id != null) setD(() => imgs[i] = id);
                          },
                          child: _avatarFor(imgs[i], 128),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextField(contextMenuBuilder: federContextMenu, 
                            key: Key('skat-player-name-$i'),
                            controller: ctrls[i],
                            maxLength: 20,
                            decoration: InputDecoration(labelText: i == 0 ? 'Du (der Mann am Tisch)' : 'Mitspieler $i', counterText: ''),
                          ),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 6),
                const Text('Tippe auf ein Bild, um es aus deiner Bildersammlung zu wählen.', style: TextStyle(fontSize: 12)),
              ],
            ),
          ),
          actions: [
            if (!first) TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Abbrechen')),
            FilledButton(key: const Key('skat-players-ok'), onPressed: () => Navigator.pop(c, true), child: const Text('Fertig')),
          ],
        ),
      ),
    );
    // Kein dispose: Der Dialog blendet noch aus und baut die Felder dabei neu auf.
    final texts = [for (final t in ctrls) t.text.trim()];
    if (ok != true || !mounted) return;
    setState(() {
      for (var i = 0; i < 3; i++) {
        _names[i] = texts[i].isEmpty ? (i == 0 ? 'Du' : 'Spieler ${i + 1}') : texts[i];
        _g.names[i] = _names[i];
      }
      _imgs = imgs;
    });
    _savePlayers();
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
          return g.actor == 0 ? (g.ramschEnabled ? 'Beide haben gepasst. Spielst du mit 18 oder gibt es Ramsch?' : 'Alle haben gepasst. Spielst du mit 18 oder passt du ein?') : '${n[g.actor]} überlegt …';
        }
        if (g.actor != 0) return '${n[g.actor]} reizt …';
        return g.awaitingHear ? '${n[g.caller]} sagt ${g.bid}. Hältst du?' : 'Du bist dran mit Reizen.';
      case SkatPhase.skatChoice:
        return g.declarer == 0 ? 'Du spielst (Reizwert ${g.bid}). Skat aufnehmen oder aus der Hand spielen?' : '${n[g.declarer]} spielt mit ${g.bid} …';
      case SkatPhase.discard:
        return g.declarer == 0 ? 'Tippe zwei Karten zum Drücken an (blau = Skat).' : '${n[g.declarer]} drückt …';
      case SkatPhase.announce:
        return g.declarer == 0 ? 'Sag dein Spiel an${g.hand ? ' (Schneider, Schwarz oder Ouvert nur bei Hand)' : ' (Null ouvert geht auch ohne Hand)'}.' : '${n[g.declarer]} sagt an …';
      case SkatPhase.play:
        if (g.kontraOpen) {
          if (g.actor == 0) return g.declarerMayRe ? '${n[g.kontraBy]} sagt Kontra! Sagst du Re?' : 'Kontra sagen oder weiterspielen?';
          return g.declarerMayRe ? '${n[g.actor]} überlegt: Re? …' : '${n[g.actor]} überlegt: Kontra? …';
        }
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

  /// Offene Karten des Alleinspielers bei Ouvert (klein, überlappend).
  Widget _openHand(List<PlayingCard> cards) {
    final sorted = _sorted(cards);
    final n = sorted.length;
    if (n == 0) return const SizedBox.shrink();
    const w = 26.0;
    return Padding(
      key: const Key('skat-open-hand'),
      padding: const EdgeInsets.only(top: 4),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: SizedBox(
          height: w * 1.4 + 4,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < n; i++)
                Align(alignment: Alignment.centerLeft, widthFactor: i == n - 1 ? 1.0 : 0.45, child: CardFace(sorted[i], width: w)),
            ],
          ),
        ),
      ),
    );
  }

  /// Niedriger Bildschirm (Querformat auf dem Handy oder Tab Active): kleinere Bilder, damit der Tisch Platz behält.
  bool _low = false;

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
            _avatarFor(_imgs[p], _low ? 34 : _bigAvatar(56)),
            const SizedBox(height: 4),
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
            if (g.ouvert && g.declarer == p && g.phase == SkatPhase.play) _openHand(g.hands[p]),
            if (isDecl) const Text('Alleinspieler', style: TextStyle(color: Colors.amber, fontSize: 12, fontWeight: FontWeight.bold)),
            if (g.phase == SkatPhase.play || g.over) Text('Stiche: ${g.tricksWon[p]}', style: const TextStyle(color: Colors.white70, fontSize: 11)),
          ],
        ),
      ),
    );
  }

  /// Reizwert groß in der Mitte, damit man ihn auch aus dem Augenwinkel sieht.
  Widget _bidBanner() {
    final g = _g;
    final who = g.awaitingHear ? '${g.names[g.caller].split(' ').first} sagt' : (g.bid > 0 ? 'Zuletzt gehalten' : 'Noch nichts gesagt');
    return Container(
      key: const Key('skat-bid-banner'),
      margin: const EdgeInsets.only(top: 4),
      padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 6),
      decoration: BoxDecoration(color: Colors.black38, borderRadius: BorderRadius.circular(14), border: Border.all(color: Colors.amber, width: 2)),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(who, style: const TextStyle(color: Colors.white70, fontSize: 14)),
          Text(g.bid > 0 ? '${g.bid}' : '–', key: const Key('skat-bid-value'), style: const TextStyle(color: Colors.amber, fontSize: 52, fontWeight: FontWeight.bold, height: 1.05)),
        ],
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
      if (!g.passedOut && g.playStart != null) {
        children.add(OutlinedButton(key: const Key('skat-trainer-btn'), onPressed: _openTrainer, style: _light, child: const Text('Stiche & Trainer')));
      }
    } else if (g.actor == 0) {
      switch (g.phase) {
        case SkatPhase.bidding:
          if (g.forced) {
            children
              ..add(FilledButton(key: const Key('skat-forced-play'), onPressed: _forcedPlay, child: const Text('Spielen (18)')))
              ..add(OutlinedButton(key: const Key('skat-forced-pass'), onPressed: _forcedPass, style: _light, child: Text(g.ramschEnabled ? 'Ramsch' : 'Einpassen')));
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
            final ok = g.canAnnounce(k, ouvert: _ouvert);
            children.add(FilledButton.tonal(key: Key('skat-kind-${k.name}'), onPressed: ok ? () => _announce(k) : null, child: Text(k.label)));
          }
          children.add(
            FilterChip(
              key: const Key('skat-ouvert'),
              label: const Text('Ouvert'),
              selected: _ouvert,
              onSelected: (v) => setState(() => _ouvert = v),
            ),
          );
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
        case SkatPhase.play:
          if (g.kontraOpen) {
            if (g.declarerMayRe) {
              children
                ..add(FilledButton(key: const Key('skat-re'), onPressed: _re, child: const Text('Re!')))
                ..add(OutlinedButton(key: const Key('skat-re-pass'), onPressed: _kontraPass, style: _light, child: const Text('Weiter')));
            } else {
              children
                ..add(FilledButton(key: const Key('skat-kontra'), onPressed: _kontra, child: const Text('Kontra!')))
                ..add(OutlinedButton(key: const Key('skat-kontra-pass'), onPressed: _kontraPass, style: _light, child: const Text('Weiter')));
            }
          }
        case SkatPhase.finished:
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
                  } else if (v == 'players') {
                    await _editPlayers();
                  } else if (v == 'trainer') {
                    _openTrainer();
                  } else if (v == 'kontra') {
                    final on = !stows.skatKontra.value;
                    stows.skatKontra.value = on;
                    setState(() {
                      if (_g.phase.index <= SkatPhase.announce.index) _g.kontraEnabled = on;
                    });
                  } else if (v == 'bock') {
                    final on = !stows.skatBock.value;
                    stows.skatBock.value = on;
                    setState(() => _g.bockEnabled = on);
                  } else if (v == 'voice') {
                    stows.skatVoice.value = !stows.skatVoice.value;
                    if (!stows.skatVoice.value) unawaited(GameVoice.stop());
                    setState(() {});
                  } else if (v == 'quips') {
                    stows.skatQuips.value = !stows.skatQuips.value;
                    setState(() {});
                  } else if (v == 'ramsch') {
                    final on = !stows.skatRamsch.value;
                    stows.skatRamsch.value = on;
                    // Gilt sofort, solange noch gereizt wird; sonst ab dem nächsten Spiel.
                    setState(() => _g.ramschEnabled = on);
                  }
                },
                itemBuilder: (_) => [
                  const PopupMenuItem(value: 'players', child: Text('Spieler festlegen …')),
                  const PopupMenuItem(value: 'series', child: Text('Neue Serie …')),
                  PopupMenuItem(value: 'trainer', enabled: _last != null || (_g.over && !_g.passedOut), child: const Text('Stiche & Trainer (letztes Spiel)')),
                  CheckedPopupMenuItem(value: 'kontra', checked: stows.skatKontra.value, child: const Text('Kontra und Re')),
                  CheckedPopupMenuItem(value: 'bock', checked: stows.skatBock.value, child: const Text('Bockrunden')),
                  CheckedPopupMenuItem(value: 'ramsch', checked: stows.skatRamsch.value, child: const Text('Ramsch statt Einpassen')),
                  CheckedPopupMenuItem(value: 'voice', checked: stows.skatVoice.value, child: const Text('Ansagen per Sprachausgabe')),
                  CheckedPopupMenuItem(value: 'quips', checked: stows.skatQuips.value, child: const Text('Kleine Sprüche dazu')),
                  const PopupMenuItem(value: 'back', child: Text('Kartenrücken wählen …')),
                  const PopupMenuItem(value: 'stats', child: Text('Bestenliste …')),
                ],
              ),
            ],
          ),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, box) {
          final phone = box.maxWidth < 520;
          _low = box.maxHeight < 560;
          // Die Höhe begrenzt die Karten (Querformat): Stichfeld höchstens gut ein Viertel, die Hand knapp ein Drittel der Höhe.
          final cw = skatClampCard(min(phone ? 62.0 : 96.0, (box.maxWidth - 40) / 4), box.maxHeight * 0.26 / 1.4);
          const f = 0.5;
          final n = myHand.length;
          final hw = skatClampCard(min(phone ? 78.0 : 110.0, (box.maxWidth - 24) / (f * (n - 1) + 1)), (box.maxHeight * 0.32 - 28) / 1.4);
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
                  'Spiel ${_series.games + (g.over ? 0 : 1)} · ${[for (var i = 0; i < 3; i++) '${i == 0 ? 'Du' : g.names[i].split(' ').first} ${_series.points[i]}'].join(' · ')}${stows.skatBock.value && _series.bockLeft > 0 ? ' · Bock ×2 (noch ${_series.bockLeft})' : ''}',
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
                              g.ramsch
                                  ? 'Ramsch: Wer die meisten Augen bekommt, verliert sie'
                                  : '${g.kind!.label}${g.ouvert ? ' ouvert' : ''}${g.hand ? ' Hand' : ''}${g.ouvert ? '' : g.schwarzAnn ? ', Schwarz angesagt' : g.schneiderAnn ? ', Schneider angesagt' : ''}${g.kontra == 1 ? ' · Kontra' : g.kontra == 2 ? ' · Kontra und Re' : ''}${g.bock ? ' · Bock' : ''} · Alleinspieler: ${g.names[g.declarer]}',
                              key: const Key('skat-game-info'),
                              style: const TextStyle(color: Colors.amber, fontSize: 12),
                              textAlign: TextAlign.center,
                            ),
                          ),
                        if (g.phase == SkatPhase.bidding && !g.forced) _bidBanner(),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                          child: Text(
                            g.log.isEmpty ? '' : g.log.skip(max(0, g.log.length - 3)).join('\n'),
                            key: const Key('skat-log'),
                            textAlign: TextAlign.center,
                            style: TextStyle(color: Colors.white70, fontSize: g.phase == SkatPhase.bidding ? 16 : 12),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                          child: Text(_status, key: const Key('skat-status'), textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              // Die Knöpfe stehen fest unter dem Tisch: Der Tisch scrollt, die Bedienung bleibt erreichbar.
              Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: _controls()),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  _avatarFor(_imgs[0], _low ? 28 : _bigAvatar(44)),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      '${g.names[0]} · ${_seat(0)}${g.dealer == 0 ? ' · Geber' : ''}${g.declarer == 0 && g.phase != SkatPhase.bidding ? ' · Alleinspieler' : ''}${g.phase == SkatPhase.play || g.over ? ' · Stiche: ${g.tricksWon[0]}' : ''}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white70, fontSize: 12),
                    ),
                  ),
                ],
              ),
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
    final lift = selected ? -14.0 : (g.phase == SkatPhase.play && g.current == 0 && !dim && !g.kontraOpen ? -8.0 : 0.0);
    return Opacity(
      opacity: dim ? 0.5 : 1,
      child: Transform.translate(
        offset: Offset(0, lift),
        child: CardFace(c, width: hw, selected: selected, hinted: inDiscard && g.skat.contains(c) && !selected),
      ),
    );
  }
}

/// Begrenzt eine Kartenbreite nach oben auf [limit], nie unter 36 (sonst unlesbar) und nie über den Ausgangswert.
double skatClampCard(double wanted, double limit) {
  if (!limit.isFinite) return wanted;
  final v = wanted < limit ? wanted : limit;
  return v < 36 ? (wanted < 36 ? wanted : 36) : v;
}
