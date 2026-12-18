import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/settings/settings_button.dart';
import 'package:saber/data/phone_background.dart';
import 'package:saber/data/phone_figure.dart';

/// Bilder nur fürs Telefonieren: das Telefon-Männchen (eigene Figur, unabhängig vom Drachen und den
/// Animationsfiguren) und das Hintergrundbild des Anrufbildschirms.
class PhoneImagesTile extends StatefulWidget {
  const PhoneImagesTile({super.key});

  @override
  State<PhoneImagesTile> createState() => _PhoneImagesTileState();
}

class _PhoneImagesTileState extends State<PhoneImagesTile> {
  final _figure = PhoneFigure.instance;
  bool _hasBg = false;
  bool _busy = false;
  int _size = PhoneFigure.sizeDefault;
  String? _message;

  @override
  void initState() {
    super.initState();
    _figure.addListener(_changed);
    _figure.load();
    PhoneFigure.readSize().then((v) {
      if (mounted) setState(() => _size = v);
    });
    PhoneBackground.exists().then((v) {
      if (mounted) setState(() => _hasBg = v);
    });
  }

  @override
  void dispose() {
    _figure.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<void> _importFigure() async {
    try {
      final picked = await FilePicker.pickFiles(type: FileType.any);
      final f = picked == null || picked.isEmpty ? null : picked.first;
      final path = f?.path;
      if (f == null || path == null || !mounted) return;
      setState(() {
        _busy = true;
        _message = null;
      });
      await _figure.importZip(await File(path).readAsBytes());
      if (mounted) {
        setState(() => _message = _figure.sheets.contains('szene')
            ? 'Telefon-Männchen eingelesen (Anruf und Szene).'
            : 'Telefon-Männchen eingelesen. Ohne Bogen „szene“ läuft es nur und telefoniert.');
      }
    } on FormatException catch (e) {
      if (mounted) setState(() => _message = e.message);
    } catch (e) {
      if (mounted) setState(() => _message = 'Das hat nicht geklappt: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _removeFigure() async {
    final ok = await showDialog<bool>(
      useRootNavigator: false,
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Telefon-Männchen löschen?'),
        content: const Text('Die Bilder werden auf diesem Gerät und in deiner Nextcloud gelöscht. Du kannst das ZIP später wieder einlesen.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Abbrechen')),
          FilledButton(key: const Key('phone-figure-remove-ok'), onPressed: () => Navigator.pop(c, true), child: const Text('Löschen')),
        ],
      ),
    );
    if (ok != true) return;
    await _figure.remove();
    if (mounted) setState(() => _message = 'Telefon-Männchen gelöscht.');
  }

  Future<void> _pickBackground() async {
    String msg;
    try {
      final file = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: ['jpg', 'jpeg', 'png', 'webp', 'bmp', 'gif']);
      if (file == null) return;
      final ok = await PhoneBackground.saveFrom(await file.readAsBytes());
      msg = ok ? 'Hintergrundbild gespeichert. Es erscheint beim nächsten Anruf.' : 'Das Bild konnte nicht gelesen werden.';
    } on Object {
      msg = 'Das Bild konnte nicht übernommen werden.';
    }
    final bg = await PhoneBackground.exists();
    if (mounted) {
      setState(() {
        _message = msg;
        _hasBg = bg;
      });
    }
  }

  Future<void> _removeBackground() async {
    await PhoneBackground.remove();
    if (mounted) {
      setState(() {
        _message = 'Hintergrundbild entfernt.';
        _hasBg = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final sheets = _figure.sheets;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ListTile(
          key: const Key('phone-figure-status'),
          leading: const Icon(Icons.directions_run),
          title: const Text('Telefon-Männchen'),
          subtitle: Text(
            _figure.ready
                ? 'Geladen: ${sheets.contains('szene') ? 'Anruf und Szene' : 'nur Anruf'}. Läuft nur, solange du telefonierst, groß über den Anrufbildschirm. Eigene Figur, unabhängig von Drache und Animationsfiguren.'
                : 'Keine Figur geladen. Lade ein ZIP mit den Bögen „anruf“ (Pflicht) und „szene“ (optional), je 3 × 2 Bilder. Die Bilder liegen verschlüsselt in deiner Nextcloud, nicht in der App.',
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Wrap(
            spacing: 8,
            children: [
              OutlinedButton(key: const Key('phone-figure-import'), onPressed: _busy ? null : _importFigure, child: Text(_figure.ready ? 'ZIP ersetzen' : 'ZIP laden')),
              if (_figure.ready) OutlinedButton(key: const Key('phone-figure-remove'), onPressed: _busy ? null : _removeFigure, child: const Text('Löschen')),
            ],
          ),
        ),
        if (_figure.ready)
          ListTile(
            key: const Key('phone-figure-size'),
            title: Text('Größe des Männchens: $_size % der Bildschirmhöhe'),
            subtitle: Slider(
              key: const Key('phone-figure-size-slider'),
              min: PhoneFigure.sizeMin.toDouble(),
              max: PhoneFigure.sizeMax.toDouble(),
              divisions: (PhoneFigure.sizeMax - PhoneFigure.sizeMin) ~/ 2,
              value: _size.toDouble(),
              label: '$_size %',
              onChanged: (v) => setState(() => _size = v.round()),
              onChangeEnd: (v) => PhoneFigure.writeSize(v.round()),
            ),
          ),
        if (_message != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Text(_message!, key: const Key('phone-images-message')),
          ),
        SettingsButton(
          key: const Key('phone-bg-set'),
          title: 'Hintergrundbild für Anrufe',
          subtitle: _hasBg
              ? 'Gesetzt. Es liegt zart über der ganzen Fläche des Anrufbildschirms. Tippen wählt ein anderes Bild.'
              : 'Ein eigenes Bild wählen. Es liegt zart über der ganzen Fläche des Anrufbildschirms. Das Bild bleibt nur auf diesem Gerät (kleiner kopiert).',
          icon: Icons.wallpaper_outlined,
          onPressed: _pickBackground,
        ),
        if (_hasBg)
          SettingsButton(
            key: const Key('phone-bg-remove'),
            title: 'Hintergrundbild entfernen',
            subtitle: 'Der Anrufbildschirm ist danach wieder einfarbig dunkel.',
            icon: Icons.hide_image_outlined,
            onPressed: _removeBackground,
          ),
      ],
    );
  }
}
