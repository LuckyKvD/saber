import 'package:saber/data/prefs.dart';
import 'package:saber/data/throttle.dart';
import 'package:saber/components/day_line.dart';
import 'package:saber/data/day_log.dart';
import 'package:saber/data/move/achievements.dart';
import 'package:saber/components/theming/feder_context_menu.dart';
import '../../components/wheel_picker.dart';
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/diary.dart';
import 'package:saber/data/diary_media.dart';
import 'package:saber/data/diary_weather.dart';
import 'package:saber/data/diary_export.dart';
import 'package:saber/components/voice/voice_sheet.dart';
import 'package:saber/pages/camera/feder_camera_page.dart';
import 'package:saber/data/voice_notes.dart';
import 'package:saber/pages/home/diary_video_page.dart';
import 'package:saber/data/file_manager/decrypted_file_image.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/routes.dart';
import 'package:saber/pages/editor/editor.dart';
import 'package:saber/pages/home/diary_import_page.dart';
import 'package:saber/pages/home/diary_map.dart';
import 'package:url_launcher/url_launcher.dart';

/// Feder-Tagebuch: Kalender mit einem handschriftlichen Notizbuch pro Tag.
class DiaryPage extends StatefulWidget {
  const new({super.key});

  @override
  State<DiaryPage> createState() => _DiaryPageState();
}

class _DiaryPageState extends State<DiaryPage> {
  static const _months = [
    'Januar',
    'Februar',
    'März',
    'April',
    'Mai',
    'Juni',
    'Juli',
    'August',
    'September',
    'Oktober',
    'November',
    'Dezember',
  ];
  static const _weekdays = ['Mo', 'Di', 'Mi', 'Do', 'Fr', 'Sa', 'So'];

  late DateTime month = DateTime(DateTime.now().year, DateTime.now().month);
  List<String> entries = []; // Pfade ohne Endung
  List<String> strays = [];
  Map<String, DiaryLocation?> locations = {};
  Map<String, int> videoCounts = {};
  Map<String, List<DiaryMedia>> media = {};
  Map<int, Uint8List> dayPhotos = {}; // Tag → Foto für die Kalenderkachel
  Map<DateTime, DayLog> dayLogs = {};
  StreamSubscription<FileOperation>? _sub;
  late final _refresh = Throttle(() {
    if (mounted) _reload();
  });

  @override
  void initState() {
    super.initState();
    _reload();
    unawaited(Diary.cleanTempVideos());
    _sub = FileManager.fileWriteStream.stream.listen((event) {
      if (event.filePath.startsWith(Diary.root) || event.filePath.startsWith(VoiceNotes.root)) _refresh();
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    _refresh.cancel();
    super.dispose();
  }

  Set<int> get days => {
    for (final e in entries) ?Diary.dayFromName(Diary.baseName(e))?.day,
  };

  var _generation = 0;
  var _loadingMonth = true;

  /// In Stufen laden: erst welche Tage Einträge haben, dann Orte und Videos, dann die Fotos.
  /// So ist der Kalender sofort richtig, auch wenn das Entschlüsseln der Vorschauen dauert.
  Future<void> _reload() async {
    final shown = month;
    final run = ++_generation;
    bool stale() => !mounted || shown != month || run != _generation;

    final found = await Diary.entriesInMonth(shown.year, shown.month);
    if (stale()) return;
    setState(() {
      entries = found;
      _loadingMonth = false;
    });

    final logs = await DayLogs.month(shown.year, shown.month);
    final locs = <String, DiaryLocation?>{};
    final vids = <String, int>{};
    for (final e in found) {
      locs[e] = await Diary.readLocation(e);
      vids[e] = Diary.videosOf(e).length;
    }
    final mediaMap = Diary.mediaFor(found, VoiceNotes.listAll());
    if (stale()) return;
    setState(() {
      locations = locs;
      videoCounts = vids;
      media = mediaMap;
      dayLogs = logs;
    });

    final photos = <int, Uint8List>{};
    for (final e in found) {
      final d = Diary.dayFromName(Diary.baseName(e))?.day;
      if (d == null || photos.containsKey(d)) continue;
      final b = await Diary.calendarPhoto(e);
      if (stale()) return;
      if (b == null) continue;
      photos[d] = b;
      setState(() => dayPhotos = Map.of(photos));
    }
    final stray = await Diary.strayEntries();
    if (stale()) return;
    setState(() {
      dayPhotos = photos;
      strays = stray;
    });
  }

  void _shift(int delta) {
    setState(() {
      month = DateTime(month.year, month.month + delta);
      entries = [];
      locations = {};
      dayPhotos = {};
      dayLogs = {};
      _loadingMonth = true;
    });
    _reload();
  }

  Future<void> _jump() async {
    final picked = await wheelDate(
      context: context,
      initialDate: month,
      firstDate: DateTime(2000),
      lastDate: DateTime(DateTime.now().year + 5),
      helpText: 'Monat wählen',
    );
    if (picked == null) return;
    setState(() {
      month = DateTime(picked.year, picked.month);
      entries = [];
      locations = {};
      dayPhotos = {};
      dayLogs = {};
      _loadingMonth = true;
    });
    _reload();
  }

  List<String> _entriesOf(DateTime day) => [
    for (final e in entries)
      if (Diary.dayFromName(Diary.baseName(e)) == day) e,
  ];

  /// Tag antippen: kein Eintrag = neuer Eintrag, einer = öffnen, mehrere =
  /// Auswahl.
  Future<void> _openDay(DateTime day) async {
    // Noch nicht geladen: erst nachsehen, sonst wirkt der Tag leer.
    if (_loadingMonth) {
      entries = await Diary.entriesInMonth(day.year, day.month);
      if (!mounted) return;
    }
    final list = _entriesOf(day);
    if (list.isEmpty) return _openNew(day);
    if (list.length == 1) return _openEntry(list.first);
    final choice = await showModalBottomSheet<String>(useRootNavigator: false, 
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final e in list)
              ListTile(
                leading: const Icon(Icons.menu_book),
                title: Text(Diary.baseName(e)),
                onTap: () => Navigator.of(sheetContext).pop(e),
              ),
          ],
        ),
      ),
    );
    if (choice != null) await _openEntry(choice);
  }

  /// Der heutige Tag in früheren Jahren, zum Antippen und Lesen.
  Future<void> _onThisDay() async {
    final today = DateTime.now();
    final found = Diary.onThisDay(await Diary.allEntries(), today);
    if (!mounted) return;
    final title = '${today.day}. ${_months[today.month - 1]} in früheren Jahren';
    if (found.isEmpty) return _snack('Zum ${today.day}. ${_months[today.month - 1]} gibt es noch keine Einträge aus früheren Jahren.');
    final choice = await showModalBottomSheet<String>(
      useRootNavigator: false,
      isScrollControlled: true,
      context: context,
      builder: (sheet) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(sheet).height * 0.75),
          child: ListView.builder(
            shrinkWrap: true,
            itemCount: found.length + 1,
            itemBuilder: (_, i) {
              if (i == 0) return ListTile(title: Text(title, style: Theme.of(sheet).textTheme.titleMedium));
              final path = found[i - 1];
              final year = Diary.dayFromName(Diary.baseName(path))!.year;
              final age = today.year - year;
              return ListTile(
                key: Key('onthisday-$year-$i'),
                leading: SizedBox.square(
                  dimension: 56,
                  child: FutureBuilder(
                    future: Diary.calendarPhoto(path),
                    builder: (_, s) => s.data == null
                        ? const Icon(Icons.menu_book)
                        : ClipRRect(borderRadius: BorderRadius.circular(10), child: Image.memory(s.data!, fit: BoxFit.cover, cacheWidth: 200)),
                  ),
                ),
                title: Text('$year${Diary.parseName(Diary.baseName(path))!.rest}'),
                subtitle: Text(age == 1 ? 'vor einem Jahr' : 'vor $age Jahren'),
                onTap: () => Navigator.of(sheet).pop(path),
              );
            },
          ),
        ),
      ),
    );
    if (choice != null && mounted) await _openEntry(choice);
  }

  Future<void> _openEntry(String path) async {
    await context.push(RoutePaths.editFilePath(path));
    if (mounted) _reload();
  }

  Future<void> _openNew(DateTime day) async {
    final path = Diary.pathFor(day);
    // Ort nur für heute: beim Nachtragen wäre er falsch.
    final Future<DiaryLocation?>? location = Diary.isToday(day)
        ? Diary.captureLocation()
        : null;
    await context.push(RoutePaths.editFilePath(path));
    // Erst die Übersicht neu laden, die Ortung (kann dauern) kommt danach nach.
    if (mounted) _reload();
    if (location != null &&
        FileManager.doesFileExist('$path${Editor.extension}')) {
      final loc = await location;
      if (loc != null) {
        // Ortsname und Wetter des Tages gleich fest zum Eintrag speichern.
        await Diary.saveLocation(path, await DiaryPlaces.enrich(loc, day));
        if (mounted) _reload();
      }
    }
  }

  Future<void> _entryMenu(String path) async {
    final choice = await showModalBottomSheet<String>(useRootNavigator: false, 
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(
                Diary.baseName(path),
                style: Theme.of(sheetContext).textTheme.titleMedium,
              ),
            ),
            ListTile(
              leading: const Icon(Icons.edit),
              title: const Text('Beschriftung ändern'),
              onTap: () => Navigator.of(sheetContext).pop('label'),
            ),
            ListTile(
              leading: const Icon(Icons.videocam),
              title: const Text('Video aufnehmen (bis 2 Minuten)'),
              onTap: () => Navigator.of(sheetContext).pop('video'),
            ),
            if ((videoCounts[path] ?? 0) > 0)
              ListTile(
                leading: const Icon(Icons.video_library),
                title: Text('Videos ansehen (${videoCounts[path]})'),
                onTap: () => Navigator.of(sheetContext).pop('videos'),
              ),
            ListTile(
              key: const Key('diary-place-item'),
              leading: const Icon(Icons.edit_location_alt),
              title: Text(locations[path] == null ? 'Ort nachtragen …' : 'Ort ändern …'),
              onTap: () => Navigator.of(sheetContext).pop('place'),
            ),
            if (locations[path] != null && locations[path]!.weather == null)
              ListTile(
                key: const Key('diary-weather-item'),
                leading: const Icon(Icons.wb_sunny_outlined),
                title: const Text('Wetter des Tages zum Eintrag speichern'),
                onTap: () => Navigator.of(sheetContext).pop('wx'),
              ),
            ListTile(
              leading: const Icon(Icons.event),
              title: const Text('Auf anderes Datum verschieben'),
              onTap: () => Navigator.of(sheetContext).pop('date'),
            ),
            ListTile(
              leading: const Icon(Icons.delete_forever),
              title: const Text('Eintrag löschen'),
              onTap: () => Navigator.of(sheetContext).pop('delete'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || choice == null) return;
    final parsed = Diary.parseName(Diary.baseName(path));
    switch (choice) {
      case 'video':
        await _recordVideo(path);
        return;
      case 'videos':
        await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => DiaryVideosPage(path: path)));
        if (mounted) _reload();
        return;
      case 'place':
        if (parsed == null) return;
        await _setPlace(path, parsed.day);
        if (mounted) _reload();
        return;
      case 'wx':
        final cur = locations[path];
        if (cur == null || parsed == null) return;
        final withWx = await DiaryPlaces.enrich(cur, parsed.day, force: true);
        if (withWx.weather == null) {
          _snack('Wetter nicht abrufbar (Internet?).');
          return;
        }
        await Diary.updateLocation(path, withWx);
        if (mounted) _snack('Wetter gespeichert.');
      case 'label':
        final text = await _askText(
          'Beschriftung',
          (parsed?.rest ?? '').trim(),
        );
        if (text == null || parsed == null) return;
        final rest = text.trim().isEmpty ? '' : ' ${text.trim()}';
        if (FileManager.validateFilename(Diary.baseName(Diary.pathForNamed(parsed.day, rest))) != null) {
          _snack('Diese Beschriftung enthält ungültige Zeichen.');
          return;
        }
        await Diary.moveEntry(path, parsed.day, rest);
      case 'date':
        final picked = await wheelDate(
          context: context,
          initialDate: parsed?.day ?? DateTime.now(),
          firstDate: DateTime(2000),
          lastDate: DateTime(DateTime.now().year + 5),
          helpText: 'Neues Datum',
        );
        if (picked == null) return;
        await Diary.moveEntry(
          path,
          DateTime(picked.year, picked.month, picked.day),
          parsed?.rest ?? '',
        );
      case 'delete':
        final ok = await showDialog<bool>(useRootNavigator: false, 
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('Eintrag löschen?'),
            content: Text(
              '„${Diary.baseName(path)}“ wird samt Bildern und Ort gelöscht. '
              'Das lässt sich nicht rückgängig machen (außer über eine '
              'Sicherung).',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: const Text('Abbrechen'),
              ),
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: const Text('Löschen'),
              ),
            ],
          ),
        );
        if (ok != true) return;
        await Diary.deleteEntry(path);
    }
    if (mounted) _reload();
  }

  /// Ort eines Eintrags nachtragen oder ändern: per Ortsname (Ortssuche) oder mit dem aktuellen
  /// Standort. Ortsname und Wetter des Tages werden mitgespeichert.
  Future<void> _setPlace(String path, DateTime day) async {
    final controller = TextEditingController(text: locations[path]?.place ?? '');
    final r = await showDialog<(String, String)>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Ort für ${day.day}.${day.month}.${day.year}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(contextMenuBuilder: federContextMenu, 
              key: const Key('diary-place-field'),
              controller: controller,
              autofocus: true,
              decoration: const InputDecoration(labelText: 'Ortsname', hintText: 'z. B. Bingen'),
            ),
            if (!Diary.isToday(day))
              const Padding(
                padding: EdgeInsets.only(top: 12),
                child: Text('„Standort jetzt“ nimmt den Ort, an dem du gerade bist, nicht den des Tages.'),
              ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(), child: const Text('Abbrechen')),
          TextButton(key: const Key('diary-place-gps'), onPressed: () => Navigator.of(dialogContext).pop(('gps', '')), child: const Text('Standort jetzt')),
          FilledButton(key: const Key('diary-place-search'), onPressed: () => Navigator.of(dialogContext).pop(('name', controller.text)), child: const Text('Ort suchen')),
        ],
      ),
    );
    controller.dispose();
    if (r == null || !mounted) return;
    _snack('Ort wird gesucht …');
    final DiaryLocation? found = r.$1 == 'gps' ? await Diary.captureLocation() : await DiaryPlaces.byName(r.$2);
    if (found == null) {
      if (mounted) _snack(r.$1 == 'gps' ? 'Standort nicht ermittelbar (Ortungsfreigabe, Empfang?).' : 'Ort nicht gefunden (Internet nötig, Schreibweise prüfen).');
      return;
    }
    final full = await DiaryPlaces.enrich(found, day, force: true);
    await Diary.updateLocation(path, full);
    if (mounted) _snack(full.weather == null ? 'Ort gespeichert, Wetter war nicht abrufbar.' : 'Ort und Wetter gespeichert.');
  }

  Future<String?> _askText(String title, String initial) {
    final controller = TextEditingController(text: initial);
    return showDialog<String>(useRootNavigator: false, 
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: TextField(contextMenuBuilder: federContextMenu, controller: controller, autofocus: true),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Abbrechen'),
          ),
          TextButton(
            onPressed: () =>
                Navigator.of(dialogContext).pop(controller.text),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  /// Kurzes Video (Frontkamera, bis 120 s) aufnehmen und dem Eintrag zuordnen.
  Future<void> _recordVideo(String path) async {
    try {
      final tmp = await FederCameraPage.open(context, video: true);
      if (tmp == null || !mounted) return;
      await Diary.addVideo(path, File(tmp));
      if (mounted) {
        _snack('Video gespeichert (verschlüsselt).');
        _reload();
      }
    } on Object catch (e) {
      if (mounted) _snack('Video konnte nicht gespeichert werden: $e');
    }
  }

  var _exporting = false;

  Future<void> _export() async {
    if (_exporting) return;
    final scope = await showModalBottomSheet<DiaryExportScope>(useRootNavigator: false, 
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const ListTile(title: Text('Tagebuch als PDF exportieren')),
            ListTile(
              leading: const Icon(Icons.calendar_month),
              title: Text('Dieser Monat (${_months[month.month - 1]} ${month.year})'),
              subtitle: const Text('Ein PDF'),
              onTap: () => Navigator.of(sheetContext).pop(DiaryExportScope.month),
            ),
            ListTile(
              leading: const Icon(Icons.menu_book),
              title: const Text('Komplettes Tagebuch'),
              subtitle: const Text('Chronologisch; bei sehr vielen Seiten mehrere PDFs als ZIP'),
              onTap: () => Navigator.of(sheetContext).pop(DiaryExportScope.all),
            ),
            ListTile(
              key: const Key('diary-export-range'),
              leading: const Icon(Icons.date_range),
              title: const Text('Zeitraum wählen (von – bis)'),
              subtitle: const Text('Alle Einträge zwischen zwei Tagen, chronologisch'),
              onTap: () => Navigator.of(sheetContext).pop(DiaryExportScope.range),
            ),
            ListTile(
              leading: const Icon(Icons.today),
              title: const Text('Ein PDF pro Tag'),
              subtitle: const Text('Alle Tage als ZIP, nach Datum sortiert'),
              onTap: () => Navigator.of(sheetContext).pop(DiaryExportScope.perDay),
            ),
          ],
        ),
      ),
    );
    if (scope == null || !mounted) return;
    DateTimeRange? range;
    List<String>? all;
    if (scope == DiaryExportScope.range) {
      all = await Diary.allEntries();
      if (!mounted) return;
      final days = [for (final e in all) Diary.dayFromName(Diary.baseName(e))].whereType<DateTime>().toList()..sort();
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final first = days.isEmpty || days.first.isAfter(today) ? today : DateTime(days.first.year, days.first.month, days.first.day);
      final last = days.isEmpty || days.last.isBefore(today) ? today : DateTime(days.last.year, days.last.month, days.last.day);
      range = await showDateRangePicker(useRootNavigator: false, 
        context: context,
        firstDate: first,
        lastDate: last,
        initialDateRange: DateTimeRange(
          start: DateTime(month.year, month.month, 1).isBefore(first) ? first : DateTime(month.year, month.month, 1),
          end: DateTime(month.year, month.month + 1, 0).isAfter(last) ? last : DateTime(month.year, month.month + 1, 0),
        ),
        helpText: 'Zeitraum für den PDF-Export',
        saveText: 'Exportieren',
      );
      if (range == null || !mounted) return;
    }
    setState(() => _exporting = true);
    final messenger = ScaffoldMessenger.of(context);
    final progress = ValueNotifier<String>('Einträge werden vorbereitet …');
    messenger.showSnackBar(
      SnackBar(
        duration: const Duration(minutes: 10),
        content: ValueListenableBuilder<String>(valueListenable: progress, builder: (_, v, _) => Text(v)),
      ),
    );
    try {
      final list = scope == DiaryExportScope.month
          ? List.of(entries)
          : scope == DiaryExportScope.range
          ? DiaryExport.inRange(all ?? await Diary.allEntries(), range!.start, range.end)
          : await Diary.allEntries();
      if (!mounted) return;
      String ymd(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
      final label = scope == DiaryExportScope.month
          ? '${month.year}-${month.month.toString().padLeft(2, '0')}'
          : scope == DiaryExportScope.range
          ? '${ymd(range!.start)} bis ${ymd(range.end)}'
          : 'komplett';
      final out = await DiaryExport.build(
        context,
        scope: scope,
        entries: list,
        label: label,
        onProgress: (d, t) => progress.value = 'PDF wird erstellt: Eintrag $d von $t',
      );
      messenger.hideCurrentSnackBar();
      if (out == null) {
        if (mounted) _snack('Keine Einträge zum Exportieren.');
      } else if (mounted) {
        await FileManager.exportFile(out.name, out.bytes, context: context);
      }
    } on Object catch (e) {
      messenger.hideCurrentSnackBar();
      if (mounted) _snack('Export fehlgeschlagen: $e');
    } finally {
      progress.dispose();
      if (mounted) setState(() => _exporting = false);
    }
  }

  void _snack(String text) => ScaffoldMessenger.of(
    context,
  ).showSnackBar(SnackBar(content: Text(text)));

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final today = DateTime.now();
    final firstWeekday = DateTime(month.year, month.month, 1).weekday; // 1=Mo
    final daysInMonth = DateTime(month.year, month.month + 1, 0).day;
    final cells = firstWeekday - 1 + daysInMonth;
    final rows = (cells / 7).ceil();

    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () =>
            _openDay(DateTime(today.year, today.month, today.day)),
        icon: const Icon(Icons.edit),
        label: const Text('Heute schreiben'),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 96),
          children: [
            Center(
              child: ValueListenableBuilder<bool>(
                valueListenable: stows.diaryTyping,
                builder: (context, typing, _) => SegmentedButton<bool>(
                  key: const Key('diary-input'),
                  segments: const [
                    ButtonSegment(value: false, icon: Icon(Icons.draw_outlined), label: Text('Handschrift')),
                    ButtonSegment(value: true, icon: Icon(Icons.keyboard_outlined), label: Text('Tippen')),
                  ],
                  selected: {typing},
                  showSelectedIcon: false,
                  onSelectionChanged: (s) => stows.diaryTyping.value = s.first,
                ),
              ),
            ),
            Align(
              alignment: Alignment.centerRight,
              child: Wrap(
                children: [
                  TextButton.icon(
                    key: const Key('diary-onthisday'),
                    icon: const Icon(Icons.history),
                    label: const Text('Früher heute'),
                    onPressed: () => unawaited(_onThisDay()),
                  ),
                  TextButton.icon(
                    key: const Key('diary-export'),
                    icon: const Icon(Icons.picture_as_pdf),
                    label: const Text('PDF'),
                    onPressed: _exporting ? null : _export,
                  ),
                  TextButton.icon(
                    key: const Key('diary-import'),
                    icon: const Icon(Icons.file_download_outlined),
                    label: const Text('Import'),
                    onPressed: () async {
                      await Navigator.of(context).push(
                        MaterialPageRoute<void>(builder: (_) => const DiaryImportPage()),
                      );
                      if (mounted) await _reload();
                    },
                  ),
                  TextButton.icon(
                    icon: const Icon(Icons.public),
                    label: const Text('Karte'),
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(builder: (_) => const DiaryMapPage()),
                    ),
                  ),
                ],
              ),
            ),
            Row(
              children: [
                IconButton(
                  tooltip: 'Vorheriger Monat',
                  icon: const Icon(Icons.chevron_left),
                  onPressed: () => _shift(-1),
                ),
                Expanded(
                  child: TextButton(
                    onPressed: _jump,
                    child: Text(
                      '${_months[month.month - 1]} ${month.year}',
                      style: theme.textTheme.titleLarge,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Nächster Monat',
                  icon: const Icon(Icons.chevron_right),
                  onPressed: () => _shift(1),
                ),
              ],
            ),
            Row(
              children: [
                for (final w in _weekdays)
                  Expanded(
                    child: Center(
                      child: Text(w, style: theme.textTheme.labelMedium),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            for (var r = 0; r < rows; r++)
              Row(
                children: [
                  for (var c = 0; c < 7; c++)
                    Expanded(
                      child: _cell(
                        r * 7 + c - (firstWeekday - 1) + 1,
                        daysInMonth,
                        today,
                        cs,
                      ),
                    ),
                ],
              ),
            const Divider(height: 24),
            if (_loadingMonth)
              const LinearProgressIndicator(key: Key('diary-loading'))
            else if (entries.isEmpty)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: Text('Keine Einträge in diesem Monat')),
              ),
            for (final e in entries.reversed) _entryTile(e),
            ..._logOnly(),
            if (strays.isNotEmpty) ...[
              const Divider(height: 24),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 16),
                child: Text(
                  'Einträge ohne Datum im Namen (Titel auf TT.MM.JJJJ setzen, '
                  'dann landen sie im Kalender)',
                ),
              ),
              for (final path in strays)
                ListTile(
                  leading: const Icon(Icons.help_outline),
                  title: Text(path.substring(path.lastIndexOf('/') + 1)),
                  subtitle: Text(path.substring(1)),
                  onTap: () => _openEntry(path),
                  onLongPress: () => _entryMenu(path),
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _cell(int day, int daysInMonth, DateTime today, ColorScheme cs) {
    if (day < 1 || day > daysInMonth) return const SizedBox(height: 64);
    final date = DateTime(month.year, month.month, day);
    final has = days.contains(day);
    final isToday = Diary.isToday(date);
    final photo = dayPhotos[day];
    final border = isToday
        ? Border.all(color: cs.primary, width: 2)
        : Border.all(color: cs.outlineVariant.withValues(alpha: 0.4));
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: () => _openDay(date),
      child: Container(
        key: photo != null ? Key('diary-day-photo-$day') : null,
        height: 64,
        margin: const EdgeInsets.all(2),
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: has ? cs.primaryContainer : null,
          border: border,
          borderRadius: BorderRadius.circular(10),
        ),
        child: photo != null
            // Foto im Eintrag: es ersetzt die gelbe Kachel mit dem Punkt; die Zahl steht lesbar darüber.
            ? Stack(
                fit: StackFit.expand,
                children: [
                  Image.memory(photo, fit: BoxFit.cover, cacheWidth: 200, gaplessPlayback: true),
                  Positioned(
                    left: 4,
                    top: 2,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.55),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        '$day',
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 12),
                      ),
                    ),
                  ),
                ],
              )
            : Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    '$day',
                    style: TextStyle(
                      fontWeight: has || isToday ? FontWeight.w700 : FontWeight.w400,
                      color: has ? cs.onPrimaryContainer : cs.onSurface,
                    ),
                  ),
                  if (_cup(date) case final Trophy t)
                    TrophyIcon(t.tier, shape: t.shape, size: 16)
                  else if (has)
                    Icon(Icons.circle, size: 6, color: cs.onPrimaryContainer),
                ],
              ),
      ),
    );
  }

  /// Ort und darunter alle Videos und Sprachnotizen des Eintrags mit Uhrzeit.
  Widget? _subtitle(String path, DiaryLocation? loc) {
    final items = media[path] ?? const <DiaryMedia>[];
    final day = Diary.parseName(Diary.baseName(path))?.day;
    final log = day == null ? null : dayLogs[DateTime(day.year, day.month, day.day)];
    if (loc == null && items.isEmpty && log == null) return null;
    String two(int n) => n.toString().padLeft(2, '0');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (loc != null) Text('Ort: ${loc.shownLabel}'),
        if (loc?.weather != null) Text(DiaryPlaces.weatherText(loc!.weather!), key: Key('diary-weather-$path')),
        if (log != null) DayLine(log, health: stows.healthShow.value, day: day),
        if (items.isNotEmpty)
          Wrap(
            spacing: 6,
            runSpacing: 0,
            children: [
              for (final m in items)
                ActionChip(
                  key: Key('diary-media-${m.isVideo ? 'v' : 's'}-${m.time.millisecondsSinceEpoch}'),
                  visualDensity: VisualDensity.compact,
                  avatar: Icon(m.isVideo ? Icons.videocam : Icons.mic, size: 16),
                  label: Text('${two(m.time.hour)}:${two(m.time.minute)}'),
                  tooltip: m.isVideo ? 'Video abspielen' : 'Sprachnotiz anhören',
                  onPressed: () async {
                    if (m.isVideo) {
                      await Navigator.of(context).push(
                        MaterialPageRoute<void>(builder: (_) => DiaryVideoPlayerPage(file: m.file!)),
                      );
                    } else {
                      final note = m.voice!.note;
                      await showVoiceSheet(context, noteName: note.isEmpty ? null : note);
                    }
                    if (mounted) _reload();
                  },
                ),
            ],
          ),
      ],
    );
  }

  /// Der höchste Pokal eines Tages für die Kalenderkachel.
  Trophy? _cup(DateTime date) {
    if (!stows.healthShow.value) return null;
    final got = [for (final t in dayLogs[date]?.awarded ?? const <Trophy>[]) if (!t.quiet) t]..sort((a, b) => b.tier.index - a.tier.index);
    return got.firstOrNull;
  }

  /// Tage mit Bilanz, aber ohne Eintrag.
  List<Widget> _logOnly() {
    final written = {
      for (final e in entries)
        if (Diary.parseName(Diary.baseName(e)) case final p?) DateTime(p.day.year, p.day.month, p.day.day),
    };
    final list = [for (final d in dayLogs.keys) if (!written.contains(d)) d]..sort((a, b) => b.compareTo(a));
    if (list.isEmpty) return const [];
    return [
      const Divider(height: 24),
      for (final d in list)
        ListTile(
          key: Key('diary-log-${d.day}'),
          title: Text('${d.day}.${d.month}.${d.year} · Tagesbilanz'),
          subtitle: DayLine(dayLogs[d]!, health: stows.healthShow.value, day: d),
          onTap: () => _openDay(d),
        ),
    ];
  }

  Widget _entryTile(String path) {
    const wd = ['Mo', 'Di', 'Mi', 'Do', 'Fr', 'Sa', 'So'];
    final parsed = Diary.parseName(Diary.baseName(path));
    if (parsed == null) return const SizedBox.shrink();
    final day = parsed.day;
    final loc = locations[path];
    final file = FileManager.getFile('$path${Editor.extension}.p');
    String two(int n) => n.toString().padLeft(2, '0');
    return ListTile(
      leading: SizedBox(
        width: 48,
        height: 64,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: Colors.white,
            border: Border.all(
              color: Theme.of(context).colorScheme.outlineVariant,
            ),
            borderRadius: BorderRadius.circular(4),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: file.existsSync()
                ? Image(
                    image: DecryptedFileImage(file),
                    fit: BoxFit.cover,
                    alignment: Alignment.topCenter,
                    gaplessPlayback: true,
                    errorBuilder: (_, _, _) =>
                        const Icon(Icons.menu_book, color: Colors.black45),
                  )
                : const Icon(Icons.menu_book, color: Colors.black45),
          ),
        ),
      ),
      title: Text(
        '${wd[day.weekday - 1]}, ${two(day.day)}.${two(day.month)}.${day.year}'
        '${parsed.rest}',
      ),
      subtitle: _subtitle(path, loc),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if ((videoCounts[path] ?? 0) > 0)
            IconButton(
              tooltip: 'Videos ansehen (${videoCounts[path]})',
              icon: const Icon(Icons.videocam),
              onPressed: () async {
                await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => DiaryVideosPage(path: path)));
                if (mounted) _reload();
              },
            ),
          IconButton(
            key: Key('diary-record-$path'),
            tooltip: 'Video aufnehmen (bis 2 Minuten)',
            icon: const Icon(Icons.video_call_outlined),
            onPressed: () => _recordVideo(path),
          ),
          if (loc != null)
            IconButton(
              tooltip: 'Auf Karte zeigen',
              icon: const Icon(Icons.place),
              onPressed: () => launchUrl(loc.mapUri),
            ),
          IconButton(
            tooltip: 'Verwalten',
            icon: const Icon(Icons.more_vert),
            onPressed: () => _entryMenu(path),
          ),
        ],
      ),
      onTap: () => _openEntry(path),
      onLongPress: () => _entryMenu(path),
    );
  }
}
