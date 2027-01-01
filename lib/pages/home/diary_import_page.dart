import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:saber/data/diary_import.dart';

/// Tagebuch aus einem Diarium-Export (ZIP mit JSON und Medien) übernehmen.
class DiaryImportPage extends StatefulWidget {
  const new({super.key});

  @override
  State<DiaryImportPage> createState() => _DiaryImportPageState();
}

class _DiaryImportPageState extends State<DiaryImportPage> {
  static const _screen = MethodChannel('de.luckykvd.feder/screen');

  DiariumArchive? archive;
  DiaryImportResult? result;
  int? year;
  int done = 0, total = 0;
  bool opening = false, running = false, stop = false;
  String? error;

  @override
  void dispose() {
    stop = true;
    if (!running) _cleanUp();
    super.dispose();
  }

  String? _picked;

  Future<void> _cleanUp() async {
    await archive?.close();
    archive = null;
    // Die Dateiauswahl legt eine unverschlüsselte Kopie im Zwischenspeicher ab.
    // Nur diese Kopie löschen, nie das Original.
    final copy = _picked;
    _picked = null;
    if (copy == null) return;
    try {
      final cache = await getTemporaryDirectory();
      if (copy.startsWith('${cache.path}/')) await File(copy).delete();
    } on Object catch (_) {}
  }

  Future<void> _keepOn(bool on) async {
    try {
      await _screen.invokeMethod('keepOn', {'on': on});
    } on Object catch (_) {}
  }

  Future<void> _pick() async {
    setState(() {
      opening = true;
      error = null;
      result = null;
    });
    try {
      await _cleanUp();
      final file = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: ['zip']);
      final path = file?.path;
      if (path != null) {
        _picked = path;
        final opened = await DiariumArchive.open(path);
        if (!mounted) {
          await opened.close();
          return;
        }
        archive = opened;
        year = null;
      }
    } on Object catch (e) {
      error = e is FormatException ? e.message : 'Die Datei lässt sich nicht lesen (${e.runtimeType}).';
    }
    if (mounted) setState(() => opening = false);
  }

  Future<void> _start() async {
    final source = archive;
    if (source == null) return;
    setState(() {
      running = true;
      stop = false;
      done = 0;
      total = 0;
      result = null;
      error = null;
    });
    await _keepOn(true);
    try {
      final out = await DiaryImport.run(
        source,
        await DiaryImportLog.standard(),
        year: year,
        cancelled: () => stop,
        onProgress: (d, t) {
          if (mounted && (d % 5 == 0 || d == t)) {
            setState(() {
              done = d;
              total = t;
            });
          }
        },
      );
      result = out;
    } on Object catch (e) {
      error = 'Import abgebrochen (${e.runtimeType}). Du kannst ihn erneut starten, er macht dort weiter.';
    } finally {
      await _keepOn(false);
      running = false;
      if (mounted) {
        setState(() {});
      } else {
        await _cleanUp();
      }
    }
  }

  static String _date(DateTime? d) {
    if (d == null) return '–';
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(d.day)}.${two(d.month)}.${d.year}';
  }

  static String _size(int bytes) => bytes > 1 << 30
      ? '${(bytes / (1 << 30)).toStringAsFixed(1)} GB'
      : '${(bytes / (1 << 20)).ceil()} MB';

  @override
  Widget build(BuildContext context) {
    final source = archive;
    final summary = source == null
        ? null
        : DiariumSummary.of(source, source.entries.where((e) => year == null || e.date.year == year));
    return PopScope(
      canPop: !running,
      child: Scaffold(
        appBar: AppBar(title: const Text('Diarium importieren')),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Text(
              'Wähle die ZIP-Datei deines Diarium-Exports (JSON). Vorhandene Einträge werden nie '
              'überschrieben. Vorher eine Gesamtsicherung anlegen. Das Gerät braucht freien Speicher '
              'von etwa der doppelten Größe des Exports.',
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: opening || running ? null : _pick,
              icon: const Icon(Icons.folder_zip_outlined),
              label: const Text('ZIP-Datei wählen'),
            ),
            if (opening) ...[
              const SizedBox(height: 16),
              const LinearProgressIndicator(),
              const Text('Datei wird geöffnet. Bei großen Exporten dauert das einige Minuten.'),
            ],
            if (error != null) ...[
              const SizedBox(height: 16),
              Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ],
            if (source != null && summary != null) ...[
              const SizedBox(height: 16),
              DropdownButton<int?>(
                value: year,
                isExpanded: true,
                onChanged: running ? null : (v) => setState(() => year = v),
                items: [
                  const DropdownMenuItem(value: null, child: Text('Alle Jahre')),
                  for (final y in {for (final e in source.entries) e.date.year})
                    DropdownMenuItem(value: y, child: Text('Nur $y')),
                ],
              ),
              Text(
                '${summary.entries} Einträge vom ${_date(summary.first)} bis ${_date(summary.last)}\n'
                '${summary.photos} Fotos, ${summary.videos} Videos, ${summary.audios} Tonaufnahmen '
                '(${_size(summary.bytes)})\n'
                '${summary.places} Einträge mit Ort für die Karte\n'
                'Nicht übernommen: ${summary.skipped} sonstige Anhänge (z. B. PDF), Schlagwörter, Tracker'
                '${summary.missing > 0 ? '\nIn der ZIP fehlen ${summary.missing} Anhänge' : ''}'
                '${summary.tooBig > 0 ? '\n${summary.tooBig} Anhänge sind zu groß (über 400 MB)' : ''}'
                '${source.unreadable > 0 ? '\n${source.unreadable} Datensätze ohne lesbares Datum' : ''}',
              ),
              const SizedBox(height: 12),
              if (!running)
                FilledButton(onPressed: summary.entries == 0 ? null : _start, child: const Text('Import starten'))
              else ...[
                LinearProgressIndicator(value: total == 0 ? null : done / total),
                Text('$done von $total Einträgen. Bitte Feder geöffnet lassen.'),
                TextButton(
                  onPressed: stop ? null : () => setState(() => stop = true),
                  child: Text(stop ? 'Wird angehalten …' : 'Anhalten'),
                ),
              ],
            ],
            if (result != null) ...[
              const SizedBox(height: 16),
              Text(
                '${result!.cancelled ? 'Angehalten. ' : 'Fertig. '}'
                '${result!.imported} übernommen, ${result!.already} waren schon da, ${result!.failed} fehlgeschlagen.\n'
                'Die neuen Dateien werden beim nächsten Abgleich hochgeladen.',
              ),
              for (final p in result!.problems.take(20)) Text(p),
            ],
          ],
        ),
      ),
    );
  }
}
