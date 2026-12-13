import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:saber/components/canvas/_asset_cache.dart';

void main() {
  test('OrderedAssetCache findet Dateien und Bytes an ihrer Nummer', () {
    final a = OrderedAssetCache();
    final f0 = File('/x/Notiz.sbn2.7');
    final f1 = File('/x/andere.pdf');
    final bytes = Uint8List.fromList([1, 2, 3]);
    expect(a.addFile(f0), 0);
    expect(a.addFile(f1), 1);
    expect(a.addBytes(bytes), 2);
    expect(a.findFile(File('/x/Notiz.sbn2.7')), 0);
    expect(a.findFile(File('/x/andere.pdf')), 1);
    expect(a.findFile(File('/x/fehlt')), isNull);
    expect(a.findBytes(bytes), 2);
    expect(a.findBytes(Uint8List.fromList([1, 2, 3])), 2);
    expect(a.findBytes(Uint8List.fromList([9])), isNull);
  });
}
