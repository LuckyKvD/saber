import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/default_targets.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/speech.dart';

void main() {
  setUpAll(FlavorConfig.setupFromEnvironment);

  test('Diktat: erster Buchstabe und Satzanfänge groß, Leerzeichen bereinigt', () {
    expect(Speech.tidy('  zahnarzt am freitag  um 14 uhr '), 'Zahnarzt am freitag um 14 uhr');
    expect(Speech.tidy('müll rausbringen. danach einkaufen! und dann? nichts'), 'Müll rausbringen. Danach einkaufen! Und dann? Nichts');
    expect(Speech.tidy('#privat anrufen'), '#privat anrufen');
    expect(Speech.tidy('14 uhr arzt'), '14 uhr arzt');
    expect(Speech.tidy(''), '');
  });

  test('Standardkalender und -liste: eigene Wahl vor erstem ausgewählten', () {
    stows.dashCalendars.value = ['a/'];
    stows.dashTaskLists.value = ['l1/'];
    stows.defaultCalendar.value = '';
    stows.defaultTaskList.value = '';
    expect(DefaultTargets.calendar(), 'a/');
    expect(DefaultTargets.taskList(), 'l1/');
    stows.defaultCalendar.value = 'b/';
    stows.defaultTaskList.value = 'l2/';
    expect(DefaultTargets.calendar(), 'b/');
    expect(DefaultTargets.taskList(), 'l2/');
    stows.defaultCalendar.value = '';
    stows.defaultTaskList.value = '';
    stows.dashCalendars.value = [];
    stows.dashTaskLists.value = [];
    expect(DefaultTargets.calendar(), isNull);
  });

  test('Adressen derselben Sammlung gelten als gleich, auch bei anderer Schreibweise', () {
    expect(DefaultTargets.sameUrl('https://cloud.example/remote.php/dav/calendars/u/privat/', 'https://cloud.example/remote.php/dav/calendars/u/privat'), isTrue);
    expect(DefaultTargets.sameUrl('http://cloud.example/remote.php/dav/calendars/u/Privat/', '/remote.php/dav/calendars/u/privat/'), isTrue);
    expect(DefaultTargets.sameUrl('/remote.php/dav/calendars/u/a%20b/', '/remote.php/dav/calendars/u/a b/'), isTrue);
    expect(DefaultTargets.sameUrl('/remote.php/dav/calendars/u/privat/', '/remote.php/dav/calendars/u/arbeit/'), isFalse);
  });
}
