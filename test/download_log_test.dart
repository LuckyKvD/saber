import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/browser/download_log.dart';

void main() {
  test('Eintrag: JSON-Rundlauf, laufende werden beim Laden zu abgebrochenen', () {
    final i = DownloadItem(id: 1, name: 'a.pdf', url: 'https://x.de/a.pdf', time: DateTime(2026, 12, 9, 12, 30))
      ..state = DownloadState.done
      ..got = 2048
      ..path = '/sdcard/a.pdf';
    final back = DownloadItem.fromJson(i.toJson())!;
    expect(back.name, 'a.pdf');
    expect(back.state, DownloadState.done);
    expect(back.got, 2048);
    expect(back.path, '/sdcard/a.pdf');
    expect(back.isPdf, isTrue);

    final run = DownloadItem(id: 2, name: 'b.zip', url: 'https://x.de/b.zip', time: DateTime(2026, 12, 9));
    final r = DownloadItem.fromJson(run.toJson())!;
    expect(r.state, DownloadState.failed);
    expect(r.error, contains('Abgebrochen'));
    expect(DownloadItem.fromJson('kaputt'), isNull);
  });

  test('Liste: Start, Fortschritt, Ende, Entfernen', () {
    final log = DownloadLog.test();
    var calls = 0;
    log.addListener(() => calls++);
    final i = log.start('c.zip', 'https://x.de/c.zip');
    expect(log.running, 1);
    log.progress(i, 100, 1000);
    expect(i.got, 100);
    log.finish(i, '/x/c.zip');
    expect(log.running, 0);
    expect(i.state, DownloadState.done);
    final j = log.start('d.zip', 'https://x.de/d.zip');
    log.fail(j, 'kein Netz');
    expect(j.error, 'kein Netz');
    log.clearFinished();
    expect(log.items, isEmpty);
    expect(calls, greaterThan(3));
  });
}
