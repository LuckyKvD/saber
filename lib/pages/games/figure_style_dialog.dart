import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/figure_images.dart';
import 'package:saber/data/prefs.dart';

/// Figurenstil wählen (gezeichnet oder Bildfiguren) und einen Figurensatz als ZIP einlesen.
Future<void> showFigureStyleDialog(BuildContext context) {
  unawaited(FigureImages.instance.load());
  return showDialog<void>(useRootNavigator: false, context: context, builder: (_) => const _FigureStyleDialog());
}

class _FigureStyleDialog extends StatefulWidget {
  const _FigureStyleDialog();

  @override
  State<_FigureStyleDialog> createState() => _FigureStyleDialogState();
}

class _FigureStyleDialogState extends State<_FigureStyleDialog> {
  var _busy = false;
  String? _message;

  Future<void> _import() async {
    try {
      final picked = await FilePicker.pickFiles(type: FileType.any);
      final path = picked == null || picked.isEmpty ? null : picked.first.path;
      if (path == null || !mounted) return;
      setState(() {
        _busy = true;
        _message = null;
      });
      final r = await FigureImages.instance.importZip(await File(path).readAsBytes());
      stows.figureStyle.value = 1;
      if (mounted) setState(() => _message = 'Eingelesen: Ludo ${r.ludo}, Schach ${r.schach}, Dame ${r.dame}, Backgammon ${r.backgammon}${r.skipped > 0 ? ' (${r.skipped} andere Dateien übersprungen)' : ''}. Die Bilder werden mit deiner Nextcloud abgeglichen.');
    } on FormatException catch (e) {
      if (mounted) setState(() => _message = e.message);
    } catch (e) {
      if (mounted) setState(() => _message = 'Das hat nicht geklappt: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _remove() async {
    final ok = await showDialog<bool>(useRootNavigator: false, 
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Figurensatz löschen?'),
        content: const Text('Die Bildfiguren werden auf diesem Gerät und in deiner Nextcloud gelöscht. Du kannst das ZIP später wieder einlesen.'),
        actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Abbrechen')), FilledButton(key: const Key('figure-remove-ok'), onPressed: () => Navigator.pop(c, true), child: const Text('Löschen'))],
      ),
    );
    if (ok != true) return;
    stows.figureStyle.value = 0;
    await FigureImages.instance.removeAll();
    if (mounted) setState(() => _message = 'Figurensatz gelöscht.');
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([FigureImages.instance, stows.figureStyle, stows.gameHand, stows.gameSpeed, stows.boardStyle]),
      builder: (context, _) {
        final f = FigureImages.instance;
        final style = f.any ? stows.figureStyle.value : 0;
        String state(bool ok, int n, int total) => ok ? 'komplett' : (n == 0 ? 'fehlt' : '$n von $total');
        return AlertDialog(
          key: const Key('figure-style-dialog'),
          title: const Text('Figuren'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SegmentedButton<int>(
                  key: const Key('figure-style'),
                  showSelectedIcon: false,
                  segments: [
                    const ButtonSegment(value: 0, label: Text('Gezeichnet')),
                    ButtonSegment(value: 1, label: const Text('Bildfiguren'), enabled: f.any),
                  ],
                  selected: {style},
                  onSelectionChanged: (s) => stows.figureStyle.value = s.first,
                ),
                const SizedBox(height: 10),
                if (!f.any && f.hands == 0 && f.boards == 0 && f.sperr == 0)
                  const Text('Noch kein Figurensatz eingelesen. Wähle dafür das ZIP mit den Figuren (Dateien wie ludo_rot_1.webp, schach_w_k.webp, dame_s_dame.webp, bg_w_1.webp).', key: Key('figure-status'))
                else
                  Text('Ludo: ${state(f.hasLudo, f.ludo, FigureImages.ludoCount)}\nSchach: ${state(f.hasSchach, f.schach, FigureImages.schachCount)}\nDame: ${state(f.hasDame, f.dame, FigureImages.dameCount)}\nBackgammon: ${state(f.hasBg, f.backgammon, FigureImages.bgCount)}\nHände: ${state(f.hasHands, f.hands, 4)}\nBretter: ${f.boards} von 5\nSperrstein: ${f.sperr > 0 ? 'vorhanden' : 'fehlt (optional)'}', key: const Key('figure-status')),
                const SizedBox(height: 12),
                const Text('Tempo der Computerzüge'),
                const SizedBox(height: 6),
                SegmentedButton<int>(
                  key: const Key('game-tempo'),
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: 0, label: Text('Langsam')),
                    ButtonSegment(value: 1, label: Text('Normal')),
                    ButtonSegment(value: 2, label: Text('Schnell')),
                  ],
                  selected: {stows.gameSpeed.value.clamp(0, 2).toInt()},
                  onSelectionChanged: (s) => stows.gameSpeed.value = s.first,
                ),
                SwitchListTile(
                  key: const Key('board-style'),
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Bildbretter statt Standardbrett'),
                  subtitle: Text(f.boards > 0 ? 'Ludo, Backgammon, Schach, Dame und Sperrstein mit den eingelesenen Brettbildern. Aus = schlichtes Standardbrett.' : 'Dafür das ZIP mit den Brettbildern einlesen. Das Standardbrett bleibt immer verfügbar.'),
                  value: stows.boardStyle.value == 1,
                  onChanged: (v) => stows.boardStyle.value = v ? 1 : 0,
                ),
                SwitchListTile(
                  key: const Key('game-hand'),
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Hand zieht für den Computer'),
                  subtitle: Text(f.hasHands ? 'Die Hand greift die Figur und setzt sie um.' : 'Dafür das ZIP mit den vier Handbildern einlesen (hand_oben, hand_rechts, hand_links, hand_unten).'),
                  value: stows.gameHand.value,
                  onChanged: (v) => stows.gameHand.value = v,
                ),
                if (_message != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(_message!, key: const Key('figure-message'))),
                if (_busy) const Padding(padding: EdgeInsets.only(top: 10), child: LinearProgressIndicator()),
              ],
            ),
          ),
          actions: [
            if (f.ludo + f.schach + f.dame + f.backgammon + f.hands + f.boards + f.sperr > 0) TextButton(key: const Key('figure-remove'), onPressed: _busy ? null : _remove, child: const Text('Satz löschen')),
            TextButton(key: const Key('figure-import'), onPressed: _busy ? null : _import, child: const Text('ZIP einlesen …')),
            FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Fertig')),
          ],
        );
      },
    );
  }
}
