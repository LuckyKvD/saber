# Feder-Gesamtsicherung, Format 1

Stand: Dezember 2026. Umsetzung: `lib/data/gesamtsicherung.dart`. Entschlüsselung ohne App: `tool/feder_entschluesseln.dart`.

## Überblick

Eine ZIP-Datei (ohne Kompression, weil der Inhalt verschlüsselt ist) mit diesen Einträgen:

| Eintrag | Inhalt | Klartext? |
|---|---|---|
| `kopf.json` | `{"format":"feder-gesamtsicherung","version":1,"vault":{…}}` | ja (Tresor-Kopie ist selbst verschlüsselt) |
| `manifest.fde` | JSON-Manifest, Feder-Krypto 1, Pfad `/_manifest` | nein |
| `einstellungen.fde` | JSON `{Schlüssel: Text}`, Pfad `/_einstellungen` (optional) | nein |
| `d/<name>.fde` | je eine Datei, Feder-Krypto 1, Pfad = logischer Pfad der Datei | nein |

`<name>` ist der verschlüsselte Pfad (`FederCrypto.encryptPath`, Kleinbuchstaben-Base32). Dateinamen, Ordner, Größen und Inhalte stehen nirgends im Klartext.

## Schlüssel

Der Hauptschlüssel (256 Bit) verschlüsselt alle Einträge. `kopf.json` enthält eine Kopie des Tresors (`feder-vault.json`): darin steckt der Hauptschlüssel zweimal umhüllt, einmal für das Passwort (Argon2id mit den im Tresor stehenden Parametern), einmal für den Wiederherstellungsschlüssel. Die Sicherung öffnet sich daher mit dem Passwort **oder** dem Wiederherstellungsschlüssel, die galten, als sie erstellt wurde. Wurde danach Schlüssel oder Passwort erneuert, öffnet der neue Wert ältere Sicherungen nicht.

## Dateiverschlüsselung (Feder-Krypto 1)

- Datei-Schlüssel: HKDF-SHA256 aus dem Hauptschlüssel, Salz leer, Info `feder-file-v1`, 32 Byte.
- Eintrag: `"FDR1"` (4 Byte) + Nonce (24 Byte) + Chiffretext + Tag (16 Byte), XChaCha20-Poly1305.
- AAD: `"FDR1"` + UTF-8 des logischen Pfads (z. B. `/Notizen/a.sbn2`). Vertauschte Einträge fallen dadurch auf.
- Tresor-Hüllen: AAD `feder-vault-v1-password` bzw. `feder-vault-v1-recovery`. Wiederherstellungsschlüssel: Base32 (52 Zeichen, Gruppen zu 5) → 32 Byte → HKDF-SHA256, Info `feder-recovery-v1`.

## Manifest

```json
{
  "format": "feder-gesamtsicherung", "version": 1,
  "created": "2026-12-11T12:00:00.000Z", "appVersion": "…", "settings": false,
  "files": [ {"p": "/Pfad", "s": Größe, "m": geändert-in-ms, "h": "sha256-hex des Klartexts", "e": "d/….fde"} ]
}
```

Das Manifest ist authentisiert. Fehlende, überzählige, vertauschte oder veränderte Einträge werden beim Prüfen erkannt (Tag, Pfadbindung, Größe, SHA-256).

## Nicht enthalten

`feder-vault.json` (als Kopie in `kopf.json`), Zwischendateien `*.feder-tmp`, Kalender, Aufgaben und Kontakte (liegen in Nextcloud), Zugangsdaten und Schlüssel. Einstellungen sind im Format vorgesehen, werden aber vom Programm noch nicht gesichert.

## Wiederherstellen

1. Kopf lesen, Hauptschlüssel über Passwort oder Wiederherstellungsschlüssel entschlüsseln.
2. Manifest entschlüsseln; **alle** Einträge entschlüsseln und prüfen, ohne zu schreiben.
3. Modus: *nur Fehlendes*; *Fehlendes und Neueres* (Sicherung neuer als lokal); *Alles ersetzen*. Vorschau mit Zahlen und Warnung, wenn lokale Dateien neuer sind. Außer bei *nur Fehlendes* wird vorher der jetzige Stand lokal gesichert.
4. Schreiben über den normalen Dateipfad der App (lokale Verschlüsselung, Sync), Änderungsdatum aus dem Manifest.
5. Pfade aus dem Manifest werden zusätzlich geprüft (absolut, kein `..`, keine leeren Teile).

## Ohne App

```
flutter pub run tool/feder_entschluesseln.dart sicherung.zip zielordner --schluessel XXXXX-XXXXX-…
flutter pub run tool/feder_entschluesseln.dart sicherung.zip zielordner            # fragt das Passwort ab
```

Das Werkzeug nutzt nur die Dart-Pakete `cryptography`, `archive`, `crypto` und schreibt Klartext. Zielordner danach sicher löschen.

## Versionierung

`version` im Kopf und im Manifest. Neuere Versionen als bekannt werden abgelehnt. Änderungen am Format erhöhen die Zahl; ältere Versionen bleiben lesbar.
