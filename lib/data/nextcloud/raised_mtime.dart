/// Feder: Dateien, die älter als die Stichzeit für „alles neu abgleichen“ sind, bekommen beim
/// Hochladen auf dem Server genau diese Stichzeit. Lokal behalten sie ihr altes Datum. Beide Stände
/// gehören zusammen und dürfen nicht als „Server ist neuer“ gelten (sonst wird alles zurückgeladen).
/// Feder: Der Server merkt sich Änderungszeiten nur auf die Sekunde, das Gerät auch Bruchteile.
/// Unterschiede unter einer Sekunde sind derselbe Stand (sonst wird bei jedem Abgleich neu hochgeladen).
bool sameStamp(DateTime local, DateTime remote) => remote.difference(local).abs() < const Duration(seconds: 1);

bool raisedOnUpload(DateTime local, DateTime? remote, DateTime cutoff) =>
    remote != null && local.isBefore(cutoff) && remote.difference(cutoff).abs() < const Duration(seconds: 1);
