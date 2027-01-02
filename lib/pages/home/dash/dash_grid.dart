import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/pages/home/dash/dash_offline.dart';
import 'package:saber/data/dash/dash_layout.dart';
import 'package:saber/pages/home/dash/dash_host.dart';
import 'package:saber/pages/home/dash/dash_registry.dart';

/// Das Raster der Startseite. Normalmodus: Widgets nur benutzen. Bearbeitungsmodus:
/// verschieben, Größe ändern, löschen, einstellen. Die Seite scrollt senkrecht.
class DashGridView extends StatefulWidget {
  const DashGridView({
    super.key,
    required this.layout,
    required this.host,
    required this.editing,
    required this.onChanged,
    required this.onDelete,
    required this.onSettings,
    required this.onEnterEdit,
    this.bottomPadding = 96,
    this.scale = 1,
  });

  final DashLayout layout;
  final DashHost host;
  final bool editing;

  /// Neuer Stand nach Verschieben oder Größenänderung (beim Loslassen).
  final ValueChanged<DashLayout> onChanged;
  final ValueChanged<DashItem> onDelete;
  final ValueChanged<DashItem> onSettings;
  final VoidCallback onEnterEdit;

  /// Platz unten, damit die runden Buttons kein Widget verdecken.
  final double bottomPadding;

  /// Zellen je „alter“ Spalte (2 = halbe Zellen auf dem Handy); die Widgets sehen ihre Größe in ganzen Zellen.
  final int scale;

  @override
  State<DashGridView> createState() => _DashGridViewState();
}

enum _Mode { move, resize }

class _DashGridViewState extends State<DashGridView> {
  final _scroll = ScrollController();
  final _stackKey = GlobalKey();
  final _viewKey = GlobalKey();

  // Zug-Zustand
  String? _dragId;
  var _direct = false; // aus der Ansicht heraus gehalten und gezogen
  Offset _pressed = Offset.zero;
  _Mode _mode = _Mode.move;
  List<DashItem> _base = const [];
  List<DashItem>? _preview;
  Offset _grab = Offset.zero; // Fingerposition relativ zur linken oberen Ecke des Widgets
  Offset _pointer = Offset.zero; // Fingerposition im Stack
  Offset _global = Offset.zero;
  Size _startSize = Size.zero;
  Timer? _edgeTimer;
  final _frozen = <String, Widget>{};

  @override
  void dispose() {
    _edgeTimer?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  // ------------------------------------------------------------ Geometrie

  double _cw = 100;
  int get _cols => widget.layout.cols;
  double get _stepX => _cw + DashGrid.gap;
  static const _stepY = DashGrid.rowHeight + DashGrid.gap;

  Rect _rect(DashItem i) => Rect.fromLTWH(i.x * _stepX, i.y * _stepY, i.w * _stepX - DashGrid.gap, i.h * _stepY - DashGrid.gap);

  List<DashItem> get _items => _preview ?? widget.layout.items;

  // --------------------------------------------------------------- Ziehen

  void _startMove(DashItem it, Offset global) {
    HapticFeedback.selectionClick();
    final box = _stackKey.currentContext?.findRenderObject() as RenderBox?;
    final local = box?.globalToLocal(global) ?? Offset.zero;
    final r = _rect(it);
    setState(() {
      _dragId = it.id;
      _mode = _Mode.move;
      _base = widget.layout.items;
      _preview = _base;
      _grab = local - r.topLeft;
      _pointer = local;
      _global = global;
    });
    _startEdgeScroll();
  }

  void _startResize(DashItem it, Offset global) {
    HapticFeedback.selectionClick();
    final box = _stackKey.currentContext?.findRenderObject() as RenderBox?;
    final local = box?.globalToLocal(global) ?? Offset.zero;
    final r = _rect(it);
    setState(() {
      _dragId = it.id;
      _mode = _Mode.resize;
      _base = widget.layout.items;
      _preview = _base;
      _grab = local - r.bottomRight;
      _pointer = local;
      _global = global;
      _startSize = r.size;
    });
    _startEdgeScroll();
  }

  void _update(Offset global) {
    if (_dragId == null) return;
    final box = _stackKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null) return;
    _global = global;
    _pointer = box.globalToLocal(global);
    final it = _base.firstWhere((i) => i.id == _dragId);
    final type = DashRegistry.byId(it.type);
    List<DashItem> next;
    if (_mode == _Mode.move) {
      final tl = _pointer - _grab;
      final tx = (tl.dx / _stepX).round();
      final ty = (tl.dy / _stepY).round();
      next = DashGrid.place(_base, it.id, tx, ty, it.w, it.h, _cols);
    } else {
      final br = _pointer - _grab; // untere rechte Ecke
      final r = _rect(it);
      var nw = ((br.dx - r.left + DashGrid.gap) / _stepX).round();
      var nh = ((br.dy - r.top + DashGrid.gap) / _stepY).round();
      final c = type?.clampSize(nw, nh, _cols, scale: widget.scale) ?? (w: math.max(1, nw), h: math.max(1, nh));
      nw = math.min(c.w, _cols - it.x);
      nh = c.h;
      next = DashGrid.place(_base, it.id, it.x, it.y, nw, nh, _cols);
    }
    setState(() => _preview = next);
  }

  void _end() {
    _edgeTimer?.cancel();
    final p = _preview;
    final changed = p != null && _dragId != null;
    setState(() {
      _dragId = null;
      _preview = null;
      _frozen.clear();
    });
    if (changed) widget.onChanged(widget.layout.withItems(p));
  }

  /// Am oberen oder unteren Rand des sichtbaren Bereichs scrollt die Seite mit.
  void _startEdgeScroll() {
    _edgeTimer?.cancel();
    _edgeTimer = Timer.periodic(const Duration(milliseconds: 16), (_) {
      if (_dragId == null || !_scroll.hasClients) return;
      final vb = _viewKey.currentContext?.findRenderObject() as RenderBox?;
      if (vb == null) return;
      final top = vb.localToGlobal(Offset.zero).dy;
      final bottom = top + vb.size.height;
      var dy = 0.0;
      if (_global.dy < top + 56) dy = -12;
      if (_global.dy > bottom - 56) dy = 12;
      if (dy == 0) return;
      final to = (_scroll.offset + dy).clamp(0.0, _scroll.position.maxScrollExtent);
      if (to == _scroll.offset) return;
      _scroll.jumpTo(to);
      _update(_global);
    });
  }

  // ---------------------------------------------------------------- Bauen

  Widget _content(BuildContext context, DashItem it, DashSize size) {
    final type = DashRegistry.byId(it.type);
    if (type == null) return const SizedBox.shrink();
    Widget build() {
      final content = type.builder(context, widget.host, it, size);
      return onlineDashTypes.contains(it.type) ? DashOfflineHint(child: content) : content;
    }
    if (_dragId == null) return build();
    // Beim Ziehen den Inhalt nicht bei jedem Bild neu bauen (flüssig bleiben).
    return _frozen.putIfAbsent('${it.id}:${it.w}x${it.h}:${it.settings}', build);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        _cw = (box.maxWidth - DashGrid.gap * (_cols - 1)) / _cols;
        final items = _items;
        final rows = items.fold<int>(0, (m, i) => math.max(m, i.bottom)) + (widget.editing ? 2 : 0);
        final totalH = math.max(rows * _stepY, 0.0) + widget.bottomPadding;
        final viewH = box.maxHeight.isFinite ? box.maxHeight : 2000.0;
        return KeyedSubtree(
          key: _viewKey,
          child: AnimatedBuilder(
            animation: _scroll,
            builder: (context, _) {
              final off = _scroll.hasClients ? _scroll.offset : 0.0;
              final from = off - viewH * 0.5;
              final to = off + viewH * 1.5;
              return SingleChildScrollView(
                controller: _scroll,
                physics: _dragId != null ? const NeverScrollableScrollPhysics() : null,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onLongPress: widget.editing ? null : widget.onEnterEdit,
                  child: SizedBox(
                    key: _stackKey,
                    width: box.maxWidth,
                    height: totalH,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        _dragId != null ? _ghost(items) : const SizedBox.shrink(key: ValueKey('dash-ghost')),
                        for (final it in items)
                          // Außerhalb des sichtbaren Bereichs wird nichts gebaut (und nichts aktualisiert).
                          if (_rect(it).bottom >= from && _rect(it).top <= to || it.id == _dragId) _tile(context, it),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }

  /// Zielplatz des gezogenen Widgets.
  Widget _ghost(List<DashItem> items) {
    final it = items.where((i) => i.id == _dragId).firstOrNull;
    if (it == null) return const SizedBox.shrink(key: ValueKey('dash-ghost'));
    final r = _rect(it);
    final cs = Theme.of(context).colorScheme;
    return Positioned.fromRect(
      key: const ValueKey('dash-ghost'),
      rect: r,
      child: IgnorePointer(
        child: DecoratedBox(
          decoration: BoxDecoration(color: cs.primary.withValues(alpha: 0.12), border: Border.all(color: cs.primary, width: 2), borderRadius: BorderRadius.circular(12)),
        ),
      ),
    );
  }

  Widget _tile(BuildContext context, DashItem it) {
    final cs = Theme.of(context).colorScheme;
    final type = DashRegistry.byId(it.type);
    final dragging = it.id == _dragId;
    var r = _rect(it);
    if (dragging) {
      if (_mode == _Mode.move) {
        final tl = _pointer - _grab;
        r = Rect.fromLTWH(tl.dx.clamp(0.0, math.max(0.0, _cw * _cols + DashGrid.gap * (_cols - 1) - r.width)), math.max(0, tl.dy), r.width, r.height);
      } else {
        final br = _pointer - _grab;
        final w = (br.dx - r.left).clamp(_startSize.width * 0.3, _cw * _cols + DashGrid.gap * (_cols - 1) - r.left);
        final h = math.max(DashGrid.rowHeight, br.dy - r.top);
        r = Rect.fromLTWH(r.left, r.top, w, h);
      }
    }
    final size = DashSize((it.w + widget.scale - 1) ~/ widget.scale, it.h);
    Widget body = type == null ? const SizedBox.shrink() : _content(context, it, size);

    if (widget.editing) {
      body = Stack(
        fit: StackFit.expand,
        children: [
          IgnorePointer(child: body),
          // Verschieben: ganze Fläche
          Positioned.fill(
            child: _DragZone(
              key: Key('dash-tile-${it.id}'),
              onStart: (g) => _startMove(it, g),
              onUpdate: _update,
              onEnd: _end,
              child: DecoratedBox(
                decoration: BoxDecoration(border: Border.all(color: cs.primary, width: 2), borderRadius: BorderRadius.circular(12), color: cs.primary.withValues(alpha: 0.04)),
              ),
            ),
          ),
          Positioned(
            top: 2,
            right: 2,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (type?.settings != null) _roundButton(cs, Key('dash-settings-${it.id}'), Icons.settings, 'Einstellungen', () => widget.onSettings(it)),
                const SizedBox(width: 4),
                _roundButton(cs, Key('dash-delete-${it.id}'), Icons.close, 'Entfernen', () => widget.onDelete(it), error: true),
              ],
            ),
          ),
          // Der Griff sitzt etwas nach innen: am rechten Rand liegt der Scrollbalken der Seite.
          Positioned(
            right: 22,
            bottom: 2,
            child: _DragZone(
              key: Key('dash-resize-${it.id}'),
              immediate: true,
              onStart: (g) => _startResize(it, g),
              onUpdate: _update,
              onEnd: _end,
              child: SizedBox(
                width: 68,
                height: 68,
                child: Align(
                  alignment: Alignment.center,
                  child: Container(
                    padding: const EdgeInsets.all(9),
                    decoration: BoxDecoration(color: cs.primary, shape: BoxShape.circle),
                    child: Icon(Icons.open_in_full, size: 22, color: cs.onPrimary),
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    }
    // Lang drücken startet das Bearbeiten, gleich weiterziehen verschiebt das Widget
    // (innere Gesten haben Vorrang). Der Aufbau bleibt gleich, damit die Geste nicht abreißt.
    body = GestureDetector(
      behavior: HitTestBehavior.translucent,
      onLongPressStart: (d) {
        _direct = !widget.editing;
        _pressed = d.globalPosition;
        if (_direct) widget.onEnterEdit();
      },
      onLongPressMoveUpdate: (d) {
        if (!_direct) return;
        if (_dragId == null) {
          if (d.offsetFromOrigin.distance < 12) return;
          _startMove(it, _pressed);
        }
        _update(d.globalPosition);
      },
      onLongPressEnd: (_) {
        if (_direct && _dragId != null) _end();
        _direct = false;
      },
      onLongPressCancel: () => _direct = false,
      child: body,
    );
    // Gleicher Aufbau mit und ohne Ziehen (sonst würde die laufende Geste abgebrochen).
    body = RepaintBoundary(
      child: Material(elevation: dragging ? 8 : 0, color: Colors.transparent, shadowColor: Colors.black, borderRadius: BorderRadius.circular(12), child: body),
    );
    return AnimatedPositioned(
      key: ValueKey('dash-pos-${it.id}'),
      duration: dragging || !widget.editing ? Duration.zero : const Duration(milliseconds: 160),
      curve: Curves.easeOut,
      left: r.left,
      top: r.top,
      width: r.width,
      height: r.height,
      child: body,
    );
  }

  Widget _roundButton(ColorScheme cs, Key key, IconData icon, String tip, VoidCallback onTap, {bool error = false}) => Tooltip(
    message: tip,
    child: Material(
      color: error ? cs.errorContainer : cs.primaryContainer,
      shape: const CircleBorder(),
      child: InkWell(
        key: key,
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(width: 32, height: 32, child: Icon(icon, size: 18, color: error ? cs.onErrorContainer : cs.onPrimaryContainer)),
      ),
    ),
  );
}


/// Zieh-Zone fürs Bearbeiten. Stift und Maus ziehen sofort; ein Finger zieht nach kurzem
/// Halten und scrollt sonst die Seite. Dadurch konkurriert die Geste nicht mehr zufällig
/// mit dem Scrollen. [immediate] (Größen-Griff) zieht auch mit dem Finger sofort.
class _DragZone extends StatelessWidget {
  const _DragZone({super.key, required this.onStart, required this.onUpdate, required this.onEnd, required this.child, this.immediate = false});

  final void Function(Offset global) onStart;
  final void Function(Offset global) onUpdate;
  final VoidCallback onEnd;
  final Widget child;
  final bool immediate;

  static const holdDelay = Duration(milliseconds: 200);
  static const _pointerKinds = {PointerDeviceKind.stylus, PointerDeviceKind.invertedStylus, PointerDeviceKind.mouse, PointerDeviceKind.trackpad, PointerDeviceKind.unknown};

  Drag _begin(Offset pos) {
    onStart(pos);
    return _ZoneDrag(onUpdate, onEnd);
  }

  @override
  Widget build(BuildContext context) {
    return RawGestureDetector(
      behavior: HitTestBehavior.opaque,
      gestures: {
        ImmediateMultiDragGestureRecognizer: GestureRecognizerFactoryWithHandlers<ImmediateMultiDragGestureRecognizer>(
          () => ImmediateMultiDragGestureRecognizer(supportedDevices: immediate ? null : _pointerKinds),
          (r) => r.onStart = _begin,
        ),
        if (!immediate)
          DelayedMultiDragGestureRecognizer: GestureRecognizerFactoryWithHandlers<DelayedMultiDragGestureRecognizer>(
            () => DelayedMultiDragGestureRecognizer(delay: holdDelay, supportedDevices: const {PointerDeviceKind.touch}),
            (r) => r.onStart = _begin,
          ),
      },
      child: child,
    );
  }
}

class _ZoneDrag extends Drag {
  _ZoneDrag(this._update, this._end);
  final void Function(Offset global) _update;
  final VoidCallback _end;

  @override
  void update(DragUpdateDetails details) => _update(details.globalPosition);

  @override
  void end(DragEndDetails details) => _end();

  @override
  void cancel() => _end();
}
