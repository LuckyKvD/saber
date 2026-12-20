import 'dart:typed_data';

import 'package:saber/data/ablage/ablage_backend.dart';
import 'package:saber/data/ablage/ablage_crypto.dart';
import 'package:saber/data/ablage/ablage_store.dart';
import 'package:saber/data/crypto/feder_session.dart';
import 'package:saber/data/prefs.dart';

/// Verbindet Einstellungen und Schlüssel mit der Ablage.
abstract class AblageService {
  const AblageService._();

  static bool get unlocked => FederSession.isUnlocked;

  static bool get hasLocation => stows.ablageTree.value.isNotEmpty;

  /// Öffnet die Ablage; wirft [AblageException], wenn kein Ordner gewählt ist oder Feder gesperrt ist.
  static Future<AblageStore> open() async {
    if (!unlocked) throw const AblageException('Feder ist nicht entsperrt (Verschlüsselung nicht aktiv).');
    if (!hasLocation) throw const AblageException('Es ist noch kein Speicherort gewählt.');
    final key = await AblageCrypto.deriveKey(FederSession.masterKey);
    return AblageStore(SafBackend(stows.ablageTree.value), Uint8List.fromList(key));
  }
}
