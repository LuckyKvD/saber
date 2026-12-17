import 'package:flutter/material.dart';
import 'package:saber/data/sheet/sheet_formula.dart';
import 'package:saber/data/sheet/sheet_model.dart';
import 'package:saber/data/sheet/sheet_spell.dart';
import 'package:saber/data/spell_check.dart';

/// Rechtschreibprüfung für Tabellenzellen: Liste der Fehler, Vorschläge zum
/// Übernehmen, Ignorieren und „Zum Wörterbuch“. [beforeChange] wird vor jeder
/// Änderung aufgerufen (Rückgängig), [changed] danach.
Future<void> showSheetSpell(
  BuildContext context, {
  required Workbook wb,
  required int si,
  ({int c1, int r1, int c2, int r2})? range,
  required VoidCallback beforeChange,
  required VoidCallback changed,
}) async {
  await UserDictionary.load();
  if (!context.mounted) return;
  await showDialog<void>(useRootNavigator: false, 
    context: context,
    builder: (c) => _SpellDialog(wb: wb, si: si, range: range, beforeChange: beforeChange, changed: changed),
  );
}

class _SpellDialog extends StatefulWidget {
  const _SpellDialog({
    required this.wb,
    required this.si,
    required this.range,
    required this.beforeChange,
    required this.changed,
  });
  final Workbook wb;
  final int si;
  final ({int c1, int r1, int c2, int r2})? range;
  final VoidCallback beforeChange, changed;

  @override
  State<_SpellDialog> createState() => _SpellDialogState();
}

class _SpellDialogState extends State<_SpellDialog> {
  final _ignore = <String>{};
  List<SpellHit>? _hits;
  final _sugg = <String, List<String>>{};
  var _locked = 0;
  var _busy = false;

  @override
  void initState() {
    super.initState();
    _scan();
  }

  Future<void> _scan() async {
    setState(() => _busy = true);
    final hits = await scanSheet(
      widget.wb,
      widget.si,
      range: widget.range,
      check: SpellCheck.check,
      ignore: _ignore,
      onSkipped: (n) => _locked = n,
    );
    final hs = await SpellCheck.engine;
    for (final h in hits.take(40)) {
      _sugg.putIfAbsent(h.issue.word, () => hs.suggest(h.issue.word, max: 3));
    }
    if (!mounted) return;
    setState(() {
      _hits = hits;
      _busy = false;
    });
  }

  Future<void> _apply(SpellHit h, String repl) async {
    widget.beforeChange();
    if (replaceHit(widget.wb, widget.si, h, repl)) widget.changed();
    await _scan();
  }

  @override
  Widget build(BuildContext context) {
    final hits = _hits;
    final scope = widget.range == null ? 'Ganzes Blatt' : '${cellName(widget.range!.c1, widget.range!.r1)}:${cellName(widget.range!.c2, widget.range!.r2)}';
    return AlertDialog(
      title: const Text('Rechtschreibung (Deutsch)'),
      content: SizedBox(
        width: double.maxFinite,
        child: hits == null
            ? const SizedBox(height: 80, child: Center(child: CircularProgressIndicator()))
            : hits.isEmpty
            ? Text('$scope: keine Fehler gefunden.${_locked > 0 ? '\n$_locked gesperrte Zelle(n) übersprungen.' : ''}')
            : ListView(
                shrinkWrap: true,
                children: [
                  Text(
                    '$scope: ${hits.length} Fehler${_locked > 0 ? ' ($_locked gesperrte Zellen übersprungen)' : ''}'
                    '${hits.length > 40 ? ' – die ersten 40 werden gezeigt' : ''}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  for (final h in hits.take(40))
                    Card(
                      key: ValueKey('spell-${h.col}-${h.row}-${h.issue.start}'),
                      margin: const EdgeInsets.symmetric(vertical: 4),
                      child: Padding(
                        padding: const EdgeInsets.all(8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('${h.issue.word}   (${cellName(h.col, h.row)})', style: const TextStyle(fontWeight: FontWeight.bold)),
                            Wrap(
                              spacing: 6,
                              children: [
                                for (final s in _sugg[h.issue.word] ?? const <String>[])
                                  ActionChip(label: Text(s), onPressed: _busy ? null : () => _apply(h, s)),
                                ActionChip(
                                  avatar: const Icon(Icons.visibility_off, size: 16),
                                  label: const Text('Ignorieren'),
                                  onPressed: _busy
                                      ? null
                                      : () {
                                          _ignore.add(h.issue.word);
                                          _scan();
                                        },
                                ),
                                ActionChip(
                                  avatar: const Icon(Icons.book_outlined, size: 16),
                                  label: const Text('Zum Wörterbuch'),
                                  onPressed: _busy
                                      ? null
                                      : () async {
                                          await UserDictionary.add(h.issue.word);
                                          await _scan();
                                        },
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
      ),
      actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Schließen'))],
    );
  }
}
