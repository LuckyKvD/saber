import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/dash/dash_defaults.dart';
import 'package:saber/data/dash/dash_layout.dart';
import 'package:saber/data/tasks/nextcloud_dav.dart';
import 'package:saber/pages/home/dash/dash_grid.dart';
import 'package:saber/pages/home/dash/dash_registry.dart';

import 'dash_test_support.dart';

bool noOverlap(List<DashItem> l) {
  for (var i = 0; i < l.length; i++) {
    for (var j = i + 1; j < l.length; j++) {
      if (l[i].overlaps(l[j])) return false;
    }
  }
  return true;
}

class _Rec {
  DashLayout layout;
  var changed = 0;
  var enterEdit = 0;
  final deleted = <String>[];
  final settings = <String>[];
  _Rec(this.layout);
}

/// Zieht in vielen kleinen Schritten (wie ein Finger) und lässt dann los.
Future<void> dragBy(WidgetTester t, Finder f, Offset total, {int steps = 12, PointerDeviceKind kind = PointerDeviceKind.touch, bool hold = true}) async {
  final g = await t.startGesture(t.getCenter(f), kind: kind);
  // Finger: kurz halten, dann zieht das Widget (sonst scrollt die Seite).
  if (hold && kind == PointerDeviceKind.touch) await t.pump(const Duration(milliseconds: 260));
  for (var i = 0; i < steps; i++) {
    await g.moveBy(total / steps.toDouble());
    await t.pump(const Duration(milliseconds: 16));
  }
  await g.up();
  await t.pumpAndSettle();
}

void main() {
  setUpAll(registerDashForTests);

  Future<_Rec> pump(WidgetTester tester, {DashLayout? layout, bool editing = false, FakeHost? host, Size size = const Size(1480, 925)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final h = host ?? FakeHost();
    final rec = _Rec(layout ?? DashDefaults.forCols(DashGrid.colsFor(size.width)));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, set) {
              h.ctx = context;
              return Padding(
                padding: const EdgeInsets.all(12),
                child: DashGridView(
                  layout: rec.layout,
                  host: h,
                  editing: editing,
                  onChanged: (l) => set(() {
                    rec.layout = l;
                    rec.changed++;
                  }),
                  onDelete: (i) => rec.deleted.add(i.id),
                  onSettings: (i) => rec.settings.add(i.id),
                  onEnterEdit: () => rec.enterEdit++,
                ),
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return rec;
  }

  group('Normalmodus', () {
    testWidgets('Ziehen verschiebt nichts (auch nicht versehentlich)', (tester) async {
      final rec = await pump(tester);
      final before = rec.layout.encode();
      await tester.drag(find.text('Anrufe'), const Offset(-400, 0));
      await tester.drag(find.text('Anrufe'), const Offset(0, 120));
      await tester.pumpAndSettle();
      expect(rec.layout.encode(), before);
      expect(rec.changed, 0);
    });

    testWidgets('Keine Bearbeitungs-Anfasser sichtbar', (tester) async {
      await pump(tester);
      expect(find.byKey(const Key('dash-delete-termine-1')), findsNothing);
      expect(find.byKey(const Key('dash-resize-termine-1')), findsNothing);
      expect(find.byKey(const Key('dash-tile-termine-1')), findsNothing);
    });

    testWidgets('Langer Druck auf ein Widget startet das Bearbeiten', (tester) async {
      final rec = await pump(tester);
      await tester.longPress(find.text('Aufgaben').first);
      await tester.pumpAndSettle();
      expect(rec.enterEdit, 1);
    });

    testWidgets('Halten und gleich ziehen startet das Bearbeiten ohne Abbruch', (tester) async {
      final rec = await pump(tester);
      final g = await tester.startGesture(tester.getCenter(find.text('Aufgaben').first));
      await tester.pump(const Duration(milliseconds: 700));
      await g.moveBy(const Offset(0, 120));
      await tester.pump();
      await g.up();
      await tester.pumpAndSettle();
      expect(rec.enterEdit, 1);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Langer Druck auf freie Fläche startet das Bearbeiten', (tester) async {
      final rec = await pump(tester);
      await tester.longPressAt(const Offset(300, 905));
      await tester.pumpAndSettle();
      expect(rec.enterEdit, 1);
    });

    testWidgets('Widgets sind benutzbar: Termin antippen, Aufgabe abhaken, Kontakt anrufen', (tester) async {
      final host = FakeHost();
      await pump(tester, host: host);
      await tester.tap(find.text('Besprechung Vorstand'));
      await tester.tap(find.text('Protokoll schreiben').first);
      await tester.tap(find.byType(Checkbox).first);
      await tester.tap(find.text('Anna Schmidt').first);
      await tester.pump();
      expect(host.calls_, containsAll(['editEvent:Besprechung Vorstand', 'editTask:Protokoll schreiben', 'complete:Protokoll schreiben', 'call:Anna Schmidt']));
    });

    testWidgets('Anrufliste zeigt verpasste Anrufe und ruft zurück', (tester) async {
      final host = FakeHost();
      await pump(tester, host: host);
      expect(find.textContaining('verpasst'), findsWidgets);
      await tester.tap(find.text('Max Beispiel').last);
      await tester.pump();
      expect(host.calls_, contains('dial:Max Beispiel'));
    });
  });

  group('Bearbeitungsmodus', () {
    testWidgets('Rahmen, Löschen, Anfasser; Zahnrad nur bei Widgets mit Einstellungen', (tester) async {
      await pump(tester, editing: true);
      for (final t in ['termine-1', 'aufgaben-1', 'monat-1', 'kontakte-1', 'anrufe-1']) {
        expect(find.byKey(Key('dash-delete-$t')), findsOneWidget, reason: t);
        expect(find.byKey(Key('dash-resize-$t')), findsOneWidget, reason: t);
      }
      expect(find.byKey(const Key('dash-settings-termine-1')), findsOneWidget);
      expect(find.byKey(const Key('dash-settings-aufgaben-1')), findsOneWidget);
      expect(find.byKey(const Key('dash-settings-monat-1')), findsNothing);
      expect(find.byKey(const Key('dash-settings-anrufe-1')), findsNothing);
    });

    testWidgets('Inhalt ist im Bearbeitungsmodus nicht bedienbar', (tester) async {
      final host = FakeHost();
      await pump(tester, editing: true, host: host);
      await tester.tap(find.text('Besprechung Vorstand'), warnIfMissed: false);
      await tester.pump();
      expect(host.calls_, isEmpty);
    });

    testWidgets('Löschen und Einstellungen melden das richtige Widget', (tester) async {
      final rec = await pump(tester, editing: true);
      await tester.tap(find.byKey(const Key('dash-delete-monat-1')));
      await tester.tap(find.byKey(const Key('dash-settings-termine-1')));
      await tester.pump();
      expect(rec.deleted, ['monat-1']);
      expect(rec.settings, ['termine-1']);
    });

    testWidgets('Verschieben: Ziel nimmt den Platz, das andere weicht aus, nichts überlappt', (tester) async {
      final rec = await pump(tester, editing: true);
      // 12 Spalten: Zelle 114 dp breit + 8 Abstand = 122 dp. Anrufe (x 10) drei Spalten nach links auf x 7.
      await dragBy(tester, find.byKey(const Key('dash-tile-anrufe-1')), const Offset(-360, 0));
      expect(rec.changed, 1);
      final a = rec.layout.byId('anrufe-1')!;
      expect(a.x, 7);
      expect(a.y, 6);
      expect(noOverlap(rec.layout.items), isTrue);
      expect(rec.layout.byId('kontakte-1')!.y, greaterThanOrEqualTo(a.bottom), reason: 'Kontakte wich nach unten aus');
      expect(rec.layout.items.length, 7);
    });

    testWidgets('Verschieben bleibt im Raster (nicht über den rechten Rand)', (tester) async {
      final rec = await pump(tester, editing: true);
      await dragBy(tester, find.byKey(const Key('dash-tile-anrufe-1')), const Offset(900, 0));
      final a = rec.layout.byId('anrufe-1')!;
      expect(rec.changed, 1);
      expect(a.right, lessThanOrEqualTo(12));
      expect(a.x, 10, reason: 'ganz rechts ist schon das Ende');
      expect(noOverlap(rec.layout.items), isTrue);
    });

    testWidgets('Stift zieht sofort, ohne Halten', (tester) async {
      final rec = await pump(tester, editing: true);
      await dragBy(tester, find.byKey(const Key('dash-tile-anrufe-1')), const Offset(-360, 0), kind: PointerDeviceKind.stylus);
      expect(rec.changed, 1);
      expect(rec.layout.byId('anrufe-1')!.x, 7);
    });

    testWidgets('Finger ohne Halten verschiebt nichts (Seite scrollt stattdessen)', (tester) async {
      final rec = await pump(tester, editing: true, size: const Size(1480, 600));
      await dragBy(tester, find.byKey(const Key('dash-tile-termine-1')), const Offset(0, -150), hold: false);
      expect(rec.changed, 0, reason: 'schnelles Wischen ist Scrollen, kein Verschieben');
    });

    testWidgets('Größe ändern über den Anfasser (mit Ausweichen)', (tester) async {
      // Hoher Bildschirm: der Finger bleibt vom unteren Rand (Mitscrollen) weg.
      final rec = await pump(tester, editing: true, size: const Size(1480, 1300));
      final before = rec.layout.byId('termine-1')!;
      await dragBy(tester, find.byKey(const Key('dash-resize-termine-1')), const Offset(240, 84));
      final t = rec.layout.byId('termine-1')!;
      expect(t.w, before.w + 2);
      expect(t.h, before.h + 1);
      expect(noOverlap(rec.layout.items), isTrue);
    });

    testWidgets('Größe bleibt zwischen Mindest- und Höchstgröße des Typs', (tester) async {
      final rec = await pump(tester, editing: true);
      await dragBy(tester, find.byKey(const Key('dash-resize-anrufe-1')), const Offset(-900, -900));
      final t = DashRegistry.byId('anrufe')!;
      final a = rec.layout.byId('anrufe-1')!;
      expect(a.w, t.minW);
      expect(a.h, t.minH);
    });

    testWidgets('Loslassen ohne Bewegung ändert nichts', (tester) async {
      final rec = await pump(tester, editing: true);
      final before = rec.layout.encode();
      await tester.tap(find.byKey(const Key('dash-tile-anrufe-1')));
      await tester.pump();
      expect(rec.layout.encode(), before);
    });
  });

  group('Inhalt passt sich der Größe an', () {
    testWidgets('Klein: Kompaktansicht mit Anzahl und nächstem Eintrag', (tester) async {
      final layout = DashLayout(cols: 12, items: [
        const DashItem(id: 'termine-1', type: 'termine', x: 0, y: 0, w: 4, h: 2),
        const DashItem(id: 'aufgaben-1', type: 'aufgaben', x: 4, y: 0, w: 4, h: 2),
        const DashItem(id: 'anrufe-1', type: 'anrufe', x: 8, y: 0, w: 4, h: 2),
      ]);
      await pump(tester, layout: layout);
      expect(find.text('Heute: 1 Termin'), findsOneWidget);
      expect(find.textContaining('Besprechung Vorstand'), findsOneWidget);
      expect(find.text('Zahnarzt'), findsNothing, reason: 'keine volle Liste');
      expect(find.text('2 fällig'), findsOneWidget);
      expect(find.text('1 verpasst'), findsOneWidget);
    });

    for (final type in ['tagesuebersicht', 'agenda']) {
      testWidgets('$type: Antippen der Aufgabe öffnet sie, nur der Haken erledigt sie', (tester) async {
        final layout = DashLayout(cols: 12, items: [DashItem(id: '$type-1', type: type, x: 0, y: 0, w: 6, h: 10)]);
        final host = FakeHost();
        await pump(tester, layout: layout, host: host);
        await tester.tap(find.text('Protokoll schreiben'));
        await tester.pump();
        expect(host.calls_, contains('editTask:Protokoll schreiben'));
        expect(host.calls_.where((c) => c.startsWith('complete:')), isEmpty);
        await tester.tap(find.byKey(const Key('agenda-task-check-Protokoll schreiben')));
        await tester.pump();
        expect(host.calls_, contains('complete:Protokoll schreiben'));
      });
    }

    testWidgets('Agenda zeigt die Farbe des Kalenders bei Terminen', (tester) async {
      final layout = DashLayout(cols: 12, items: [const DashItem(id: 'agenda-1', type: 'agenda', x: 0, y: 0, w: 6, h: 10)]);
      final host = FakeHost();
      final today = DateTime.now();
      final d = DateTime(today.year, today.month, today.day);
      host.events = [
        DavEvent(title: 'Mit Farbe', start: d.add(const Duration(hours: 23)), end: d.add(const Duration(hours: 23, minutes: 30)), allDay: false, calendar: 'Privat', calendarColor: 0xFF00AA00),
        DavEvent(title: 'Ohne Farbe', start: d.add(const Duration(hours: 23, minutes: 31)), end: d.add(const Duration(hours: 23, minutes: 50)), allDay: false, calendar: 'Arbeit'),
      ];
      await pump(tester, layout: layout, host: host);
      expect(find.byKey(const Key('agenda-event-color-Mit Farbe')), findsOneWidget);
      expect(find.byKey(const Key('agenda-event-color-Ohne Farbe')), findsNothing);
    });

    testWidgets('Groß: volle Liste mit Tagesüberschriften', (tester) async {
      final layout = DashLayout(cols: 12, items: [const DashItem(id: 'termine-1', type: 'termine', x: 0, y: 0, w: 6, h: 8)]);
      await pump(tester, layout: layout);
      expect(find.textContaining('Heute ·'), findsOneWidget);
      expect(find.text('Besprechung Vorstand'), findsOneWidget);
      expect(find.text('Zahnarzt'), findsOneWidget);
    });

    testWidgets('Termine: Zeitraum „Heute“ blendet spätere Tage aus, Kalenderfilter wirkt', (tester) async {
      final layout = DashLayout(cols: 12, items: [
        const DashItem(id: 'termine-1', type: 'termine', x: 0, y: 0, w: 6, h: 8, settings: {'tage': 1}),
        const DashItem(id: 'termine-2', type: 'termine', x: 6, y: 0, w: 6, h: 8, settings: {'tage': 7, 'kal': ['Privat']}),
      ]);
      await pump(tester, layout: layout);
      expect(find.text('Besprechung Vorstand'), findsOneWidget, reason: 'nur im Heute-Widget');
      expect(find.text('Zahnarzt'), findsOneWidget, reason: 'nur im 7-Tage-Widget mit Kalender Privat');
      expect(find.text('Geburtstag Anna'), findsOneWidget);
      expect(find.text('Termine heute'), findsOneWidget);
    });

    testWidgets('Monatstag als Filter: Termine-Widget zeigt nur diesen Tag und lässt sich lösen', (tester) async {
      final host = FakeHost();
      host.filterDay = DateTime(host.now.year, host.now.month, host.now.day + 1);
      final layout = DashLayout(cols: 12, items: [const DashItem(id: 'termine-1', type: 'termine', x: 0, y: 0, w: 6, h: 8)]);
      await pump(tester, layout: layout, host: host);
      expect(find.text('Zahnarzt'), findsOneWidget);
      expect(find.text('Besprechung Vorstand'), findsNothing);
      expect(find.byKey(const Key('dash-filter-clear')), findsOneWidget);
      await tester.tap(find.byKey(const Key('dash-filter-clear')));
      expect(host.filterDay, isNull);
    });

    testWidgets('Aufgaben: Liste wählen, erledigte anzeigen', (tester) async {
      final host = FakeHost();
      host.doneTasks = [const DavTask(title: 'Fertig heute', list: 'Arbeit', href: '/t/9')];
      final layout = DashLayout(cols: 12, items: [
        const DashItem(id: 'aufgaben-1', type: 'aufgaben', x: 0, y: 0, w: 6, h: 8, settings: {'liste': 'Arbeit', 'erledigt': true}),
      ]);
      await pump(tester, layout: layout, host: host);
      expect(find.text('Protokoll schreiben'), findsOneWidget);
      expect(find.text('Müll rausbringen'), findsNothing, reason: 'andere Liste');
      expect(find.text('Fertig heute'), findsOneWidget);
    });

    testWidgets('Ohne gewählte Nextcloud-Quellen steht ein Hinweis statt einer Liste', (tester) async {
      final host = FakeHost()..nextcloudChosen = false;
      final layout = DashLayout(cols: 12, items: [const DashItem(id: 'termine-1', type: 'termine', x: 0, y: 0, w: 6, h: 6)]);
      await pump(tester, layout: layout, host: host);
      expect(find.text('Kalender und Aufgabenlisten wählen'), findsOneWidget);
      await tester.tap(find.text('Kalender und Aufgabenlisten wählen'));
      expect(host.calls_, contains('chooseSources'));
    });

    testWidgets('Ohne Anruflisten-Erlaubnis steht der Freigabe-Hinweis da', (tester) async {
      final host = FakeHost()..callsAllowed = false;
      final layout = DashLayout(cols: 12, items: [const DashItem(id: 'anrufe-1', type: 'anrufe', x: 0, y: 0, w: 4, h: 4)]);
      await pump(tester, layout: layout, host: host);
      await tester.tap(find.text('Anrufliste anzeigen'));
      expect(host.calls_, contains('allowCalls'));
    });

    testWidgets('Kontakt-Favoriten: Avatar-Raster, Antippen ruft an, langes Drücken öffnet das Blatt', (tester) async {
      final host = FakeHost();
      final layout = DashLayout(cols: 12, items: [const DashItem(id: 'kontakte-1', type: 'kontakte', x: 0, y: 0, w: 4, h: 4)]);
      await pump(tester, layout: layout, host: host);
      expect(find.byIcon(Icons.phone), findsWidgets);
      await tester.tap(find.byKey(const ValueKey('dash-contact-u2')));
      await tester.longPress(find.byKey(const ValueKey('dash-contact-u3')));
      await tester.pump();
      expect(host.calls_, containsAll(['call:Max Beispiel', 'sheet:Claudia Meier']));
    });
  });

  group('Sichtbarkeit und Defekte', () {
    testWidgets('Widgets weit außerhalb des Bildschirms werden nicht gebaut, beim Scrollen schon', (tester) async {
      final layout = DashLayout(cols: 12, items: [
        const DashItem(id: 'termine-1', type: 'termine', x: 0, y: 0, w: 6, h: 4),
        const DashItem(id: 'anrufe-1', type: 'anrufe', x: 0, y: 60, w: 6, h: 4),
      ]);
      await pump(tester, layout: layout);
      expect(find.text('Anrufe'), findsNothing);
      await tester.drag(find.byType(SingleChildScrollView), const Offset(0, -5000));
      await tester.pumpAndSettle();
      expect(find.text('Anrufe'), findsOneWidget);
    });

    testWidgets('Unbekannter Widget-Typ im Layout führt nicht zum Absturz', (tester) async {
      final layout = DashLayout(cols: 12, items: [
        const DashItem(id: 'x-1', type: 'gibtsnicht', x: 0, y: 0, w: 4, h: 2),
        const DashItem(id: 'monat-1', type: 'monat', x: 4, y: 0, w: 4, h: 4),
      ]);
      await pump(tester, layout: layout);
      expect(tester.takeException(), isNull);
      expect(find.byType(SingleChildScrollView), findsOneWidget);
    });

    testWidgets('Leeres Layout: leere Seite ohne Fehler', (tester) async {
      await pump(tester, layout: const DashLayout(cols: 12, items: []));
      expect(tester.takeException(), isNull);
    });
  });
}
