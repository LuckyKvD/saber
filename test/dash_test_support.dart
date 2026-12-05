import 'package:material_ui/material_ui.dart';
import 'package:saber/data/call_log.dart';
import 'package:saber/data/dash/dash_defaults.dart';
import 'package:saber/data/dash/dash_layout.dart';
import 'package:saber/data/tasks/dav_contacts.dart';
import 'package:saber/data/tasks/nextcloud_dav.dart';
import 'package:saber/pages/home/dash/dash_host.dart';
import 'package:saber/pages/home/dash/dash_registry.dart';
import 'package:saber/pages/home/dash/dash_widgets.dart';

/// Ein Host mit festen Beispieldaten; merkt sich, was die Widgets auslösen.
class FakeHost implements DashHost {
  FakeHost({DateTime? now}) : now = now ?? DateTime.now();

  final DateTime now;
  final calls_ = <String>[];

  late final DateTime _today = DateTime(now.year, now.month, now.day);

  @override
  late List<DavEvent> events = [
    DavEvent(title: 'Besprechung Vorstand', start: _today.add(const Duration(minutes: 5)), end: _today.add(const Duration(hours: 23, minutes: 55)), allDay: false, calendar: 'Arbeit', location: 'Raum 2'),
    DavEvent(title: 'Zahnarzt', start: _today.add(const Duration(days: 1, hours: 14)), end: _today.add(const Duration(days: 1, hours: 15)), allDay: false, calendar: 'Privat'),
    DavEvent(title: 'Geburtstag Ailis', start: _today.add(const Duration(days: 5)), end: _today.add(const Duration(days: 6)), allDay: true, calendar: 'Privat'),
  ];
  @override
  late List<DavEvent> monthEvents = events;
  @override
  late List<DavTask> tasks = [
    DavTask(title: 'Protokoll schreiben', due: _today.add(const Duration(hours: 17)), dueHasTime: true, list: 'Arbeit', href: '/t/1', priority: 1),
    DavTask(title: 'Müll rausbringen', due: _today.add(const Duration(days: 1)), list: 'Haushalt', href: '/t/2'),
    const DavTask(title: 'Irgendwann', list: 'Haushalt', href: '/t/3'),
  ];
  @override
  List<DavTask> doneTasks = [];
  @override
  List<DavContact> favContacts = const [
    DavContact(uid: 'u1', name: 'Anna Schmidt', phones: [DavPhone('Mobil', '0171 1')]),
    DavContact(uid: 'u2', name: 'Bernd Kissel', phones: [DavPhone('Mobil', '0171 2')]),
    DavContact(uid: 'u3', name: 'Claudia Meier', phones: [DavPhone('Mobil', '0171 3')]),
    DavContact(uid: 'u4', name: 'Dieter Hansen', phones: [DavPhone('Mobil', '0171 4')]),
    DavContact(uid: 'u5', name: 'Eva Dittberner', phones: [DavPhone('Mobil', '0171 5')]),
  ];
  @override
  List<CallEntry> calls = [
    CallEntry(number: '0171 1', name: 'Anna Schmidt', type: 3, date: DateTime.now().subtract(const Duration(hours: 1)), duration: 0),
    CallEntry(number: '0171 2', name: 'Bernd Kissel', type: 2, date: DateTime.now().subtract(const Duration(hours: 5)), duration: 125),
    CallEntry(number: '069 55', type: 1, date: DateTime.now().subtract(const Duration(days: 2)), duration: 40),
  ];
  @override
  bool callsAllowed = true;
  @override
  bool nextcloudChosen = true;
  @override
  DateTime? filterDay;
  @override
  String? filterTargetId = 'termine-1';

  late BuildContext ctx;
  final configured = <String>[];
  @override
  bool editing = false;
  @override
  Future<void> configure(DashItem item) async => configured.add(item.id);
  @override
  BuildContext get hostContext => ctx;

  @override
  void setFilterDay(DateTime? d) => filterDay = d;
  @override
  Future<void> editEvent([DavEvent? e]) async => calls_.add('editEvent:${e?.title ?? ''}');
  @override
  Future<void> editTask([DavTask? t]) async => calls_.add('editTask:${t?.title ?? ''}');
  @override
  Future<void> completeTask(DavTask t) async => calls_.add('complete:${t.title}');
  @override
  Future<void> setPriority(DavTask t, int p) async => calls_.add('prio:${t.title}:$p');
  @override
  Future<void> rescheduleTask(DavTask t, String when) async => calls_.add('resched:${t.title}:$when');
  @override
  Future<void> callContact(DavContact c) async => calls_.add('call:${c.name}');
  @override
  Future<void> contactSheet(DavContact c) async => calls_.add('sheet:${c.name}');
  @override
  Future<void> chooseFavContacts() async => calls_.add('chooseFavs');
  @override
  Future<void> allowCalls() async => calls_.add('allowCalls');
  @override
  Future<void> dial(CallEntry c) async => calls_.add('dial:${c.label}');
  @override
  Future<void> chooseSources() async => calls_.add('chooseSources');
  @override
  void loadMonth(DateTime month) => calls_.add('month');
  @override
  void onDay(DateTime d) => calls_.add('day:${d.day}');
  @override
  Future<List<String>> calendarNames() async => ['Arbeit', 'Privat'];
  @override
  Future<List<String>> taskListNames() async => ['Arbeit', 'Haushalt'];
}

/// Meldet die echten Widgets an und ersetzt „Favoriten“ und „Zuletzt geöffnet“ durch
/// Platzhalter, weil diese Dateien und Gerätespeicher brauchen.
void registerDashForTests() {
  registerDashWidgets();
  for (final id in [DashTypes.favoriten, DashTypes.zuletzt]) {
    final real = DashRegistry.byId(id)!;
    DashRegistry.register(
      DashWidgetType(
        id: id,
        name: real.name,
        description: real.description,
        icon: real.icon,
        minW: real.minW,
        minH: real.minH,
        defW: real.defW,
        defH: real.defH,
        maxW: real.maxW,
        maxH: real.maxH,
        settings: null,
        builder: (c, h, i, s) => DashCard(
          icon: real.icon,
          title: real.name,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: Row(
              children: [
                for (var k = 0; k < 6; k++)
                  Container(width: 52, margin: const EdgeInsets.only(right: 8), decoration: BoxDecoration(color: Colors.primaries[(k * 3) % Colors.primaries.length].shade300, borderRadius: BorderRadius.circular(5))),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
