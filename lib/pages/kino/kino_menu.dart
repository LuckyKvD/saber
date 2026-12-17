import 'package:saber/components/theming/feder_context_menu.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/kino/kino_library.dart';
import 'package:saber/data/kino/trakt.dart';
import 'package:url_launcher/url_launcher.dart';

/// Langer Druck auf ein Plakat: umbenennen, in einen anderen Reiter verschieben, gesehen markieren.
Future<void> showKinoEntryMenu(BuildContext context, KinoEntry e) {
  final lib = KinoLibrary.instance;
  final cat = lib.category(e);
  final targets = <(String, String)>[
    if (e.isSeries) (KinoCat.serie, 'Serien') else (KinoCat.film, 'Filme'),
    (KinoCat.eigene, 'Eigene Filme'),
  ];
  return showModalBottomSheet<void>(useRootNavigator: false, 
    context: context,
    builder: (ctx) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(title: Text(lib.titleOf(e), style: Theme.of(ctx).textTheme.titleMedium, maxLines: 1, overflow: TextOverflow.ellipsis)),
          ListTile(
            key: const Key('kino-menu-rename'),
            leading: const Icon(Icons.edit),
            title: const Text('Titel ändern …'),
            onTap: () {
              Navigator.pop(ctx);
              renameKinoEntry(context, e);
            },
          ),
          for (final t in targets)
            if (t.$1 != cat)
              ListTile(
                key: Key('kino-menu-move-${t.$1}'),
                leading: const Icon(Icons.drive_file_move_outline),
                title: Text('Nach „${t.$2}“ verschieben'),
                onTap: () {
                  Navigator.pop(ctx);
                  lib.setCategory(e, t.$1);
                },
              ),
          ListTile(
            key: const Key('kino-menu-rate'),
            leading: const Icon(Icons.star_outline),
            title: Text(lib.myRating[e.key] == null ? 'Bewerten …' : 'Meine Bewertung ändern …'),
            onTap: () {
              Navigator.pop(ctx);
              rateKinoEntry(context, e);
            },
          ),
          ListTile(
            key: const Key('kino-menu-genres'),
            leading: const Icon(Icons.label_outline),
            title: const Text('Genres ändern …'),
            onTap: () {
              Navigator.pop(ctx);
              editKinoGenres(context, e);
            },
          ),
          ListTile(
            key: const Key('kino-menu-seen'),
            leading: Icon(lib.isSeen(e) ? Icons.visibility_off : Icons.check_circle_outline),
            title: Text(lib.isSeen(e) ? 'Als ungesehen markieren' : (e.isSeries ? 'Ganze Serie als gesehen markieren' : 'Als gesehen markieren')),
            onTap: () {
              Navigator.pop(ctx);
              lib.setWatched(e.files, watched: !lib.isSeen(e));
            },
          ),
        ],
      ),
    ),
  );
}

/// Fünf Sterne in halben Schritten (Wert 0 bis 10). Linke Hälfte eines Sterns = halber Stern,
/// rechte Hälfte = ganzer; erneutes Antippen desselben Werts löscht die Bewertung.
class KinoStars extends StatelessWidget {
  const KinoStars({super.key, required this.value, required this.onChanged, this.size = 32});

  final int value;
  final ValueChanged<int> onChanged;
  final double size;

  static IconData iconFor(int value, int star) {
    // star = 1..5; value in halben Sternen
    if (value >= star * 2) return Icons.star;
    if (value == star * 2 - 1) return Icons.star_half;
    return Icons.star_border;
  }

  /// Anzeige wie „4,5“ für 9 halbe Sterne.
  static String label(int value) => value % 2 == 0 ? '${value ~/ 2}' : '${value ~/ 2},5';

  @override
  Widget build(BuildContext context) {
    final color = Colors.amber.shade700;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var star = 1; star <= 5; star++)
          SizedBox(
            width: size,
            height: size,
            child: Stack(
              children: [
                Center(child: Icon(iconFor(value, star), color: color, size: size)),
                Row(
                  children: [
                    Expanded(
                      child: GestureDetector(
                        key: Key('kino-star-${star * 2 - 1}'),
                        behavior: HitTestBehavior.opaque,
                        onTap: () => onChanged(value == star * 2 - 1 ? 0 : star * 2 - 1),
                      ),
                    ),
                    Expanded(
                      child: GestureDetector(
                        key: Key('kino-star-${star * 2}'),
                        behavior: HitTestBehavior.opaque,
                        onTap: () => onChanged(value == star * 2 ? 0 : star * 2),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
      ],
    );
  }
}

Future<void> rateKinoEntry(BuildContext context, KinoEntry e) {
  final lib = KinoLibrary.instance;
  var v = lib.myRating[e.key] ?? 0;
  return showDialog<void>(useRootNavigator: false, 
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => AlertDialog(
        title: Text(lib.titleOf(e), maxLines: 2, overflow: TextOverflow.ellipsis),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            KinoStars(value: v, size: 40, onChanged: (n) => set(() => v = n)),
            const SizedBox(height: 8),
            Text(v == 0 ? 'Keine Bewertung' : '${KinoStars.label(v)} von 5 Sternen'),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Abbrechen')),
          FilledButton(
            key: const Key('kino-rate-save'),
            onPressed: () {
              lib.setMyRating(e, v);
              Navigator.pop(ctx);
            },
            child: const Text('Speichern'),
          ),
        ],
      ),
    ),
  );
}

Future<void> editKinoGenres(BuildContext context, KinoEntry e) async {
  final lib = KinoLibrary.instance;
  final c = TextEditingController(text: lib.genresOf(e).join(', '));
  final v = await showDialog<String>(useRootNavigator: false, 
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Genres ändern'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('Mit Komma trennen. Das erste Genre bestimmt die Gruppe bei „nach Genre“. Leer lassen setzt auf die Genres von TMDB zurück.'),
          const SizedBox(height: 8),
          TextField(contextMenuBuilder: federContextMenu, key: const Key('kino-genres-field'), controller: c, autofocus: true),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Abbrechen')),
        TextButton(onPressed: () => Navigator.pop(ctx, c.text), child: const Text('Speichern')),
      ],
    ),
  );
  c.dispose();
  if (v != null) await lib.setCustomGenres(e, v.split(','));
}

Future<void> renameKinoEntry(BuildContext context, KinoEntry e) async {
  final lib = KinoLibrary.instance;
  final c = TextEditingController(text: lib.customTitle[e.key] ?? lib.titleOf(e));
  final v = await showDialog<String>(useRootNavigator: false, 
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Titel ändern'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('Nur in Feder, die Datei wird nicht umbenannt. Leer lassen setzt den Titel zurück.'),
          const SizedBox(height: 8),
          TextField(contextMenuBuilder: federContextMenu, key: const Key('kino-rename'), controller: c, autofocus: true),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Abbrechen')),
        TextButton(onPressed: () => Navigator.pop(ctx, c.text), child: const Text('Speichern')),
      ],
    ),
  );
  if (v != null) await lib.setCustomTitle(e, v);
}

/// Trakt.tv verbinden: Der Nutzer legt auf trakt.tv eine eigene API-App an und trägt Client-ID und
/// -Secret ein; die Freigabe erfolgt mit einem Code auf trakt.tv/activate.
class TraktDialog extends StatefulWidget {
  const TraktDialog({super.key});

  @override
  State<TraktDialog> createState() => _TraktDialogState();
}

class _TraktDialogState extends State<TraktDialog> {
  final lib = KinoLibrary.instance;
  late final _id = TextEditingController(text: lib.traktId);
  late final _secret = TextEditingController(text: lib.traktSecret);
  TraktDeviceCode? _code;
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    if (_busy) lib.traktCancel();
    _id.dispose();
    _secret.dispose();
    super.dispose();
  }

  Future<void> _connect() async {
    await lib.setTraktApp(_id.text, _secret.text);
    setState(() {
      _busy = true;
      _error = null;
    });
    final err = await lib.traktConnect((c) {
      if (mounted) setState(() => _code = c);
      launchUrl(Uri.parse(c.verificationUrl), mode: LaunchMode.externalApplication);
    });
    if (!mounted) return;
    setState(() {
      _busy = false;
      _code = null;
      _error = err;
    });
  }

  @override
  Widget build(BuildContext context) {
    final linked = lib.traktLinked;
    return AlertDialog(
      title: const Text('Trakt.tv'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(linked ? 'Verbunden. Ein fertig gesehener Film bzw. eine Folge wird an Trakt gemeldet; wartende Meldungen: ${lib.traktQueue.length}.' : 'Lege auf trakt.tv unter Einstellungen → Your API Apps eine App an (Redirect URI: urn:ietf:wg:oauth:2.0:oob) und trage die Client-ID ein. Ein Client-Secret ist nur nötig, wenn Trakt für die App eins ausgestellt hat; neue Apps haben keins (PKCE). Alles bleibt nur auf diesem Gerät.'),
            if (!linked) ...[
              const SizedBox(height: 8),
              TextField(contextMenuBuilder: federContextMenu, key: const Key('trakt-id'), controller: _id, decoration: const InputDecoration(labelText: 'Client-ID')),
              TextField(contextMenuBuilder: federContextMenu, key: const Key('trakt-secret'), controller: _secret, decoration: const InputDecoration(labelText: 'Client-Secret (leer lassen, wenn keins)')),
            ],
            if (_code != null) ...[
              const SizedBox(height: 12),
              const Text('Gib diesen Code auf trakt.tv/activate ein:'),
              Row(
                children: [
                  SelectableText(contextMenuBuilder: federContextMenu, _code!.userCode, key: const Key('trakt-code'), style: Theme.of(context).textTheme.headlineSmall),
                  IconButton(tooltip: 'Kopieren', icon: const Icon(Icons.copy), onPressed: () => Clipboard.setData(ClipboardData(text: _code!.userCode))),
                ],
              ),
              const Text('Ich warte auf die Freigabe …'),
            ],
            if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
            if (lib.traktStatus != null && linked) Padding(padding: const EdgeInsets.only(top: 8), child: Text(lib.traktStatus!, style: const TextStyle(fontSize: 12))),
            const SizedBox(height: 8),
            const Text('Gemeldet werden Filme und Folgen mit TMDB-Zuordnung (nicht „Eigene Filme“) beim Ende der Wiedergabe bzw. beim einzelnen „Als gesehen“. Ganze Serien auf einmal und „ungesehen“ werden nicht gemeldet.', style: TextStyle(fontSize: 12)),
          ],
        ),
      ),
      actions: [
        if (linked && lib.traktQueue.isNotEmpty) TextButton(onPressed: lib.flushTrakt, child: const Text('Jetzt senden')),
        if (linked) TextButton(key: const Key('trakt-disconnect'), onPressed: () async { await lib.traktDisconnect(); if (mounted) setState(() {}); }, child: const Text('Trennen')),
        if (!linked) TextButton(key: const Key('trakt-connect'), onPressed: _busy ? null : _connect, child: const Text('Verbinden')),
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Schließen')),
      ],
    );
  }
}
