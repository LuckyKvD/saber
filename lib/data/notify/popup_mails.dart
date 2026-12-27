import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:saber/data/mail/mail_db.dart';

/// Kennung einer Mail für das Sammelfenster.
String popupMailKey(MailHeader h) => '${h.acc}\n${h.path}\n${h.uid}';

/// Hängt neue Mails an die noch nicht abgeholten an; die neuesten [max] bleiben.
List<Map<String, Object?>> mergePopupMails(List<Object?> old, List<MailHeader> fresh, {required bool withContent, int max = 200}) {
  final byKey = <String, Map<String, Object?>>{
    for (final o in old)
      if (o is Map && o['key'] is String) o['key'] as String: {...o.cast<String, Object?>()},
  };
  for (final h in [...fresh]..sort((a, b) => a.date.compareTo(b.date))) {
    final key = popupMailKey(h);
    byKey[key] = {'key': key, 'from': withContent ? h.fromLabel : '', 'subject': withContent ? (h.subject.isEmpty ? '(ohne Betreff)' : h.subject) : ''};
  }
  final all = byKey.values.toList();
  return all.length > max ? all.sublist(all.length - max) : all;
}

/// Legt die neuen Mails für das Fenster bereit (privater Speicher, Android leert die Datei beim Anzeigen).
Future<void> writePopupMails(List<MailHeader> fresh, {required bool withContent}) async {
  if (!Platform.isAndroid) return;
  try {
    final file = File('${(await getApplicationSupportDirectory()).parent.path}/no_backup/popup_mails.json');
    var old = const <Object?>[];
    if (file.existsSync()) {
      final read = jsonDecode(await file.readAsString());
      if (read is List) old = read;
    }
    await file.parent.create(recursive: true);
    await file.writeAsString(jsonEncode(mergePopupMails(old, fresh, withContent: withContent)), flush: true);
  } on Object {
    // Ohne die Datei zeigt das Fenster nur die Sammelmeldung.
  }
}
