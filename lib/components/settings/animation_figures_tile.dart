import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/animation_packs.dart';
import 'package:saber/data/prefs.dart';

/// Auswahl der Animationsfigur: eingebauter Drache oder bis zu vier zugeladene Pakete (ZIP).
class AnimationFiguresTile extends StatefulWidget {
  const AnimationFiguresTile({super.key});

  @override
  State<AnimationFiguresTile> createState() => _AnimationFiguresTileState();
}

class _AnimationFiguresTileState extends State<AnimationFiguresTile> {
  String? _message;
  var _busy = false;

  @override
  void initState() {
    super.initState();
    AnimationPacks.instance.load();
  }

  Future<void> _import(int slot) async {
    try {
      final picked = await FilePicker.pickFiles(type: FileType.any);
      final f = picked == null || picked.isEmpty ? null : picked.first;
      final path = f?.path;
      if (f == null || path == null || !mounted) return;
      setState(() {
        _busy = true;
        _message = null;
      });
      final p = await AnimationPacks.instance.importZip(await File(path).readAsBytes(), slot, fallbackName: f.name);
      stows.dragonFigure.value = slot;
      if (mounted) setState(() => _message = '„${p.name}“ eingelesen und gewählt. Fehlt ein Bogen, bleibt das zugehörige Verhalten aus.');
    } on FormatException catch (e) {
      if (mounted) setState(() => _message = e.message);
    } catch (e) {
      if (mounted) setState(() => _message = 'Das hat nicht geklappt: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _remove(int slot) async {
    final ok = await showDialog<bool>(useRootNavigator: false, 
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Figur löschen?'),
        content: const Text('Die Bilder werden auf diesem Gerät und in deiner Nextcloud gelöscht. Du kannst das ZIP später wieder einlesen.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Abbrechen')),
          FilledButton(key: const Key('figure-pack-remove-ok'), onPressed: () => Navigator.pop(c, true), child: const Text('Löschen')),
        ],
      ),
    );
    if (ok != true) return;
    if (stows.dragonFigure.value == slot) stows.dragonFigure.value = 0;
    await AnimationPacks.instance.remove(slot);
    if (mounted) setState(() => _message = 'Figur gelöscht.');
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([AnimationPacks.instance, stows.dragonFigure]),
      builder: (context, _) {
        final current = stows.dragonFigure.value;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Text('Figur', style: TextStyle(fontWeight: FontWeight.w600)),
            ),
            RadioGroup<int>(
              groupValue: current,
              onChanged: (v) => stows.dragonFigure.value = v ?? 0,
              child: Column(
                children: [
                  const RadioListTile<int>(key: Key('figure-slot-0'), dense: true, value: 0, title: Text('Drache (eingebaut)')),
                  for (var slot = 1; slot <= AnimationPacks.slots; slot++) _slot(slot),
                ],
              ),
            ),
            if (_busy) const Padding(padding: EdgeInsets.symmetric(horizontal: 16), child: LinearProgressIndicator()),
            if (_message != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: Text(_message!, key: const Key('figure-pack-message')),
              ),
          ],
        );
      },
    );
  }

  Widget _slot(int slot) {
    final p = AnimationPacks.instance.pack(slot);
    if (p == null) {
      return ListTile(
        key: Key('figure-slot-$slot'),
        dense: true,
        leading: const Icon(Icons.add_circle_outline),
        title: Text('Platz $slot: leer'),
        trailing: OutlinedButton(key: Key('figure-import-$slot'), onPressed: _busy ? null : () => _import(slot), child: const Text('ZIP laden')),
      );
    }
    return RadioListTile<int>(
      key: Key('figure-slot-$slot'),
      dense: true,
      value: slot,
      title: Text(p.name),
      subtitle: Text('${p.sheets.length} von 10 Bögen'),
      secondary: PopupMenuButton<String>(
        onSelected: (v) => v == 'replace' ? _import(slot) : _remove(slot),
        itemBuilder: (_) => const [
          PopupMenuItem(value: 'replace', child: Text('Durch anderes ZIP ersetzen')),
          PopupMenuItem(value: 'remove', child: Text('Löschen')),
        ],
      ),
    );
  }
}
