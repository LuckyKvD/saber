import 'package:saber/components/theming/feder_context_menu.dart';
import 'dart:async';

import 'package:flutter/services.dart';

import 'package:material_ui/material_ui.dart';
import 'package:saber/data/notify/note_reminders.dart';
import 'package:saber/data/notify/notices.dart';
import 'package:saber/data/notify/resume_reminders.dart';
import 'package:saber/data/speech.dart';
import 'package:saber/data/voice_notes.dart';
import 'package:saber/pages/calendar/note_reminders_page.dart';

/// Öffnet die Sprachnotizen: Aufnehmen und Abspielen.
/// Mit [noteName] gehören neue Aufnahmen zu dieser Notiz und nur ihre werden gelistet;
/// ohne ist es die Schnellaufnahme und die Liste zeigt alle.
/// Die Aufnahme beginnt nie von selbst: erst der Knopf „Aufnahme starten“ startet sie.
Future<void> showVoiceSheet(
  BuildContext context, {
  String? noteName,
  void Function(String text)? onInsertText,
  void Function(VoiceNote recording)? onRecorded,
}) {
  return showModalBottomSheet<void>(useRootNavigator: false, 
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    // Auf Tablets nicht über die ganze Breite.
    constraints: const BoxConstraints(maxWidth: 440),
    builder: (_) => VoiceSheet(noteName: noteName, onInsertText: onInsertText, onRecorded: onRecorded),
  );
}

class VoiceSheet extends StatefulWidget {
  const VoiceSheet({super.key, this.noteName, this.onInsertText, this.onRecorded});

  final String? noteName;

  /// Gesetzt, wenn das Fenster aus einer offenen Notiz kommt: Die Abschrift kann dann (nur auf Wunsch)
  /// als Textfeld an die Notiz gehängt werden.
  final void Function(String text)? onInsertText;

  /// Wird nach jeder gespeicherten Aufnahme gerufen (für das Audiosymbol in der Notiz).
  final void Function(VoiceNote recording)? onRecorded;

  @override
  State<VoiceSheet> createState() => _VoiceSheetState();
}

class _VoiceSheetState extends State<VoiceSheet> with WidgetsBindingObserver {
  List<VoiceNote> _items = const [];
  List<String> _folders = const [];

  /// Aktueller Ordner innerhalb von `/Sprachnotizen` (leer = oberste Ebene).
  var _folder = '';
  var _recording = false;
  var _busy = false;
  var _elapsed = Duration.zero;
  Timer? _tick;
  String? _message;

  VoiceNote? _playing;
  var _playPos = 0;
  var _playDur = 0;
  var _isPlaying = false;
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _reload();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _tick?.cancel();
    _poll?.cancel();
    // Nichts verlieren: laufende Aufnahme beim Schließen speichern
    if (VoiceNotes.isRecording) {
      final recorded = widget.onRecorded;
      unawaited(
        VoiceNotes.stop().then((v) {
          if (v != null) recorded?.call(v);
        }),
      );
    }
    unawaited(VoiceNotes.stopPlay());
    _titleCtl.dispose();
    super.dispose();
  }

  /// Geht die App in den Hintergrund, endet die Aufnahme sofort (gespeichert) und die
  /// Wiedergabe stoppt. Aufnahmen im Hintergrund soll es nie geben.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.hidden && state != AppLifecycleState.paused) return;
    if (_recording) {
      _tick?.cancel();
      _recording = false;
      unawaited(
        VoiceNotes.stop().then((v) {
          if (v != null) widget.onRecorded?.call(v);
          if (!mounted) return;
          _message = v == null ? 'Aufnahme zu kurz, nicht gespeichert.' : 'Aufnahme beendet (App im Hintergrund): ${_clock(v.time)}';
          _reload();
        }),
      );
    }
    if (_playing != null) unawaited(_stopPlayback());
  }

  final _titleCtl = TextEditingController();
  final _lengths = <String, int>{};
  var _measuring = false;

  /// Längen der Aufnahmen im Hintergrund bestimmen (nacheinander; gemerkt, also nur einmal je Aufnahme).
  Future<void> _loadDurations() async {
    if (_measuring) return;
    _measuring = true;
    try {
      for (final v in [..._items]) {
        if (!mounted) return;
        if (_lengths.containsKey(v.path)) continue;
        final secs = await VoiceNotes.durationSeconds(v);
        if (secs != null && mounted) setState(() => _lengths[v.path] = secs);
      }
    } finally {
      _measuring = false;
    }
  }

  void _reload() {
    _items = VoiceNotes.list(noteName: widget.noteName, folder: _folder);
    _folders = widget.noteName == null ? VoiceNotes.folders(folder: _folder) : const [];
    if (mounted) setState(() {});
    unawaited(_loadDurations());
    // Neue/abgelegte Schnellaufnahme: tägliche Erinnerung (19:00) neu planen.
    if (VoiceNotes.supported) unawaited(Notices.instance.planResume().catchError((Object _) => -1));
  }

  Future<void> _toggleRecord() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      if (_recording) {
        _tick?.cancel();
        var v = await VoiceNotes.stop();
        _recording = false;
        // Optionaler Titel statt Datum: gleich beim Speichern vergeben (später jederzeit über ⋮ → Umbenennen änderbar).
        final title = _titleCtl.text.trim();
        if (v != null && title.isNotEmpty) {
          v = await VoiceNotes.rename(v, title) ?? v;
        }
        _titleCtl.clear();
        if (v != null) widget.onRecorded?.call(v);
        _message = v == null ? 'Aufnahme zu kurz, nicht gespeichert.' : 'Gespeichert: ${v.custom.isNotEmpty ? v.custom : _clock(v.time)}';
        _reload();
      } else {
        await _stopPlayback();
        final err = await VoiceNotes.start(noteName: widget.noteName);
        if (err != null) {
          _message = err;
        } else {
          _recording = true;
          _message = null;
          _elapsed = Duration.zero;
          _tick = Timer.periodic(const Duration(seconds: 1), (_) {
            if (mounted) setState(() => _elapsed += const Duration(seconds: 1));
          });
        }
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _stopPlayback() async {
    _poll?.cancel();
    await VoiceNotes.stopPlay();
    _playing = null;
    _isPlaying = false;
    if (mounted) setState(() {});
  }

  Future<void> _play(VoiceNote v) async {
    if (_recording) return;
    if (_playing?.path == v.path) {
      if (_isPlaying) {
        await VoiceNotes.pause();
      } else {
        await VoiceNotes.resume();
      }
      return;
    }
    final dur = await VoiceNotes.play(v);
    if (dur == null) {
      setState(() => _message = 'Wiedergabe nicht möglich.');
      return;
    }
    _playing = v;
    _playDur = dur;
    _playPos = 0;
    _isPlaying = true;
    _poll?.cancel();
    _poll = Timer.periodic(const Duration(milliseconds: 300), (_) async {
      final s = await VoiceNotes.state();
      if (!mounted) return;
      setState(() {
        _isPlaying = s.playing;
        _playPos = s.pos;
        if (s.dur > 0) _playDur = s.dur;
      });
      // Ende erreicht: zurücksetzen
      if (!s.playing && _playDur > 0 && s.pos >= _playDur - 200) {
        _poll?.cancel();
        await VoiceNotes.stopPlay();
        if (mounted) {
          setState(() {
            _playing = null;
            _isPlaying = false;
          });
        }
      }
    });
    setState(() {});
  }

  Future<void> _delete(VoiceNote v) async {
    final ok = await showDialog<bool>(useRootNavigator: false, 
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Aufnahme löschen?'),
        content: Text('Die Aufnahme vom ${_clock(v.time)} wird gelöscht (nur über eine Sicherung wiederherstellbar).'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Abbrechen')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Löschen')),
        ],
      ),
    );
    if (ok != true) return;
    if (_playing?.path == v.path) await _stopPlayback();
    await VoiceNotes.delete(v);
    for (final r in NoteReminders.instance.forPath(v.path)) {
      await NoteReminders.instance.remove(r.id);
    }
    _reload();
  }

  Future<String?> _askText(String title, {String initial = '', String ok = 'OK'}) {
    final c = TextEditingController(text: initial);
    return showDialog<String>(useRootNavigator: false, 
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(contextMenuBuilder: federContextMenu, 
          key: const Key('voice-text-input'),
          controller: c,
          autofocus: true,
          textCapitalization: TextCapitalization.sentences,
          onSubmitted: (v) => Navigator.pop(ctx, v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Abbrechen')),
          TextButton(onPressed: () => Navigator.pop(ctx, c.text), child: Text(ok)),
        ],
      ),
    );
  }

  void _say(String m) {
    if (mounted) setState(() => _message = m);
  }

  Future<void> _rename(VoiceNote v) async {
    final t = await _askText('Aufnahme umbenennen', initial: v.custom, ok: 'Umbenennen');
    if (t == null) return;
    if (_playing?.path == v.path) await _stopPlayback();
    final n = await VoiceNotes.rename(v, t);
    if (n != null && n.path != v.path) await NoteReminders.instance.moved(v.path, n.path);
    _reload();
  }

  /// Abschrift zeigen; gibt es noch keine, wird die Aufnahme zuerst abgeschrieben.
  Future<void> _transcript(VoiceNote v, {bool again = false}) async {
    if (_recording) return;
    String? text = again ? null : await VoiceNotes.transcriptOf(v);
    if (text == null) {
      if (_playing?.path == v.path) await _stopPlayback();
      final progress = ValueNotifier<String>('Aufnahme wird vorbereitet …');
      var open = true;
      unawaited(
        showDialog<void>(
          useRootNavigator: false,
          context: context,
          barrierDismissible: false,
          builder: (c) => AlertDialog(
            key: const Key('voice-transcribe-dialog'),
            title: const Text('Schreibe ab …'),
            content: ValueListenableBuilder<String>(
              valueListenable: progress,
              builder: (_, t, _) => Column(mainAxisSize: MainAxisSize.min, children: [const LinearProgressIndicator(), const SizedBox(height: 12), Text(t)]),
            ),
            actions: [TextButton(onPressed: () => unawaited(Speech.cancelTranscribe()), child: const Text('Abbrechen'))],
          ),
        ).then((_) => open = false),
      );
      String? error;
      try {
        text = await VoiceNotes.transcribe(v, onProgress: (d, t) => progress.value = 'Abschnitt ${d + 1} von $t');
      } on StateError catch (e) {
        error = e.message;
      } on Object catch (e) {
        error = 'Abschreiben fehlgeschlagen: $e';
      }
      if (mounted && open) Navigator.of(context).pop();
      progress.dispose();
      if (!mounted) return;
      if (text == null) {
        _say(error ?? 'Abschreiben fehlgeschlagen.');
        return;
      }
      _reload();
    }
    if (!mounted) return;
    final shown = text;
    final again2 = await showDialog<bool>(
      useRootNavigator: false,
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Abschrift'),
        content: SingleChildScrollView(child: SelectableText(shown, key: const Key('voice-transcript-text'), contextMenuBuilder: federContextMenu)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Neu abschreiben')),
          if (widget.onInsertText != null)
            FilledButton(
              key: const Key('voice-transcript-attach'),
              onPressed: () {
                widget.onInsertText!(shown);
                Navigator.pop(c, false);
                _say('Als Textfeld an die Notiz gehängt.');
              },
              child: const Text('An Notiz hängen'),
            ),
          TextButton(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: shown));
              if (c.mounted) Navigator.pop(c, false);
            },
            child: const Text('Kopieren'),
          ),
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Schließen')),
        ],
      ),
    );
    if (again2 == true) unawaited(_transcript(v, again: true));
  }

  /// Hängt die Abschrift (nur auf Wunsch) als Textfeld an die Notiz; schreibt bei Bedarf zuerst ab.
  Future<void> _attach(VoiceNote v) async {
    if (_recording) return;
    final text = await VoiceNotes.transcriptOf(v);
    if (text == null) {
      // Erst abschreiben; im Ergebnisfenster entscheidest du dann mit „An Notiz hängen“.
      await _transcript(v);
      return;
    }
    widget.onInsertText?.call(text);
    _say('Als Textfeld an die Notiz gehängt.');
  }

  Future<void> _archive(VoiceNote v) async {
    if (_playing?.path == v.path) await _stopPlayback();
    final n = await VoiceNotes.archive(v);
    if (n != null && n.path != v.path) await NoteReminders.instance.moved(v.path, n.path);
    _say('Archiviert (Ordner „${VoiceNotes.archiveFolder}“).');
    _reload();
  }

  Future<void> _move(VoiceNote v) async {
    final targets = <String>['', ...VoiceNotes.allFolders()]..remove(v.folder);
    final dest = await showModalBottomSheet<String>(useRootNavigator: false, 
      context: context,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const ListTile(title: Text('Verschieben nach …')),
            for (final f in targets)
              ListTile(
                leading: Icon(f.isEmpty ? Icons.mic : Icons.folder_outlined),
                title: Text(f.isEmpty ? 'Oberste Ebene' : f),
                onTap: () => Navigator.pop(ctx, f),
              ),
            ListTile(
              leading: const Icon(Icons.create_new_folder_outlined),
              title: const Text('Neuer Ordner …'),
              onTap: () => Navigator.pop(ctx, '\u0000neu'),
            ),
          ],
        ),
      ),
    );
    if (dest == null) return;
    var target = dest;
    if (dest == '\u0000neu') {
      final name = await _askText('Neuer Ordner', ok: 'Anlegen');
      if (name == null) return;
      final clean = VoiceNotes.cleanFolderName(name);
      if (clean == null) return _say('Der Ordnername ist nicht brauchbar.');
      await VoiceNotes.createFolder(_folder, clean);
      target = _folder.isEmpty ? clean : '$_folder/$clean';
    }
    if (_playing?.path == v.path) await _stopPlayback();
    final n = await VoiceNotes.moveToFolder(v, target);
    if (n != null && n.path != v.path) await NoteReminders.instance.moved(v.path, n.path);
    _say('Verschoben nach ${target.isEmpty ? 'Oberste Ebene' : target}.');
    _reload();
  }

  Future<void> _newFolder() async {
    final name = await _askText('Neuer Ordner', ok: 'Anlegen');
    if (name == null) return;
    final ok = await VoiceNotes.createFolder(_folder, name);
    if (!ok) _say('Ordner nicht angelegt (Name unbrauchbar oder schon vorhanden).');
    _reload();
  }

  Future<void> _folderMenu(String name, String choice) async {
    if (choice == 'rename') {
      final t = await _askText('Ordner umbenennen', initial: name, ok: 'Umbenennen');
      if (t == null) return;
      if (!await VoiceNotes.renameFolder(_folder, name, t)) _say('Umbenennen nicht möglich (Name unbrauchbar oder schon vorhanden).');
    } else if (choice == 'delete') {
      if (!await VoiceNotes.deleteFolder(_folder, name)) _say('Der Ordner ist nicht leer. Erst die Aufnahmen verschieben oder löschen.');
    }
    _reload();
  }

  void _openFolder(String name) {
    _folder = _folder.isEmpty ? name : '$_folder/$name';
    _message = null;
    unawaited(_stopPlayback());
    _reload();
  }

  void _up() {
    final i = _folder.lastIndexOf('/');
    _folder = i < 0 ? '' : _folder.substring(0, i);
    _message = null;
    unawaited(_stopPlayback());
    _reload();
  }

  static String _two(int n) => n.toString().padLeft(2, '0');

  static String _clock(DateTime t) => '${_two(t.day)}.${_two(t.month)}.${t.year} ${_two(t.hour)}:${_two(t.minute)}';

  static String _mmss(int ms) {
    final s = ms ~/ 1000;
    return '${_two(s ~/ 60)}:${_two(s % 60)}';
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final forNote = widget.noteName != null;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.8),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                forNote ? 'Aufnahmen zu „${widget.noteName}“' : 'Sprachnotizen',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 12),
              TextField(contextMenuBuilder: federContextMenu, 
                key: const Key('voice-title'),
                controller: _titleCtl,
                textInputAction: TextInputAction.done,
                decoration: const InputDecoration(
                  isDense: true,
                  border: OutlineInputBorder(),
                  labelText: 'Titel (optional)',
                  hintText: 'Sonst gilt das Datum',
                  prefixIcon: Icon(Icons.title),
                ),
              ),
              const SizedBox(height: 12),
              Center(
                child: FilledButton.icon(
                  key: const Key('voice-record'),
                  style: FilledButton.styleFrom(
                    backgroundColor: _recording ? cs.error : cs.primary,
                    foregroundColor: _recording ? cs.onError : cs.onPrimary,
                    padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 16),
                  ),
                  onPressed: _busy ? null : _toggleRecord,
                  icon: Icon(_recording ? Icons.stop : Icons.mic),
                  label: Text(_recording ? 'Stopp  ${_mmss(_elapsed.inMilliseconds)}' : 'Aufnahme starten'),
                ),
              ),
              if (_message != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(_message!, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodySmall),
                ),
              const SizedBox(height: 8),
              const Divider(height: 1),
              if (!forNote)
                Row(
                  children: [
                    if (_folder.isNotEmpty)
                      IconButton(key: const Key('voice-up'), tooltip: 'Eine Ebene hoch', icon: const Icon(Icons.arrow_back), onPressed: _up),
                    Expanded(
                      child: Text(
                        _folder.isEmpty ? 'Oberste Ebene' : _folder,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.labelLarge,
                      ),
                    ),
                    TextButton.icon(
                      key: const Key('voice-new-folder'),
                      onPressed: _newFolder,
                      icon: const Icon(Icons.create_new_folder_outlined),
                      label: const Text('Ordner'),
                    ),
                  ],
                ),
              Flexible(
                child: (_items.isEmpty && _folders.isEmpty)
                    ? Padding(
                        padding: const EdgeInsets.symmetric(vertical: 24),
                        child: Text(
                          forNote ? 'Zu dieser Notiz gibt es noch keine Aufnahme.' : 'Noch keine Aufnahmen.',
                          textAlign: TextAlign.center,
                        ),
                      )
                    : ListView(
                        shrinkWrap: true,
                        children: [
                          for (final f in _folders) _folderRow(f),
                          for (final v in _items) _row(v),
                        ],
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _folderRow(String name) => ListTile(
    key: Key('voice-folder-$name'),
    dense: true,
    contentPadding: EdgeInsets.zero,
    leading: const Icon(Icons.folder_outlined),
    title: Text(name),
    onTap: () => _openFolder(name),
    trailing: PopupMenuButton<String>(
      tooltip: 'Ordner',
      onSelected: (c) => _folderMenu(name, c),
      itemBuilder: (_) => const [
        PopupMenuItem(value: 'rename', child: Text('Umbenennen')),
        PopupMenuItem(value: 'delete', child: Text('Löschen (nur wenn leer)')),
      ],
    ),
  );

  Widget _row(VoiceNote v) {
    final active = _playing?.path == v.path;
    return Column(
      children: [
        ListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          leading: IconButton(
            key: Key('voice-play-${v.path}'),
            icon: Icon(active && _isPlaying ? Icons.pause_circle : Icons.play_circle),
            iconSize: 36,
            onPressed: _recording ? null : () => _play(v),
          ),
          title: Text(v.custom.isNotEmpty ? v.custom : _clock(v.time)),
          subtitle: Text(
            [
              if (_lengths[v.path] != null) VoiceNotes.formatLength(_lengths[v.path]!),
              if (v.custom.isNotEmpty) _clock(v.time),
              if (widget.noteName == null && v.custom.isEmpty) v.title,
              if (widget.noteName != null && v.folder.isNotEmpty) v.folder,
              if (VoiceNotes.hasTranscript(v)) 'mit Abschrift',
            ].join(' · '),
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (Speech.supported)
                IconButton(
                  key: Key('voice-transcript-${v.path}'),
                  tooltip: VoiceNotes.hasTranscript(v) ? 'Abschrift anzeigen' : 'Abschreiben',
                  icon: Icon(VoiceNotes.hasTranscript(v) ? Icons.notes : Icons.subtitles_outlined),
                  onPressed: () => unawaited(_transcript(v)),
                ),
              PopupMenuButton<String>(
            key: Key('voice-menu-${v.path}'),
            tooltip: 'Mehr',
            onSelected: (c) {
              switch (c) {
                case 'transcript':
                  unawaited(_transcript(v));
                case 'attach':
                  unawaited(_attach(v));
                case 'rename':
                  unawaited(_rename(v));
                case 'move':
                  unawaited(_move(v));
                case 'archive':
                  unawaited(_archive(v));
                case 'daily':
                  unawaited(ResumeReminders.instance.setOff(ResumeReminders.voiceKey(v), !ResumeReminders.instance.isOff(ResumeReminders.voiceKey(v))));
                case 'remind':
                  unawaited(showNoteReminderDialog(context, path: v.path, kind: 'v'));
                case 'delete':
                  unawaited(_delete(v));
              }
            },
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'remind', child: Text('Erinnerung …')),
              if (v.note.isEmpty)
                PopupMenuItem(
                  value: 'daily',
                  child: Text(ResumeReminders.instance.isOff(ResumeReminders.voiceKey(v)) ? 'Tägliche Erinnerung (19:00) einschalten' : 'Tägliche Erinnerung (19:00) abschalten'),
                ),
              if (Speech.supported) PopupMenuItem(value: 'transcript', child: Text(VoiceNotes.hasTranscript(v) ? 'Abschrift anzeigen' : 'Abschreiben')),
              if (Speech.supported && widget.onInsertText != null) const PopupMenuItem(value: 'attach', child: Text('Abschrift an die Notiz hängen')),
              const PopupMenuItem(value: 'rename', child: Text('Umbenennen')),
              const PopupMenuItem(value: 'move', child: Text('Verschieben …')),
              if (v.folder != VoiceNotes.archiveFolder) const PopupMenuItem(value: 'archive', child: Text('Archivieren')),
              const PopupMenuItem(value: 'delete', child: Text('Löschen')),
            ],
          ),
            ],
          ),
        ),
        if (active)
          Row(
            children: [
              Text(_mmss(_playPos), style: Theme.of(context).textTheme.bodySmall),
              Expanded(
                child: Slider(
                  value: _playPos.clamp(0, _playDur <= 0 ? 1 : _playDur).toDouble(),
                  max: _playDur <= 0 ? 1 : _playDur.toDouble(),
                  onChanged: (x) {
                    setState(() => _playPos = x.round());
                    unawaited(VoiceNotes.seek(x.round()));
                  },
                ),
              ),
              Text(_mmss(_playDur), style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
      ],
    );
  }
}
