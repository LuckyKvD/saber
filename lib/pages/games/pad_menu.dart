import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Eine Zeile eines Spielmenüs: [onSelect] bei A oder Antippen, [onStep] bei links/rechts.
class PadRow {
  const PadRow(this.id, this.label, {this.onSelect, this.onStep});
  final String id, label;
  final VoidCallback? onSelect;
  final ValueChanged<int>? onStep;
}

/// Beide Sticks gleichzeitig gedrückt öffnen das Cheatmenü.
bool cheatCombo(Set<LogicalKeyboardKey> held) => held.contains(LogicalKeyboardKey.gameButtonThumbLeft) && held.contains(LogicalKeyboardKey.gameButtonThumbRight);

/// Menüblatt, das sich ganz mit dem Controller bedienen lässt: hoch/runter wählt,
/// A führt aus, links/rechts ändert, B schließt.
Future<void> showPadSheet(BuildContext context, String title, List<PadRow> Function() rows) => showModalBottomSheet<void>(
  context: context,
  useRootNavigator: false,
  isScrollControlled: true,
  builder: (context) => SafeArea(child: PadMenu(title: title, rows: rows)),
);

class PadMenu extends StatefulWidget {
  const PadMenu({super.key, required this.title, required this.rows});
  final String title;

  /// Wird nach jeder Aktion neu gelesen, damit die Werte stimmen.
  final List<PadRow> Function() rows;

  @override
  State<PadMenu> createState() => _PadMenuState();
}

class _PadMenuState extends State<PadMenu> {
  var _at = 0;
  final _chosen = GlobalKey();
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKey);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    _focus.dispose();
    super.dispose();
  }

  /// Hängt nicht am Fokus: So wirken die Tasten auch, wenn Android ihn woanders hinlegt.
  bool _onKey(KeyEvent e) {
    if (!mounted || !(ModalRoute.of(context)?.isCurrent ?? false)) return false;
    final k = e.logicalKey;
    if (k.keyLabel.startsWith('Audio') || k.keyLabel.startsWith('Media') || k == LogicalKeyboardKey.goBack || k == LogicalKeyboardKey.escape) return false;
    if (e is KeyUpEvent) return true;
    final rows = widget.rows();
    final row = rows[_at.clamp(0, rows.length - 1)];
    if (k == LogicalKeyboardKey.arrowUp) {
      _move(-1, rows.length);
    } else if (k == LogicalKeyboardKey.arrowDown) {
      _move(1, rows.length);
    } else if (k == LogicalKeyboardKey.arrowLeft) {
      _run(() => row.onStep?.call(-1));
    } else if (k == LogicalKeyboardKey.arrowRight) {
      _run(() => row.onStep?.call(1));
    } else if (e is KeyDownEvent && (k == LogicalKeyboardKey.gameButtonA || k == LogicalKeyboardKey.enter || k == LogicalKeyboardKey.select || k == LogicalKeyboardKey.space)) {
      _select(row);
    } else if (e is KeyDownEvent && k == LogicalKeyboardKey.gameButtonB) {
      Navigator.of(context).pop();
    }
    return true;
  }

  void _move(int by, int count) {
    setState(() => _at = (_at + by) % count);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final at = _chosen.currentContext;
      if (at != null) Scrollable.ensureVisible(at, alignment: 0.5);
    });
  }

  void _run(VoidCallback action) {
    action();
    if (mounted) setState(() {});
  }

  void _select(PadRow row) => _run(() => row.onSelect != null ? row.onSelect!() : row.onStep?.call(1));

  @override
  Widget build(BuildContext context) {
    final rows = widget.rows();
    final colors = Theme.of(context).colorScheme;
    return Focus(
      focusNode: _focus,
      autofocus: true,
      // Die Tasten verarbeitet _onKey; hier nur verhindern, dass sie noch etwas auslösen.
      onKeyEvent: (_, e) => e.logicalKey.keyLabel.startsWith('Game Button') || e.logicalKey.keyLabel.startsWith('Arrow') ? KeyEventResult.handled : KeyEventResult.ignored,
      child: ExcludeFocus(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(8, 12, 8, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(widget.title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              for (final (i, row) in rows.indexed)
                ListTile(
                  key: i == _at ? _chosen : null,
                  dense: true,
                  selected: i == _at,
                  selectedTileColor: colors.primaryContainer,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  title: Text(row.label, key: Key('pad-${row.id}')),
                  onTap: () {
                    setState(() => _at = i);
                    _select(row);
                  },
                ),
              const Text('▲▼ wählen · A ausführen · ◀▶ ändern · B zurück', style: TextStyle(fontSize: 11)),
            ],
          ),
        ),
      ),
    );
  }
}

/// Das gemeinsame Hauptmenü der Spiele: Überschrift, Text, Knöpfe untereinander; der gewählte ist gefüllt.
class GameMenuCard extends StatelessWidget {
  const GameMenuCard({super.key, required this.title, this.texts = const [], required this.entries, required this.selected, required this.prefix, this.chosen});

  final String title, prefix;
  final List<Widget> texts;
  final List<(String, String, VoidCallback)> entries;
  final int selected;

  /// Markiert den gewählten Knopf, damit er ins Bild gerollt werden kann.
  final GlobalKey? chosen;

  @override
  Widget build(BuildContext context) {
    final at = entries.isEmpty ? 0 : selected.clamp(0, entries.length - 1);
    return Center(
      child: Card(
        color: const Color(0xEE101C24),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(title, style: const TextStyle(color: Color(0xFFFFD36B), fontSize: 22, fontWeight: FontWeight.w800)),
                ...texts,
                const SizedBox(height: 8),
                for (final (i, e) in entries.indexed)
                  Padding(
                    key: i == at ? chosen : null,
                    padding: const EdgeInsets.only(top: 6),
                    child: SizedBox(
                      width: 250,
                      child: i == at
                          ? FilledButton(key: Key('$prefix-${e.$1}'), onPressed: e.$3, child: Text(e.$2, textAlign: TextAlign.center))
                          : OutlinedButton(
                              key: Key('$prefix-${e.$1}'),
                              style: OutlinedButton.styleFrom(foregroundColor: Colors.white),
                              onPressed: e.$3,
                              child: Text(e.$2, textAlign: TextAlign.center),
                            ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
