import 'package:saber/components/theming/feder_context_menu.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/mail/mail_account.dart';
import 'package:saber/data/mail/mail_cache.dart';
import 'package:saber/data/mail/mail_push.dart';
import 'package:saber/data/mail/mail_service.dart';
import 'package:saber/data/notify/notices.dart';
import 'package:saber/data/mail/folder_tree.dart';
import 'package:saber/data/mail/mail_db.dart';
import 'package:saber/data/mail/mail_sync.dart';
import 'package:saber/data/prefs.dart';

/// Aktionen für Wischgesten und Menüs.
enum MailAction {
  move('Verschieben', Icons.drive_file_move_outline),
  archive('Archiv', Icons.archive_outlined),
  trash('Papierkorb', Icons.delete_outline),
  delete('Endgültig löschen', Icons.delete_forever_outlined),
  none('Nichts', Icons.block);

  const MailAction(this.label, this.icon);
  final String label;
  final IconData icon;

  static MailAction parse(String v) => values.firstWhere((a) => a.name == v, orElse: () => none);

  static MailAction get right => parse(stows.mailSwipeRight.value);
  static MailAction get left => parse(stows.mailSwipeLeft.value);
}

IconData mailFolderIcon(String flags) => switch (flags) {
  'inbox' => Icons.inbox,
  'sent' => Icons.send_outlined,
  'drafts' => Icons.drafts_outlined,
  'trash' => Icons.delete_outline,
  'junk' => Icons.report_gmailerrorred,
  'archive' => Icons.archive_outlined,
  _ => Icons.folder_outlined,
};

/// Ordnerauswahl als Blatt von unten, mit Suche. [top]: häufig genutzte Ziele
/// (werden oben angeboten). [exclude]: aktueller Ordner.
Future<MailFolder?> pickMailFolder(
  BuildContext context,
  List<MailFolder> folders, {
  String? exclude,
  String title = 'Ordner wählen',
  String? selected,
  List<String> top = const [],
  bool allowOtherAccount = false,
}) {
  return showModalBottomSheet<MailFolder>(useRootNavigator: false, 
    context: context,
    isScrollControlled: true,
    builder: (ctx) => _FolderPicker(folders: folders, exclude: exclude, title: title, selected: selected, top: top, allowOtherAccount: allowOtherAccount),
  );
}

/// Marke für „anderes Postfach wählen“ in der Ordnerauswahl.
const _otherAccountMark = MailFolder(acc: '', path: '\u0000andere', name: '', flags: '');

/// Zielordner in irgendeinem Postfach wählen: erst die Ordner des eigenen Kontos,
/// über „In anderes Postfach …“ auch die jedes anderen Kontos.
Future<MailFolder?> pickMailFolderAnywhere(
  BuildContext context,
  MailDb db,
  String accId, {
  String? exclude,
  String title = 'Verschieben nach',
  List<String> top = const [],
}) async {
  final t = await pickMailFolder(context, db.folders(accId), exclude: exclude, title: title, top: top, allowOtherAccount: true);
  if (t == null || t.path != _otherAccountMark.path) return t;
  if (!context.mounted) return null;
  final accounts = [for (final a in await MailAccounts.load()) if (a.id != accId && db.folders(a.id).isNotEmpty) a];
  if (!context.mounted) return null;
  if (accounts.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Kein anderes Postfach mit geladenen Ordnern (dort erst einmal öffnen).')));
    return null;
  }
  final a = accounts.length == 1
      ? accounts.first
      : await showDialog<MailAccount>(useRootNavigator: false, 
          context: context,
          builder: (ctx) => SimpleDialog(
            title: const Text('Postfach wählen'),
            children: [for (final x in accounts) SimpleDialogOption(onPressed: () => Navigator.pop(ctx, x), child: Text(x.label))],
          ),
        );
  if (a == null || !context.mounted) return null;
  return pickMailFolder(context, db.folders(a.id), title: 'Verschieben nach (${a.label})');
}

/// Filtert Ordner nach Teilwort im Pfad (Groß-/Kleinschreibung egal, auch Umlaute).
List<MailFolder> filterMailFolders(List<MailFolder> folders, String query) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return folders;
  return folders.where((f) => f.path.toLowerCase().contains(q)).toList();
}

class _FolderPicker extends StatefulWidget {
  const _FolderPicker({required this.folders, this.exclude, required this.title, this.selected, this.top = const [], this.allowOtherAccount = false});
  final bool allowOtherAccount;
  final List<MailFolder> folders;
  final String? exclude;
  final String title;
  final String? selected;
  final List<String> top;

  @override
  State<_FolderPicker> createState() => _FolderPickerState();
}

/// Ein- und Ausklappen merkt sich Feder für die laufende Sitzung.
final mailExpandedFolders = <String>{};

/// Baumansicht der Ordner zum Auf- und Zuklappen.
class MailFolderTree extends StatefulWidget {
  const MailFolderTree({super.key, required this.folders, required this.itemBuilder});
  final List<MailFolder> folders;

  /// Baut die Zeile; [toggle] klappt auf/zu (null bei Ordnern ohne Unterordner).
  final Widget Function(FolderNode node, bool expanded, VoidCallback? toggle) itemBuilder;

  @override
  State<MailFolderTree> createState() => _MailFolderTreeState();
}

class _MailFolderTreeState extends State<MailFolderTree> {
  @override
  Widget build(BuildContext context) {
    final tree = buildFolderTree(widget.folders);
    final visible = visibleFolderNodes(tree, mailExpandedFolders);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final n in visible)
          widget.itemBuilder(
            n,
            mailExpandedFolders.contains(n.path),
            n.hasChildren
                ? () => setState(() {
                      if (!mailExpandedFolders.remove(n.path)) mailExpandedFolders.add(n.path);
                    })
                : null,
          ),
      ],
    );
  }
}

/// Zeile im Ordnerbaum mit Einrückung und Pfeil zum Aufklappen.
Widget mailFolderTreeTile(
  BuildContext context,
  FolderNode n,
  bool expanded,
  VoidCallback? toggle, {
  String? selected,
  ValueChanged<MailFolder>? onSelect,
  Widget? trailing,
}) {
  final f = n.folder;
  return ListTile(
    dense: true,
    contentPadding: EdgeInsets.only(left: 8.0 + n.depth * 20, right: 8),
    leading: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: 32,
          child: toggle == null
              ? null
              : IconButton(
                  padding: EdgeInsets.zero,
                  visualDensity: VisualDensity.compact,
                  tooltip: expanded ? 'Zuklappen' : 'Aufklappen',
                  icon: Icon(expanded ? Icons.expand_more : Icons.chevron_right),
                  onPressed: toggle,
                ),
        ),
        Icon(f == null ? Icons.folder_open_outlined : mailFolderIcon(f.flags)),
      ],
    ),
    title: Text(n.label, style: f == null ? TextStyle(color: Theme.of(context).disabledColor) : null),
    trailing: trailing ?? ((f?.unseen ?? 0) > 0 ? Text('${f!.unseen}') : null),
    selected: f != null && f.path == selected,
    onTap: f == null ? toggle : (onSelect == null ? null : () => onSelect(f)),
  );
}

class _FolderPickerState extends State<_FolderPicker> {
  var _q = '';

  Widget _tile(MailFolder f) => ListTile(
    dense: true,
    leading: Icon(mailFolderIcon(f.flags)),
    title: Text(f.path),
    trailing: f.unseen > 0 ? Text('${f.unseen}') : null,
    selected: f.path == widget.selected,
    onTap: () => Navigator.pop(context, f),
  );

  @override
  Widget build(BuildContext context) {
    final all = widget.folders.where((f) => f.path != widget.exclude).toList();
    final byPath = {for (final f in all) f.path: f};
    final top = _q.isEmpty ? [for (final p in widget.top) ?byPath[p]] : const <MailFolder>[];
    final list = filterMailFolders(all, _q);
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.85),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(padding: const EdgeInsets.fromLTRB(12, 12, 12, 4), child: Text(widget.title, style: Theme.of(context).textTheme.titleMedium)),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: TextField(contextMenuBuilder: federContextMenu, 
                  key: const Key('mail-folder-search'),
                  decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Ordner suchen', isDense: true),
                  onChanged: (v) => setState(() => _q = v),
                ),
              ),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    if (widget.allowOtherAccount && _q.isEmpty)
                      ListTile(
                        key: const Key('mail-folder-other-account'),
                        leading: const Icon(Icons.swap_horiz),
                        title: const Text('In anderes Postfach …'),
                        onTap: () => Navigator.pop(context, _otherAccountMark),
                      ),
                    if (top.isNotEmpty) ...[
                      const Padding(padding: EdgeInsets.fromLTRB(16, 10, 16, 2), child: Text('Häufig genutzt')),
                      for (final f in top) _tile(f),
                      const Divider(),
                    ],
                    if (_q.trim().isEmpty)
                      MailFolderTree(
                        folders: all,
                        itemBuilder: (n, exp, toggle) => mailFolderTreeTile(
                          context,
                          n,
                          exp,
                          toggle,
                          selected: widget.selected,
                          onSelect: (f) => Navigator.pop(context, f),
                        ),
                      )
                    else
                      for (final f in list) _tile(f),
                    if (list.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Text('Kein Ordner gefunden.', textAlign: TextAlign.center)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Vorbereitete Aktion: Zielordner steht fest, ausgeführt wird erst nach der Rückgängig-Frist.
class PlannedMailAction {
  PlannedMailAction(this.action, this.header, {this.target});
  final MailAction action;
  final MailHeader header;
  final MailFolder? target;

  String get doneText => switch (action) {
    MailAction.move => target != null && target!.acc != header.acc ? 'In anderes Postfach verschoben: „${target?.path}“' : 'Verschoben nach „${target?.path}“',
    MailAction.archive => 'Archiviert',
    MailAction.trash => 'In den Papierkorb gelegt',
    MailAction.delete => 'Endgültig gelöscht',
    MailAction.none => '',
  };

  Future<void> run(MailSync sync) async {
    final h = header;
    switch (action) {
      case MailAction.move:
        if (target!.acc != h.acc) {
          final other = (await MailAccounts.load()).where((a) => a.id == target!.acc).firstOrNull;
          if (other == null) throw StateError('Das Zielpostfach gibt es nicht mehr.');
          final n = await sync.moveAcross([h], MailSync(other, sync.db), target!.path);
          if (n == 0) throw StateError('Die Mail ist auf dem Server nicht mehr vorhanden.');
        } else {
          await sync.move(h.path, [h.uid], target!.path);
          sync.db.noteMoveTarget(h.acc, target!.path);
        }
      case MailAction.archive:
      case MailAction.trash:
        await sync.move(h.path, [h.uid], target!.path);
      case MailAction.delete:
        await sync.deleteForever(h.path, [h.uid]);
      case MailAction.none:
        break;
    }
  }
}

/// Bestimmt Zielordner und Rückfragen. `null` = abgebrochen oder nicht möglich (Hinweis wird gezeigt).
Future<PlannedMailAction?> planMailAction(BuildContext context, MailAction action, MailHeader h, MailAccount acc, List<MailFolder> folders, {List<String> top = const []}) async {
  void hint(String t) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));
  final current = folders.where((f) => f.path == h.path).firstOrNull;
  switch (action) {
    case MailAction.none:
      return null;
    case MailAction.move:
      final db = await MailDb.instance();
      if (!context.mounted) return null;
      final t = await pickMailFolderAnywhere(context, db, h.acc, exclude: h.path, title: 'Verschieben nach', top: top);
      return t == null ? null : PlannedMailAction(action, h, target: t);
    case MailAction.archive:
      final t = folders.where((f) => f.path == acc.archivePath).firstOrNull ?? folders.where((f) => f.flags == 'archive').firstOrNull;
      if (t == null) {
        hint('Kein Archivordner gewählt (⋮ → Konto bearbeiten).');
        return null;
      }
      if (t.path == h.path) return null;
      return PlannedMailAction(action, h, target: t);
    case MailAction.trash:
      final t = folders.where((f) => f.flags == 'trash').firstOrNull;
      // Im Papierkorb selbst heißt „Papierkorb“: endgültig löschen, mit Rückfrage.
      if (t == null || current?.flags == 'trash') {
        return await _confirmDelete(context) ? PlannedMailAction(MailAction.delete, h) : null;
      }
      return PlannedMailAction(action, h, target: t);
    case MailAction.delete:
      return PlannedMailAction(action, h);
  }
}

Future<bool> _confirmDelete(BuildContext context) async =>
    await showDialog<bool>(useRootNavigator: false, 
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Endgültig löschen?'),
        content: const Text('Die Mail wird auf dem Server gelöscht und landet nicht im Papierkorb.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Abbrechen')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Löschen')),
        ],
      ),
    ) ??
    false;

/// Einstellung der Wischgesten.
Future<void> showSwipeSettings(BuildContext context) => showDialog<void>(useRootNavigator: false, 
  context: context,
  builder: (ctx) => StatefulBuilder(
    builder: (ctx, setState) {
      Widget pick(String label, MailAction value, void Function(MailAction) set) => DropdownButtonFormField<MailAction>(
        initialValue: value,
        decoration: InputDecoration(labelText: label),
        items: [for (final a in MailAction.values) DropdownMenuItem(value: a, child: Row(children: [Icon(a.icon, size: 18), const SizedBox(width: 8), Text(a.label)]))],
        onChanged: (v) => setState(() => set(v ?? MailAction.none)),
      );
      return AlertDialog(
        title: const Text('Wischgesten'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            pick('Nach rechts wischen', MailAction.right, (a) => stows.mailSwipeRight.value = a.name),
            const SizedBox(height: 12),
            pick('Nach links wischen', MailAction.left, (a) => stows.mailSwipeLeft.value = a.name),
            const SizedBox(height: 12),
            const Text('Nach jeder Aktion bleibt einige Sekunden „Rückgängig“ stehen. „Endgültig löschen“ umgeht den Papierkorb.'),
          ],
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Fertig'))],
      );
    },
  ),
);

/// Abruf im Hintergrund und Meldungen, mit Stand des letzten Hintergrundlaufs und Testmeldung.
Future<void> showMailFetchSettings(BuildContext context) async {
  final platform = Notices.instance.platform;
  await platform.init();
  var allowed = await platform.enabled();
  var pushRunning = await MailPush.isRunning;
  String last = 'noch keiner';
  String pushLast = '';
  try {
    final raw = (await MailDb.instance()).getValue('bg:last');
    if (raw != null) {
      final p = raw.split('|');
      final t = DateTime.fromMillisecondsSinceEpoch(int.parse(p[0]));
      String two(int n) => n.toString().padLeft(2, '0');
      last = '${two(t.day)}.${two(t.month)}. ${two(t.hour)}:${two(t.minute)} Uhr, ${p[1]} neu${p.length > 2 && p[2].isNotEmpty ? ', Fehler: ${p[2]}' : ''}';
    }
    final rawPush = (await MailDb.instance()).getValue('push:last');
    if (rawPush != null) {
      final t = DateTime.fromMillisecondsSinceEpoch(int.parse(rawPush.split('|').first));
      String two(int n) => n.toString().padLeft(2, '0');
      pushLast = 'zuletzt ${two(t.day)}.${two(t.month)}. ${two(t.hour)}:${two(t.minute)} Uhr';
    }
  } catch (_) {}
  if (!context.mounted) return;
  await showDialog<void>(useRootNavigator: false, 
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) => AlertDialog(
        title: const Text('Abruf und Meldungen'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              DropdownButtonFormField<int>(
                initialValue: const [0, 15, 30, 60, 180].contains(stows.mailFetchMin.value) ? stows.mailFetchMin.value : 15,
                decoration: const InputDecoration(labelText: 'Posteingänge im Hintergrund abrufen'),
                items: const [
                  DropdownMenuItem(value: 0, child: Text('Aus')),
                  DropdownMenuItem(value: 15, child: Text('alle 15 Minuten')),
                  DropdownMenuItem(value: 30, child: Text('alle 30 Minuten')),
                  DropdownMenuItem(value: 60, child: Text('jede Stunde')),
                  DropdownMenuItem(value: 180, child: Text('alle 3 Stunden')),
                ],
                onChanged: (v) => setState(() => stows.mailFetchMin.value = v ?? 15),
              ),
              DropdownButtonFormField<int>(
                key: const Key('mail-undo'),
                initialValue: const [0, 3, 5, 10].contains(stows.mailUndoSec.value) ? stows.mailUndoSec.value : 5,
                decoration: const InputDecoration(labelText: 'Senden: Zeit für „Rückgängig“'),
                items: const [
                  DropdownMenuItem(value: 0, child: Text('Sofort senden')),
                  DropdownMenuItem(value: 3, child: Text('3 Sekunden')),
                  DropdownMenuItem(value: 5, child: Text('5 Sekunden')),
                  DropdownMenuItem(value: 10, child: Text('10 Sekunden')),
                ],
                onChanged: (v) => setState(() => stows.mailUndoSec.value = v ?? 5),
              ),
              SwitchListTile(
                key: const Key('mail-push'),
                contentPadding: EdgeInsets.zero,
                title: const Text('Sofort-Abruf (dauerhaft verbunden)'),
                subtitle: Text(
                  'Neue Mails in Sekunden (IMAP IDLE). Zeigt dauerhaft „E-Mail wird überwacht“ in der Statusleiste. '
                  '${stows.mailPush.value ? (pushRunning ? 'Läuft' : 'Startet …') : 'Aus'}${pushLast.isEmpty ? '' : ', $pushLast'}.',
                ),
                value: stows.mailPush.value,
                onChanged: (v) async {
                  stows.mailPush.value = v;
                  if (v) {
                    await MailPush.start();
                  } else {
                    await MailPush.stop();
                  }
                  pushRunning = await MailPush.isRunning;
                  setState(() {});
                },
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Bei neuen Mails melden'),
                value: stows.mailNotify.value,
                onChanged: (v) => setState(() => stows.mailNotify.value = v),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Absender und Betreff in der Meldung zeigen'),
                subtitle: const Text('Auf dem gesperrten Bildschirm wird der Inhalt immer verborgen.'),
                value: stows.mailNotifyContent.value,
                onChanged: stows.mailNotify.value ? (v) => setState(() => stows.mailNotifyContent.value = v) : null,
              ),
              if (!allowed)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.notifications_off_outlined),
                  title: const Text('Feder darf keine Meldungen zeigen.'),
                  trailing: TextButton(
                    onPressed: () async {
                      await platform.requestPermission();
                      allowed = await platform.enabled();
                      setState(() {});
                    },
                    child: const Text('Erlauben'),
                  ),
                ),
              const SizedBox(height: 8),
              Text('Letzter Hintergrundabruf: $last', style: Theme.of(ctx).textTheme.bodySmall),
              const SizedBox(height: 8),
              const Text('Ist Feder geöffnet, gleicht es die Posteingänge selbst alle 3 Minuten ab. '
                  'Im Hintergrund bestimmt Android den Zeitpunkt; mit Akku-Einschränkung (Samsung: „Ruhende Apps“) kann der Abruf ausbleiben.'),
            ],
          ),
        ),
        actions: [
          TextButton(
            key: const Key('mail-test-notice'),
            onPressed: () => showMailNotice([
              MailHeader(acc: '', path: '', uid: 0, date: DateTime.now(), fromName: 'Feder', fromAddr: '', to: '', subject: 'Testmeldung: Meldungen funktionieren', seen: false, flagged: false, answered: false, size: 0),
            ]),
            child: const Text('Testmeldung'),
          ),
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Fertig')),
        ],
      ),
    ),
  );
}

/// Zwischenspeicher: Größe, Ort, Obergrenze, leeren.
Future<void> showMailCacheSettings(BuildContext context) async {
  final cache = await MailCache.instance();
  var size = await cache.size();
  if (!context.mounted) return;
  String mb(int b) => '${(b / 1024 / 1024).toStringAsFixed(1)} MB';
  await showDialog<void>(useRootNavigator: false, 
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) => AlertDialog(
        title: const Text('Zwischenspeicher'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Gelesene Mails werden verschlüsselt zwischengespeichert und lassen sich so auch ohne Internet erneut öffnen. '
                'Ort: ${cache.onSdCard ? 'SD-Karte' : 'interner Speicher'}. Belegt: ${mb(size)}.'),
            const SizedBox(height: 12),
            DropdownButtonFormField<int>(
              initialValue: const [0, 256, 512, 1024, 2048, 4096].contains(stows.mailCacheMb.value) ? stows.mailCacheMb.value : 1024,
              decoration: const InputDecoration(labelText: 'Höchstens'),
              items: const [
                DropdownMenuItem(value: 0, child: Text('Aus')),
                DropdownMenuItem(value: 256, child: Text('256 MB')),
                DropdownMenuItem(value: 512, child: Text('512 MB')),
                DropdownMenuItem(value: 1024, child: Text('1 GB')),
                DropdownMenuItem(value: 2048, child: Text('2 GB')),
                DropdownMenuItem(value: 4096, child: Text('4 GB')),
              ],
              onChanged: (v) async {
                stows.mailCacheMb.value = v ?? 1024;
                await cache.prune(stows.mailCacheMb.value * 1024 * 1024);
                size = await cache.size();
                setState(() {});
              },
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<int>(
              initialValue: const [0, 50, 100, 200, 500].contains(stows.mailPrefetch.value) ? stows.mailPrefetch.value : 100,
              decoration: const InputDecoration(labelText: 'Neueste Mails automatisch offline vorhalten'),
              items: const [
                DropdownMenuItem(value: 0, child: Text('Aus (nur geöffnete)')),
                DropdownMenuItem(value: 50, child: Text('50 je Ordner')),
                DropdownMenuItem(value: 100, child: Text('100 je Ordner')),
                DropdownMenuItem(value: 200, child: Text('200 je Ordner')),
                DropdownMenuItem(value: 500, child: Text('500 je Ordner')),
              ],
              onChanged: (v) => setState(() => stows.mailPrefetch.value = v ?? 100),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () async {
              await cache.clear();
              size = await cache.size();
              setState(() {});
            },
            child: const Text('Leeren'),
          ),
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Fertig')),
        ],
      ),
    ),
  );
}

/// Rückfrage beim Markieren als Spam: `true` = mit Absenderregel, `false` = nur diese Mails, `null` = abbrechen.
Future<bool?> askSpamRule(BuildContext context, Set<String> addrs) {
  final who = addrs.isEmpty ? 'diesen Absendern' : addrs.length == 1 ? addrs.first : '${addrs.length} Absendern';
  return showDialog<bool>(useRootNavigator: false, 
    context: context,
    builder: (ctx) => AlertDialog(
      key: const Key('spam-rule-dialog'),
      title: const Text('Als Spam markieren'),
      content: Text(
        'Künftig Mails von $who beim Abruf automatisch in den Spam-Ordner sortieren?\n\n'
        'Das ist eine Sortierregel in Feder auf diesem Gerät. Sie lässt sich unter ⋮ → Sortierregeln wieder löschen.',
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Abbrechen')),
        TextButton(key: const Key('spam-only'), onPressed: () => Navigator.pop(ctx, false), child: const Text('Nur diese Mails')),
        FilledButton(key: const Key('spam-with-rule'), onPressed: () => Navigator.pop(ctx, true), child: const Text('Mit Regel')),
      ],
    ),
  );
}
