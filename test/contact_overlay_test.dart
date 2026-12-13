import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/offline/contact_overlay.dart';
import 'package:saber/data/offline/offline_queue.dart';
import 'package:saber/data/tasks/dav_contacts.dart';

const _book = 'https://nc.example/dav/addressbooks/u/kontakte/';

DavContact _c(String name, String href, {String? uid}) => DavContact(uid: uid ?? name, name: name, href: href, phones: const [DavPhone('Mobil', '111')]);

OfflineOp _op(int id, String kind, Map<String, dynamic> data) => OfflineOp(id: id, kind: kind, data: data, created: 0);

List<DavContact> _apply(List<DavContact> c, List<OfflineOp> o) => ContactOverlay.apply(c, o, bookUrl: _book);

void main() {
  final a = _c('Anna', 'h/a.vcf'), b = _c('Bernd', 'h/b.vcf');

  test('ohne wartende Änderungen bleibt die Liste gleich', () {
    expect(_apply([a, b], []).map((c) => c.name), ['Anna', 'Bernd']);
  });

  test('Löschen blendet den Kontakt sofort aus', () {
    final r = _apply([a, b], [_op(1, 'contact.delete', {'href': 'h/a.vcf'})]);
    expect(r.map((c) => c.name), ['Bernd']);
  });

  test('Ändern zeigt Name, Nummern und E-Mail sofort und markiert nur diesen Kontakt', () {
    final r = _apply([a, b], [
      _op(1, 'contact.update', {
        'href': 'h/a.vcf',
        'name': 'Anna Neu',
        'phones': [['Arbeit', '222']],
        'emails': ['a@example.org'],
      }),
    ]);
    expect(r[0].name, 'Anna Neu');
    expect(r[0].phones.single.number, '222');
    expect(r[0].emails, ['a@example.org']);
    expect(r[0].pending, isTrue);
    expect(r[1].pending, isFalse);
  });

  test('Neu angelegt erscheint mit lokaler Adresse und Merker, nur im richtigen Adressbuch, nicht doppelt', () {
    final add = _op(1, 'contact.create', {
      'book': _book,
      'uid': 'u1',
      'name': 'Neu Kontakt',
      'phones': [['Mobil', '333']],
      'emails': ['n@example.org'],
      'urls': ['https://n.example'],
    });
    final out = _apply([a], [add]);
    expect(out.length, 2);
    expect(out.last.href, 'offline:u1');
    expect(ContactOverlay.isLocalHref(out.last.href), isTrue);
    expect(out.last.pending, isTrue);
    expect(out.last.phones.single.number, '333');
    expect(ContactOverlay.apply([a], [add], bookUrl: 'https://anders/'), hasLength(1));
    // schon angekommen: kein Duplikat
    expect(_apply([a, _c('Neu Kontakt', 'h/u1.vcf', uid: 'u1')], [add]).length, 2);
  });

  test('Abgelehnte Änderungen werden ignoriert', () {
    final rejected = OfflineOp(id: 1, kind: 'contact.delete', data: {'href': 'h/a.vcf'}, created: 0, rejected: true);
    expect(_apply([a], [rejected]).single.name, 'Anna');
  });

  test('Aufgaben-Änderungen stören nicht', () {
    expect(_apply([a], [_op(1, 'task.delete', {'href': 'h/a.vcf'})]).length, 1);
  });

  test('Merker überlebt das Zwischenspeichern nicht (wird nie gespeichert)', () {
    final p = DavContact(uid: 'x', name: 'X', pending: true);
    expect(DavContact.fromJson(p.toJson())!.pending, isFalse);
  });

  test('Queue: Kontakt-Änderungen laufen mit eigenem Handler und blockieren Aufgaben nicht', () async {
    final q = OfflineQueue(MemoryOfflineStore());
    final done = <String>[];
    q.handlers['contact'] = (op) async => done.add(op.kind);
    q.handlers['task'] = (op) async => done.add(op.kind);
    await q.enqueue('contact.create', {'uid': 'u'});
    await q.enqueue('task.add', {});
    await q.flush(prefix: 'contact.');
    expect(done, ['contact.create']);
    expect(await q.waiting(prefix: 'task.'), 1);
  });
}
