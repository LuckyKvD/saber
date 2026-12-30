import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/dock/feder_dock.dart';
import 'package:saber/components/page_jump.dart';
import 'package:saber/data/pptx/pptx_model.dart';
import 'package:saber/data/pptx/second_screen.dart';
import 'package:saber/pages/pptx/pptx_viewer_page.dart';
import 'package:saber/pages/pptx/pres_transition.dart';

/// Vortragsansicht: im Vollbild auf diesem Gerät, oder die Folie allein auf
/// einem zweiten Bildschirm und hier Steuerung, nächste Folie und Notizen.
class PptxPresentPage extends StatefulWidget {
  const PptxPresentPage({super.key, required this.deck, this.start = 0, this.secondScreen = false});
  final PptxDeck deck;
  final int start;
  final bool secondScreen;

  /// Ersatz für das Abfotografieren der Folie in Tests.
  @visibleForTesting
  static Future<Uint8List?> Function(int page)? debugCapture;

  @override
  State<PptxPresentPage> createState() => _PptxPresentPageState();
}

class _PptxPresentPageState extends State<PptxPresentPage> {
  static const _screen = MethodChannel('de.luckykvd.feder/screen');

  final _boundary = GlobalKey();
  late int _page = widget.start.clamp(0, widget.deck.slides.length - 1);
  late var _remote = widget.secondScreen;
  List<ScreenInfo> _screens = const [];
  int? _previous;

  /// Schon eingeblendete Objekte der Folie; [_building] während eines davon erscheint.
  var _step = 0;
  var _building = false;
  String? _problem;
  var _sent = 0;
  var _asked = false;

  /// Dauer des Vortrags; Antippen der Anzeige beginnt neu.
  final _watch = Stopwatch()..start();
  final _elapsed = ValueNotifier('00:00');
  Timer? _tick;

  static String _clock(Duration d) {
    String two(int n) => n.toString().padLeft(2, '0');
    final m = two(d.inMinutes % 60), s = two(d.inSeconds % 60);
    return d.inHours > 0 ? '${d.inHours}:$m:$s' : '$m:$s';
  }

  @override
  void initState() {
    super.initState();
    FederDock.suppress();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) => _elapsed.value = _clock(_watch.elapsed));
    unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky));
    unawaited(_keepOn(true));
    SecondScreen.channel.setMethodCallHandler((call) async {
      if (call.method == 'changed' && mounted && _remote) await _refresh();
    });
    HardwareKeyboard.instance.addHandler(_onKey);
    if (_remote) WidgetsBinding.instance.addPostFrameCallback((_) => _refresh());
  }

  @override
  void dispose() {
    FederDock.release();
    HardwareKeyboard.instance.removeHandler(_onKey);
    _tick?.cancel();
    _elapsed.dispose();
    SecondScreen.channel.setMethodCallHandler(null);
    unawaited(SecondScreen.close());
    unawaited(_keepOn(false));
    unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
    super.dispose();
  }

  Future<void> _keepOn(bool on) async {
    try {
      await _screen.invokeMethod<void>('keepOn', {'on': on});
    } on PlatformException {
      // nur Komfort
    } on MissingPluginException {
      // nur Komfort
    }
  }

  /// Pfeiltasten, Leertaste und Bild auf/ab (auch Funk-Presenter).
  bool _onKey(KeyEvent event) {
    if (event is! KeyDownEvent) return false;
    // Nicht blättern, während ein Dialog offen ist.
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) return false;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowRight || key == LogicalKeyboardKey.arrowDown || key == LogicalKeyboardKey.pageDown || key == LogicalKeyboardKey.space) {
      _forward();
      return true;
    }
    if (key == LogicalKeyboardKey.arrowLeft || key == LogicalKeyboardKey.arrowUp || key == LogicalKeyboardKey.pageUp) {
      _back();
      return true;
    }
    return false;
  }

  int _builds(int page) => PptxSlideView.animated(widget.deck.slides[page]).length;

  /// Nächstes Objekt einblenden, danach zur nächsten Folie.
  void _forward() {
    if (_step < _builds(_page)) {
      setState(() {
        _step++;
        _building = true;
      });
      if (_remote) unawaited(_send());
    } else {
      _go(_page + 1, step: 0);
    }
  }

  /// Einen Schritt zurück; die vorige Folie zeigt alles.
  void _back() {
    if (_step > 0) {
      setState(() {
        _step--;
        _building = false;
        _previous = null;
      });
      if (_remote) unawaited(_send());
    } else if (_page > 0) {
      _go(_page - 1, step: _builds(_page - 1));
    }
  }

  void _go(int i, {required int step}) {
    if (i < 0 || i >= widget.deck.slides.length || i == _page) return;
    setState(() {
      _previous = _page;
      _page = i;
      _step = step;
      _building = false;
    });
    if (_remote) unawaited(_send());
  }

  Future<void> _jump() async {
    final i = await askPageJump(context, total: widget.deck.slides.length, current: _page);
    if (i != null && mounted) _go(i, step: 0);
  }

  void _swipe(DragEndDetails d) {
    final v = d.primaryVelocity ?? 0;
    if (v < 0) _forward();
    if (v > 0) _back();
  }

  Future<void> _refresh() async {
    final screens = await SecondScreen.displays();
    if (!mounted) return;
    setState(() => _screens = screens);
    // Noch nichts verbunden: gleich die Auswahl des Systems anbieten (einmal je Vortrag).
    if (!_asked && !screens.any((s) => s.usable)) {
      _asked = true;
      await SecondScreen.choose();
    }
    await _send();
  }

  Future<void> _send() async {
    final turn = ++_sent;
    final png = await _capture(turn);
    if (png == null || !mounted || turn != _sent || !_remote) return;
    // Ein neu erscheinendes Objekt wird dort eingeblendet.
    final slide = widget.deck.slides[_page];
    final transition = _building
        ? switch (PptxSlideView.animated(slide)[_step - 1].anim) { 'appear' => '', 'pixel' => 'pixel', _ => 'fade' }
        : slide.transition;
    final set = _building ? PptxSlideView.animated(slide)[_step - 1].animMs : slide.transitionMs;
    final problem = await SecondScreen.show(png, transition: transition, ms: set);
    if (!mounted || turn != _sent) return;
    setState(() => _problem = problem);
  }

  Future<Uint8List?> _capture(int turn) async {
    final fake = PptxPresentPage.debugCapture;
    if (fake != null) return fake(_page);
    // Erst alle Bilder der Folie laden, sonst fehlen sie auf dem Abbild.
    final slide = widget.deck.effective(widget.deck.slides[_page]);
    final images = [
      if (slide.backgroundImage != null) slide.backgroundImage!,
      for (final s in slide.shapes)
        if (s.kind == PptxKind.image && s.image != null) s.image!,
    ];
    for (final bytes in images) {
      if (!mounted || turn != _sent) return null;
      await precacheImage(MemoryImage(bytes), context, onError: (_, __) {});
    }
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted || turn != _sent) return null;
    final box = _boundary.currentContext?.findRenderObject();
    if (box is! RenderRepaintBoundary || box.size.width <= 0) return null;
    final target = _screens.where((s) => s.usable).map((s) => s.width).fold<int>(1920, math.min);
    final image = await box.toImage(pixelRatio: target / box.size.width);
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      return data?.buffer.asUint8List();
    } finally {
      image.dispose();
    }
  }

  void _toggleRemote() {
    setState(() {
      _remote = !_remote;
      _problem = null;
    });
    if (_remote) {
      unawaited(_refresh());
    } else {
      _sent++;
      unawaited(SecondScreen.close());
    }
  }

  void _leave() => Navigator.of(context).pop(_page);

  Widget _current() {
    return Center(child: PptxSlideView(deck: widget.deck, slide: widget.deck.slides[_page], step: _step));
  }

  /// Wie [_current], mit laufender Einblendung des neuesten Objekts.
  Widget _built() {
    if (!_building) return _current();
    final ms = PptxSlideView.animated(widget.deck.slides[_page])[_step - 1].animMs;
    return TweenAnimationBuilder<double>(
      key: ValueKey('build-$_page-$_step'),
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: ms > 0 ? ms : 500),
      builder: (_, t, __) => Center(child: PptxSlideView(deck: widget.deck, slide: widget.deck.slides[_page], step: _step, progress: t)),
    );
  }

  /// Vollbild auf diesem Gerät: die neue Folie mit ihrem Übergang über der alten.
  Widget _transitioned() {
    final slide = widget.deck.slides[_page];
    final previous = _previous;
    if (_building || previous == null || slide.transition.isEmpty) return _built();
    final old = PptxSlideView(deck: widget.deck, slide: widget.deck.slides[previous]);
    return Center(
      child: AspectRatio(
        aspectRatio: widget.deck.width / widget.deck.height,
        child: ClipRect(
          child: TweenAnimationBuilder<double>(
            key: ValueKey('transition-$previous-$_page'),
            tween: Tween(begin: 0, end: 1),
            duration: Duration(milliseconds: slide.transitionMs > 0 ? slide.transitionMs : (slide.transition.startsWith('fall') ? 900 : 600)),
            builder: (_, t, child) => PresTransition(kind: slide.transition, t: t, old: old, next: child!),
            child: _current(),
          ),
        ),
      ),
    );
  }

  Widget _bar() {
    final n = widget.deck.slides.length;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        IconButton(key: const Key('present-close'), tooltip: 'Beenden', color: Colors.white, icon: const Icon(Icons.close), onPressed: _leave),
        const SizedBox(width: 16),
        IconButton(key: const Key('present-prev'), tooltip: 'Vorherige Folie', color: Colors.white, icon: const Icon(Icons.chevron_left), onPressed: _page > 0 || _step > 0 ? _back : null),
        TextButton(
          onPressed: n < 2 ? null : _jump,
          child: Text('${_page + 1} / $n', key: const Key('present-page'), style: const TextStyle(color: Colors.white)),
        ),
        IconButton(key: const Key('present-next'), tooltip: 'Nächste Folie', color: Colors.white, icon: const Icon(Icons.chevron_right), onPressed: _page < n - 1 || _step < _builds(_page) ? _forward : null),
        const SizedBox(width: 8),
        TextButton(
          onPressed: () {
            _watch.reset();
            _elapsed.value = _clock(_watch.elapsed);
          },
          child: ValueListenableBuilder<String>(
            valueListenable: _elapsed,
            builder: (_, time, __) => Text(time, key: const Key('present-time'), style: const TextStyle(color: Colors.white, fontFeatures: [ui.FontFeature.tabularFigures()])),
          ),
        ),
        const SizedBox(width: 8),
        IconButton(
          key: const Key('present-second'),
          tooltip: _remote ? 'Zweiten Bildschirm beenden' : 'Auf zweiten Bildschirm',
          color: Colors.white,
          icon: Icon(_remote ? Icons.cast_connected : Icons.cast),
          onPressed: _toggleRemote,
        ),
      ],
    );
  }

  Widget _fullscreen() {
    return Column(
      children: [
        Expanded(
          child: GestureDetector(
            key: const Key('present-area'),
            behavior: HitTestBehavior.opaque,
            // Linkes Drittel zurück, sonst weiter; Wischen in beide Richtungen.
            onTapUp: (d) => d.localPosition.dx < MediaQuery.sizeOf(context).width / 3 ? _back() : _forward(),
            onHorizontalDragEnd: _swipe,
            child: _transitioned(),
          ),
        ),
        _bar(),
      ],
    );
  }

  Widget _presenter() {
    final slides = widget.deck.slides;
    final notes = slides[_page].notes;
    const style = TextStyle(color: Colors.white);
    final side = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('Nächste Folie', style: style),
        const SizedBox(height: 4),
        if (_page + 1 < slides.length)
          Flexible(child: PptxSlideView(key: const Key('present-upcoming'), deck: widget.deck, slide: slides[_page + 1]))
        else
          const Text('Ende der Präsentation', style: style),
        const SizedBox(height: 12),
        const Text('Notizen', style: style),
        const SizedBox(height: 4),
        Expanded(
          child: SingleChildScrollView(
            child: Text(notes.isEmpty ? 'Keine Notizen zu dieser Folie.' : notes, key: const Key('present-notes'), style: style),
          ),
        ),
      ],
    );
    return Column(
      children: [
        if (_problem != null)
          Padding(
            padding: const EdgeInsets.all(8),
            child: Text(
              [_problem!, 'Android meldet:', for (final s in _screens) s.description].join('\n'),
              key: const Key('present-problem'),
              style: const TextStyle(color: Colors.amber),
            ),
          ),
        if (_problem != null)
          TextButton.icon(
            key: const Key('present-choose'),
            onPressed: () => unawaited(SecondScreen.choose()),
            icon: const Icon(Icons.cast, color: Colors.white),
            label: const Text('Bildschirm verbinden', style: TextStyle(color: Colors.white)),
          ),
        Expanded(
          child: GestureDetector(
            key: const Key('present-swipe'),
            behavior: HitTestBehavior.opaque,
            onHorizontalDragEnd: _swipe,
            child: Padding(
            padding: const EdgeInsets.all(12),
            child: LayoutBuilder(
              builder: (_, box) => box.maxWidth > box.maxHeight
                  ? Row(children: [Expanded(flex: 3, child: _built()), const SizedBox(width: 12), Expanded(flex: 2, child: side)])
                  : Column(children: [Expanded(child: _built()), const SizedBox(height: 12), Expanded(child: side)]),
            ),
          ),
          ),
        ),
        _bar(),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: _remote
            ? Stack(
                children: [
                  // Vorlage für den zweiten Bildschirm: immer in Foliengröße, unabhängig davon,
                  // wie das Gerät gerade gehalten wird. Sie liegt verdeckt unter der Steuerung.
                  Positioned(
                    left: 0,
                    top: 0,
                    width: widget.deck.width,
                    height: widget.deck.height,
                    child: ExcludeSemantics(
                      child: RepaintBoundary(key: _boundary, child: PptxSlideView(deck: widget.deck, slide: widget.deck.slides[_page], step: _step)),
                    ),
                  ),
                  Positioned.fill(child: ColoredBox(color: Colors.black, child: SafeArea(child: _presenter()))),
                ],
              )
            : SafeArea(child: _fullscreen()),
      ),
    );
  }
}
