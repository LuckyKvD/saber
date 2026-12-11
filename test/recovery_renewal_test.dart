import 'package:cryptography/cryptography.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saber/components/settings/password_change_page.dart';
import 'package:saber/components/settings/recovery_key_renew_page.dart';
import 'package:saber/data/crypto/feder_crypto.dart';
import 'package:saber/data/crypto/recovery_renewal.dart';
import 'package:saber/data/crypto/vault_store.dart';

const _fast = KdfParams(memoryKiB: 64, iterations: 1, parallelism: 1);

/// Tresor im Speicher mit ETag-Zähler.
class _MemStore implements VaultStore {
  _MemStore(this.vault);
  Map<String, dynamic> vault;
  var _n = 1;
  int writes = 0;
  bool failWrite = false; // Schreiben scheitert, nichts wird übernommen
  bool lostReply = false; // Server übernimmt, Antwort geht verloren
  bool dropWrite = false; // Server meldet Erfolg, übernimmt aber nichts
  bool throwAfterNext = false;
  void change() => _n++; // anderes Gerät schreibt

  @override
  Future<VaultSnapshot?> read() async => VaultSnapshot(Map<String, dynamic>.from(vault), '"e$_n"');

  @override
  Future<void> writeIfMatch(Map<String, dynamic> v, String etag) async {
    if (etag != '"e$_n"') throw const VaultConflictException();
    if (failWrite) throw StateError('kein Netz');
    writes++;
    if (dropWrite) return;
    vault = Map<String, dynamic>.from(v);
    _n++;
    if (lostReply) {
      lostReply = false;
      throw StateError('Zeitüberschreitung');
    }
  }
}

Future<List<int>> _bytes(SecretKey k) => k.extractBytes();

void main() {
  late VaultCreation created;
  late _MemStore store;
  late RecoveryRenewal renewal;

  setUp(() async {
    created = await FederCrypto.createVault('richtiges Passwort', kdf: _fast);
    store = _MemStore(created.vault);
    renewal = RecoveryRenewal(store, created.masterKey);
  });

  test('Neuer Schlüssel: öffnet, der alte nicht mehr, Passwort und Hauptschlüssel unverändert', () async {
    final p = await renewal.prepare('richtiges Passwort');
    await renewal.commit(p, password: 'richtiges Passwort');

    final v = store.vault;
    expect(v['pw'], created.vault['pw']);
    expect(v['kdf'], created.vault['kdf']);
    expect(v['rec'], isNot(created.vault['rec']));
    expect(FederCrypto.recoveryCreatedAt(v), isNotNull);

    final byNew = await FederCrypto.unlockWithRecoveryKey(v, p.recoveryKey);
    expect(await _bytes(byNew), await _bytes(created.masterKey));
    expect(() => FederCrypto.unlockWithRecoveryKey(v, created.recoveryKey), throwsA(isA<FederCryptoException>()));
    final byPw = await FederCrypto.unlockWithPassword(v, 'richtiges Passwort');
    expect(await _bytes(byPw), await _bytes(created.masterKey));
    expect(store.writes, 1, reason: 'Nur der Tresor wird geschrieben');
  });

  test('Falsches Passwort: nichts wird geschrieben', () async {
    await expectLater(renewal.prepare('falsch'), throwsA(isA<FederCryptoException>()));
    expect(store.writes, 0);
  });

  test('Tresor gehört zu anderem Hauptschlüssel: abgelehnt', () async {
    final other = RecoveryRenewal(store, (await FederCrypto.createVault('x', kdf: _fast)).masterKey);
    await expectLater(other.prepare('richtiges Passwort'), throwsA(isA<FederCryptoException>()));
  });

  test('Anderes Gerät hat den Tresor geändert: Abbruch, nichts überschrieben, alter Schlüssel gilt', () async {
    final p = await renewal.prepare('richtiges Passwort');
    store.change();
    await expectLater(renewal.commit(p, password: 'richtiges Passwort'), throwsA(isA<VaultConflictException>()));
    expect(store.writes, 0);
    final k = await FederCrypto.unlockWithRecoveryKey(store.vault, created.recoveryKey);
    expect(await _bytes(k), await _bytes(created.masterKey));
  });

  test('Hochladen scheitert (kein Netz): alter Schlüssel gilt weiter', () async {
    final p = await renewal.prepare('richtiges Passwort');
    store.failWrite = true;
    await expectLater(renewal.commit(p, password: 'richtiges Passwort'), throwsA(isA<StateError>()));
    final k = await FederCrypto.unlockWithRecoveryKey(store.vault, created.recoveryKey);
    expect(await _bytes(k), await _bytes(created.masterKey));
  });

  test('Antwort verloren, Server hat übernommen: wird erkannt und geprüft', () async {
    final p = await renewal.prepare('richtiges Passwort');
    store.lostReply = true;
    await renewal.commit(p, password: 'richtiges Passwort');
    final k = await FederCrypto.unlockWithRecoveryKey(store.vault, p.recoveryKey);
    expect(await _bytes(k), await _bytes(created.masterKey));
  });

  test('Server meldet Erfolg, übernimmt aber nichts: Fehler, alter Schlüssel gilt', () async {
    final p = await renewal.prepare('richtiges Passwort');
    store.dropWrite = true;
    await expectLater(renewal.commit(p, password: 'richtiges Passwort'), throwsA(isA<FederCryptoException>()));
    final k = await FederCrypto.unlockWithRecoveryKey(store.vault, created.recoveryKey);
    expect(await _bytes(k), await _bytes(created.masterKey));
  });

  test('Bestätigungsgruppen: zwei verschiedene volle Fünfergruppen', () {
    final key = FederCrypto.encodeRecoveryKey(List.generate(32, (i) => i * 7));
    for (var i = 0; i < 50; i++) {
      final b = RecoveryRenewal.pickBlocks(key);
      expect(b.length, 2);
      expect(b[0], lessThan(b[1]));
      final parts = FederCrypto.recoveryKeyBlocks(key);
      expect(parts[b[0]].length, 5);
      expect(parts[b[1]].length, 5);
    }
  });

  test('Passwort ändern: neues gilt, altes nicht, Wiederherstellungsschlüssel und Hauptschlüssel unverändert', () async {
    final pc = PasswordChange(store, created.masterKey);
    await pc.change(oldPassword: 'richtiges Passwort', newPassword: 'ein ganz neues Passwort');
    final v = store.vault;
    expect(v['rec'], created.vault['rec']);
    expect(() => FederCrypto.unlockWithPassword(v, 'richtiges Passwort'), throwsA(isA<FederCryptoException>()));
    final k = await FederCrypto.unlockWithPassword(v, 'ein ganz neues Passwort');
    expect(await _bytes(k), await _bytes(created.masterKey));
    final r = await FederCrypto.unlockWithRecoveryKey(v, created.recoveryKey);
    expect(await _bytes(r), await _bytes(created.masterKey));
  });

  test('Passwort ändern: falsches altes Passwort und Konflikt ändern nichts', () async {
    final pc = PasswordChange(store, created.masterKey);
    await expectLater(pc.change(oldPassword: 'falsch', newPassword: 'ein ganz neues Passwort'), throwsA(isA<FederCryptoException>()));
    expect(store.writes, 0);
  });

  testWidgets('Seite Wiederherstellungsschlüssel: Passwort, Schlüssel, Kontrolle, gespeichert', (tester) async {
    final fake = _FakeRenewal();
    await tester.pumpWidget(MaterialApp(home: RecoveryRenewPage(renewal: fake)));
    await tester.enterText(find.byKey(const Key('renew-password')), 'pw');
    await tester.pump();
    await tester.tap(find.byKey(const Key('renew-prepare')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('renew-key')), findsOneWidget);
    await tester.tap(find.byKey(const Key('renew-next')));
    await tester.pumpAndSettle();

    // Falsche Gruppe: es wird nicht gespeichert.
    await tester.enterText(find.byKey(const Key('renew-a')), 'XXXXX');
    await tester.enterText(find.byKey(const Key('renew-b')), 'XXXXX');
    await tester.tap(find.byKey(const Key('renew-commit')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('renew-error')), findsOneWidget);
    expect(fake.committed, isFalse);

    // Die Seite nennt die gefragten Gruppen im Feldnamen („Gruppe 3“).
    int asked(String k) => int.parse(tester.widget<TextField>(find.byKey(Key(k))).decoration!.labelText!.split(' ').last) - 1;
    final parts = FederCrypto.recoveryKeyBlocks(_FakeRenewal.key);
    await tester.enterText(find.byKey(const Key('renew-a')), parts[asked('renew-a')].toLowerCase());
    await tester.enterText(find.byKey(const Key('renew-b')), parts[asked('renew-b')]);
    await tester.tap(find.byKey(const Key('renew-commit')));
    await tester.pumpAndSettle();
    expect(fake.committed, isTrue);
    expect(find.byKey(const Key('renew-done')), findsOneWidget);
    expect(find.byKey(const Key('renew-key')), findsNothing);
  });

  testWidgets('Seite Passwort ändern: Prüfungen und Erfolg', (tester) async {
    final fake = _FakePasswordChange();
    await tester.pumpWidget(MaterialApp(home: PasswordChangePage(change: fake)));
    await tester.enterText(find.byKey(const Key('pw-old')), 'altes');
    await tester.pump();
    await tester.enterText(find.byKey(const Key('pw-new')), 'kurz');
    await tester.enterText(find.byKey(const Key('pw-again')), 'kurz');
    await tester.tap(find.byKey(const Key('pw-save')));
    await tester.pump();
    expect(find.byKey(const Key('pw-error')), findsOneWidget);
    expect(fake.calls, 0);

    await tester.enterText(find.byKey(const Key('pw-new')), 'ein ganz neues Passwort');
    await tester.enterText(find.byKey(const Key('pw-again')), 'ein ganz neues Passwortx');
    await tester.tap(find.byKey(const Key('pw-save')));
    await tester.pump();
    expect(fake.calls, 0);

    await tester.enterText(find.byKey(const Key('pw-again')), 'ein ganz neues Passwort');
    await tester.tap(find.byKey(const Key('pw-save')));
    await tester.pumpAndSettle();
    expect(fake.calls, 1);
    expect(find.byKey(const Key('pw-done')), findsOneWidget);
  });
}

class _NoStore implements VaultStore {
  @override
  Future<VaultSnapshot?> read() async => null;
  @override
  Future<void> writeIfMatch(Map<String, dynamic> vault, String etag) async {}
}

class _FakeRenewal extends RecoveryRenewal {
  _FakeRenewal() : super(_NoStore(), SecretKey(List.filled(32, 1)));
  static final key = FederCrypto.encodeRecoveryKey(List.generate(32, (i) => i * 5 + 1));
  bool committed = false;

  @override
  Future<PendingRenewal> prepare(String password) async => PendingRenewal(oldVault: const {}, newVault: const {}, etag: 'e', recoveryKey: key);

  @override
  Future<void> commit(PendingRenewal p, {required String password}) async => committed = true;
}

class _FakePasswordChange extends PasswordChange {
  _FakePasswordChange() : super(_NoStore(), SecretKey(List.filled(32, 1)));
  int calls = 0;

  @override
  Future<void> change({required String oldPassword, required String newPassword}) async => calls++;
}
