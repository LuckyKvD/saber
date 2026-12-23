import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/attachments.dart';
import 'package:saber/data/crypto/local_crypto.dart';
import 'package:saber/data/feder_link.dart';
import 'package:saber/data/tasks/nextcloud_dav.dart';
import 'package:saber/pages/attachment_viewer.dart';

const _base = 'BEGIN:VCALENDAR\r\nVERSION:2.0\r\nBEGIN:VTODO\r\nUID:u1\r\nSUMMARY:Alt\r\n'
    'BEGIN:VALARM\r\nACTION:DISPLAY\r\nTRIGGER:-PT5M\r\nEND:VALARM\r\nEND:VTODO\r\nEND:VCALENDAR\r\n';

DavTask _roundTrip(DavTask t) {
  final p = NextcloudDav.taskEditProps(t);
  var ics = NextcloudDav.editComponent(_base, 'VTODO', p);
  ics = NextcloudDav.replaceTaskAlarms(ics, NextcloudDav.taskAlarmLines(t.alarms, relatedToDue: t.due != null));
  return NextcloudDav.parseTasks(ics, 'L').single;
}

void main() {
  test('Aufgabe: alle Felder überstehen Schreiben und Lesen', () {
    final t = DavTask(
      title: 'Bericht; fertig, bitte',
      description: 'Zeile 1\nZeile 2',
      start: DateTime(2026, 12, 7, 8, 30),
      startHasTime: true,
      due: DateTime(2026, 12, 9, 17, 5),
      dueHasTime: true,
      priority: 1,
      percent: 40,
      tags: const ['Arbeit', 'Bank, intern'],
      rrule: 'FREQ=WEEKLY;BYDAY=MO',
      alarms: const [60, 10],
      parentUid: 'eltern-1',
      links: const ['feder://open?path=%2FNotizen%2FA&p=2', 'https://cloud.example/f/1'],
      color: 0xFF1E88E5,
    );
    final r = _roundTrip(t);
    expect(r.uid, 'u1');
    expect(r.title, t.title);
    expect(r.description, t.description);
    expect(r.start, t.start);
    expect(r.startHasTime, isTrue);
    expect(r.due, t.due);
    expect(r.dueHasTime, isTrue);
    expect(r.priority, 1);
    expect(r.percent, 40);
    expect(r.tags, t.tags);
    expect(r.rrule, t.rrule);
    expect(r.alarms, [60, 10]);
    expect(r.parentUid, 'eltern-1');
    expect(r.links, t.links);
    expect(r.color, 0xFF1E88E5);
  });

  test('Farben: Hex, Apple-Hex mit Alpha, CSS-Name, Unsinn', () {
    expect(DavColor.parse('#1E88E5'), 0xFF1E88E5);
    expect(DavColor.parse('#1e88e5ff'), 0xFF1E88E5);
    expect(DavColor.parse('#fff'), 0xFFFFFFFF);
    expect(DavColor.parse('Red'), 0xFFF44336);
    expect(DavColor.parse('kein'), isNull);
    expect(DavColor.parse(null), isNull);
    expect(DavColor.hex(0xFF1E88E5), '#1E88E5');
    expect(DavTask.fromJson(const DavTask(title: 'a', listColor: 0xFF43A047).toJson()).shownColor, 0xFF43A047);
    expect(const DavTask(title: 'a', color: 0xFFE53935, listColor: 0xFF43A047).shownColor, 0xFFE53935);
  });

  test('Aufgabe: leere Felder entfernen vorhandene; alte Erinnerung wird ersetzt', () {
    final r = _roundTrip(const DavTask(title: 'Neu'));
    expect(r.title, 'Neu');
    expect(r.alarms, isEmpty);
    expect(r.links, isEmpty);
    expect(r.tags, isEmpty);
    expect(r.due, isNull);
    expect(r.isSub, isFalse);
  });

  test('JSON-Zwischenspeicher behält alle Felder', () {
    final t = DavTask(
      title: 'X',
      due: DateTime(2026, 1, 2),
      start: DateTime(2026, 1, 1, 9),
      startHasTime: true,
      percent: 20,
      tags: const ['a'],
      alarms: const [15],
      parentUid: 'p',
      links: const ['feder://open?path=%2Fx'],
      uid: 'k',
      description: 'd',
      rrule: 'FREQ=DAILY',
    );
    final r = DavTask.fromJson(t.toJson());
    expect(r.toJson(), t.toJson());
  });

  test('Feder-Link: Notiz mit Seite und Höhe, Dokument, Tabelle', () {
    final n = FederLink('/Notizen/Plan', page: 2, y: 120.5);
    final back = FederLink.tryParse(n.uri)!;
    expect(back.path, '/Notizen/Plan');
    expect(back.page, 2);
    expect(back.y, 120.5);
    expect(back.kind, FederLinkKind.note);
    expect(back.route, contains('/edit'));
    expect(back.label, 'Plan · S. 3');
    expect(FederLink('/Dokumente/Brief').kind, FederLinkKind.doc);
    expect(FederLink('/Tabellen/Etat').kind, FederLinkKind.sheet);
    expect(FederLink('/Tabellen/Etat').isRemoved, isTrue);
    final ref = FederLink.tryParse(const FederLink('ablage:abc/Etat 2027.ftab').uri)!;
    expect(ref.kind, FederLinkKind.sheet);
    expect(ref.label, 'Etat 2027');
    expect(ref.isRemoved, isFalse);
    expect(FederLink('/Tagebuch/2026/12/05').kind, FederLinkKind.diary);
    expect(FederLink.tryParse('https://x'), isNull);
    expect(FederLink.tryParse('feder://open'), isNull);
  });

  test('Anhang: Pfad, Originalname, Verknüpfungsart und Verschlüsselung', () {
    final p = Attachments.pathFor(DateTime(2026, 12, 6, 14, 5, 22), 'Be/richt: 1?.pdf');
    expect(p, '/Anhänge/2026-12-06 14.05.22 - Be_richt_ 1_.pdf.fatt');
    expect(Attachments.originalName(p), 'Be_richt_ 1_.pdf');
    expect(Attachments.isAttachmentPath(p), isTrue);
    expect(Attachments.isAttachmentPath('/Notizen/x'), isFalse);
    final l = FederLink.tryParse(FederLink(p).uri)!;
    expect(l.kind, FederLinkKind.file);
    expect(l.label, 'Be_richt_ 1_.pdf');
    expect(LocalCrypto.isEncryptablePath(p), isTrue);
    expect(LocalCrypto.isMediaPath(p), isTrue);
  });

  test('Anhang: Art nach Dateiendung (Feder-Betrachter oder Android)', () {
    expect(attachmentTypeOf('Foto.JPG'), AttachmentType.image);
    expect(attachmentTypeOf('a.pdf'), AttachmentType.pdf);
    expect(attachmentTypeOf('a.docx'), AttachmentType.word);
    expect(attachmentTypeOf('a.xlsx'), AttachmentType.excel);
    expect(attachmentTypeOf('a.doc'), AttachmentType.other);
    expect(attachmentTypeOf('a.zip'), AttachmentType.other);
  });
}
