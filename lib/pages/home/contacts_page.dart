import 'package:saber/components/theming/feder_context_menu.dart';
import 'package:saber/components/scroll_actions.dart';
import 'dart:async';

import 'package:saber/components/offline_banner.dart';
import 'package:saber/components/phone_call_button.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/tasks/contact_actions.dart';
import 'package:saber/components/tasks/contact_avatar.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/tasks/contact_favorites.dart';
import 'package:saber/data/tasks/contact_groups.dart';
import 'package:saber/data/tasks/dav_contacts.dart';
import 'package:saber/data/tasks/nextcloud_dav.dart';

/// Kontaktverwaltung: Liste aus dem Nextcloud-Adressbuch mit Suche, Sortierung, Gruppenfilter und
/// Mehrfachauswahl (Löschen, Gruppen, Verschieben, Zusammenführen). Einzelne Kontakte antippen = ändern.
class ContactsPage extends StatefulWidget {
  const ContactsPage({super.key, required this.initial, required this.reload, required this.onNew, this.onDuplicates, this.onSync, this.books, this.onFavoritesChanged, this.setFavorites});

  final List<DavContact> initial;

  /// Lädt die Kontakte frisch aus Nextcloud.
  final Future<List<DavContact>> Function() reload;

  /// Öffnet den Neu-Anlegen-Dialog; danach wird neu geladen.
  final Future<void> Function() onNew;

  /// Öffnet die Suche nach Doppelten (optional).
  final Future<void> Function()? onDuplicates;

  /// Öffnet den Abgleich mit dem Android-Telefonbuch (optional).
  final Future<void> Function()? onSync;

  /// Wird aufgerufen, wenn sich die Favoriten geändert haben (Startseite aktualisiert ihre Leiste).
  final VoidCallback? onFavoritesChanged;

  /// Schreibt die Favoriten-Markierung nach Nextcloud (für Tests ersetzbar); liefert die Namen, bei denen es scheiterte.
  final Future<List<String>> Function(List<DavContact> list, bool fav)? setFavorites;

  /// Adressbücher für „Verschieben“; `null` = bei Bedarf aus Nextcloud laden.
  final Future<List<DavCollection>> Function()? books;

  @override
  State<ContactsPage> createState() => _ContactsPageState();
}

class _ContactsPageState extends State<ContactsPage> {
  late List<DavContact> _all = widget.initial;
  final _selected = <String>{};
  final _search = TextEditingController();
  var _sort = ContactSort.name;
  String? _group;
  var _favOnly = false;
  var _busy = false;

  bool get _selecting => _selected.isNotEmpty;

  @override
  void initState() {
    super.initState();
    var ready = false;
    try {
      ready = NextcloudDav.notReadyReason() == null;
    } on Object {
      ready = false;
    }
    if (ready) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _refresh();
      });
    }
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _snack(String t) => ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(t)));

  Future<void> _refresh() async {
    setState(() => _busy = true);
    try {
      final all = await widget.reload();
      if (mounted) {
        _all = all;
        _favOverride.clear();
        _selected.removeWhere((u) => !all.any((c) => c.uid == u));
        final g = _group;
        if (g != null && g != ContactGroups.none && !ContactGroups.all(all).any((x) => x.toLowerCase() == g.toLowerCase())) _group = null;
      }
    } on Object catch (e) {
      _snack('Kontakte nicht ladbar: $e');
    }
    if (mounted) setState(() => _busy = false);
  }

  /// Sofortanzeige, bis Nextcloud bestätigt hat.
  final _favOverride = <String, bool>{};

  bool _isFav(DavContact c) => _favOverride[c.uid] ?? c.markedFavorite;

  List<DavContact> get _shown {
    final l = ContactGroups.filter(_all, query: _search.text, group: _group);
    return ContactGroups.sorted(_favOnly ? [for (final c in l) if (_isFav(c)) c] : l, _sort);
  }

  /// Setzt oder nimmt den Favoriten-Stern. Der Stern wird in Nextcloud am Kontakt gespeichert
  /// und gilt damit auf allen Geräten.
  Future<void> _setFavorite(List<DavContact> list, bool fav) async {
    for (final c in list) {
      _favOverride[c.uid] = fav;
    }
    setState(() => _busy = true);
    List<String> failed;
    try {
      failed = await (widget.setFavorites ?? ContactFavorites.set)(list, fav);
    } on Object catch (e) {
      failed = [for (final c in list) c.name];
      _snack('Favoriten nicht gespeichert: $e');
    }
    if (failed.isNotEmpty) {
      for (final c in list) {
        if (failed.contains(c.name)) _favOverride.remove(c.uid);
      }
      _snack('Nicht gespeichert: ${failed.take(3).join(', ')}${failed.length > 3 ? ' …' : ''}');
    }
    if (mounted) setState(() => _busy = false);
    widget.onFavoritesChanged?.call();
  }

  List<DavContact> get _chosen => [for (final c in _all) if (_selected.contains(c.uid)) c];

  void _toggle(DavContact c) => setState(() {
    if (!_selected.remove(c.uid)) _selected.add(c.uid);
  });

  Future<void> _favoriteSelected() async {
    final list = _chosen;
    if (list.isEmpty) return;
    final allFav = list.every(_isFav);
    await _setFavorite(list, !allFav);
    if (mounted) setState(_selected.clear);
  }

  Future<void> _edit(DavContact c) async {
    if (await editContact(context, c) != null) await _refresh();
  }

  Future<void> _deleteOne(DavContact c) async {
    if (await deleteContact(context, c)) await _refresh();
  }

  Future<void> _deleteSelected() async {
    final list = _chosen;
    if (list.isEmpty) return;
    final names = list.take(5).map((c) => '„${c.name}“').join(', ');
    final ok = await showDialog<bool>(useRootNavigator: false, 
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(list.length == 1 ? 'Kontakt löschen?' : '${list.length} Kontakte löschen?'),
        content: Text('$names${list.length > 5 ? ' und ${list.length - 5} weitere' : ''} ${list.length == 1 ? 'wird' : 'werden'} im Nextcloud-Adressbuch gelöscht und verschwinden auch auf deinen anderen Geräten. Das lässt sich nicht rückgängig machen.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Abbrechen')),
          FilledButton(key: const Key('contacts-delete-confirm'), onPressed: () => Navigator.pop(ctx, true), child: const Text('Löschen')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    var done = 0;
    final failed = <String>[];
    for (final c in list) {
      try {
        await NextcloudDav.deleteContact(c);
        done++;
      } on Object catch (e) {
        failed.add('${c.name}: $e');
      }
    }
    final favs = stows.dashFavContacts.value;
    stows.dashFavContacts.value = [for (final u in favs) if (!list.any((c) => c.uid == u)) u];
    _selected.clear();
    _snack(failed.isEmpty ? '$done gelöscht.' : '$done gelöscht, ${failed.length} fehlgeschlagen (${failed.first}).');
    await _refresh();
  }

  Future<void> _groupsForSelected() async {
    final list = _chosen;
    if (list.isEmpty) return;
    final known = ContactGroups.all(_all);
    final initial = <String, bool?>{
      for (final g in known)
        g: list.every((c) => ContactGroups.inGroup(c, g))
            ? true
            : list.any((c) => ContactGroups.inGroup(c, g))
            ? null
            : false,
    };
    final state = Map<String, bool?>.of(initial);
    final newName = TextEditingController();
    final ok = await showDialog<bool>(useRootNavigator: false, 
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: Text('Gruppen für ${list.length} ${list.length == 1 ? 'Kontakt' : 'Kontakte'}'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (known.isEmpty) const Text('Noch keine Gruppen. Unten eine neue anlegen.'),
                for (final g in known)
                  CheckboxListTile(
                    key: Key('group-box-$g'),
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    tristate: true,
                    title: Text(g),
                    value: state[g],
                    onChanged: (_) => set(() => state[g] = state[g] == true ? false : true),
                  ),
                TextField(contextMenuBuilder: federContextMenu, 
                  key: const Key('group-new'),
                  controller: newName,
                  decoration: const InputDecoration(labelText: 'Neue Gruppe', isDense: true),
                ),
                const SizedBox(height: 6),
                Text('Ein Haken in der Mitte = nur ein Teil der Auswahl ist in der Gruppe; so bleibt es, bis du ihn änderst.', style: Theme.of(ctx).textTheme.bodySmall),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Abbrechen')),
            FilledButton(key: const Key('group-apply'), onPressed: () => Navigator.pop(ctx, true), child: const Text('Übernehmen')),
          ],
        ),
      ),
    );
    final extra = newName.text.trim();
    newName.dispose();
    if (ok != true || !mounted) return;
    final add = <String>{for (final e in state.entries) if (e.value == true && initial[e.key] != true) e.key, if (extra.isNotEmpty) extra};
    final remove = <String>{for (final e in state.entries) if (e.value == false && initial[e.key] != false) e.key};
    if (add.isEmpty && remove.isEmpty) return;
    setState(() => _busy = true);
    var changed = 0;
    final failed = <String>[];
    for (final c in list) {
      try {
        if (await NextcloudDav.transformContactCard(c, (t) => ContactGroups.rewriteCategories(t, add: add, remove: remove))) changed++;
      } on Object catch (e) {
        failed.add('${c.name}: $e');
      }
    }
    _snack(failed.isEmpty ? '$changed geändert.' : '$changed geändert, ${failed.length} fehlgeschlagen (${failed.first}).');
    await _refresh();
  }

  Future<void> _moveSelected() async {
    final list = _chosen;
    if (list.isEmpty) return;
    List<DavCollection> books;
    try {
      books = await (widget.books ?? () => NextcloudDav.fetchCollections(NcKind.contact))();
    } on Object catch (e) {
      _snack('Adressbücher nicht ladbar: $e');
      return;
    }
    if (!mounted) return;
    if (books.length < 2) {
      _snack('Es gibt nur ein Adressbuch. Zum Verschieben braucht es ein zweites in Nextcloud.');
      return;
    }
    final target = await showDialog<DavCollection>(useRootNavigator: false, 
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text('${list.length} ${list.length == 1 ? 'Kontakt' : 'Kontakte'} verschieben nach'),
        children: [
          for (final b in books)
            SimpleDialogOption(
              key: Key('move-to-${b.name}'),
              onPressed: () => Navigator.pop(ctx, b),
              child: Text(b.name),
            ),
        ],
      ),
    );
    if (target == null || !mounted) return;
    setState(() => _busy = true);
    var moved = 0;
    final failed = <String>[];
    for (final c in list) {
      try {
        await NextcloudDav.moveContact(c, target);
        moved++;
      } on Object catch (e) {
        failed.add('${c.name}: $e');
      }
    }
    _selected.clear();
    _snack(failed.isEmpty ? '$moved verschoben.' : '$moved verschoben, ${failed.length} fehlgeschlagen (${failed.first}).');
    await _refresh();
  }

  Future<void> _mergeSelected() async {
    final list = _chosen;
    if (list.length < 2) return;
    var keep = list.first;
    final ok = await showDialog<bool>(useRootNavigator: false, 
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: const Text('Zusammenführen'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Dieser Kontakt bleibt:'),
                for (final c in list)
                  RadioListTile<String>(
                    key: Key('contacts-keep-${c.uid}'),
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    secondary: ContactAvatar(c, radius: 16),
                    title: Text(c.name),
                    value: c.uid,
                    groupValue: keep.uid,
                    onChanged: (_) => set(() => keep = c),
                  ),
                const SizedBox(height: 6),
                Text(
                  'Die anderen werden danach gelöscht, ohne Rückgängig. Fehlen beim Haupteintrag E-Mail oder Foto, kommen sie von den anderen; '
                  'abweichende Nummern werden übernommen. Notizen und Adressen der anderen gehen verloren.',
                  style: Theme.of(ctx).textTheme.bodySmall,
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Abbrechen')),
            FilledButton(key: const Key('contacts-merge-confirm'), onPressed: () => Navigator.pop(ctx, true), child: const Text('Zusammenführen')),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await mergeContacts(keep, [for (final c in list) if (c.uid != keep.uid) c]);
      _selected.clear();
      _snack('Zusammengeführt in „${keep.name}“.');
    } on Object catch (e) {
      _snack('Zusammenführen fehlgeschlagen: $e');
    }
    await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final shown = _shown;
    final counts = ContactGroups.counts(_all);
    final noGroup = _all.where((c) => ContactGroups.of(c).isEmpty).length;
    return PopScope(
      canPop: !_selecting,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _selecting) setState(_selected.clear);
      },
      child: Scaffold(
        appBar: AppBar(
          leading: _selecting ? IconButton(key: const Key('contacts-clear-sel'), icon: const Icon(Icons.close), onPressed: () => setState(_selected.clear)) : null,
          title: Text(_selecting ? '${_selected.length} ausgewählt' : 'Kontakte (${_all.length})'),
          actions: _selecting
              ? [ScrollActions(children: [
                  IconButton(key: const Key('contacts-select-all'), tooltip: 'Alle angezeigten wählen', icon: const Icon(Icons.select_all), onPressed: () => setState(() => _selected.addAll(shown.map((c) => c.uid)))),
                  IconButton(key: const Key('contacts-fav'), tooltip: _chosen.every(_isFav) ? 'Aus Favoriten nehmen' : 'Zu Favoriten', icon: Icon(_chosen.every(_isFav) ? Icons.star : Icons.star_outline), onPressed: _busy ? null : _favoriteSelected),
                  IconButton(key: const Key('contacts-groups'), tooltip: 'Gruppen', icon: const Icon(Icons.label_outline), onPressed: _busy ? null : _groupsForSelected),
                  IconButton(key: const Key('contacts-move'), tooltip: 'In anderes Adressbuch verschieben', icon: const Icon(Icons.drive_file_move_outline), onPressed: _busy ? null : _moveSelected),
                  if (_selected.length >= 2) IconButton(key: const Key('contacts-merge'), tooltip: 'Zusammenführen', icon: const Icon(Icons.merge_type), onPressed: _busy ? null : _mergeSelected),
                  IconButton(key: const Key('contacts-delete'), tooltip: 'Löschen', icon: const Icon(Icons.delete_outline), onPressed: _busy ? null : _deleteSelected),
                ])]
              : [
                  PopupMenuButton<ContactSort>(
                    key: const Key('contacts-sort'),
                    tooltip: 'Sortieren',
                    icon: const Icon(Icons.sort),
                    onSelected: (s) => setState(() => _sort = s),
                    itemBuilder: (_) => [
                      for (final s in ContactSort.values) CheckedPopupMenuItem(value: s, checked: s == _sort, child: Text(s.label)),
                    ],
                  ),
                  if (widget.onDuplicates != null)
                    IconButton(key: const Key('contacts-dups'), tooltip: 'Doppelte suchen', icon: const Icon(Icons.content_copy), onPressed: () async {
                      await widget.onDuplicates!();
                      if (mounted) await _refresh();
                    }),
                  if (widget.onSync != null)
                    IconButton(key: const Key('contacts-sync'), tooltip: 'Mit Telefonbuch abgleichen', icon: const Icon(Icons.sync_alt), onPressed: () => widget.onSync!()),
                  IconButton(key: const Key('contacts-refresh'), tooltip: 'Aktualisieren', icon: const Icon(Icons.refresh), onPressed: _busy ? null : _refresh),
                ],
          bottom: _busy ? const PreferredSize(preferredSize: Size.fromHeight(3), child: LinearProgressIndicator(minHeight: 3)) : null,
        ),
        floatingActionButton: _selecting
            ? null
            : FloatingActionButton(
                key: const Key('contacts-new'),
                tooltip: 'Neuer Kontakt',
                onPressed: () async {
                  await widget.onNew();
                  if (mounted) await _refresh();
                },
                child: const Icon(Icons.person_add_alt_1),
              ),
        body: Column(
          children: [
            OfflineBanner(prefix: 'contact.', onChanged: () => unawaited(_refresh())),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
              child: TextField(contextMenuBuilder: federContextMenu, 
                key: const Key('contacts-search'),
                controller: _search,
                decoration: InputDecoration(
                  isDense: true,
                  prefixIcon: const Icon(Icons.search),
                  hintText: 'Name, Nummer, E-Mail, Gruppe',
                  suffixIcon: _search.text.isEmpty ? null : Row(mainAxisSize: MainAxisSize.min, children: [PhoneCallSuffix(controller: _search), IconButton(icon: const Icon(Icons.clear), onPressed: () => setState(_search.clear))]),
                  border: const OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(24))),
                ),
                onChanged: (_) => setState(() {}),
              ),
            ),
            SizedBox(
              height: 44,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                children: [
                  _chip('Alle (${_all.length})', null, key: 'group-chip-all'),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 4),
                    child: FilterChip(
                      key: const Key('fav-chip'),
                      avatar: Icon(_favOnly ? Icons.star : Icons.star_outline, size: 18),
                      label: Text('Favoriten (${_all.where(_isFav).length})'),
                      selected: _favOnly,
                      showCheckmark: false,
                      onSelected: (v) => setState(() => _favOnly = v),
                    ),
                  ),
                  if (noGroup > 0 && counts.isNotEmpty) _chip('Ohne Gruppe ($noGroup)', ContactGroups.none, key: 'group-chip-none'),
                  for (final e in counts.entries) _chip('${e.key} (${e.value})', e.key, key: 'group-chip-${e.key}'),
                ],
              ),
            ),
            Expanded(
              child: shown.isEmpty
                  ? Center(child: Text(_all.isEmpty ? 'Keine Kontakte geladen.' : (_favOnly && _search.text.isEmpty && _group == null ? 'Noch keine Favoriten. Stern neben einem Kontakt antippen.' : 'Keine Treffer.')))
                  : ListView.builder(
                      key: const Key('contacts-list'),
                      itemCount: shown.length,
                      itemBuilder: (_, i) => _tile(shown[i]),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _chip(String label, String? group, {required String key}) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 4),
    child: ChoiceChip(key: Key(key), label: Text(label), selected: _group == group, onSelected: (_) => setState(() => _group = group)),
  );

  Widget _tile(DavContact c) {
    final sel = _selected.contains(c.uid);
    final groups = ContactGroups.of(c);
    final sub = [
      if (c.phones.isNotEmpty) c.phones.first.number,
      if (groups.isNotEmpty) groups.join(', '),
    ].join('  ·  ');
    return ListTile(
      key: Key('contact-${c.uid}'),
      selected: sel,
      leading: sel ? const CircleAvatar(child: Icon(Icons.check)) : ContactAvatar(c),
      title: Text(c.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: sub.isEmpty ? null : Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: _selecting
          ? null
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (c.pending) const Icon(Icons.cloud_upload_outlined, key: Key('contact-pending'), size: 18),
                if (c.phones.isNotEmpty)
                  IconButton(
                    key: Key('call-${c.uid}'),
                    tooltip: 'Anrufen',
                    icon: const Icon(Icons.call_outlined),
                    onPressed: () => callNumbers(context, [for (final p in c.phones) p.number]),
                  ),
                IconButton(
                  key: Key('fav-${c.uid}'),
                  tooltip: _isFav(c) ? 'Aus Favoriten nehmen' : 'Zu Favoriten',
                  icon: Icon(_isFav(c) ? Icons.star : Icons.star_outline, color: _isFav(c) ? Colors.amber.shade700 : null),
                  onPressed: _busy ? null : () => _setFavorite([c], !_isFav(c)),
                ),
                ContactMenuButton(
                  onSelected: (a) => switch (a) {
                    ContactAction.edit => _edit(c),
                    ContactAction.delete => _deleteOne(c),
                  },
                ),
              ],
            ),
      onTap: _selecting ? () => _toggle(c) : () => _edit(c),
      onLongPress: () => _toggle(c),
    );
  }
}
