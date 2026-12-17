import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/card_images.dart';
import 'package:saber/data/prefs.dart';

const _suitLabels = ['Kreuz (grün)', 'Pik (blau)', 'Karo (orange)', 'Herz (rot)'];

/// Kartenstil wählen (gezeichnet oder Bildkarten), Rückseite wählen und einen Kartensatz als ZIP einlesen.
Future<void> showCardStyleDialog(BuildContext context) {
  unawaited(CardImages.instance.load());
  return showDialog<void>(useRootNavigator: false, context: context, builder: (_) => const _CardStyleDialog());
}

class _CardStyleDialog extends StatefulWidget {
  const _CardStyleDialog();

  @override
  State<_CardStyleDialog> createState() => _CardStyleDialogState();
}

class _CardStyleDialogState extends State<_CardStyleDialog> {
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
      final r = await CardImages.instance.importZip(await File(path).readAsBytes());
      stows.cardStyle.value = 1;
      if (mounted) setState(() => _message = 'Eingelesen: ${r.cards} Karten, ${r.backs} Rückseiten${r.skipped > 0 ? ' (${r.skipped} andere Dateien übersprungen)' : ''}. Die Bilder werden mit deiner Nextcloud abgeglichen.');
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
        title: const Text('Kartensatz löschen?'),
        content: const Text('Die Bildkarten werden auf diesem Gerät und in deiner Nextcloud gelöscht. Du kannst das ZIP später wieder einlesen.'),
        actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Abbrechen')), FilledButton(key: const Key('card-remove-ok'), onPressed: () => Navigator.pop(c, true), child: const Text('Löschen'))],
      ),
    );
    if (ok != true) return;
    stows.cardStyle.value = 0;
    await CardImages.instance.removeAll();
    if (mounted) setState(() => _message = 'Kartensatz gelöscht.');
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([CardImages.instance, stows.cardStyle, stows.cardBackSuit]),
      builder: (context, _) {
        final imgs = CardImages.instance;
        final style = imgs.complete ? stows.cardStyle.value : 0;
        return AlertDialog(
          key: const Key('card-style-dialog'),
          title: const Text('Karten'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SegmentedButton<int>(
                  key: const Key('card-style'),
                  showSelectedIcon: false,
                  segments: [
                    const ButtonSegment(value: 0, label: Text('Gezeichnet')),
                    ButtonSegment(value: 1, label: const Text('Bildkarten'), enabled: imgs.complete),
                  ],
                  selected: {style},
                  onSelectionChanged: (s) => stows.cardStyle.value = s.first,
                ),
                const SizedBox(height: 10),
                Text(imgs.complete ? 'Kartensatz da: ${imgs.faces} Karten, ${imgs.backs} Rückseiten.' : 'Noch kein Kartensatz eingelesen. Wähle dafür das ZIP mit den Karten (Dateien wie kreuz_02.webp, herz_01.webp, back_pik.webp).', key: const Key('card-status')),
                if (imgs.complete) ...[
                  const SizedBox(height: 10),
                  const Text('Rückseite der Bildkarten:'),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (var i = 0; i < 4; i++)
                        ChoiceChip(key: Key('card-back-$i'), label: Text(_suitLabels[i]), selected: stows.cardBackSuit.value == i, onSelected: imgs.hasBack(i) ? (_) => stows.cardBackSuit.value = i : null),
                    ],
                  ),
                  const Text('Ein Bild aus der Bildersammlung als Rückseite hat weiterhin Vorrang.', style: TextStyle(fontSize: 12)),
                ],
                if (_message != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(_message!, key: const Key('card-message'))),
                if (_busy) const Padding(padding: EdgeInsets.only(top: 10), child: LinearProgressIndicator()),
              ],
            ),
          ),
          actions: [
            if (imgs.faces > 0) TextButton(key: const Key('card-remove'), onPressed: _busy ? null : _remove, child: const Text('Satz löschen')),
            TextButton(key: const Key('card-import'), onPressed: _busy ? null : _import, child: const Text('ZIP einlesen …')),
            FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Fertig')),
          ],
        );
      },
    );
  }
}
