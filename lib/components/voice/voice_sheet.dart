import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:saber/data/voice_notes.dart';

/// Öffnet die Sprachnotizen: Aufnehmen und Abspielen.
/// Mit [noteName] gehören neue Aufnahmen zu dieser Notiz und nur ihre werden gelistet;
/// ohne ist es die Schnellaufnahme und die Liste zeigt alle.
Future<void> showVoiceSheet(BuildContext context, {String? noteName}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => VoiceSheet(noteName: noteName),
  );
}

class VoiceSheet extends StatefulWidget {
  const VoiceSheet({super.key, this.noteName});

  final String? noteName;

  @override
  State<VoiceSheet> createState() => _VoiceSheetState();
}

class _VoiceSheetState extends State<VoiceSheet> {
  List<VoiceNote> _items = const [];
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
    _reload();
  }

  @override
  void dispose() {
    _tick?.cancel();
    _poll?.cancel();
    // Nichts verlieren: laufende Aufnahme beim Schließen speichern
    if (VoiceNotes.isRecording) unawaited(VoiceNotes.stop());
    unawaited(VoiceNotes.stopPlay());
    super.dispose();
  }

  void _reload() {
    _items = VoiceNotes.list(noteName: widget.noteName);
    if (mounted) setState(() {});
  }

  Future<void> _toggleRecord() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      if (_recording) {
        _tick?.cancel();
        final v = await VoiceNotes.stop();
        _recording = false;
        _message = v == null ? 'Aufnahme zu kurz, nicht gespeichert.' : 'Gespeichert: ${_clock(v.time)}';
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
    final ok = await showDialog<bool>(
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
              Flexible(
                child: _items.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.symmetric(vertical: 24),
                        child: Text(
                          forNote ? 'Zu dieser Notiz gibt es noch keine Aufnahme.' : 'Noch keine Aufnahmen.',
                          textAlign: TextAlign.center,
                        ),
                      )
                    : ListView.builder(
                        shrinkWrap: true,
                        itemCount: _items.length,
                        itemBuilder: (context, i) => _row(_items[i]),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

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
          title: Text(_clock(v.time)),
          subtitle: widget.noteName == null ? Text(v.title) : null,
          trailing: IconButton(
            tooltip: 'Löschen',
            icon: const Icon(Icons.delete_outline),
            onPressed: () => _delete(v),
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
