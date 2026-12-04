import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:saber/data/kino/kino_library.dart';
import 'package:saber/data/kino/mediathek.dart';
import 'package:saber/pages/kino/kino_player_page.dart';

typedef MediathekSearcher = Future<MediathekResult> Function({String text, String? channel, int minMinutes, int offset});

/// Mediathek der öffentlich-rechtlichen Sender: Suche, Senderfilter, Mindestdauer, Merkliste.
/// Nur Streaming; die Beiträge laufen im Kino-Player.
class MediathekPage extends StatefulWidget {
  const MediathekPage({super.key, this.searcher});

  /// Für Tests: ersetzt die Netzabfrage.
  final MediathekSearcher? searcher;

  @override
  State<MediathekPage> createState() => _MediathekPageState();
}

class _MediathekPageState extends State<MediathekPage> {
  final lib = KinoLibrary.instance;
  final _text = TextEditingController();
  Timer? _debounce;
  var _items = <MediathekItem>[];
  var _total = 0;
  var _loading = false;
  var _favs = false;
  String? _channel;
  var _minMinutes = 0;
  String? _error;
  var _round = 0; // verwirft veraltete Antworten

  MediathekSearcher get _search => widget.searcher ?? ({String text = '', String? channel, int minMinutes = 0, int offset = 0}) => MediathekApi.search(text: text, channel: channel, minMinutes: minMinutes, offset: offset);

  @override
  void initState() {
    super.initState();
    lib.addListener(_changed);
    unawaited(_load(reset: true));
  }

  @override
  void dispose() {
    lib.removeListener(_changed);
    _debounce?.cancel();
    _text.dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<void> _load({required bool reset}) async {
    final round = ++_round;
    setState(() {
      _loading = true;
      _error = null;
      if (reset) _items = [];
    });
    try {
      final r = await _search(text: _text.text, channel: _channel, minMinutes: _minMinutes, offset: reset ? 0 : _items.length);
      if (!mounted || round != _round) return;
      setState(() {
        _items = reset ? r.items : [..._items, ...r.items];
        _total = r.total;
      });
    } on Object catch (e) {
      if (!mounted || round != _round) return;
      setState(() => _error = 'Die Mediathek-Suche ist gerade nicht erreichbar: $e');
    }
    if (mounted && round == _round) setState(() => _loading = false);
  }

  void _queued() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 450), () => unawaited(_load(reset: true)));
  }

  Future<void> _pickChannel() async {
    final c = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: ListView(
          children: [
            ListTile(key: const Key('mt-channel-all'), title: const Text('Alle Sender'), selected: _channel == null, onTap: () => Navigator.pop(ctx, '')),
            for (final s in MediathekApi.channels) ListTile(key: Key('mt-channel-$s'), title: Text(s), selected: _channel == s, onTap: () => Navigator.pop(ctx, s)),
          ],
        ),
      ),
    );
    if (c == null) return;
    _channel = c.isEmpty ? null : c;
    unawaited(_load(reset: true));
  }

  Future<void> _pickMinutes() async {
    final m = await showModalBottomSheet<int>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final v in const [0, 20, 45, 60, 90]) ListTile(key: Key('mt-min-$v'), title: Text(v == 0 ? 'Jede Länge' : 'Mindestens $v Minuten'), selected: _minMinutes == v, onTap: () => Navigator.pop(ctx, v)),
          ],
        ),
      ),
    );
    if (m == null) return;
    _minMinutes = m;
    unawaited(_load(reset: true));
  }

  Future<void> _play(MediathekItem i) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => KinoPlayerPage(file: i.toFile(), title: i.title, overview: i.description)));
  }

  static String _date(int ts) {
    if (ts <= 0) return '';
    final d = DateTime.fromMillisecondsSinceEpoch(ts * 1000);
    return '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}.${d.year}';
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final shown = _favs ? MediathekFavs.load() : _items;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Mediathek'),
        actions: [
          IconButton(
            key: const Key('mt-favs'),
            tooltip: _favs ? 'Suche anzeigen' : 'Merkliste anzeigen',
            icon: Icon(_favs ? Icons.star : Icons.star_border),
            onPressed: () => setState(() => _favs = !_favs),
          ),
        ],
        bottom: _loading ? const PreferredSize(preferredSize: Size.fromHeight(3), child: LinearProgressIndicator()) : null,
      ),
      body: Column(
        children: [
          if (!_favs)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              child: TextField(
                key: const Key('mt-search'),
                controller: _text,
                decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Titel oder Sendung suchen', isDense: true),
                textInputAction: TextInputAction.search,
                onChanged: (_) => _queued(),
                onSubmitted: (_) => unawaited(_load(reset: true)),
              ),
            ),
          if (!_favs)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Wrap(
                spacing: 8,
                children: [
                  ActionChip(key: const Key('mt-channel'), avatar: const Icon(Icons.tv, size: 16), label: Text(_channel ?? 'Alle Sender'), onPressed: _pickChannel),
                  ActionChip(key: const Key('mt-minutes'), avatar: const Icon(Icons.timer_outlined, size: 16), label: Text(_minMinutes == 0 ? 'Jede Länge' : 'ab $_minMinutes Min'), onPressed: _pickMinutes),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 2),
            child: Text(
              _favs
                  ? '${shown.length} gemerkt. '
                  : 'Beiträge der öffentlich-rechtlichen Sender, gefunden über die Community-Suche MediathekViewWeb (kein Angebot der Sender). Nur Streaming; Altersfreigaben der Sender-Apps gelten hier nicht.',
              key: const Key('mt-note'),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.all(12),
              child: Text(_error!, key: const Key('mt-error'), style: TextStyle(color: cs.error)),
            ),
          Expanded(
            child: shown.isEmpty && !_loading && _error == null
                ? Center(child: Text(_favs ? 'Noch nichts gemerkt. Stern an einem Beitrag antippen.' : 'Nichts gefunden.', key: const Key('mt-empty')))
                : ListView.builder(
                    itemCount: shown.length + (!_favs && _items.length < _total ? 1 : 0),
                    itemBuilder: (context, i) {
                      if (i >= shown.length) {
                        return Padding(
                          padding: const EdgeInsets.all(12),
                          child: OutlinedButton(key: const Key('mt-more'), onPressed: _loading ? null : () => unawaited(_load(reset: false)), child: Text('Mehr laden (${_items.length} von $_total)')),
                        );
                      }
                      return _tile(shown[i]);
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _tile(MediathekItem i) {
    final p = lib.progressOf(i.toFile());
    final frac = p.durMs > 0 ? (p.posMs / p.durMs).clamp(0.0, 1.0) : 0.0;
    return Column(
      key: Key('mt-item-${i.id}'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListTile(
          onTap: () => unawaited(_play(i)),
          leading: Icon(p.watched ? Icons.check_circle : Icons.play_circle_outline),
          title: Text(i.title, maxLines: 2, overflow: TextOverflow.ellipsis),
          subtitle: Text([i.subtitle, _date(i.timestamp)].where((s) => s.isNotEmpty).join(' · ') + (i.description.isEmpty ? '' : '\n${i.description}'), maxLines: 3, overflow: TextOverflow.ellipsis),
          isThreeLine: i.description.isNotEmpty,
          trailing: IconButton(
            key: Key('mt-star-${i.id}'),
            tooltip: MediathekFavs.contains(i) ? 'Aus Merkliste entfernen' : 'Merken',
            icon: Icon(MediathekFavs.contains(i) ? Icons.star : Icons.star_border),
            onPressed: () => setState(() => MediathekFavs.toggle(i)),
          ),
        ),
        if (frac > 0 && !p.watched) LinearProgressIndicator(key: Key('mt-progress-${i.id}'), value: frac, minHeight: 3),
      ],
    );
  }
}
