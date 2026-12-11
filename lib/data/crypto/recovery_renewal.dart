import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:saber/data/crypto/feder_crypto.dart';
import 'package:saber/data/crypto/vault_store.dart';

/// Vorbereiteter neuer Wiederherstellungsschlüssel. Noch nichts ist geschrieben.
class PendingRenewal {
  const PendingRenewal({required this.oldVault, required this.newVault, required this.etag, required this.recoveryKey});
  final Map<String, dynamic> oldVault;
  final Map<String, dynamic> newVault;
  final String etag;

  /// Wird nur angezeigt, nie gespeichert oder protokolliert.
  final String recoveryKey;
}

/// Neuen Wiederherstellungsschlüssel erzeugen und atomar speichern.
///
/// Ablauf: [prepare] prüft das Passwort und erzeugt den Schlüssel im Speicher, [commit] schreibt den Tresor mit
/// `If-Match` und prüft danach durch erneutes Lesen. Bis [commit] gelingt, gilt unverändert der alte Schlüssel.
class RecoveryRenewal {
  RecoveryRenewal(this.store, this.masterKey);

  final VaultStore store;
  final SecretKey masterKey;

  Future<PendingRenewal> prepare(String password) async {
    final snap = await store.read();
    if (snap == null) throw const FederCryptoException('Auf dem Server gibt es keinen Tresor.');
    final etag = snap.etag;
    if (etag == null || etag.isEmpty) {
      throw const FederCryptoException('Der Server liefert keine Versionskennung (ETag). Sicheres Speichern ist nicht möglich.');
    }
    // Das Passwort muss zum Tresor auf dem Server passen und denselben Hauptschlüssel ergeben wie diese Sitzung.
    final key = await FederCrypto.unlockWithPassword(snap.vault, password);
    if (!await _same(key, masterKey)) {
      throw const FederCryptoException('Der Tresor auf dem Server gehört zu einem anderen Schlüssel als dieses Gerät.');
    }
    final r = await FederCrypto.renewRecoveryKey(snap.vault, masterKey);
    return PendingRenewal(oldVault: snap.vault, newVault: r.vault, etag: etag, recoveryKey: r.recoveryKey);
  }

  /// Schreibt und prüft. Scheitert das Schreiben, bleibt der alte Schlüssel gültig. Scheitert die Prüfung,
  /// wird der alte Tresor wiederhergestellt (soweit möglich) und ein Fehler gemeldet.
  Future<void> commit(PendingRenewal p, {required String password}) => writeVerifiedVault(
    store,
    oldVault: p.oldVault,
    newVault: p.newVault,
    etag: p.etag,
    marker: 'rec',
    verify: (back) async {
      final byRecovery = await FederCrypto.unlockWithRecoveryKey(back, p.recoveryKey);
      final byPassword = await FederCrypto.unlockWithPassword(back, password);
      return await sameKey(byRecovery, masterKey) && await sameKey(byPassword, masterKey);
    },
  );

  static Future<bool> _same(SecretKey a, SecretKey b) => sameKey(a, b);

  /// Zwei verschiedene Fünfergruppen (nur volle Gruppen), die der Nutzer zur Bestätigung abtippen soll.
  static List<int> pickBlocks(String recoveryKey, {Random? random}) {
    final r = random ?? Random.secure();
    final full = [
      for (final (i, b) in FederCrypto.recoveryKeyBlocks(recoveryKey).indexed)
        if (b.length == 5) i,
    ]..shuffle(r);
    return (full.take(2).toList()..sort());
  }
}

/// Vergleicht zwei Schlüssel in gleichbleibender Zeit.
Future<bool> sameKey(SecretKey a, SecretKey b) async {
  final x = await a.extractBytes();
  final y = await b.extractBytes();
  if (x.length != y.length) return false;
  var diff = 0;
  for (var i = 0; i < x.length; i++) {
    diff |= x[i] ^ y[i];
  }
  return diff == 0;
}

/// Schreibt [newVault] atomar (`If-Match`), liest ihn zurück und prüft ihn mit [verify].
/// - Scheitert das Schreiben (Konflikt, kein Netz), bleibt der alte Tresor unverändert.
/// - Ging die Antwort nur verloren, erkennt das der Vergleich des Feldes [marker] beim Nachlesen.
/// - Scheitert die Prüfung, wird [oldVault] wiederhergestellt (soweit möglich) und der Fehler gemeldet.
Future<void> writeVerifiedVault(
  VaultStore store, {
  required Map<String, dynamic> oldVault,
  required Map<String, dynamic> newVault,
  required String etag,
  required String marker,
  required Future<bool> Function(Map<String, dynamic> back) verify,
}) async {
  try {
    await store.writeIfMatch(newVault, etag);
  } on VaultConflictException {
    rethrow;
  } on Object {
    final now = await store.read();
    if (now == null || jsonEncode(now.vault[marker]) != jsonEncode(newVault[marker])) rethrow;
  }
  try {
    final back = await store.read();
    if (back == null) throw const FederCryptoException('Tresor nach dem Speichern nicht lesbar.');
    if (!await verify(back.vault)) throw const FederCryptoException('Prüfung nach dem Speichern fehlgeschlagen.');
  } on Object {
    try {
      final now = await store.read();
      final e = now?.etag;
      if (e != null) await store.writeIfMatch(oldVault, e);
    } on Object {
      // Letzter Ausweg: Der Fehler selbst wird gemeldet.
    }
    rethrow;
  }
}

/// Passwort ändern: neues Salz und neue Hülle `pw`; `rec` und Hauptschlüssel bleiben, keine Datei wird neu verschlüsselt.
class PasswordChange {
  PasswordChange(this.store, this.masterKey);

  final VaultStore store;
  final SecretKey masterKey;

  Future<void> change({required String oldPassword, required String newPassword}) async {
    final snap = await store.read();
    if (snap == null) throw const FederCryptoException('Auf dem Server gibt es keinen Tresor.');
    final etag = snap.etag;
    if (etag == null || etag.isEmpty) {
      throw const FederCryptoException('Der Server liefert keine Versionskennung (ETag). Sicheres Speichern ist nicht möglich.');
    }
    final key = await FederCrypto.unlockWithPassword(snap.vault, oldPassword);
    if (!await sameKey(key, masterKey)) {
      throw const FederCryptoException('Der Tresor auf dem Server gehört zu einem anderen Schlüssel als dieses Gerät.');
    }
    final changed = await FederCrypto.changePassword(snap.vault, masterKey, newPassword);
    await writeVerifiedVault(
      store,
      oldVault: snap.vault,
      newVault: changed,
      etag: etag,
      marker: 'pw',
      verify: (back) async => sameKey(await FederCrypto.unlockWithPassword(back, newPassword), masterKey),
    );
  }
}
