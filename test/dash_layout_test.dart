import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/dash/dash_defaults.dart';
import 'package:saber/data/dash/dash_layout.dart';
import 'package:saber/data/dash/dash_ops.dart';
import 'package:saber/data/dash/dash_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/pages/home/dash/dash_registry.dart';

DashItem it(String id, int x, int y, int w, int h, [String type = 'termine']) => DashItem(id: id, type: type, x: x, y: y, w: w, h: h);

bool noOverlap(List<DashItem> l) {
  for (var i = 0; i < l.length; i++) {
    for (var j = i + 1; j < l.length; j++) {
      if (l[i].overlaps(l[j])) return false;
    }
  }
  return true;
}

bool inside(List<DashItem> l, int cols) => l.every((i) => i.x >= 0 && i.y >= 0 && i.w >= 1 && i.h >= 1 && i.right <= cols);

void main() {
  group('Raster', () {
    test('Spaltenzahl nach Breite', () {
      expect(DashGrid.colsFor(1480), 12);
      expect(DashGrid.colsFor(1200), 12);
      expect(DashGrid.colsFor(1199.9), 8);
      expect(DashGrid.colsFor(925), 8);
      expect(DashGrid.colsFor(600), 8);
      expect(DashGrid.colsFor(599.9), 4);
      expect(DashGrid.colsFor(412), 4);
    });

    test('Verschieben auf ein anderes Widget: das andere weicht nach unten aus', () {
      final l = [it('a', 0, 0, 4, 2), it('b', 4, 0, 4, 2)];
      final r = DashGrid.place(l, 'a', 4, 0, 4, 2, 8);
      expect(noOverlap(r), isTrue);
      expect(r.firstWhere((i) => i.id == 'a').x, 4);
      expect(r.firstWhere((i) => i.id == 'b').y, 2, reason: 'b rutscht unter a');
    });

    test('Ausweichen läuft als Kette (drei übereinander)', () {
      final l = [it('a', 0, 0, 4, 2), it('b', 0, 2, 4, 2), it('c', 0, 4, 4, 2), it('x', 4, 0, 4, 2)];
      final r = DashGrid.place(l, 'x', 0, 0, 4, 2, 8);
      expect(noOverlap(r), isTrue);
      expect(r.firstWhere((i) => i.id == 'a').y, 2);
      expect(r.firstWhere((i) => i.id == 'b').y, 4);
      expect(r.firstWhere((i) => i.id == 'c').y, 6);
    });

    test('Ein Zug beginnt immer vom Ausgangsstand: zurückziehen stellt alles her', () {
      final l = [it('a', 0, 0, 4, 2), it('b', 4, 0, 4, 2)];
      final over = DashGrid.place(l, 'a', 4, 0, 4, 2, 8);
      final back = DashGrid.place(l, 'a', 0, 0, 4, 2, 8);
      expect(over.firstWhere((i) => i.id == 'b').y, 2);
      expect(back.firstWhere((i) => i.id == 'b').y, 0);
    });

    test('Platz wird auf das Raster begrenzt', () {
      final l = [it('a', 0, 0, 4, 2)];
      final r = DashGrid.place(l, 'a', 20, -3, 12, 2, 8);
      expect(inside(r, 8), isTrue);
      expect(r.single.w, 8);
      expect(r.single.y, 0);
    });

    test('Zufällige Züge ergeben nie Überlappung oder Überstand', () {
      final rnd = math.Random(7);
      for (final cols in [4, 8, 12]) {
        var l = DashDefaults.forCols(cols).items;
        for (var n = 0; n < 300; n++) {
          final pick = l[rnd.nextInt(l.length)];
          final w = 1 + rnd.nextInt(cols);
          final h = 1 + rnd.nextInt(5);
          l = DashGrid.place(l, pick.id, rnd.nextInt(cols + 2) - 1, rnd.nextInt(14) - 1, w, h, cols);
          expect(noOverlap(l), isTrue, reason: 'cols=$cols n=$n');
          expect(inside(l, cols), isTrue, reason: 'cols=$cols n=$n');
        }
      }
    });

    test('Normalisieren löst Überlappungen eines gespeicherten Layouts auf und kürzt zu breite', () {
      final bad = DashLayout(cols: 12, items: [it('a', 0, 0, 12, 3), it('b', 6, 1, 6, 3), it('c', 10, 0, 6, 1)]);
      final n = DashGrid.normalize(bad, 4);
      expect(noOverlap(n.items), isTrue);
      expect(inside(n.items, 4), isTrue);
      expect(n.cols, 4);
    });

    test('Erste freie Stelle', () {
      final l = [it('a', 0, 0, 4, 2), it('b', 4, 0, 4, 2)];
      expect(DashGrid.firstFree(l, 4, 2, 12), (x: 8, y: 0));
      expect(DashGrid.firstFree(l, 6, 2, 8), (x: 0, y: 2));
      expect(DashGrid.firstFree(const [], 3, 3, 8), (x: 0, y: 0));
    });

    test('Eindeutige Kennungen', () {
      expect(DashGrid.newId([it('termine-1', 0, 0, 1, 1)], 'termine'), 'termine-2');
      expect(DashGrid.newId(const [], 'monat'), 'monat-1');
    });
  });

  group('Hinzufügen, Entfernen, Wiederherstellen', () {
    test('Hinzufügen setzt an die erste freie Stelle ohne Überlappung', () {
      var l = DashDefaults.forCols(12);
      final (l2, added) = DashOps.add(l, 'monat', 4, 4);
      expect(l2.items.length, l.items.length + 1);
      expect(noOverlap(l2.items), isTrue);
      expect(added.id, 'monat-2');
      l = l2;
      expect(DashOps.remove(l, added.id).items.length, l.items.length - 1);
    });

    test('Rückgängig nach Löschen: gleicher Platz, Nachbarn weichen aus', () {
      final l = DashLayout(cols: 8, items: [it('a', 0, 0, 4, 2), it('b', 4, 0, 4, 2)]);
      final a = l.byId('a')!;
      var cur = DashOps.remove(l, 'a');
      // in der Zwischenzeit wird der Platz belegt
      cur = cur.withItems([...cur.items, it('c', 0, 0, 4, 2)]);
      final back = DashOps.restore(cur, a);
      expect(noOverlap(back.items), isTrue);
      expect(back.byId('a')!.x, 0);
      expect(back.byId('a')!.y, 0);
      expect(back.byId('c')!.y, 2);
      // doppelt wiederherstellen ändert nichts
      expect(DashOps.restore(back, a).items.length, back.items.length);
    });
  });

  group('Standard-Layouts', () {
    for (final cols in [4, 8, 12]) {
      test('$cols Spalten: vollständig, ohne Überlappung', () {
        final l = DashDefaults.forCols(cols);
        expect(noOverlap(l.items), isTrue);
        expect(inside(l.items, cols), isTrue);
        expect({for (final i in l.items) i.type}, {
          DashTypes.zuletzt,
          DashTypes.favoriten,
          DashTypes.termine,
          DashTypes.aufgaben,
          DashTypes.monat,
          DashTypes.kontakte,
          DashTypes.anrufe,
        });
        expect({for (final i in l.items) i.id}.length, l.items.length);
      });
    }

    test('Breites Querformat: Band oben, Termine links breit, Monat rechts', () {
      final l = DashDefaults.forCols(12);
      expect(l.byId('zuletzt-1')!.y, 0);
      expect(l.byId('zuletzt-1')!.h, lessThanOrEqualTo(2));
      final t = l.byId('termine-1')!;
      expect(t.x, 0);
      expect(t.w, greaterThanOrEqualTo(4));
      expect(l.byId('monat-1')!.x, greaterThan(l.byId('aufgaben-1')!.x));
    });
  });

  group('Speichern und Laden', () {
    test('Rundreise erhält alle Felder', () {
      final l = DashLayout(cols: 8, items: [
        DashItem(id: 'termine-1', type: 'termine', x: 1, y: 2, w: 3, h: 4, settings: {'tage': 7, 'kal': ['Privat']}),
      ]);
      final back = DashLayout.tryDecode(l.encode())!;
      expect(back.cols, 8);
      expect(back.schemaVersion, DashLayout.currentSchema);
      final i = back.items.single;
      expect((i.id, i.type, i.x, i.y, i.w, i.h), ('termine-1', 'termine', 1, 2, 3, 4));
      expect(i.settings['tage'], 7);
      expect(i.settings['kal'], ['Privat']);
    });

    test('Defekte Einträge werden übersprungen, der Rest bleibt', () {
      final raw = jsonEncode({
        'schemaVersion': 1,
        'spalten': 8,
        'widgets': [
          {'id': 'ok-1', 'typ': 'termine', 'x': 0, 'y': 0, 'breite': 4, 'hoehe': 2, 'einstellungen': {}},
          {'id': 'kaputt-1', 'typ': 'termine', 'x': 'links', 'y': 0, 'breite': 4, 'hoehe': 2},
          {'id': 'neg', 'typ': 'termine', 'x': -1, 'y': 0, 'breite': 4, 'hoehe': 2},
          {'id': 'null', 'typ': null, 'x': 0, 'y': 0, 'breite': 4, 'hoehe': 2},
          {'typ': 'termine', 'x': 0, 'y': 0, 'breite': 4, 'hoehe': 2},
          'Unsinn',
          42,
          null,
          {'id': 'ok-1', 'typ': 'termine', 'x': 4, 'y': 0, 'breite': 4, 'hoehe': 2},
          {'id': 'fremd-1', 'typ': 'gibtsnicht', 'x': 0, 'y': 5, 'breite': 2, 'hoehe': 2},
          {'id': 'ok-2', 'typ': 'monat', 'x': 4, 'y': 0, 'breite': 4, 'hoehe': 4, 'einstellungen': 'kaputt'},
        ],
      });
      final l = DashLayout.tryDecode(raw, known: (t) => t != 'gibtsnicht')!;
      expect(l.items.map((i) => i.id), ['ok-1', 'ok-2']);
      expect(l.byId('ok-2')!.settings, isEmpty);
    });

    test('Kaputtes oder fremdes JSON ergibt null statt Absturz', () {
      for (final raw in [null, '', 'xyz', '[]', '{}', '{"schemaVersion":1}', '{"schemaVersion":1,"spalten":8}', '{"schemaVersion":99,"spalten":8,"widgets":[]}', '{"schemaVersion":"1","spalten":8,"widgets":[]}', '{"schemaVersion":1,"spalten":0,"widgets":[]}']) {
        expect(DashLayout.tryDecode(raw), isNull, reason: '$raw');
      }
    });

    test('Ablage: je Ausrichtung und Spaltenzahl ein eigenes Layout', () {
      final store = MemoryDashStore();
      final quer = DashLayout(cols: 12, items: [it('termine-1', 0, 0, 12, 3)]);
      final hoch = DashLayout(cols: 8, items: [it('monat-1', 0, 0, 8, 3, 'monat')]);
      store.save(DashStore.keyFor(landscape: true, cols: 12), quer);
      store.save(DashStore.keyFor(landscape: false, cols: 8), hoch);
      expect(store.load('q12')!.items.single.id, 'termine-1');
      expect(store.load('h8')!.items.single.id, 'monat-1');
      expect(store.load('q8'), isNull);
      // neu aus dem gespeicherten Text lesen (Neustart)
      final again = MemoryDashStore(store.raw);
      expect(again.loadOrDefault('q12', 12).items.single.id, 'termine-1');
    });

    test('Fehlt ein Layout oder ist es defekt, gibt es das Standard-Layout', () {
      final store = MemoryDashStore('{"q12":"kaputt","h8":"{\\"schemaVersion\\":1,\\"spalten\\":4,\\"widgets\\":[]}"}');
      expect(store.loadOrDefault('q12', 12).items.length, DashDefaults.forCols(12).items.length);
      expect(store.loadOrDefault('h8', 8).cols, 8, reason: 'Spaltenzahl passt nicht: Standard');
      expect(MemoryDashStore('irgendwas').loadOrDefault('q4', 4).items, isNotEmpty);
      expect(MemoryDashStore('[1,2]').loadOrDefault('q4', 4).items, isNotEmpty);
    });

    test('Gespeichertes Layout mit Überlappung wird beim Laden bereinigt', () {
      final store = MemoryDashStore();
      store.save('q8', DashLayout(cols: 8, items: [it('a', 0, 0, 8, 3), it('b', 0, 1, 8, 3)]));
      expect(noOverlap(store.load('q8')!.items), isTrue);
    });

    test('Unbekannte Typen fallen beim Laden weg und das Layout bleibt benutzbar', () {
      final store = MemoryDashStore();
      store.save('q8', DashLayout(cols: 8, items: [it('a', 0, 0, 4, 2), it('x-1', 4, 0, 4, 2, 'zukunft')]));
      expect(store.load('q8', known: (t) => t == 'termine')!.items.map((i) => i.id), ['a']);
    });
  });

  group('Feineres Raster (Handy hochkant)', () {
    test('Zellen je Spalte: nur unter 600 dp doppelt', () {
      expect(DashGrid.scaleFor(412), 2);
      expect(DashGrid.scaleFor(599.9), 2);
      expect(DashGrid.scaleFor(600), 1);
      expect(DashGrid.scaleFor(1480), 1);
      expect(DashGrid.fineColsFor(412), 8);
      expect(DashGrid.fineColsFor(925), 8);
      expect(DashGrid.fineColsFor(1480), 12);
      expect(DashStore.keyFor(landscape: false, cols: 8, fine: true), 'hf8');
      expect(DashStore.keyFor(landscape: false, cols: 8), 'h8');
    });

    test('Größenbegrenzung in halben Zellen', () {
      final t = DashWidgetType(
        id: 'probe', name: 'Probe', description: '', icon: Icons.add,
        minW: 2, minH: 2, defW: 2, defH: 2, maxW: 4, maxH: 6,
        builder: (_, _, _, _) => const SizedBox(),
      );
      expect(t.clampSize(1, 3, 8, scale: 2).w, 3, reason: 'kleinste Breite: anderthalb Zellen');
      expect(t.clampSize(5, 3, 8, scale: 2).w, 5);
      expect(t.clampSize(20, 3, 8, scale: 2).w, 8);
      expect(t.clampSize(1, 3, 4).w, 2);
      expect(t.clampSize(2, 99, 4).h, 6);
    });

    test('Standard-Layout in halben Zellen: doppelte Breite und Lage, passt in 8 Spalten', () {
      final l = DashDefaults.scaled(4, 2);
      expect(l.cols, 8);
      expect(noOverlap(l.items), isTrue);
      expect(inside(l.items, 8), isTrue);
      expect(l.items.every((i) => i.w == 8), isTrue);
    });

    test('Bisheriges Layout wird übernommen und verdoppelt', () {
      final store = MemoryDashStore();
      store.save('h4', DashLayout(cols: 4, items: [it('termine-1', 0, 0, 3, 5), it('aufgaben-1', 3, 0, 1, 5, 'aufgaben')]));
      final l = store.loadOrDefault('hf8', 8, legacyKey: 'h4', scale: 2);
      expect(l.cols, 8);
      expect(l.items.map((i) => (i.id, i.x, i.w)), [('termine-1', 0, 6), ('aufgaben-1', 6, 2)]);
      // Ein eigenes Layout im neuen Schlüssel hat Vorrang.
      store.save('hf8', DashLayout(cols: 8, items: [it('monat-1', 0, 0, 5, 3, 'monat')]));
      expect(store.loadOrDefault('hf8', 8, legacyKey: 'h4', scale: 2).items.single.id, 'monat-1');
      // Ohne altes Layout: Standard in halben Zellen.
      expect(MemoryDashStore().loadOrDefault('hf8', 8, legacyKey: 'h4', scale: 2).items.length, DashDefaults.forCols(4).items.length);
      // Altes Tablet-Layout unter 'h8' wird nicht für das Handy gehalten.
      final tablet = MemoryDashStore();
      tablet.save('h8', DashLayout(cols: 8, items: [it('x-1', 0, 0, 4, 2)]));
      expect(tablet.loadOrDefault('hf8', 8, legacyKey: 'h4', scale: 2).items.length, DashDefaults.forCols(4).items.length);
    });
  });
}

