import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/health_steps.dart';

void main() {
  group('StepsStatus.fromMap', () {
    test('liest Werte, Quellen und Auswahl', () {
      final s = StepsStatus.fromMap({
        'sdk': 3,
        'granted': true,
        'background': false,
        'state': 'ok',
        'total': 7532,
        'goal': 10000,
        'mode': 'max',
        'selected': ['app.beispiel.uhr'],
        'sources': [
          {'pkg': 'app.beispiel.uhr', 'label': 'Beispiel Uhr', 'steps': 7532},
          {'pkg': 'app.beispiel.health', 'label': 'Beispiel Health', 'steps': 4100},
        ],
      });
      expect(s.available, isTrue);
      expect(s.granted, isTrue);
      expect(s.background, isFalse);
      expect(s.total, 7532);
      expect(s.goal, 10000);
      expect(s.selected, {'app.beispiel.uhr'});
      expect(s.sources.length, 2);
      expect(s.sources.first.label, 'Beispiel Uhr');
      expect(s.sources.last.steps, 4100);
    });

    test('fehlende Felder bekommen sichere Standardwerte', () {
      final s = StepsStatus.fromMap({});
      expect(s.available, isFalse);
      expect(s.granted, isFalse);
      expect(s.goal, 10000);
      expect(s.mode, 'max');
      expect(s.selected, isEmpty);
      expect(s.sources, isEmpty);
    });

    test('Zählweisen sind vollständig', () {
      expect(HealthSteps.modes.keys, containsAll(['max', 'avg', 'sum', 'min']));
    });
  });
}
