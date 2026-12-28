import 'package:material_ui/material_ui.dart';
import 'package:saber/components/pip_windows.dart';
import 'package:saber/data/mail/mail_badge.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/pages/calc/calc_page.dart';
import 'package:saber/pages/calendar/calendar_page.dart';
import 'package:saber/pages/mail/mail_home.dart';
import 'package:saber/pages/move/move_page.dart';
import 'package:saber/pages/organizer/contacts_host.dart';
import 'package:saber/pages/tasks/tasks_page.dart';
import 'package:saber/pages/usage/usage_page.dart';

enum OrganizerTab { mail, calendar, todo, contacts, calc, move, usage }

/// Reihenfolge der Bereiche nach der gespeicherten Einstellung. Unbekannte Namen fallen weg, fehlende kommen hinten dazu.
List<OrganizerTab> organizerOrderFrom(String saved) {
  final out = <OrganizerTab>[];
  for (final n in saved.split(',')) {
    final t = OrganizerTab.values.where((e) => e.name == n.trim()).firstOrNull;
    if (t != null && !out.contains(t)) out.add(t);
  }
  for (final t in OrganizerTab.values) {
    if (!out.contains(t)) out.add(t);
  }
  return out;
}

/// Reiter „Organizer“: Kalender, To-Do, Kontakte und eMail an einer Stelle, umgeschaltet über eine Zeile.
class OrganizerPage extends StatefulWidget {
  const OrganizerPage({super.key, this.builders});

  /// Letzte Auswahl dieser Sitzung.
  static OrganizerTab last = OrganizerTab.calendar;

  /// Von außen (z. B. Meldung) auf einen Bereich springen, auch wenn die Seite schon offen ist.
  static final requested = ValueNotifier<OrganizerTab?>(null);

  static void open(OrganizerTab t) {
    last = t;
    requested.value = t;
  }

  /// Für Tests: Seiten ersetzen.
  final Map<OrganizerTab, WidgetBuilder>? builders;

  @override
  State<OrganizerPage> createState() => _OrganizerPageState();
}

class _OrganizerPageState extends State<OrganizerPage> {
  late OrganizerTab _tab = OrganizerPage.last;
  final _visited = <OrganizerTab>{};

  void _onRequest() {
    final t = OrganizerPage.requested.value;
    if (t != null && mounted) setState(() => _tab = t);
  }

  @override
  void initState() {
    super.initState();
    OrganizerPage.requested.addListener(_onRequest);
  }

  @override
  void dispose() {
    OrganizerPage.requested.removeListener(_onRequest);
    super.dispose();
  }

  static const _labels = {
    OrganizerTab.mail: ('eMail', Icons.mail_outline),
    OrganizerTab.calendar: ('Kalender', Icons.calendar_month_outlined),
    OrganizerTab.todo: ('To-Do', Icons.checklist),
    OrganizerTab.contacts: ('Kontakte', Icons.contacts_outlined),
    OrganizerTab.calc: ('Rechner', Icons.calculate_outlined),
    OrganizerTab.move: ('Gesundheit', Icons.favorite_outline),
    OrganizerTab.usage: ('Verbrauch', Icons.speed_outlined),
  };

  static const _pipOf = {
    OrganizerTab.mail: PipKind.mail,
    OrganizerTab.calendar: PipKind.calendar,
    OrganizerTab.todo: PipKind.tasks,
    OrganizerTab.contacts: PipKind.contacts,
    OrganizerTab.calc: PipKind.calc,
  };

  Widget _page(OrganizerTab t) {
    final b = widget.builders?[t];
    if (b != null) return b(context);
    return switch (t) {
      OrganizerTab.calendar => const CalendarPage(),
      OrganizerTab.todo => const TasksPage(),
      OrganizerTab.contacts => const ContactsHost(),
      OrganizerTab.mail => const MailHome(),
      OrganizerTab.calc => const CalcPage(),
      OrganizerTab.move => const MovePage(),
      OrganizerTab.usage => const UsagePage(),
    };
  }

  Future<void> _reorder() async {
    var order = organizerOrderFrom(stows.organizerOrder.value);
    await showModalBottomSheet<void>(
      useRootNavigator: false,
      context: context,
      builder: (x) => StatefulBuilder(
        builder: (x, set) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const ListTile(title: Text('Reihenfolge der Bereiche'), subtitle: Text('Ziehen zum Verschieben. Der oberste steht ganz links.')),
              Flexible(
                child: ReorderableListView(
                  shrinkWrap: true,
                  onReorder: (a, b) {
                    set(() {
                      if (b > a) b--;
                      final t = order.removeAt(a);
                      order.insert(b, t);
                      stows.organizerOrder.value = order.map((e) => e.name).join(',');
                    });
                    if (mounted) setState(() {});
                  },
                  children: [
                    for (final t in order) ListTile(key: Key('org-order-${t.name}'), leading: Icon(_labels[t]!.$2), title: Text(_labels[t]!.$1), trailing: const Icon(Icons.drag_handle)),
                  ],
                ),
              ),
              TextButton(
                key: const Key('org-order-reset'),
                onPressed: () {
                  set(() {
                    order = List.of(OrganizerTab.values);
                    stows.organizerOrder.value = order.map((e) => e.name).join(',');
                  });
                  if (mounted) setState(() {});
                },
                child: const Text('Zurücksetzen'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    _visited.add(_tab);
    return SafeArea(
      bottom: false,
      child: Column(
        children: [
          SizedBox(
            height: 52,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              children: [
                for (final e in [for (final t in organizerOrderFrom(stows.organizerOrder.value)) MapEntry(t, _labels[t]!)])
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    // Lange drücken öffnet den Bereich als schwebendes Fenster.
                    child: GestureDetector(
                      key: Key('org-pip-${e.key.name}'),
                      onLongPress: _pipOf[e.key] == null ? null : () => FederPip.open(_pipOf[e.key]!),
                      child: ChoiceChip(
                      key: Key('org-tab-${e.key.name}'),
                      avatar: e.key == OrganizerTab.mail
                          ? ValueListenableBuilder<int?>(
                              valueListenable: MailBadge.unread,
                              builder: (_, n, _) => Badge(isLabelVisible: n != null && n > 0, label: Text('$n'), child: Icon(e.value.$2, size: 18)),
                            )
                          : Icon(e.value.$2, size: 18),
                      label: Text(e.value.$1),
                      selected: _tab == e.key,
                      showCheckmark: false,
                      onSelected: (_) => setState(() => _tab = OrganizerPage.last = e.key),
                    ),
                    ),
                  ),
                IconButton(key: const Key('org-reorder'), tooltip: 'Reihenfolge ändern', icon: const Icon(Icons.swap_horiz), onPressed: _reorder),
              ],
            ),
          ),
          Expanded(
            // Besuchte Seiten bleiben erhalten (Ansicht, Suche, Auswahl), die anderen werden erst bei Bedarf gebaut.
            child: IndexedStack(
              index: _tab.index,
              children: [
                for (final t in OrganizerTab.values)
                  KeyedSubtree(key: ValueKey(t), child: _visited.contains(t) ? _page(t) : const SizedBox.shrink()),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
