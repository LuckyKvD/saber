/// Feder: Dateien, die älter als die Stichzeit für „alles neu abgleichen“ sind, bekommen beim
/// Hochladen auf dem Server genau diese Stichzeit. Lokal behalten sie ihr altes Datum. Beide Stände
/// gehören zusammen und dürfen nicht als „Server ist neuer“ gelten (sonst wird alles zurückgeladen).
bool raisedOnUpload(DateTime local, DateTime? remote, DateTime cutoff) =>
    remote != null && local.isBefore(cutoff) && remote.difference(cutoff).abs() < const Duration(seconds: 1);
