import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/dock/button_scale.dart';
import 'package:saber/components/mail_pip.dart';
import 'package:saber/components/pip_scope.dart';
import 'package:saber/data/kino/kino_player_service.dart';
import 'package:saber/data/quick_note.dart';
import 'package:saber/data/mail/mail_badge.dart';
import 'package:saber/pages/ai/ai_ask_page.dart';
import 'package:saber/pages/browser/feder_browser.dart';
import 'package:saber/pages/calc/calc_page.dart';
import 'package:saber/pages/calendar/calendar_page.dart';
import 'package:saber/pages/editor/editor.dart';
import 'package:saber/pages/organizer/contacts_host.dart';
import 'package:saber/pages/tasks/tasks_page.dart';
import 'package:saber/pages/weather/weather_page.dart';

/// Bereiche, die als schwebendes Fenster über allen Seiten der App geöffnet werden können.
enum PipKind {
  mail('E-Mail', Icons.mail_outline),
  calendar('Kalender', Icons.calendar_month_outlined),
  tasks('To-Do', Icons.checklist),
  contacts('Kontakte', Icons.contacts_outlined),
  calc('Rechner', Icons.calculate_outlined),
  note('Schnellnotiz', Icons.sticky_note_2_outlined),
  weather('Wetter', Icons.wb_sunny_outlined),
  browser('Browser', Icons.public),
  ai('KI', Icons.auto_awesome);

  const PipKind(this.title, this.icon);

  final String title;
  final IconData icon;

  /// Vorsilbe der Widget-Schlüssel (`mailpip-window`, `calendarpip-window`, …).
  String get prefix => '${name}pip';
}

/// Schwebende Fenster: Mail, Kalender, To-Do, Kontakte, Rechner, Schnellnotiz, Wetter, Browser und KI, auch alle gleichzeitig.
/// Jedes Fenster ist verschiebbar, in der Größe änderbar und auf eine kleine Blase verkleinerbar.
/// Ein angetipptes Fenster kommt nach vorn.
abstract class FederPip {
  static final _entries = <PipKind, OverlayEntry>{};

  /// Unsichtbarer Anker: `Overlay.rearrange` setzt die übrigen Einträge (Seiten) direkt hinter den
  /// Eintrag `above`; steht der Anker vorn in der neuen Liste, liegen alle Seiten unter den Fenstern.
  static OverlayEntry? _anchor;
  static final _order = <PipKind>[];
  static final _notifiers = {for (final k in PipKind.values) k: ValueNotifier<bool>(false)};

  /// Für Tests: Inhalte ersetzen.
  @visibleForTesting
  static Map<PipKind, WidgetBuilder>? testBuilders;

  static ValueNotifier<bool> notifier(PipKind k) => _notifiers[k]!;

  static bool isOpen(PipKind k) => _entries.containsKey(k);

  static List<PipKind> get openKinds => List.unmodifiable(_order);

  static void toggle(PipKind k) => isOpen(k) ? close(k) : open(k);

  /// Öffnet das Fenster oder holt ein offenes nach vorn. `false`, wenn gerade keine Oberfläche da ist.
  static bool open(PipKind k) {
    final overlay = kinoNavigatorKey.currentState?.overlay;
    if (overlay == null) return false;
    if (isOpen(k)) {
      raise(k);
      return true;
    }
    if (_anchor == null) {
      _anchor = OverlayEntry(builder: (_) => const SizedBox.shrink());
      overlay.insert(_anchor!);
    }
    final entry = OverlayEntry(builder: (_) => PipHost(kind: k));
    _entries[k] = entry;
    _order.add(k);
    overlay.insert(entry);
    _notifiers[k]!.value = true;
    return true;
  }

  static void close(PipKind k) {
    final entry = _entries.remove(k);
    _order.remove(k);
    entry?.remove();
    entry?.dispose();
    _notifiers[k]!.value = false;
    if (_order.isEmpty) {
      _anchor?.remove();
      _anchor?.dispose();
      _anchor = null;
    }
  }

  static void closeAll() {
    for (final k in List.of(_order)) {
      close(k);
    }
  }

  /// Bringt das Fenster nach vorn, ohne seinen Zustand (offene Mail, Suche, …) zu verlieren.
  static void raise(PipKind k) {
    if (_order.isEmpty || _order.last == k || !isOpen(k)) return;
    final overlay = kinoNavigatorKey.currentState?.overlay;
    if (overlay == null) return;
    _order
      ..remove(k)
      ..add(k);
    overlay.rearrange([?_anchor, for (final x in _order) _entries[x]!], above: _anchor);
  }

  static Widget _content(BuildContext context, PipKind k) {
    final b = testBuilders?[k];
    if (b != null) return b(context);
    return switch (k) {
      PipKind.mail => const MailPipList(),
      PipKind.calendar => const CalendarPage(),
      PipKind.tasks => const TasksPage(),
      PipKind.contacts => const ContactsHost(),
      PipKind.calc => const CalcPage(),
      PipKind.note => Editor(path: QuickNote.path, inSplit: true),
      PipKind.weather => const WeatherPage(),
      // Eigener Stand: rührt die gemerkten Tabs des großen Browsers nicht an.
      PipKind.browser => const FederBrowserPage(inWindow: true),
      PipKind.ai => const AiAskPage(),
    };
  }
}

class PipHost extends StatefulWidget {
  const PipHost({super.key, required this.kind});

  final PipKind kind;

  @override
  State<PipHost> createState() => _PipHostState();
}

class _PipHostState extends State<PipHost> {
  late Offset _pos = Offset(24.0 + 28 * widget.kind.index, 80.0 + 36 * widget.kind.index);
  late Size _size = widget.kind == PipKind.browser ? const Size(460, 600) : const Size(380, 520);
  var _mini = false;

  /// Zum Schreiben vorübergehend bildschirmfüllend (Größe und Platz des Fensters bleiben gemerkt).
  var _large = false;

  static const _minSize = Size(260, 300);
  static const _titleHeight = 40.0;

  @override
  Widget build(BuildContext context) {
    final kind = widget.kind;
    final k = kind.prefix;
    final mq = MediaQuery.of(context);
    final screen = mq.size;
    final size = _large
        ? Size(screen.width, screen.height - mq.padding.top - mq.padding.bottom)
        : Size(_size.width.clamp(_minSize.width, screen.width), _size.height.clamp(_minSize.height, screen.height));
    final sc = federButtonScale(screen);
    final bubble = 32.0 * sc;
    final extent = _mini ? Size(bubble, bubble) : size;
    final pos = _large && !_mini
        ? Offset(0, mq.padding.top)
        : Offset(
            _pos.dx.clamp(0, (screen.width - extent.width).clamp(0, double.infinity)).toDouble(),
            _pos.dy.clamp(0, (screen.height - extent.height).clamp(0, double.infinity)).toDouble(),
          );
    final scheme = Theme.of(context).colorScheme;

    Widget? knob;
    if (_mini) {
      knob = GestureDetector(
          key: Key('$k-bubble'),
          onPanUpdate: (d) => setState(() => _pos = pos + d.delta),
          onTap: () {
            setState(() => _mini = false);
            FederPip.raise(kind);
          },
          child: Material(
            elevation: 8,
            shape: const CircleBorder(),
            color: scheme.primaryContainer,
            child: Center(
              child: kind == PipKind.mail
                  ? ValueListenableBuilder<int?>(
                      valueListenable: MailBadge.unread,
                      builder: (_, n, _) => Badge(
                        isLabelVisible: (n ?? 0) > 0,
                        smallSize: 8,
                        label: null,
                        child: Icon(kind.icon, color: scheme.onPrimaryContainer, size: 17 * sc),
                      ),
                    )
                  : Icon(kind.icon, color: scheme.onPrimaryContainer, size: 17 * sc),
            ),
          ),
        );
    }
    // Browser und KI bleiben beim Verkleinern am Leben (sonst wären Seite bzw. Verlauf weg); die anderen werden abgebaut.
    final keep = !_mini || kind == PipKind.browser || kind == PipKind.ai;

    // Im Fenster gilt die Fenstergröße, nicht die des Bildschirms (sonst wählen die Seiten falsche Layouts);
    // von der Tastatur zählt nur der Teil, der das Fenster wirklich überdeckt.
    final bodySize = Size(size.width, size.height - _titleHeight);
    final keyboardTop = screen.height - mq.viewInsets.bottom;
    final overlap = (pos.dy + size.height - keyboardTop).clamp(0, bodySize.height).toDouble();
    final inner = mq.copyWith(
      size: bodySize,
      padding: EdgeInsets.zero,
      viewPadding: EdgeInsets.zero,
      viewInsets: EdgeInsets.only(bottom: overlap),
    );

    final window = !keep
        ? const SizedBox.shrink()
        : Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (_) => FederPip.raise(kind),
        child: Material(
          key: Key('$k-window'),
          elevation: 12,
          borderRadius: BorderRadius.circular(12),
          clipBehavior: Clip.antiAlias,
          color: scheme.surface,
          child: Stack(
            children: [
              Column(
                children: [
                  GestureDetector(
                    key: Key('$k-title'),
                    behavior: HitTestBehavior.opaque,
                    onPanUpdate: _large ? null : (d) => setState(() => _pos = pos + d.delta),
                    child: Container(
                      color: scheme.secondaryContainer,
                      height: _titleHeight,
                      padding: const EdgeInsets.only(left: 12),
                      child: Row(
                        children: [
                          Icon(Icons.drag_indicator, size: 18, color: scheme.onSecondaryContainer),
                          const SizedBox(width: 6),
                          Expanded(child: Text(kind.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: scheme.onSecondaryContainer))),
                          IconButton(key: Key('$k-mini'), tooltip: 'Verkleinern', visualDensity: VisualDensity.compact, icon: const Icon(Icons.minimize), onPressed: () => setState(() => _mini = true)),
                          IconButton(key: Key('$k-close'), tooltip: 'Schließen', visualDensity: VisualDensity.compact, icon: const Icon(Icons.close), onPressed: () => FederPip.close(kind)),
                        ],
                      ),
                    ),
                  ),
                  Expanded(
                    child: MediaQuery(
                      data: inner,
                      // Eigener ScaffoldMessenger: Hinweise („Gespeichert“ …) erscheinen im Fenster, nicht dahinter.
                      child: PipScope(
                        setLarge: (v) {
                          if (mounted) setState(() => _large = v);
                        },
                        minimize: () {
                          if (mounted) setState(() => _mini = true);
                        },
                        child: ScaffoldMessenger(
                          child: Navigator(
                            onGenerateRoute: (_) => MaterialPageRoute<void>(builder: (c) => FederPip._content(c, kind)),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              if (!_large)
                Positioned(
                right: 0,
                bottom: 0,
                child: GestureDetector(
                  key: Key('$k-resize'),
                  behavior: HitTestBehavior.opaque,
                  onPanUpdate: (d) => setState(() => _size = Size(size.width + d.delta.dx, size.height + d.delta.dy)),
                  child: Container(
                    width: 36,
                    height: 36,
                    alignment: Alignment.bottomRight,
                    padding: const EdgeInsets.all(4),
                    child: Icon(Icons.open_in_full, size: 18, color: scheme.primary),
                  ),
                ),
              ),
            ],
          ),
        ),
      );

    return Positioned(
      left: pos.dx,
      top: pos.dy,
      width: extent.width,
      height: extent.height,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(left: 0, top: 0, width: size.width, height: size.height, child: Offstage(offstage: _mini, child: window)),
          if (knob != null) Positioned.fill(child: knob),
        ],
      ),
    );
  }
}
