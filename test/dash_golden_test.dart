import 'package:flutter_test/flutter_test.dart';
import 'package:golden_screenshot/golden_screenshot.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/dash/dash_defaults.dart';
import 'package:saber/data/dash/dash_layout.dart';
import 'package:saber/pages/home/dash/dash_grid.dart';

import 'dash_test_support.dart';

/// Bilder der Startseite in vier Größen (Standard-Layout). Favoriten und „Zuletzt geöffnet“
/// sind hier Platzhalter, weil sie Dateien des Geräts brauchen.
/// In CI werden die Bilder beim ersten Lauf erzeugt (siehe Workflow) und danach verglichen.
void main() {
  setUpAll(registerDashForTests);

  const sizes = <(String, Size)>[
    ('1480x925', Size(1480, 925)),
    ('925x1480', Size(925, 1480)),
    ('960x600', Size(960, 600)),
    ('412x915', Size(412, 915)),
  ];

  for (final (name, size) in sizes) {
    for (final editing in [false, true]) {
      testGoldens('Startseite $name${editing ? ' bearbeiten' : ''}', (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        final host = FakeHost();
        final cols = DashGrid.colsFor(size.width);
        await tester.pumpWidget(
          MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              appBar: AppBar(title: const Text('Samstag, 5. Dezember 2026')),
              body: Builder(
                builder: (context) {
                  host.ctx = context;
                  return Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                    child: DashGridView(
                      layout: DashDefaults.forCols(cols),
                      host: host,
                      editing: editing,
                      onChanged: (_) {},
                      onDelete: (_) {},
                      onSettings: (_) {},
                      onEnterEdit: () {},
                    ),
                  );
                },
              ),
              floatingActionButton: Row(
                mainAxisSize: MainAxisSize.min,
                children: const [
                  FloatingActionButton(heroTag: 'a', onPressed: null, child: Icon(Icons.mic)),
                  SizedBox(width: 12),
                  FloatingActionButton(heroTag: 'b', onPressed: null, child: Icon(Icons.dialpad)),
                  SizedBox(width: 12),
                  FloatingActionButton(heroTag: 'c', onPressed: null, child: Icon(Icons.add)),
                ],
              ),
            ),
          ),
        );
        await tester.loadAssets();
        await tester.pumpAndSettle();
        // Keine Überläufe oder anderen Fehler beim Bauen.
        expect(tester.takeException(), isNull);
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/dash_${name}${editing ? '_edit' : ''}.png'));
      });
    }
  }

  test('Alle Standard-Layouts passen in ihre Spaltenzahl', () {
    for (final cols in [4, 8, 12]) {
      final l = DashDefaults.forCols(cols);
      expect(l.items.every((i) => i.right <= cols), isTrue);
    }
    expect(const DashLayout(cols: 4, items: []).rows, 0);
  });
}
