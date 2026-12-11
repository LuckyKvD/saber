import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/crypto/vault_store.dart';

void main() {
  test('normalizeEtag: Anführungszeichen, W/, -gzip, Entitäten', () {
    expect(normalizeEtag('"abc123"'), '"abc123"');
    expect(normalizeEtag('abc123'), '"abc123"');
    expect(normalizeEtag('W/"abc123"'), '"abc123"');
    expect(normalizeEtag('"abc123-gzip"'), '"abc123"');
    expect(normalizeEtag('&quot;abc123&quot;'), '"abc123"');
    expect(normalizeEtag('  "abc123"  '), '"abc123"');
  });

  test('etagFromPropfind liest getetag mit beliebigem Präfix', () {
    const a = '<?xml version="1.0"?><d:multistatus xmlns:d="DAV:"><d:response><d:propstat><d:prop><d:getetag>&quot;f00d&quot;</d:getetag></d:prop></d:propstat></d:response></d:multistatus>';
    const b = '<multistatus xmlns="DAV:"><response><propstat><prop><getetag>"f00d"</getetag></prop></propstat></response></multistatus>';
    expect(etagFromPropfind(a), '"f00d"');
    expect(etagFromPropfind(b), '"f00d"');
    expect(etagFromPropfind('<multistatus/>'), isNull);
  });
}
