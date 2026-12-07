import 'package:material_ui/material_ui.dart';
import 'package:saber/data/mail/mail_badge.dart';
import 'package:saber/pages/calendar/calendar_page.dart';
import 'package:saber/pages/mail/mail_home.dart';
import 'package:saber/pages/organizer/contacts_host.dart';
import 'package:saber/pages/tasks/tasks_page.dart';

enum OrganizerTab { calendar, todo, contacts, mail }

/// Reiter „Organizer“: Kalender, To-Do, Kontakte und E-Mail an einer Stelle, umgeschaltet über eine Zeile.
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
    OrganizerTab.calendar: ('Kalender', Icons.calendar_month_outlined),
    OrganizerTab.todo: ('To-Do', Icons.checklist),
    OrganizerTab.contacts: ('Kontakte', Icons.contacts_outlined),
    OrganizerTab.mail: ('E-Mail', Icons.mail_outline),
  };

  Widget _page(OrganizerTab t) {
    final b = widget.builders?[t];
    if (b != null) return b(context);
    return switch (t) {
      OrganizerTab.calendar => const CalendarPage(),
      OrganizerTab.todo => const TasksPage(),
      OrganizerTab.contacts => const ContactsHost(),
      OrganizerTab.mail => const MailHome(),
    };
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
                for (final e in _labels.entries)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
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
