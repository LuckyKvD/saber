import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/pdf_library/epub_state.dart';
import 'package:saber/data/pdf_library/pdf_library.dart';

PdfBook _b(String rel) => PdfBook(rootName: 'Lib', rel: rel, uri: 'content://x', size: 1, modified: 1);

void main() {
  test('EPUB: Format erkennen, Titel ohne Endung, Schlüssel', () {
    expect(_b('Romane/Dune.EPUB').isEpub, isTrue);
    expect(_b('a/b.pdf').isEpub, isFalse);
    expect(_b('Romane/Dune.epub').title, 'Dune');
    expect(_b('a/Heft.pdf').title, 'Heft');
    expect(_b('Romane/Dune.epub').key, 'Lib/Romane/Dune.epub');
  });

  test('EPUB-Lesestand: Speichern und Lesen; kaputt, falsche Version und leere Werte ergeben nichts', () {
    final m = {'Lib/a.epub': 'epubcfi(/6/4!/4/2)', 'Lib/b.epub': 'epubcfi(/6/8)'};
    expect(EpubState.decode(EpubState.encode(m)), m);
    expect(EpubState.decode('{kaputt'), isEmpty);
    expect(EpubState.decode('{"v":3,"cfi":{"a":"x"}}'), isEmpty);
    expect(EpubState.decode('{"v":1,"cfi":{"a":"x"}}'), {'a': 'x'}, reason: 'Version 1 bleibt lesbar');
    expect(EpubState.decode('{"v":1,"cfi":{"a":"","b":3,"c":"ok"}}'), {'c': 'ok'});
    expect(EpubState.decode('[1]'), isEmpty);
  });

  test('EPUB-Lesezeichen: Speichern und Lesen, kaputte Einträge fallen weg, Version 1 hat keine', () {
    const b1 = EpubBookmark(id: '1', cfi: 'epubcfi(/6/2)', progress: 0.1, created: 5);
    const b2 = EpubBookmark(id: '2', cfi: 'epubcfi(/6/8)', progress: 0.6, created: 9);
    final raw = EpubState.encode({'k': 'epubcfi(/6/2)'}, {'Lib/a.epub': [b1, b2]});
    final back = EpubState.decodeBookmarks(raw)['Lib/a.epub']!;
    expect(back.map((b) => b.cfi), ['epubcfi(/6/2)', 'epubcfi(/6/8)']);
    expect(back.last.progress, 0.6);
    expect(EpubState.decodeBookmarks('{"v":1,"cfi":{}}'), isEmpty);
    expect(EpubState.decodeBookmarks('{"v":2,"bm":{"a":[{"id":"","cfi":"x"},3,{"id":"i","cfi":"c","p":9}]}}')['a']!.single.progress, 1.0);
    expect(EpubState.decodeBookmarks('{kaputt'), isEmpty);
  });

  test('EPUB-Lesezeichen: Mischen zweier Geräte – gelöscht gewinnt, Doppelte entfallen, alte Löschmarken fallen weg', () {
    const a = EpubBookmark(id: 'a', cfi: 'c1', progress: 0.1, created: 1);
    const b = EpubBookmark(id: 'b', cfi: 'c2', progress: 0.5, created: 2);
    final aDel = a.withDeleted(5000);
    final m = EpubState.merge({'k': [a, b]}, {'k': [aDel], 'z': [b]}, now: 6000);
    expect(m['k']!.map((x) => (x.id, x.isDeleted)), [('a', true), ('b', false)]);
    expect(m['z']!.single.id, 'b');
    // Umgekehrte Reihenfolge ergibt dasselbe.
    final r = EpubState.merge({'k': [aDel]}, {'k': [a, b]}, now: 6000);
    expect(EpubState.encode(const {}, {'k': r['k']!}), EpubState.encode(const {}, {'k': m['k']!}));
    final old = EpubState.merge({'k': [a.withDeleted(1)]}, const {}, now: EpubState.tombstoneMs + 10);
    expect(old, isEmpty);
  });

  test('EPUB-Lesezeichen: Abgleichsdatei hin und zurück, fremde Version und Müll ergeben nichts', () async {
    final st = EpubState.instance;
    final now = DateTime.now().millisecondsSinceEpoch;
    st.bookmarks['k'] = [const EpubBookmark(id: 'a', cfi: 'c', progress: 0.3, created: 1), EpubBookmark(id: 'd', cfi: 'e', progress: 0.9, created: 2, deleted: now)];
    final raw = st.syncJson();
    final back = EpubState.decodeSync(raw)['k']!;
    expect(back.map((x) => x.id), ['a', 'd']);
    expect(back.last.deleted, now);
    expect(EpubState.decodeSync('{"v":2,"bm":{}}'), isEmpty);
    expect(EpubState.decodeSync('{kaputt'), isEmpty);
    st.bookmarks.clear();
  });
}
