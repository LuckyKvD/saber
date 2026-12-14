import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/figure_images.dart';
import 'package:saber/data/prefs.dart';

/// Figurenstil wählen (gezeichnet oder Bildfiguren) und einen Figurensatz als ZIP einlesen.
Future<void> showFigureStyleDialog(BuildContext context) {
  unawaited(FigureImages.instance.load());
  return showDialog<void>(context: context, builder: (_) => const _FigureStyleDialog());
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
    final ok = await showDialog<bool>(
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
      listenable: Listenable.merge([FigureImages.instance, stows.figureStyle]),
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
                if (!f.any)
                  const Text('Noch kein Figurensatz eingelesen. Wähle dafür das ZIP mit den Figuren (Dateien wie ludo_rot_1.webp, schach_w_k.webp, dame_s_dame.webp, bg_w_1.webp).', key: Key('figure-status'))
                else
                  Text('Ludo: ${state(f.hasLudo, f.ludo, FigureImages.ludoCount)}\nSchach: ${state(f.hasSchach, f.schach, FigureImages.schachCount)}\nDame: ${state(f.hasDame, f.dame, FigureImages.dameCount)}\nBackgammon: ${state(f.hasBg, f.backgammon, FigureImages.bgCount)}', key: const Key('figure-status')),
                if (_message != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(_message!, key: const Key('figure-message'))),
                if (_busy) const Padding(padding: EdgeInsets.only(top: 10), child: LinearProgressIndicator()),
              ],
            ),
          ),
          actions: [
            if (f.ludo + f.schach + f.dame + f.backgammon > 0) TextButton(key: const Key('figure-remove'), onPressed: _busy ? null : _remove, child: const Text('Satz löschen')),
            TextButton(key: const Key('figure-import'), onPressed: _busy ? null : _import, child: const Text('ZIP einlesen …')),
            FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Fertig')),
          ],
        );
      },
    );
  }
}
