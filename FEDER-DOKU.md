# Feder – Projektdokumentation

Feder ist ein Fork von [Saber](https://github.com/saber-notes/saber) (GPL-3.0) für Android.
Dieses Dokument ist die gemeinsame Gedächtnisstütze über Chat-Sitzungen hinweg.
Jede Aussage ist als **Fakt** (im Code/Build geprüft), **Vermutung** oder **Unsicher** gekennzeichnet.

## 1. Entscheidungen

| Datum | Entscheidung |
|---|---|
| 2026-11-23 | Fork behalten, kein Neubau. Gründe: Zeichenkern, PDF, Sync existieren und laufen; ein Neubau hätte lange keine testbare Basis. |
| 2026-11-23 | Name **Feder**, applicationId `de.luckykvd.feder`. Der frühere Arbeitsname war wegen Verwechslungsgefahr mit Samsung-Produktnamen ungeeignet und ist entfernt. Der Name ist ein Arbeitsname und jederzeit änderbar (vor der ersten Installation kostenlos). |
| 2026-11-23 | Fork läuft parallel zu Saber (andere applicationId). Saber-Notizen werden **kopiert importiert**, die Originale bleiben unverändert. |
| 2026-11-23 | Eigener Nextcloud-Ordner für Feder. Der Saber-Ordner wird nie beschrieben. |
| 2026-11-23 | Schutzziele der lokalen Verschlüsselung: Verlust/Diebstahl des Geräts, Zugriff anderer Apps, USB-Zugriff. |
| 2026-11-23 | Neues Aussehen (Symbol, Farben, Startseite, Notizbuch-Regal) kommt gesammelt in Phase 5. Stil: gezeichnete Schreibfeder, Nachtblau und Gold, eigenes Original-Symbol. |
| 2026-11-23 | Startseite zeigt die Zeile "Idee & Veränderung: LuckyKvD · Ausführung: Claude" und darunter den Saber-Urhebervermerk (GPL-3.0, darf nicht entfallen). Bauteil: `lib/components/home/credits_line.dart`. |
| 2026-11-23 | Handballe: Es bleibt bei "Stift erkannt → Fingerzeichnen aus" (wie Saber). Der Zwei-Pointer-Zweig in `isDrawGesture` wird trotzdem geprüft. |

## 2. Stand der Basis (Phase 0)

- **Fakt:** Basis ist Saber v1.37.2 (`d9a8a15`), Flutter 3.50, Dateiformat `sbnVersion = 19` (BSON-Container `.sbn2` plus Assets `.sbn2.N`).
- **Fakt:** Dateien mit höherer Versionsnummer öffnet Saber nur lesend. Feder-Notizen im Format 20 sind für Saber daher schreibgeschützt. Das ist gewollt.
- **Fakt:** Das Original enthielt `android/fallback-key.jks` samt Passwörtern öffentlich im Repo, und der frühere Build-Workflow hat damit signiert. Beides ist entfernt. Die zwei Test-APKs vom 17.11. waren mit diesem öffentlichen Schlüssel signiert und dürfen nicht installiert bleiben.
- **Fakt:** `allowBackup="false"` ist im Manifest gesetzt. Notizen liegen standardmäßig im app-privaten Ordner (`getApplicationDocumentsDirectory`). Ein benutzerdefinierter Datenordner (`customDataDir`) ist möglich und würde die Notizen aus dem geschützten Bereich nehmen. Für Feder wird diese Option geprüft und voraussichtlich gesperrt.
- **Fakt:** Es gibt keine App-Sperre und keine lokale Verschlüsselung.
- **Fakt (Nextcloud-Verschlüsselung in Saber):** fester Salt im Quelltext, Schlüssel = einmaliges SHA-256 aus Passwort + Salt, ein IV pro Konto für alle Dateien. **Unsicher:** der AES-Modus (Standard des `encrypt`-Pakets) ist noch nicht verifiziert. Das wird vor Phase 4 geklärt.
- **Fakt:** Zielgerät 8"-Tablet: Exynos 1380, Mali-G68 MP5, 8" 1920×1200 TFT bis 120 Hz, 6 oder 8 GB RAM (256-GB-Variante: 8 GB).

## 3. Sicherheitskonzept (Entwurf, Phase 2 und 4)

- **App-Sperre:** Biometrie mit Geräte-PIN als Rückfall; Sperre beim Wechsel in den Hintergrund; Inhalt in der App-Übersicht verbergen. **Unsicher:** Paket `local_auth` muss vor dem Einbau auf pub.dev geprüft werden (Version, Lizenz, Pflegezustand).
- **Lokale Verschlüsselung:** Notizdatei, Anhänge, Vorschaubilder und Caches werden verschlüsselt abgelegt, Schlüssel im Android-Keystore, Freigabe nach Biometrie. Wiederherstellungsschlüssel wird dem Nutzer einmalig angezeigt und offline gesichert (Schlüsselverlust sonst = lokaler Datenverlust).
- **Nextcloud (neu):** eigenes Verfahren mit authentifizierter Verschlüsselung, Zufallswert pro Datei und echter Schlüsselableitung. Das alte Saber-Verfahren wird nur **lesend** für den Import unterstützt.
- **Vermutung:** Der Import aus Saber läuft über dessen Nextcloud-Ordner (nur lesen), weil eine App den privaten Ordner einer anderen App nicht lesen kann.

## 4. Signing (einmalig einzurichten, durch den Projektinhaber)

Ohne diese Schritte baut der Workflow bewusst nicht (kein Fallback-Key).

**Warum zuerst offline erzeugen?** Das Repo ist öffentlich. Artefakte öffentlicher Repos kann jeder angemeldete GitHub-Nutzer herunterladen. Der Schlüssel darf deshalb weder im Repo noch als Artefakt liegen.

### 4.1 Schlüssel erzeugen (Windows-PC, z. B. Windows-PC)

1. Windows-Taste drücken, "PowerShell" tippen, **Windows PowerShell** öffnen.
2. Java suchen: `winget search openjdk` und die Zeile **Microsoft.OpenJDK** mit der höchsten Zahl merken (Unsicher: genaue Paketnummer ändert sich).
3. Installieren, z. B.: `winget install Microsoft.OpenJDK.21` (Nummer aus Schritt 2 einsetzen). PowerShell danach schließen und neu öffnen.
4. Eigenen Ordner anlegen und hineinwechseln: `mkdir $HOME\feder-key; cd $HOME\feder-key`. (Nicht in "Dokumente": Der Windows-Ransomware-Schutz kann dort das Schreiben durch Java blockieren, Meldung `FileNotFoundException`.)
5. Schlüssel erzeugen (Passwort nur aus Buchstaben und Ziffern, mindestens 16 Zeichen; Passwortmanager nutzen):
   `keytool -genkeypair -v -keystore feder-release.jks -alias feder -keyalg RSA -keysize 4096 -validity 10000`
6. Auf die Fragen antworten (Name, Ort usw. frei, "Ja" zum Bestätigen). Beim Schlüsselpasswort einfach Enter (gleiches Passwort).
7. Datei `feder-release.jks` und das Passwort **sofort doppelt offline sichern** (Passwortmanager als Anhang plus USB-Stick). **Ohne diese Datei sind keine Updates über die installierte App möglich.**

### 4.2 Secrets in GitHub eintragen

1. Fork `Nutzer/saber` auf github.com öffnen, **Settings → Secrets and variables → Actions → New repository secret**.
2. Drei Secrets anlegen:
   - `FEDER_KEYSTORE_PASSWORD` = dein Passwort
   - `FEDER_KEY_ALIAS` = `feder`
   - `FEDER_KEYSTORE_BASE64` = Ausgabe von diesem PowerShell-Befehl (landet in der Zwischenablage):
     `[Convert]::ToBase64String([IO.File]::ReadAllBytes((Resolve-Path .\feder-release.jks).Path)) | Set-Clipboard` (im selben Ordner wie die Datei ausführen)
3. Danach in **Actions → Feder Android APK → Run workflow** (Branch `feder`).

## 5. Backup deiner Saber-Daten (vor der ersten Installation von Feder)

**Fakt:** Saber hat keine Backup-Funktion in den Einstellungen (Suche im Code ohne Treffer). Die Notizen liegen app-privat und sind ohne Root nicht kopierbar. Feder wird Saber **nicht** verändern. Das Risiko liegt also beim Gerät, nicht bei der Installation. Trotzdem:

1. In Saber prüfen, ob der Nextcloud-Sync aktiv und aktuell ist (Einstellungen → Nextcloud, kein offener Sync-Fehler). **Vermutung:** Das ist deine vollständige Sicherung.
2. In der Nextcloud-Weboberfläche den Saber-Ordner als ZIP herunterladen und offline ablegen. Die Dateinamen sind dort verschlüsselt, lesbar nur mit Saber und deinem Verschlüsselungspasswort. **Dieses Passwort gehört in deinen Passwortmanager.**
3. Von den 5 wichtigsten Notizen zusätzlich eine PDF-Kopie exportieren.
4. Feder installieren erst, nachdem 1 und 2 erledigt sind.

## 6. Phasen

| Phase | Inhalt | Status |
|---|---|---|
| 0 | Analyse und Machbarkeit | erledigt |
| 1 | Fundament: Name, Signing, Workflow, Doku | abgeschlossen (Build grün, Test auf Tablet bestanden) |
| 2 | App-Sperre (Biometrie/Geräte-PIN, FLAG_SECURE) | abgeschlossen, auf Tablet getestet, in `feder` |
| 3 | Eingabe: Stift-Priorität, Druckkurve, Strichradierer | 3a Druckkurve gebaut (Branch `feature/pressure-curve`, Build grün, Test offen). Offen: Teilstrich-Radierer, Prüfung Handfläche+Stift |
| 4 | Neue Verschlüsselung, lokale Verschlüsselung, Format 20, Import als Kopie | offen |
| 5 | Notizbuch, Deckblatt, Vorlagen, Seitenübersicht | offen |
| 6 | Lasso mit Skalieren/Drehen, Bilder über Seiten, PDF-Import härten | offen |
| 7 | Lineal, Dekoband, Schreibfeld, A4-Export, Druck, Härtetest | offen |

## 7. Lizenz (GPL-3.0)

- Der Quelltext von Feder bleibt GPL-3.0; Lizenztext und Urheberhinweise von Saber (Adil Hanney und Mitwirkende) bleiben erhalten.
- **Vermutung (keine Rechtsberatung):** Gibst du eine APK an Dritte weiter, musst du denen auf Anfrage den vollständigen Quelltext (deinen Fork) unter GPL-3.0 bereitstellen. Der öffentliche Fork erfüllt das. Für die private Nutzung auf eigenen Geräten ergibt sich keine Pflicht.
- Der Name "Saber" und das Original-Logo gehören dem Originalprojekt. Vor einer Weitergabe prüfe ich App-Icon und Texte auf Reste.
- Der in dieser Phase gesetzte App-Titel ist "Feder"; das Icon ist noch das von Saber (offen).

## 8. Bekannte Fehler und offene Punkte

- App-Icon und Texte enthalten noch Saber-Reste (Phase 7).
- Herstellerspezifische Mehrfenster-Modi und Manifest-Attribute nicht geprüft.
- AES-Modus der Saber-Nextcloud-Verschlüsselung nicht verifiziert.

## 9. Technische Notizen Phase 2 und 3

- App-Sperre: `lib/components/security/app_lock.dart`, Pref `appLockEnabled`, Karenzzeit 30 s, MethodChannel `de.luckykvd.feder/secure` (FLAG_SECURE) in `MainActivity.kt`. Pakete: `local_auth 3.0.2`, `local_auth_android 2.3.0` (Fakt, Build-Log). **Unsicher:** Paketlizenz (vermutlich BSD-3) vor Weitergabe prüfen.
- Die Sperre schützt nicht die Dateien (siehe Abschnitt 3, lokale Verschlüsselung folgt in Phase 4).
- Druckkurve: `lib/data/pressure_curve.dart`, Pref `pressureCurve` (Prozent, 100 = normal), Formel `druck^(prozent/100)`, angewendet in `canvas_gesture_detector.dart`. Dateiformat unverändert; gespeichert wird der bereits gekrümmte Druck. Wirkt nur bei Werkzeugen mit Druckauswertung (Füller), nicht beim Kugelschreiber. Pro-Stift-Kurve ist noch nicht umgesetzt.
- Workflow: Analyze prüft nur `lib/` und bricht bei Fehlern ab.


## 10. Prototyp Kalligrafie-Feder (Branch `feature/calligraphy`)

- Neuer Stift „Kalligrafie-Feder“ (Federspitze flach, fester Winkel, einstellbar in den Einstellungen: 15–75°). Linienbreite hängt von der Strichrichtung ab, nicht vom Druck.
- Gespeichert als Füller (`ty = fountainPen`) plus Zusatzschlüssel `na` (Winkel). Original-Saber ignoriert `na` und zeigt eine einfache Linie. **Nur Testdaten – sauberes Format folgt in Phase 4 (Format 20).**
- Neu: Einstellung „Druckempfindlichkeit des Füllers“ (`thinning`: Keine / Normal 50 / Stark 75 / Maximal 95).
- Bekannte Risiken (Vermutung): PDF-Export mehrerer Teilpfade, Leistung bei sehr langen Strichen auf dem Tablet.

- **Testergebnis (Test):** Winkel, Strichbild, Druckempfindlichkeit und Latenz gut (auch lange Striche); Linkshänder- und Rechtshänder-Test ok; PDF-Export der Kalligrafie-Striche gefüllt und vollständig. Prototyp damit bestanden.
- **Wunsch für Phase 5 (GUI):** Stift-Einstellungen (Federwinkel, Druckempfindlichkeit u. a.) direkt im Dokument erreichbar machen (Stift-Leiste), nicht nur in den Einstellungen. Dazu gehört: Einstellungen pro Stift speichern, Kalligrafie-Feder nach Neustart wiederherstellen.

## 11. Teilstrich-Radierer (Branch `feature/stroke-eraser`)

- Einstellung „Radierer löscht nur berührten Teil“ (Standard: aus = altes Verhalten, ganze Linie). Bei „an“ wird der Strich an der Radierstelle aufgetrennt (Radius = Radierergröße).
- Undo/Redo: ein Radierzug = ein Schritt (`HistoricReplace`). Formen (Kreis/Rechteck aus dem Form-Stift) werden weiter ganz gelöscht.
- Kalligrafie-Striche behalten beim Teilen ihren Federwinkel.
- Offen (Vermutung): Bei sehr schnellem Radieren können kleine Reste stehen bleiben; Radiergröße jetzt einstellbar (Fein 5 … Riesig 60, Standard 10).
- Test Teilstrich-Radierer (Test): alle Tests erfolgreich; Wunsch Radiergröße einstellbar umgesetzt. Spätere GUI: Größe direkt in der Radierer-Leiste.

- **Handflächen-Test (Test):** Handfläche aufgelegt + Stift: keine Probleme, keine Latenz. Kein Code nötig. Phase 3 damit abgeschlossen.

## 12. Phase 4 – Befund Saber-Verschlüsselung (Code gelesen, 24.11.2026)

- Fakt (Code): `Encrypter(AES(passwordKey))` ohne Modusangabe; Schlüssel = einmal SHA-256(Passwort + festes Salz im Quelltext); ein IV pro Konto, für alle Dateien wiederverwendet; der Dateischlüssel (`key`) wird mit demselben IV in `config.sbc` abgelegt.
- Vermutung (Standard des `encrypt`-Pakets, vor Umsetzung gegen Paketquelltext zu prüfen): Standardmodus ist `AESMode.sic` (CTR-artig) – dann ohne Authentifizierung und mit Schlüsselstrom-Wiederverwendung: aus zwei verschlüsselten Dateien lässt sich die XOR-Verknüpfung der Klartexte gewinnen; Manipulation wäre unbemerkt.
- Folge: Feder bekommt ein eigenes Schema (authentifizierte Verschlüsselung, eigenes Nonce pro Datei, echte Schlüsselableitung mit Zufalls-Salt) im eigenen Nextcloud-Ordner. Das alte Schema bleibt nur lesend für den Import aus dem Saber-Ordner.

## 13. Entscheidungen Phase 4 (Test)

- Wiederherstellungsschlüssel beim Einrichten der Verschlüsselung: **ja**.
- Nextcloud-Server: privat gehostet, nur für eigene Tests (keine Server-Adresse und keine Zugangsdaten im Repo).
- Lokale Verschlüsselung: **nach** der Nextcloud-Verschlüsselung.
- Quantencomputer-Sicherheit: umgesetzt über AES-256 bzw. XChaCha20-Poly1305 mit 256-Bit-Schlüsseln und Argon2id; keine asymmetrische Kryptografie in Feder nötig.
- Wunsch: allgemeine WebDAV-Anbindung (Nextcloud, IONOS HiDrive, Synology …); pCloud zunächst per WebDAV (EU: `ewebdav.pcloud.com`, nur Bezahltarif, ohne 2FA); natives pCloud-API später nur falls nötig.

## 14. Schritt 2: eigener Nextcloud-Ordner + Tresor (Branch `feature/crypto`)

- Server-Ordner: `Feder/` (der Ordner `Saber/` wird nie berührt). Tresor-Datei `Feder/feder-vault.json` (nur eingepackter Schlüssel + Argon2id-Parameter + Salz; ohne Passwort wertlos).
- Dateien: `<verschlüsselter Name>.fde`; Dateiname = deterministisch verschlüsselter Pfad (authentifiziert, Base32 klein), Inhalt mit XChaCha20-Poly1305, Pfad als zugehörige Daten.
- Lokal gespeichert wird nur der Hauptschlüssel (sicherer Speicher); das Passwort nie. Der „Login mit Saber-Server“ wurde entfernt.
- Einrichtung: Passwort (min. 12 Zeichen) → Wiederherstellungsschlüssel anzeigen → erst nach Bestätigung wird der Tresor hochgeladen.
- Bekannte Grenzen (Vermutung/Unsicher): gleichzeitige Ersteinrichtung auf zwei Geräten (wird per Prüfung vor dem Upload abgefangen, aber nicht atomar); Passwortwechsel noch ohne Oberfläche; Dateien werden im Hauptprozess ver-/entschlüsselt (große PDFs könnten kurz ruckeln); Pfadlänge: sehr lange Pfade können das 255-Zeichen-Limit der Dateinamen sprengen.

- **Test Schritt 2 (Test):** Anmeldung, Tresor, Wiederherstellungsschlüssel, Sync nach `Feder/` ok. Reines Dart-Argon2id brauchte >20 Minuten auf dem Tablet; ersetzt durch Argon2id in Java (BouncyCastle 1.78.1, MethodChannel `de.luckykvd.feder/crypto`) – danach „rasend schnell“, bestehender Tresor blieb entsperrbar (Dart und Java liefern dasselbe Ergebnis). Speicherplatz-Anzeige lädt jetzt beim Öffnen. Krypto-Schritte 1+2 in `feder` übernommen.

## 15. Import aus Saber (Branch `feature/saber-import`, in `feder` übernommen)

- Ablauf: Einstellungen → Import aus Saber. Passwort des alten Saber-Kontos eingeben; Feder liest `Saber/config.sbc` und die `.sbe`-Dateien **nur lesend** und legt Kopien unter `Import aus Saber/` an. Danach laufen sie wie alle Notizen durch den Feder-Sync (verschlüsselt nach `Feder/`). Lokale Kopien sind (wie bei Saber) unverschlüsselt; lokale Verschlüsselung folgt später.
- Bereits vorhandene Dateien werden übersprungen (Wiederholung ist ungefährlich). 0-Byte-Dateien (in Saber gelöscht) werden ignoriert.
- Der Sync-Kreis oben rechts zeigt jetzt auch Uploads (vorher nur Downloads).
- **Befund defekte Quelldateien (Fakt):** Einzelne Dateien im alten Saber-Ordner sind auf dem Server abgeschnitten (Dateikopf nennt größere Länge als vorhanden; Größe glatt durch 4096 teilbar). Das ist kein Feder-Fehler. Der Import meldet sie mit Größe, Kopfwert und letztem Byte; Notizen daraus müssen aus der lokalen Saber-Kopie exportiert und per „+“ → Import übernommen werden (Unsicher, ob inklusive Bildern vollständig). Vorschaubilder (`.p`) werden von der App neu erzeugt (Vermutung).
- **Offener Prüfpunkt:** Schneidet der Server große Uploads ab? Test: Größe einer großen `.fde`-Datei = lokale Größe + 44 Byte.
- **Wunsch Phase 5:** Statt des Fortschrittskreises eine Prozentanzeige; die Anzeige braucht einen eigenen Takt, weil sie sich bisher nur bei Änderungen der Warteschlange oder beim Neuaufbau der Seite aktualisiert (Vermutung).

## 16. Lokale Verschlüsselung (Branch `feature/local-crypto`, in `feder` übernommen)

- **Umfang Stufe 1:** Notizdateien (`.sbn2`, `.sbn`), Vorschaubilder (`.sbn2.p`) und Anhänge (`.sbn2.N`: Fotos, SVG, PDF). Nicht verschlüsselt: Ordnerstruktur und Dateinamen (Klartext im App-Ordner), Einstellungen.
- **Format:** `FDL1` + 24 Byte Nonce + Chiffretext + 16 Byte MAC (XChaCha20-Poly1305). Schlüssel per HKDF (`feder-local-file-v1`) aus dem Hauptschlüssel, getrennt vom Sync-Schlüssel. Pfad wird nicht gebunden (Umbenennen/Verschieben bleibt möglich).
- **Wann:** Beim Schreiben (`FileManager.writeFile`), sobald der Schlüssel vorliegt. Lesen über `FileManager.readBytes` (entschlüsselt bei Bedarf, liest Klartext-Altdateien unverändert). Bilder über `DecryptedFileImage`, PDFs aus dem Speicher, SVGs als String.
- **Automatische Umwandlung** beim Start nach der Anmeldung (`LocalMigration.encryptAll`): Zwischendatei, Rücktest, atomares Umbenennen, Zeitstempel bleibt erhalten, Änderung während der Umwandlung führt zum Überspringen. Fortschritt im Durchsuchen-Bildschirm.
- **Abmelden** entschlüsselt vorher alles (zwei Durchläufe); schlägt eine Datei fehl, wird nicht abgemeldet.
- **Anzeige:** Einstellungen → „Lokale Verschlüsselung" zählt verschlüsselte/unverschlüsselte Dateien; Antippen verschlüsselt Rest.
- **Tests (Praxis):** Altdaten wurden automatisch verschlüsselt (Geschwindigkeit ok), Anzeige und Import ok, Foto-/PDF-/SVG-Anzeige ok.
- **Offen/Grenzen (Vermutung/Unsicher):** Geht der Hauptschlüssel verloren (Gerät zurückgesetzt) und fehlen Passwort und Wiederherstellungsschlüssel, sind lokale Daten und die Nextcloud-Kopie nicht lesbar – so gewollt. Reines Dart-XChaCha20 im Hintergrund-Isolate; sehr große Dateien (> 50 MB) ungetestet. Dateinamen sind lokal und in Statusmeldungen lesbar.

## 17. Stand 26.11.2026 (in `feder` übernommen: Regale, Blättern, Stifte, Widget)

Zusammengeführte Zweige: `feature/regal`, `feature/blaettern`, `feature/widget`.

- **Regale und Sync:** Regal verschieben/umbenennen meldet dem Sync die alten Pfade; vorgemerkte Löschungen (`fileSyncPendingDeletes`) verhindern das Zurückladen. Löschungen auf dem Server sind 0-Byte-Dateien („Löschmarken“). Einstellungen → „Server aufräumen“ löscht sie nach Rückfrage (nur sicher, wenn alle Geräte synchron sind; `feder-vault.json` bleibt unangetastet).
- **Blättern:** horizontales Blättern mit Umblätter-Effekt, Quermodus (Seite füllt die Breite, senkrecht scrollbar), Werkzeugleiste ausblendbar. Schnelleres Laden durch eigenen BSON-Leser (`fast_bson.dart`).
- **Stifte:** Bleistift im Stiftmenü; Pinsel, Fineliner (harte, eckige Linie), Muster-Stift (gestrichelt, Punkte, Sterne, Herzen, Kreuze, Ausrufezeichen, Doppelstriche, Pfeile), Glitzer (Regenbogen oder einfarbig), gerader Textmarker, Text-Stempel (als Bild, frei skalierbar). Jeder Stift merkt sich seine letzte Farbe. Neue Strichstile werden als Zusatzschlüssel `ps` gespeichert; ältere Versionen zeigen eine normale Linie.
- **Hilfsmittel:** Lineal und Winkelmesser wechseln beim Loslassen auf die Nachbarseite; das Schreibfeld darf über den Seitenrand gezogen werden.
- **Werkzeugleiste:** gestrafft; „Hilfsmittel“ und „Mehr“ sind Aufklappmenüs.
- **Widget „Schnellnotiz“:** gelber Zettel mit roter Nadel (Farbe wählbar). Ein Tipp öffnet die feste Notiz `/Schnellnotiz`. Die Vorschau (erste Seite) liegt unverschlüsselt im privaten App-Speicher und ist auf dem Startbildschirm sichtbar; abschaltbar in den Einstellungen (löscht sie sofort).
- **Offen:** SVG-Export der Muster-Zeichen (nur normale Linie), Doppelseite im Quermodus, dauerhafte Stempel-Bilder, mehrere Seiten im Widget, Saber-Upstream-Update prüfen.

## 18. Aufgaben aus Handschrift (Branch `feature/aufgaben`, Stand 26.11.2026)

- **Ablauf:** Lasso um die handgeschriebene Aufgabe → „Als Aufgabe“ in der Auswahlleiste → Bestätigungsfenster (Text korrigieren, Liste wählen, Fälligkeit) → Aufgabe landet per CalDAV (VTODO) direkt auf dem eigenen Nextcloud-Server. Es läuft nichts über Fremddienste.
- **Erkennung:** Googles ML Kit „Digital Ink Recognition“ (Android, nativ in `InkRecognizer.kt`, Kanal `de.luckykvd.feder/ink`). Die Erkennung läuft auf dem Gerät; nur das deutsche Sprachmodell (ca. 20 MB) wird einmalig geladen (Internet nötig). Gelesen werden die Strichdaten, nicht ein Bild. Textmarker und Klebeband zählen nicht mit.
- **Fälligkeit:** Pflichtfeld. Aus dem Text abgeleitet (`due_date_parser.dart`: heute, morgen, übermorgen, Wochentage, „in 2 Wochen“, Monatsende, 15.12., 15. Dezember, Uhrzeiten), immer zur Kontrolle sichtbar. Tests: `test/due_date_parser_test.dart`.
- **Liste:** wird jedes Mal gewählt (letzte Wahl nur als Vorauswahl). Gefunden werden alle Kalender, die Aufgaben erlauben.
- **Kein Bildanhang:** Ein Anhang mit dem Handschrift-Bild wurde probiert und wieder entfernt (funktionierte nicht, wird nicht gebraucht). Es geht nur der Text an Nextcloud.
- **Grenzen (Vermutung/Unsicher):** Erkennungsqualität bei Schreibschrift ist erst im Praxistest bekannt; mehrzeilige Auswahl wird schlechter gelesen als eine Zeile. Die Google-Bibliothek ist proprietär (für Privatgebrauch unkritisch; bei einer Weitergabe von Feder lizenzrechtlich zu klären).


### 18a. Termine und Kontakte (Branch `feature/aufgaben`)
- Lasso-Auswahl → Menü „An Nextcloud" → Aufgabe / Termin / Kontakt. Die Handschrifterkennung läuft wie bei Aufgaben auf dem Gerät.
- Termin: Kalender wird jedes Mal gewählt (letzte Wahl vorbelegt), Datum und Uhrzeit aus dem Text vorgeschlagen, Ende standardmäßig +1 Stunde, optional ganztägig. Speicherung per CalDAV (VEVENT, Zeiten als UTC).
- Kontakt: Name, Telefon und E-Mail werden aus dem Text vorbelegt (zum Korrigieren), Adressbuch wird gewählt. Speicherung per CardDAV (vCard 3.0).
- Automatisch erzeugte Sammlungen (Geburtstage, Papierkorb) werden nicht angeboten.

### 18b. Whiteboard entfernt (27.11.2026)
- Die Whiteboard-Seite, ihre Einstellung ("automatisch löschen") und die zugehörige Logik sind entfernt. Der Dateipfad `/_whiteboard` bleibt nur als reservierter Name, damit eine alte Whiteboard-Datei nicht im Regal auftaucht.

## 19. Mathe-Solver (Branch `feature/mathe`, Stand 27.11.2026)
- Lasso-Auswahl → „Rechnen". Die Handschrift wird wie bei Aufgaben auf dem Gerät gelesen (ML Kit), danach rechnet ein eigener Rechner in Dart. Nichts verlässt das Gerät.
- Kann: + − · ÷ ^, Klammern, √, Dezimalzahlen (Komma/Punkt), Brüche exakt, Gleichungen mit einer Unbekannten bis x² mit Rechenweg und Probe (linear).
- Grenzen: Die Texterkennung liest keine Formelschrift (Brüche mit Strich, Hochzahlen oben, Integrale). Deshalb Schreibweise mit Zeichen: `3x+5=20`, `x^2-4=0`, `(12+8)*3/4`. Das erkannte Ergebnis lässt sich im Fenster korrigieren, das Ergebnis wird live neu gerechnet.
- Tests: `test/math_solver_test.dart`.
- Ergebnis schreiben: Im Fenster „In Notiz schreiben" setzt das Ergebnis in Handschrift-Optik (Schrift Neucha, Farbe der Aufgabe) rechts hinter die Aufgabe, bei Platzmangel darunter. Es ist ein verschiebbares Bild und mit Rückgängig entfernbar. Ein schlecht gelesenes Gleichheitszeichen am Ende der Aufgabe wird ignoriert.

## 20. Tabellen (Branch `feature/tabelle`, Stand 27.11.2026)
- Einfügen: ⋮-Menü → „Tabelle einfügen". Wahl von Spalten, Zeilen, Zellhöhe (1 / 1,5 / 2 / 3 Kästchen) und Zellbreite (2 / 3 / 4 / 6 Kästchen). Die Tabelle erscheint in der Bildmitte, am Kästchenraster ausgerichtet.
- Aussehen: Jede Linie ist ein normaler Strich im aktuellen Stift (Farbe, Dicke), leicht wellig und schief mit kleinem Überstand, damit sie handgezogen wirkt. Gespeichert mit Zusatzschlüssel `tb` (1 waagerecht, 2 senkrecht); ältere Versionen zeigen normale Linien.
- Schreiben: Zellen werden einfach mit dem Stift beschrieben (Handschrift), die Tabelle ist nur Rahmen.
- Erweitern: Lasso um die ganze Tabelle → „Tabelle" → Zeilen unten / Spalten rechts anfügen. Die Tabelle wird aus den markierten Linien erkannt, es gibt kein eigenes Tabellenobjekt. Inhalte werden dabei nicht verschoben; unter der Tabelle muss Platz sein.
- Grenzen: Sonderstifte (Glitzer, Muster, gestrichelt) werden für die Linien als normale Linie gezeichnet. Zeilen oder Spalten in der Mitte einfügen und einzelne Spaltenbreiten ziehen gibt es noch nicht.
- Lasso „Strichdicke und Größe" (Symbol Regler): markierte Striche dünner/dicker (±25 %) oder vergrößern/verkleinern (125 % / 80 %, Ankerpunkt oben links der Auswahl). Mit Rückgängig. Gilt für alle freien Striche, auch für Tabellen samt Inhalt; Bilder und Formstriche (Kreis, Rechteck) bleiben unverändert.
- Smartphone: Rückgängig und Wiederholen bleiben in der Werkzeugleiste sichtbar; die Knopfbreite wird gemessen, damit der ⋮-Knopf nicht abgeschnitten wird.

## 21. Notizvorlagen (Besprechung, Jour fixe)

- Im Editor: ⋮-Menü → **Vorlage einfügen** → *Besprechung* oder *Jour fixe*. Die Vorlage wird in die **geöffnete Notiz** an die sichtbare Stelle der aktuellen Seite gesetzt. Vorhandener Inhalt bleibt unberührt, es entsteht keine neue Notiz.
- Aufbau ohne neues Dateiformat: Beschriftungen als Handschrift-Bilder (Neucha), Schreiblinien und Tabellen als normale Striche (wie in Abschnitt 20). Alles ist danach frei bearbeitbar.
- Einfügen ist **ein** Rückgängig-Schritt. Passt ein Abschnitt nicht mehr auf die Seite, wird er weggelassen und ein Hinweis gezeigt.
- Layout in Kästchen-Einheiten (`lib/data/templates/note_templates.dart`), Tests: `test/note_templates_test.dart`.

## 22. Tabelle erweitern verschiebt Inhalt darunter

- Beim Erweitern um Zeilen (Lasso → Tabelle) wird alles, was unterhalb der Tabelle liegt, um die neue Höhe nach unten geschoben (eigener Rückgängig-Schritt).
- Grenzen: es zählt die ganze Seitenbreite unterhalb der Tabelle; ragt Inhalt dadurch über das Seitenende, erscheint ein Hinweis (nichts geht verloren, liegt aber außerhalb).

## 23. Freie Stelle beim Einfügen

- Neue Tabellen und Vorlagen werden nicht mehr über vorhandenen Inhalt gesetzt: Der Editor sucht ab der gewünschten Stelle den nächsten freien Streifen auf der Seite (zuerst nach unten, dann nach oben). Gibt es keinen, bleibt es bei der gewünschten Stelle.
- Grund: Beim Lasso um eine Tabelle würde sonst der Text darunter mit ausgewählt und am Lassorand zerschnitten.
- Grenze: Prüfung nur nach Höhe (ganze Seitenbreite), nicht nach Fläche.

## 24. Tabelle vergrößern/verkleinern schiebt Inhalt mit

- Lasso → Regler → Verkleinern/Vergrößern: Enthält die Auswahl Tabellenlinien, wird der Inhalt unterhalb um die Höhenänderung nach unten bzw. oben mitgeschoben (eigener Rückgängig-Schritt).
- Skaliert wird um die linke obere Ecke der Auswahl. Inhalt neben der Tabelle (gleiche Höhe) bleibt stehen, was darunter liegt wandert über die ganze Seitenbreite.

## 25. Textbänder mit eigenen Texten

- Klebeband-Muster 11–15 sind „Textband 1–5": farbiges Band (blau, schwarz, dunkelrot, grün, violett) mit weißer, wiederholter Schrift.
- Die Texte werden in den Einstellungen („Texte für Textbänder") eingegeben und liegen nur lokal in den App-Einstellungen, nicht im Code und nicht im Repository. Leere Textbänder erscheinen im Stift-Menü nicht.
- Die Bandfarbe jedes Textbands wählst du im selben Dialog aus 12 Farben (nur lokal gespeichert).
- Der Text steht nicht im Strich: Ändert man ihn später, ändern sich alle bereits gezeichneten Bänder dieser Nummer. Alte Bänder mit festem Namen (frühere Muster 11/12) zeigen jetzt den Text von Textband 1 bzw. 2.

## 26. Fehlersuche Vorlagen (Doppellinien, verfälschtes Titelbild)

- Vorlagen-Linien nutzen jetzt immer einen festen Kugelschreiber-Strich, nicht mehr den aktuell gewählten Stift (Spezialstifte konnten Linien doppeln).
- Handschrift-Bilder (Vorlagen-Beschriftung, Mathe-Ergebnis) werden nach dem Rendern geprüft: Enthalten sie fremde Farben (Grafikspeicher-Reste), wird bis zu 4-mal neu gerendert. Test: `test/handwriting_pixels_test.dart`.
- Gemeinsamer Renderer `lib/data/images/safe_render.dart` (`renderInkPng`): wird von Handschrift-Bildern **und Text-Stempeln** genutzt, gibt Zeichnung und Bild immer frei und rendert bei fremden Farben neu.
- Beides ist eine Vermutung, die Ursache wurde nicht auf dem Gerät nachgestellt. Offen: Tritt der Fehler erst beim Anzeigen auf (Bytes sauber), hilft die Prüfung nicht.

## 27. Eigene Vorlagen

- Lasso-Auswahl → Lesezeichen-Symbol **„Als Vorlage speichern"** → Name vergeben (gleicher Name: Rückfrage zum Ersetzen). Gespeichert werden Striche (auch Tabellen, Linien, Formen) und PNG-Bilder (auch Handschrift-Beschriftungen) der Auswahl.
- Einfügen: ⋮ → **Vorlage einfügen** → Abschnitt „Eigene Vorlagen". Sie landet horizontal zentriert an der sichtbaren, freien Stelle der Seite (wie Abschnitt 23), ein Rückgängig-Schritt. Löschen über das Papierkorb-Symbol in der Liste (löscht auch auf den anderen Geräten).
- **Format:** Eine Vorlage ist eine normale Feder-Notiz (`.sbn2`) mit einer Seite im versteckten Ordner `/_Vorlagen` (`lib/data/templates/custom_templates.dart`). Daher gelten lokale Verschlüsselung und der Nextcloud-Abgleich (Ordner `Feder/_Vorlagen`) automatisch, ein Gerät sieht die Vorlagen der anderen nach dem nächsten Abgleich.
- Der Ordner `_Vorlagen` ist in Dateilisten, Verschieben-Dialog und Zuletzt-Liste ausgeblendet. „Alles neu synchronisieren" nimmt ihn mit.
- Erste Fassung (JSON-Datei, nur lokal) hat nicht funktioniert: Striche enthalten BSON-Binärdaten, die `jsonEncode` nicht schreiben kann.
- Grenzen: gedrehte Bilder verlieren die Drehung; SVG-/PDF-Bilder und nicht lesbare Bilder werden übersprungen (Hinweis). Text-Felder (Quill) gehören nicht zur Lasso-Auswahl.

## 28. Seitenübersicht als Vollbild-Raster

- Raster-Symbol in der Notiz-Leiste öffnet jetzt einen Vollbild-Bildschirm (`lib/components/toolbar/page_overview.dart`) statt des schmalen Dialogs.
- Miniaturen in 2–6 Spalten je nach Breite, Seitenzahl unter jeder Miniatur, aktuelle Seite farbig umrandet.
- Tippen springt zur Seite und schließt die Übersicht. Lang drücken und auf eine andere Miniatur ziehen sortiert um. Das Umsortieren ist ein Rückgängig-Schritt im Editor (`HistoricPageReorder`).
- „Auswählen": mehrere Seiten markieren, dann Kopieren/Verschieben in ein anderes Notizbuch, Duplizieren oder Löschen (Löschen mit Rückfrage, per Rückgängig im Editor wiederholbar). „+" fügt am Ende eine Seite ein.
- Der alte Dialog (`EditorPageManager`) bleibt im Code, wird aber nicht mehr geöffnet.
- Offen: Ob Fotos in Miniaturen von nicht sichtbaren Seiten sofort erscheinen, ist ungeprüft (Unsicher).

## 29. Handschrift-Suche (Branch `feature/handschrift-suche`)

- Lupe in der Startseiten-Leiste → Suchseite. Gesucht wird in Handschrift **und** getipptem Text aller Notizen. Treffer zeigen Notiz, Seite und die erkannte Zeile; Tippen öffnet die Notiz direkt auf der Seite (`/edit?path=…&page=N`).
- **Index:** Pro Notiz werden die Seiten gelesen. Striche werden anhand ihrer Lage zu Zeilen gebündelt (`LineGrouper`; Linien, Tabellen, Formen und große Zeichnungen werden übersprungen), jede Zeile wird mit der vorhandenen Handschrift-Erkennung (ML Kit, auf dem Gerät) gelesen. Gespeichert werden bis zu 3 Kandidaten je Zeile. Getippter Text kommt unverändert in den Index.
- **Aktualisierung:** Beim Öffnen der Suche werden nur neue oder geänderte Notizen (Änderungszeit) neu gelesen, gelöschte entfernt. Menü: „Index aktualisieren", „komplett neu aufbauen". Der erste Lauf kann bei vielen Notizen dauern; die Suche funktioniert währenddessen mit dem bisherigen Stand.
- **Unscharfe Suche** (`SearchText`): Umlaute/Akzente vereinfacht, Teilwörter und Wortanfänge, bei längeren Wörtern 1–2 Zeichen Abweichung (4 Zeichen und kürzer exakt). Alle Suchwörter müssen auf der Seite vorkommen.
- **Datenschutz:** Der Index liegt nur lokal im App-Ordner (`feder_suche/index.bin`), wird bei aktiver lokaler Verschlüsselung verschlüsselt, **nicht** mit Nextcloud abgeglichen und nicht im Repo. Jedes Gerät baut seinen eigenen Index. Der Ordner `_Vorlagen` wird nicht indexiert.
- **Grenzen (Vermutung/Unsicher):** Erkennungsqualität hängt an der Schrift; Fotos, PDF-Text und Handschrift-Beschriftungen als Bild (Vorlagen) werden nicht gelesen; erste Erkennung braucht einmalig Internet für das Sprachmodell.

### 29a. Hintergrund-Indexierung

- Nach dem Speichern einer Notiz wird nach 30 s Ruhe nur diese Notiz neu gelesen. Beim Start der App (nach 45 s) und beim Zurückkehren (nach 90 s) werden neue oder geänderte Notizen leise nachgezogen (eine Notiz nach der anderen, kurze Pausen).
- Alle Indexläufe (Suchseite, Speichern, Hintergrund) laufen nacheinander, nie gleichzeitig.
- Abschaltbar in den Einstellungen („Suchindex im Hintergrund pflegen"). Ohne Handschrift-Erkennung (nicht Android) bleibt es aus.
- Schnellnotiz wird nicht im Hintergrund indexiert.

## 30. Dateiformat .fba (Branch `feature/fba-format`)
- Export (Teilen, Export-Leiste, Startseite) erzeugt jetzt `.fba` statt `.sba`. Inhalt und Aufbau sind unverändert (Zip mit `main.sbn2` und Anhängen).
- Import liest `.fba`, `.sba`, `.sbn`, `.sbn2` (alte Saber-Dateien bleiben importierbar, nur als Kopie).
- Android-Doppeltipp („Öffnen mit“) ist nur noch für `.fba` auf Feder eingetragen, damit Saber seine eigenen Dateien behält, wenn beide Apps installiert sind. Teilen-an-Feder (SEND) akzeptiert weiterhin alle Typen.

## 31. Mehrere Textfelder, Textformatierung, Inhaltsverzeichnis (Branch `feature/textfelder-verzeichnis`)
- **Textfelder:** In der Textfunktion (Symbol „T“) ein Rechteck mit dem Stift aufziehen (mit eingeschaltetem Fingerzeichnen auch mit dem Finger); dort entsteht ein Textfeld, beliebig viele pro Seite. Zusätzlich gibt es links in der Leiste „Textfeld hinzufügen“. Der alte Seitentext oben links ist nur noch bei Notizen aktiv, die schon Text darauf haben. Das Feld lässt sich über den Griff oben links verschieben, über den Griff unten rechts in der Größe ändern und über das Kreuz oben rechts löschen. Alles ist rückgängig machbar. Der bisherige Seitentext bleibt unverändert erhalten (alte Notizen laden wie vorher).
- Speicherformat: pro Seite optionaler Schlüssel `tb` (Liste der Felder mit Position, Größe, Text). Alte Feder-/Saber-Versionen ignorieren ihn (Text der Felder ginge dort nicht verloren, würde aber nicht angezeigt).
- **Formatierung:** Schriftart, Größe, Farbe, Hintergrundfarbe, Überschriften, Aufzählung/Nummerierung, Ausrichtung inkl. Blocksatz, Durchstreichen, Format löschen, Suchen in der Textleiste.
- **Inhaltsverzeichnis:** Symbol „Lesezeichen“ neben der Seitenübersicht. Zeigt alle Seiten mit Lesezeichen (Name, Seitenzahl), Tippen springt zur Seite; unten Lesezeichen für die aktuelle Seite setzen oder umbenennen. Speicherformat: pro Seite `bm`. Lesezeichen und Text in Textfeldern sind auch in der Suche auffindbar.
- Nicht enthalten: Tabellen im Text, Rechtschreibprüfung, Word-Export, PDF-Export einzelner Seiten (folgen).
- **Haken im Werkzeugmenü:** „Farbleiste“, „Export“ und „Fingerzeichnen“ aktualisierten ihren Haken nicht sofort; behoben.
- **Textfarbe:** Die Farbleiste war im Textmodus ausgegraut (sie kannte keine Textfarbe); jetzt aktiv, der Haken zeigt die Farbe des markierten Textes. Die Eckgriffe der Textfelder sind größer.
- **Hintergrund:** Jedes Textfeld hat unten links einen Knopf (Farbeimer), der zwischen Seitenhintergrund und weißem Hintergrund umschaltet (rückgängig machbar, wird gespeichert, auch im PDF).
- **Nachbesserung (Runde 2):** Schriftgrößen funktionierten nicht, weil die Stufen Klein/Groß/Riesig in der App alle auf dieselbe Größe gesetzt waren. Jetzt echte Größen und eine Zahlenliste (14–96). Schriftarten: Handschrift, Dekko, Lesbar, Schreibmaschine, Serif, Sans. Die Textfarbe kommt aus der normalen Farbleiste (im Textmodus färbt sie den markierten Text); die eigene Farbwahl der Textleiste ist entfernt.
- **PDF aus der Seitenübersicht:** „Auswählen“, Seiten markieren, „Als PDF“. Das PDF enthält nur die markierten Seiten in ihrer Reihenfolge. Die Seitenübersicht hat auch das Inhaltsverzeichnis (Symbol oben) und zeigt Lesezeichen-Namen unter den Seiten.
- **Suche in einer Notiz oder einem Ordner:** Lupe im Editor sucht nur in dieser Notiz, Lupe in der Dateiliste nur im aktuellen Ordner. In der Suche lässt sich „Nur in …“ ein- und ausschalten.

## 32. Handschrift in Text umwandeln (Branch `feature/handschrift-zu-text`)
- Lasso um die Handschrift ziehen, in der Auswahlleiste „In Text“. Die Erkennung läuft auf dem Gerät, Zeile für Zeile (gleiche Technik wie bei der Suche). Ein Fenster zeigt den erkannten Text zum Korrigieren; optional „Handschrift danach löschen“.
- Ergebnis ist ein normales Textfeld an der Stelle der Handschrift (verschiebbar, formatierbar). Rückgängig: erst das Textfeld, dann (falls gelöscht) die Handschrift.
- Voraussetzung: einmalig Internet für das Sprachmodell; die Qualität hängt von der Handschrift ab.

## 33. Notizen verlinken, zwei Notizen nebeneinander, Rechtschreibung (Branch `feature/verlinken-fenster`)
- **Verknüpfung:** In der Textfunktion links in der Leiste „Verknüpfung zu einer Notiz“. Notiz wählen, Zielseite eingeben; es entsteht ein Textfeld mit hellem Hintergrund. Außerhalb der Textfunktion öffnet ein Tipp darauf die Ziel-Notiz an der Seite. Speicher: pro Textfeld `lp` (Pfad) und `lg` (Seite). Gelöschte Zielnotiz → Hinweis. Wird die Ziel-Notiz später verschoben oder umbenannt, bricht der Link (Pfad ist fest).
- **Zwei Notizen nebeneinander:** Symbol „geteilter Bildschirm“ in der Editor-Leiste. Beide Seiten sind volle Editoren; Trenner in der Mitte ist verschiebbar; „Andere Notiz“ pro Seite. Beide Notizen müssen verschieden sein. Innerhalb von Feder, nicht über Android-Mehrfenster.
- **Rechtschreibung:** Nicht umgesetzt. Die verwendete Editor-Bibliothek bietet keine Anbindung an die Android-Rechtschreibprüfung (Compiler-Test: Parameter existiert nicht). Offen: eigene Prüfung mit Wörterbuch.
- Handschrift → Text: Text jetzt in Zeilenhöhe-Größe.

## 34. Schreibfeld-Höhe, Korrekturwörterbuch, Lasso-Link, Zwei-Notizen-X

- Schreibfeld: Das Symbol links in der Leiste des Feldes (Pfeile hoch/runter) ziehen = Eingabefläche höher oder niedriger. Der Wert bleibt gespeichert (`easyWritingHeight`); der blaue Rahmen auf dem Blatt passt sich an.
- Zwei Notizen: Jede Seite hat ein X. Schließt man eine Seite, bleibt die andere Notiz allein im Vollbild.
- Korrekturwörterbuch (`correction_dictionary.dart`): Beim Bestätigen von „Handschrift in Text" werden geänderte Wörter (erkannt → richtig) gemerkt, sofern der Text gleich viele Wörter hat. Beim nächsten Umwandeln und bei der Indexierung für die Suche wird das Wörterbuch angewandt. Die Einträge liegen nur lokal in den Einstellungen, nicht im Code.
- Lasso-Link: Auswahl → „Link" → Ziel-Notiz und Seite wählen. Über der Auswahl liegt ein leicht getönter Link-Bereich (technisch ein Verknüpfungs-Textfeld ohne Text); Antippen öffnet das Ziel.

## 35. Textfeld → Nextcloud

Im Textmodus gibt es in der Leiste neben „Textfeld hinzufügen" ein Wolken-Symbol: markierter Text (sonst der ganze Inhalt des zuletzt benutzten Textfelds) kann als Aufgabe, Termin oder Kontakt an Nextcloud gesendet werden. Das Lasso wählt weiterhin nur Handschrift, keine Textfelder.

## 36. Zwei Seiten nebeneinander

- Senkrechtes Scrollen, Querformat: Wird weit genug ausgezoomt, stehen zwei Seiten pro Zeile nebeneinander; Einzoomen schaltet zurück auf eine Seite. Die Umschaltung hat eine Hysterese (Eintritt früher als Rückkehr), die Ansicht bleibt dabei auf der gleichen Stelle. Sprünge zu einer Seite (Seitenübersicht, neue Seite) schalten auf eine Seite pro Zeile zurück.
- Buch-Blättern, Querformat: Doppelblatt wie ein echtes Buch (Seite 1 allein rechts, dann 2/3, 4/5 …; letzte Seite allein links). Jede Seite passt komplett ins Bild. Blättern geht um ein Blatt; statt des Blätter-Effekts gleitet das Blatt seitlich.
- Im Hochformat bleibt alles wie bisher (eine Seite).

### Nachbesserung Doppelblatt
- Tippen auf die äußeren ~35 % der rechten/linken Buchseite blättert; die rechte Seite rollt über den Falz und blendet am Falz aus (rückwärts umgekehrt). Wischen blättert ebenso.
- Lineal und Winkelmesser lassen sich über den Falz auf die Nachbarseite ziehen und von dort auch wieder greifen.

### Nachbesserung Doppelblatt, Runde 2
- Echtes Buch-Umblättern (`book_flip_painter.dart`): Das Blatt klappt um den Falz. Erst die alte rechte Seite, nach der Hälfte die Rückseite (= neue linke Seite), die links liegen bleibt; darunter kommt die neue rechte Seite zum Vorschein. Rückwärts läuft es umgekehrt. Sind die benötigten Seiten noch nicht gerendert, wird seitlich gewechselt statt zu blättern.
- Tempo: Im Doppelblatt wird nur das sichtbare Blatt gerendert; die Nachbarblätter folgen erst nach kurzer Ruhe (450 ms) im Hintergrund. Die Bilder für den Blättereffekt entstehen mit geringerer Auflösung (max. 1,5-fach).
- Beim Öffnen und beim Drehen wird die Ansicht mit den echten Maßen der Fläche auf das Blatt gesetzt (vorher: Bildschirmbreite, dadurch eine Lücke zwischen den Seiten).
- Textfelder lassen sich über den Seitenrand auf die Nachbarseite ziehen (Doppelblatt und Zwei-Seiten-Ansicht), mit Rückgängig (`HistoricTextBoxMove`).
- Lineal/Winkelmesser: Das Ausschalten wirkt auf die Seite, auf der das Hilfsmittel liegt (vorher: wurde es auf der linken Seite neu angelegt).

### Nachbesserung Doppelblatt, Runde 3
- Blätter-Effekt: Das Blatt biegt sich jetzt beim Umklappen (freie Kante eilt dem Falz voraus), mit Perspektive, Schattierung nach Neigung und Schatten auf der darunterliegenden Seite. Vorher klappte es starr wie ein Brett.
- Fehler beim schnellen Blättern behoben: Tipps während der Bildaufnahme starteten ein zweites Umblättern gleichzeitig; ein Antippen mitten im Umblättern ließ das Doppelblatt auf dem alten Blatt stehen. Jetzt gibt es eine Sperre, und ein Abbruch schließt das Umblättern sofort ab.
- Einstellungen → „Leistungsanzeige": zeigt die Flutter-Messbalken (UI und Raster), um Ruckeln zu analysieren.

### Nachbesserung Runde 4 (Blättern/Rendern)
- Blätteranimation startet immer bei 0 (kein Rest-Wert der letzten Animation).
- Tipp-Blättern merkt sich die Zielseite des letzten Blätterns, solange die Ansicht unverändert ist (gegen Rückwärts-Sprünge).
- PDF-Seiten werden mit höchstens 170 dpi gerendert (vorher 300 dpi).
- Schnelles Tippen während einer Blätteranimation wird vorgemerkt (höchstens 3) statt verschluckt.
- Tipp-Blättern: Der Einrast-Timer der Tipp-Geste läuft nicht mehr gegen ein laufendes oder vorbereitetes Blättern (Ursache für Hin-und-her-Springen, Vermutung).
- Blätter-Protokoll: Tippen, Blättern und Einrasten schreiben Zeilen („Blaettern | …“) ins Protokoll (Einstellungen → Protokoll anzeigen), um Fehler beim Tippen mit echten Daten zu finden.

## 37. Geodreieck, Zirkel und Hilfsmittel-Menü
- Ein Werkzeugleisten-Symbol „Zeichenhilfen" öffnet ein Menü: Lineal, Winkelmesser (Halbkreis/Vollkreis), Geodreieck, Zirkel. Mehrere können gleichzeitig sichtbar sein.
- Geodreieck: gleichschenklig-rechtwinklig (Hypotenuse 16 cm), cm-Skala an allen Kanten, Griff in der Mitte zum Drehen; Stifte rasten an allen drei Kanten ein.
- Zirkel: Nadelspitze verschieben, Griff am Kreisrand stellt Radius (1–12 cm) und Richtung ein; der Stift rastet auf dem Kreis ein.
- Maße gehen von 21 cm Seitenbreite aus (wie beim Lineal).
- **Ursache Rückwärts-Sprung (Protokoll vom Test, Build 165, Fakt aus den Zeilen):** Nach einem Tipp-Blättern stand die Ansicht 155 px neben dem Blatt (Gleit-Animation mittendrin gestoppt); der Einrast-Timer las das als „mehr als 1/7 gezogen" und blätterte von selbst zurück oder vor. Behebung: ein angehaltenes Gleiten wird sofort ans Ziel gesetzt, und nach einem Tipp-Blättern rastet die Ansicht nur noch auf der Zielseite ein, bis ein Finger aufgesetzt wird (`_settlePage`).
- Einstellungen → „Blätter-Protokoll als Datei teilen“ speichert nur die Blätter-Zeilen als Textdatei (Teilen-Dialog).
- Nachbarblätter werden nach 200 ms Ruhe vorgerendert (vorher 450 ms), damit beim schnellen Tippen weniger oft auf das seitliche Gleiten ohne Blättereffekt ausgewichen wird (Vermutung, Protokoll zeigte Gleiten bei großen PDF-Seiten).

## 38. Ordner verschieben und Notizbuch-Auswahl (Teilen-Ansicht)

- **Ordner in andere Ordner/Notizbücher verschieben:** In der aufgeklappten Ordnerkarte gibt es jetzt die Schaltfläche „Verschieben …". Sie öffnet die Ordnerauswahl (`pickFolder`, `/` = Hauptregal) und ruft `FileManager.moveDirectory` auf. Verboten sind: in sich selbst oder einen Unterordner verschieben, und ein Ziel mit gleichem Namen (dann wird ein eindeutiger Name vergeben).
- **Notizbuch-Auswahl für die zweite Hälfte der geteilten Ansicht** (`pick_notebook_dialog.dart`): Titel groß, Ordner klein und grau darunter; „Zuletzt geöffnet" steht oben; Ordner-Schnellfilter als Chips; Vorschaubild (dieselbe `.p`-Datei wie auf der Startseite, ggf. entschlüsselt), ersatzweise ein Buch-Symbol.

## 39. Feste Regale, Konfliktkopie, PDF-Laden

- **Feste Regale „Dienst" und „Privat":** stehen immer neben Schnellnotiz und Hauptregal in der Leiste. Das Regal wird beim ersten Antippen angelegt. Umbenennen/Löschen per Langdruck ist für sie gesperrt.
- **Konfliktkopie (Nextcloud):** Pro Notiz wird der Zeitstempel der zuletzt abgeglichenen Version gespeichert (`KnownMtimes`, Einstellung `fileSyncKnownMtimes`). Haben beide Seiten (lokal und Server) die Notiz seit dem letzten Abgleich verändert, wird die unterlegene Version als eigene Notiz „… (Konflikt JJJJ-MM-TT HH.mm)" gesichert und synchronisiert, statt stillschweigend überschrieben zu werden. Das gilt für das Herunterladen (lokale Änderungen werden gesichert) und das Hochladen (Server-Stand wird gesichert). Grenze: Notizen ohne gemerkten Stand (erster Abgleich nach dem Update) werden nicht geprüft; es wird nichts zusammengeführt.
- **PDF-Laden:** Beim Öffnen jeder PDF-Seite wurde die komplette Datei neu gelesen und ggf. entschlüsselt, auch wenn das Dokument schon im Cache lag. Jetzt wird die Datei nur noch bei einem Cache-Fehlgriff gelesen (`PdfDocumentCache.load(readBytes: …)`).

## 40. Tagebuch (Rubrik)

- **Neuer Reiter „Tagebuch"** in der Navigation. Monatskalender (Tage mit Eintrag sind markiert, heute ist umrandet), Monatswechsel per Pfeile oder Tipp auf den Monatsnamen, Liste der Einträge des Monats mit Vorschaubild, Knopf „Heute schreiben".
- **Ablage:** pro Kalendertag ein normales handschriftliches Notizbuch unter `/Tagebuch/JJJJ/MM/JJJJ-MM-TT`. Mehrere Einträge am Tag = weitere Seiten desselben Notizbuchs. Fotos, Stifte, Zeichenhilfen usw. wie in jedem Notizbuch. Verschlüsselung und Nextcloud-Sync wie bei allen Notizen.
- **Getrennt von den Notizen:** Der Ordner „Tagebuch" erscheint nicht in der Regalleiste und nicht in der Notizbuch-Auswahl der geteilten Ansicht.
- **Ort:** Beim ersten Schreiben **am selben Tag** werden die Koordinaten über den Android-Standortdienst (`LocationManager`, keine Google-Dienste, keine Online-Abfrage) in `….ort` neben dem Notizbuch gespeichert. Die Datei ist lokal verschlüsselt und wird synchronisiert. Nachgetragene Tage bekommen bewusst keinen Ort. Anzeige: Koordinaten und ein Knopf, der die Karten-App öffnet. Ein Ortsname (Adresse) wird nicht ermittelt, dafür wäre ein Online-Dienst nötig.
- **Nicht enthalten:** Wetter, Video, Tags, Statistiken, Volltextsuche der Handschrift.

## 41. Tagebuch: Nachbesserungen, Karte, Fotoreihe, Sicherung

- **Fehler „Eintrag verschwindet" (Fakt, Ursache):** Der Titel oben links ist der Dateiname. Wurde er geändert, hieß die Datei nicht mehr nach einem Datum und der Kalender fand sie nicht mehr. Jetzt: Bei Tagebucheinträgen ist der Titel gesperrt, solange er ein Datum ist. Einträge ohne Datum im Namen (z. B. frühere Umbenennungen) stehen unten in der Tagebuch-Ansicht; dort lässt sich der Titel auf `TT.MM.JJJJ` oder `JJJJ-MM-TT` setzen, dann wird der Eintrag an den richtigen Tag verschoben (samt Ort).
- **Karte:** Knopf „Karte" in der Tagebuch-Ansicht. Zeigt alle gespeicherten Orte als Markierungen (Paket `flutter_map`), Antippen öffnet den Eintrag. Kartenkacheln kommen von openstreetmap.org (kostenlos, Fakt: dabei sieht der Server den Kartenausschnitt und die IP-Adresse, aber keine Tagebuchinhalte). Ohne Internet bleibt die Karte leer.
- **Fotoreihe:** In Tagebuchnotizen werden eingefügte Fotos in einer Reihe am unteren Seitenrand platziert (5 pro Reihe, weitere Reihen darüber; Größe passt sich an). Sie lassen sich danach wie sonst verschieben.
- **Sicherung:** Einstellungen → „Sicherung erstellen und weitergeben". Packt alle Dateien in eine ZIP (lokal verschlüsselte Notizen bleiben verschlüsselt), legt sie außerhalb des Sync-Ordners ab (die letzten 3 bleiben) und öffnet das Teilen-Menü (Cloud, USB, andere App). Wiederherstellen ist noch nicht in der App.

## 42. Rücksicherung, Tagebuch verwalten, Fotoleiste

- **Sicherung einspielen** (Einstellungen): ZIP wählen, dann „Nur Fehlendes" (vorhandene Dateien bleiben) oder „Alles ersetzen" (überschreibt gleichnamige Dateien; vorher entsteht automatisch eine Sicherung des jetzigen Stands). Dateien werden unverändert (also ggf. weiter lokal verschlüsselt) zurückgeschrieben, aus der Löschliste des Syncs genommen und neu hochgeladen. Pfade mit `..` oder absoluten Anteilen werden abgelehnt. Grenze: Die Sicherung ist nur mit demselben Hauptschlüssel (Passwort) lesbar.
- **Tagebuch verwalten:** Pro Eintrag Menü (Punkte rechts oder Langdruck): Beschriftung ändern, auf anderes Datum verschieben, löschen (mit Rückfrage, samt Bildern und Ort). Der Titel im Editor akzeptiert `TT.MM.JJJJ Text` oder `JJJJ-MM-TT Text`; das Datum bestimmt den Tag, der Text ist die Beschriftung. Mehrere Einträge pro Tag sind damit möglich; ein Tipp auf einen Tag mit mehreren Einträgen zeigt eine Auswahl.
- **Fotoleiste:** Fotos in Tagebuchnotizen gehören zur Leiste am unteren Seitenrand (Markierung `sr` in der Notiz). Sie werden in Reihen zu 5 angeordnet, darüber steht „Fotos" mit einer Linie. Wird ein Leistenfoto gelöscht, rücken die übrigen nach. Verschieben von Hand ist weiter möglich, bis zum nächsten Löschen.

## 43. Textverarbeitung (Dokumente)

- Eigene Rubrik „Dokumente“; Ablage unter `/Dokumente/…` als `.fdoc` (JSON: Ränder + Quill-Delta). Liegt im Dokumentenverzeichnis, daher lokal verschlüsselt (LocalCrypto), synchronisiert und in der Sicherung enthalten (wie das Tagebuch).
- Freies A4-Blatt, Ränder in cm einstellbar (Standard 2,5/2,0/2,5/2,0), Blocksatz, fett/kursiv/unterstrichen, Listen, Einzug, Überschriften, Schriften Arial/Times New Roman/Courier New/Calibri (metrikgleiche Liberation-/Carlito-Schriften eingebettet).
- Export: Word (.docx, eigener Minimal-Writer) und PDF/Druck.
- Rechtschreibprüfung: im Quill-Editor nicht verfügbar (Option fehlt). Offen.
- Testdokument mit ca. 100 Seiten über das Menü der Dokumentenliste.

### Offene Wünsche (Notiz)

## Textverarbeitung: Kopf-/Fußzeile, Bilder, Vorlagen, Lizenzen

- Kopf- und Fußzeile sind Rich-Text (Schrift, Farbe, Bilder, Seitenzahl-Felder), optional „Erste Seite anders“.
- Bilder im Text: inline oder frei positioniert, drehbar; Auswahl mit Anfasserpunkten (Ecken = Größe, oben = Drehen). Text-Umfluss ist noch nicht umgesetzt.
- Bilder werden beim Einfügen verkleinert (max. 1600 px); PNG mit Transparenz bleibt PNG.
- Im Editor markiert eine dünne hellgraue Linie den Bereich von Kopf- und Fußzeile (nicht im Export/Druck).
- Vorlagen: Ordner „Vorlagen“ im Dokumentenbereich, eigene Verwaltung über das Vorlagen-Symbol. Werden wie alle Dokumente verschlüsselt, synchronisiert und gesichert. `{Datum}` wird beim Anlegen ersetzt.
- Export (PDF/Word) ist bewusst unverschlüsselt; vorher erscheint ein Hinweisdialog.
- Lizenzen: gebündelte Schriften (Liberation, Carlito: OFL 1.1) und Wörterbuch (de_DE_frami: GPL 2 oder 3) stehen in `lib/data/credits.dart`, in der Startgrafik, in den Einstellungen und auf der Lizenzseite.
- Sperrbildschirm: Fallback bei nicht erkanntem Fingerabdruck ist die Geräte-PIN/das Muster/Passwort (System-Dialog).

## 44. Textverarbeitung: Stand 29.11.2026 (Branch `feature/textverarbeitung`, noch nicht in `feder`)

- **Textumfluss um Bilder** (Modi: im Text, Text läuft herum, oben/unten, vor dem Text). Eigene Seitenaufteilung (`DocLayout`), gedrehte Bilder mit echtem Umriss, Bilder wirken auch auf Folgeseiten. Bilder werden an den Absatz unter ihrer Oberkante „verankert“ (Umfluss wirkt nur auf Absätze nach dem Anker).
- **Kopf-/Fußzeile** laufen auf derselben Seitenaufteilung wie der Text (Umfluss, Ausrichtung, Zeilenabstand, Bilder, Hintergrund entfernen). Felder: `{Seite}`, `{Seiten}`, `{Tagesdatum}` (Groß-/Kleinschreibung egal). Word: echte PAGE/NUMPAGES/DATE-Felder.
- **Vorlagen:** `{Datum}` und `{Tagesdatum}` im Text werden beim Anlegen durch das heutige Datum ersetzt (fest). In Kopf-/Fußzeilen bleibt `{Tagesdatum}` ein lebendes Feld.
- **Ausrichtung** (links, zentriert, rechts, Blocksatz) und **Zeilenabstand** im Text und in Kopf-/Fußzeile; Export PDF und Word.
- **Tabellen**, zwei Arten (beim Einfügen wählbar):
  - *Frei verschiebbares Objekt* (Standard): wie ein Bild (Ziehen, Textumfluss, Breite), Zeilen liegen im Objekt (`DocImage.rows`). Bricht nicht über Seiten um. Word: schwebende Tabelle (`w:tblpPr`).
  - *Im Text:* jede Zeile ist ein eigener Absatz mit einem Einbettungszeichen (`frow`); eine Zeile ist die Einheit für den Seitenumbruch, lange Tabellen laufen über Seiten. Word: normale Tabelle, Kopfzeile wiederholt sich.
  - Zellen enthalten Rich-Text und werden direkt auf der Seite bearbeitet (Eingabefeld über der Zelle, Formatleiste oben schaltet um, Tab/Umschalt+Tab springt). Spaltenbreite und Zeilenhöhe per Ziehen (blaue Griffe an den Rändern der aktiven Zelle). Menü: Zeile/Spalte einfügen und löschen, Kopfzeile, Tabelle löschen.
  - Grenzen: keine Bilder/Listen in Zellen, keine verbundenen Zellen, Zellinhalt nicht im Dokument-Rückgängig, Objekt-Tabelle ohne Seitenumbruch.
- **Tests:** `test/doc_model_test.dart`, `doc_editor_test.dart`, `doc_perf_test.dart`, `doc_table_test.dart` (in der CI).
- Offen: Word-Import (.docx), Briefvorlagen, Rechtschreibung mit Wellenlinien und Benutzerwörterbuch, PDFs `Feder-Release-Uebersicht` und `Feder-Programmierbeschreibung` aktualisieren.

## 45. Tabellenkalkulation (Branch `feature/textverarbeitung`)

Eigener Menüpunkt „Tabellen“ (Menüleiste unten schmaler, damit fünf Punkte passen). Ablage unter `/Tabellen/…/Name.ftab` (JSON), lokal verschlüsselt (`LocalCrypto`), synchronisiert und in der Sicherung wie Dokumente.

**Rechnen**
- Mehrere Blätter (Reiter unten): neu, umbenennen (Formeln werden angepasst), verschieben, löschen. Blattbezüge `Tabelle2!A1` und `'Mein Blatt'!A1:B5`.
- Formeln in Echtzeit, deutsche Syntax wie in Planmaker/Excel (`;` trennt, `,` ist immer das Dezimalzeichen); englische Funktionsnamen werden auch verstanden. Relative/absolute Bezüge (`$A$1`), Bereiche, Zirkelbezüge ergeben `#ZIRKEL!`.
- Rund 130 Funktionen: Mathematik/Statistik (SUMME, MITTELWERT, MEDIAN, STABW, QUANTIL, SUMMENPRODUKT, TEILERGEBNIS …), Bedingungen (WENN, WENNFEHLER, UND/ODER, SUMMEWENN(S), ZÄHLENWENN(S), MITTELWERTWENNS), Suchen (SVERWEIS, WVERWEIS, XVERWEIS, VERGLEICH, INDEX), Text, Datum/Zeit (KALENDERWOCHE, NETTOARBEITSTAGE, DATEDIF …), Finanzen (RMZ, BW, ZW, ZZR, ZINS, ZINSZ, KAPZ, NBW). Die Funktionsliste im Editor zeigt alle mit Kurzhilfe.
- Eingabeerkennung: `12 €`, `12 $`, `15%`, `29.11.2026`, `100, 50` setzen das passende Format selbst. Ein führendes `'` erzwingt Text.

**Formatieren**
- Ausrichtung, Hintergrund-/Schriftfarbe, fett, kursiv, unterstrichen (einfach/doppelt), durchgestrichen, Schriftart (Liberation Sans/Serif/Mono), Schriftgröße, Zeilenumbruch in der Zelle (auch per Zeilenschaltung in der Formelleiste), Spaltenbreite/Zeilenhöhe (auch „optimal“, per Fingerzug an der Kopfkante).
- Zahlenformate: Standard, Ganzzahl, Zahl mit n Nachkommastellen (Tausenderpunkt), Währung, Prozent, Datum. Währungen: EUR, GBP, CHF, DKK, SEK, NOK, ISK, PLN, CZK, HUF, RON, USD.
- Rahmen: Menü in der Format-Leiste (alle Linien, Außenrahmen, dicker Außenrahmen, einzelne Seiten, Farbe, kein Rahmen); dünn/mittel/dick pro Seite.
- Verbundene Zellen: Auswahl markieren → „Zellen verbinden“; nur der Inhalt oben links bleibt (Hinweis, Rückgängig stellt ihn wieder her). Antippen wählt die ganze Verbindung.
- Bedingte Formatierung (Regeln-Symbol in der Format-Leiste): Zellwert (größer, kleiner, gleich, zwischen …), Text (enthält, beginnt, endet), Formel (relativ zur ersten Zelle, z. B. `=$B1="offen"` färbt Zeilen), Farbskalen (2/3 Farben), höchste/niedrigste Werte, über/unter Durchschnitt, doppelte/eindeutige Werte, leer/nicht leer. Format: Hintergrund, Schriftfarbe, fett, kursiv, durchgestrichen. Regeln gelten in der Reihenfolge der Liste, die erste gewinnt je Eigenschaft.
- Diagramme: Daten markieren → Diagramm-Symbol. Säulen, Balken, Linie, Kreis, Streudiagramm (erste Spalte = x-Werte), Netz (ab drei Rubriken), Wasserfall (erste Reihe als Veränderungen, Summe kommt hinzu; Excel zeigt ihn als Säulen); Titel, Legende, Reihen in Spalten oder Zeilen. Antippen wählt ein Diagramm, lang drücken und ziehen verschiebt es, Ecke unten rechts ändert die Größe; Leiste „Ändern/Löschen“. Die Werte folgen den Zellen live.

**Bedienen**
- Zelle antippen = markieren, nochmal antippen = bearbeiten (Formelleiste oben). Beim Schreiben einer Formel setzt Antippen einer Zelle den Bezug ein; Fingerzug oder lang drücken und ziehen markiert einen Bereich. Mit Hardware-Tastatur in einer Formel: Pfeiltasten bewegen den Zeiger (Umschalt = Bereich, Strg = frei bewegen, Enter = als neues Argument einfügen).
- Spalten-/Zeilenkopf antippen markiert Spalte/Zeile, Ecke alles. **Langes Drücken auf einen Kopf** öffnet das Menü: davor/danach einfügen (fragt die Anzahl), löschen, Breite/Höhe, optimale Breite, Seitenumbruch. Zu markieren ist nur die Spalte bzw. Zeile; eine Zeilenauswahl lässt sich nicht als Spalteneinfügung missbrauchen (wurde früher abgelehnt: Datenverlust, behoben). Einfügen, das Inhalt über den Blattrand schöbe, wird verweigert.
- Beim Einfügen/Löschen werden Formelbezüge auf allen Blättern, verbundene Zellen, Diagrammbereiche, Seitenumbrüche und Regeln der bedingten Formatierung angepasst; gelöschte Bezüge ergeben `#BEZUG!`.
- Zwei Finger auf der Tabelle zoomen (50–300 %). Kopieren/Ausschneiden/Einfügen, nach unten/rechts ausfüllen, Σ-Schnellsumme, Rückgängig/Wiederholen. Hardware-Tastatur: Pfeile, Tab, Enter, F2, Entf, Strg+C/X/V/Z/Y/B/I.

**Excel**
- Import (`.xlsx`, Tabellenliste → Menü) liest Werte, Formeln (auch geteilte), Formate, Farben (Theme, Spalten-/Zeilenformate, Verläufe), Rahmen, verbundene Zellen, Schriftarten/-größen, Zeilenumbruch, Spaltenbreiten, Zeilenhöhen und **bedingte Formatierung** (Zellwert, Text, Formel, Farbskala, Top/Bottom, Durchschnitt, Duplikate, Leer). Nach dem Import erscheint eine Zusammenfassung mit Hinweisen: unbekannte Funktionen (zuletzt berechneter Wert), nicht unterstützte Regeln (Datenbalken, Symbolsätze, Datumsregeln), Tabellenformatvorlagen, Diagramme der Datei.
- Export (Editor → Menü, mit Hinweis auf Unverschlüsselung): alles oben Genannte außer Diagrammen. Unbekannt: wie Planmaker die Dateien darstellt.

**Drucken und PDF** (Menü → „Drucken / als PDF …“)
- A4 hoch oder quer; nur markierte Zellen, aktuelles Blatt oder alle Blätter; Maßstab in Prozent, „alles auf eine Seite“ oder „auf Seitenbreite“; Gitternetzlinien optional; manuelle Seitenumbrüche (lang drücken auf Kopf, im Gitter gestrichelt); Kopf-/Fußzeile `links|mitte|rechts` mit `{Seite} {Seiten} {Blatt} {Datum} {Zeit}`. Seitenreihenfolge: erst nach unten, dann nach rechts. Rahmen, Verbindungen, Farben, bedingte Formatierung und Diagramme werden mitgedruckt. Ausgabe: Vorschau/Drucken (Android-Druckdienst) oder PDF teilen. Das PDF ist nicht verschlüsselt (Hinweis im Dialog).
- Option „Zeilen- und Spaltenüberschriften drucken“ (A, B… / 1, 2…) im Druckdialog.
- Nicht enthalten: Wiederholungszeilen, eigene Papiergrößen.

**Auswahl-Griff und Reihen (Tabellen)**
- Unten rechts an der Markierung sitzt ein Punkt. Mit dem Finger darauf ziehen vergrößert die Markierung (am Rand scrollt die Tabelle mit). Ein einfacher Fingerzug auf einer Zelle scrollt weiterhin; Markieren per Langdruck + Ziehen bleibt.
- Menü „Reihe nach unten/rechts fortsetzen“: Markierung aufziehen, die ersten Zellen sind die Vorgabe, der Rest wird gefüllt. Erkannt werden Monate (lang/kurz), Wochentage (lang/kurz), Quartale, Zahlen (konstante Schrittweite, sonst lineare Regression), Daten (Tage oder ganze Monate, Monatsende wird gekürzt), Text mit Zahl („Woche 1“, „Nr. 007“ mit Nullen), Formeln (Bezüge werden verschoben). Alles andere wird zyklisch wiederholt. Sind alle Zellen belegt, dienen die ersten zwei als Vorgabe.

**Fixieren, Sortieren, Filtern (Tabellen)**
- Menü „Fenster fixieren …“: bis vor die aktive Zelle, nur oberste Zeile, nur erste Spalte oder aufheben. Fixierte Zeilen/Spalten bleiben beim Scrollen stehen (dicke Linie als Kante). Gespeichert pro Blatt, in .xlsx als fixierter Bereich.
- Menü „Sortieren …“: Spalte, auf-/absteigend, „Erste Zeile ist Überschrift“. Bereich = Markierung, sonst der zusammenhängende Datenbereich. Zahlen vor Text vor Wahrheitswerten, Leeres bleibt unten; Umlaute werden wie Grundbuchstaben einsortiert. Formelbezüge wandern mit der Zeile (wie in Excel). Verbundene Zellen im Bereich verhindern das Sortieren.
- Menü „Filter ein/aus“: setzt Pfeile in die Überschriftenzeile. Antippen eines Pfeils öffnet Werteliste (Haken = sichtbar) und die Schnellsortierung A→Z / Z→A. Gefilterte Zeilen sind ausgeblendet (PDF druckt sie nicht). Pfeil ist farbig, wenn die Spalte filtert.
- Langdruck auf den Zeilenkopf: „Zeilen ausblenden“ und „Ausgeblendete Zeilen in der Auswahl einblenden“ (Auswahl muss die ausgeblendeten Zeilen umschließen). Ausgeblendete Zeilen sind am Kopf durch eine Linie markiert.
- Excel: Fixierung, ausgeblendete Zeilen und Autofilter (inkl. Werteauswahl beim Export) werden geschrieben; beim Import werden Autofilter-Bereich, Fixierung und ausgeblendete Zeilen übernommen, die Werteauswahl der Filterspalten nicht (die Zeilen bleiben ausgeblendet).
- Nicht enthalten: Mehrfach-Sortierschlüssel, Textfilter („beginnt mit“), Fixierung wandert nicht mit eingefügten Zeilen.

**Benannte Bereiche und Zellschutz (Tabellen)**
- Menü „Benannte Bereiche …“: Markierung unter einem Namen speichern (Buchstaben, Ziffern, `_`, `.`; kein Zellbezug wie A1; Groß-/Kleinschreibung egal). Namen gelten für die ganze Mappe und stehen in Formeln (`=SUMME(Umsatz)`). Antippen in der Liste springt zum Bereich, der Papierkorb löscht. Beim Einfügen/Löschen von Zeilen und Spalten wandert der Bezug mit. Excel: Namen werden als definierte Namen geschrieben/gelesen (nur einfache Zell-/Bereichsbezüge mit Blattname; Namen für Formeln/Konstanten oder nur für ein Blatt werden beim Import übersprungen und gemeldet).
- Menü „Zellen sperren/entsperren“ setzt bei der Markierung das Merkmal „entsperrt“ (Standard: alle Zellen gesperrt). Menü „Blatt schützen“ aktiviert den Schutz: gesperrte Zellen lassen sich dann nicht mehr ändern (Eingabe, Löschen, Einfügen, Ausfüllen, Reihe, Sortieren, Formate, Verbinden, Zeilen/Spalten einfügen oder löschen); entsperrte Zellen bleiben bearbeitbar. Erzwungen wird das im Datenmodell, nicht nur in der Oberfläche. Der Schutz hat kein Kennwort und ist keine Sicherheitsfunktion, sondern Schutz vor Versehen (Datei verschlüsselt Feder unabhängig davon). Undo kann einen Schutz-/Sperrwechsel zurücknehmen. Excel: `sheetProtection` und `locked="0"` werden geschrieben und gelesen; ein Excel-Kennwort wird nicht übernommen.

**Formeln Batch 4 (37)**: QUARTILE, BESTIMMTHEITSMASS, STFEHLERYX, KOVAR, SCHIEFE, KURT, ARCTAN2, SINUSHYP, KOSINUSHYP, TANGENSHYP, ZWEIFAKULTÄT, RÖMISCH, ARABISCH, BASIS, DEZIMAL, BININDEZ, DEZINBIN, DEZINHEX, HEXINDEZ, FEST, UNICODE, UNIZEICHEN, ISOKALENDERWOCHE, TAGE360, BRTEILJAHRE, ZEITWERT, EFFEKTIV, NOMINALZINS, ZW2, NV, ISTFEHL, INDIREKT, BEREICH.VERSCHIEBEN, ADRESSE (nur A1-Stil), VERWEIS (sortierte Vektorform), TEXTVOR, TEXTNACH. Hinweis: BRTEILJAHRE Basis 1 folgt dem bekannten Excel-Verfahren, wurde aber nicht gegen Excel abgeglichen.

**Technik**
- `lib/data/sheet/`: `sheet_formula.dart` (Parser, Funktionen, Bezugsanpassung), `sheet_format.dart` (Zahlenformate, Eingabeerkennung), `sheet_model.dart` (Zellen, Blätter, Verbindungen, Umbrüche, Arbeitsmappe mit Ergebnis-Cache), `sheet_cond.dart` (Regeln, Auswertung), `sheet_chart.dart` (Diagramm-Modell, Datenlesen), `sheet_pdf.dart` (Seitenaufteilung und PDF), `xlsx_io.dart` (Import/Export). `lib/pages/sheet/`: Gitter (`sheet_grid.dart`, eigener `CustomPainter`, nur sichtbare Zellen), Editor, `chart_painter.dart`, Dialoge für Regeln, Diagramme und Druck.
- Rechengenauigkeit: `double`; Anzeige und RUNDEN rechnen wie Excel auf 15 signifikante Stellen.
- Tests: `test/sheet_test.dart` (Rechenkern, Regeln, Diagramme, PDF), `test/xlsx_test.dart`, `test/sheet_editor_test.dart` (Bedienung).

**Grenzen (Stand jetzt)**
- Noch nicht: gesperrte Zellen, benannte Bereiche, fixierte Zeilen/Spalten, Sortieren/Filtern, Tabellen in Dokumenten einbetten, Rechtschreibprüfung in Zellen, Datenbalken/Symbolsätze, Diagramme im xlsx-Export und -Import, Matrixformeln, Pivot, Makros.
- Formate für ganze Spalten/Zeilen gelten für die aktuell angezeigten Zeilen/Spalten, nicht für später hinzukommende.
- Diagramme sind an Pixelpositionen des Blatts gebunden und wandern beim Einfügen von Zeilen nicht mit (ihre Datenbereiche schon).
- Die Rechenzeit wurde noch nicht auf dem Tablet gemessen (nur kleine Tabellen getestet).

### 45.x Nachbesserungen nach Test (30.11.2026)

- Blattschutz: Eingabe über die Formelleiste in gesperrte Zellen wird jetzt mit Hinweis verweigert (vorher stillschweigend verworfen). Titel zeigt „· geschützt“.
- Blattschutz mit optionalem Kennwort. Das Kennwort wird als Excel-Hash (16 Bit, ECMA-376 „legacy“) gespeichert, damit Planmaker/Excel es lesen und schreiben können. Fakt: das ist nur Schutz vor Versehen, keine Verschlüsselung; ein vergessenes Kennwort lässt sich nicht wiederherstellen (außer über Excel-Werkzeuge).
- Namensdialog zeigt die Ablehnungsbegründung sofort im Feld (A1-ähnlich, Leerzeichen, Ziffer am Anfang …); OK ist bis dahin gesperrt.
- Reihe fortsetzen mit nur einer markierten Zelle erklärt, was zu markieren ist.
- Filter nennt beim Einschalten den gewählten Bereich.
- xlsx: neuere Funktionen (ARABIC, BASE, DECIMAL, UNICODE, UNICHAR, ISOWEEKNUM, TEXTBEFORE/AFTER, BIT*, COMBINA, IFS, TEXTJOIN, XLOOKUP …) werden mit `_xlfn.` geschrieben und beim Lesen davon befreit.
- Formel-Stapel 5: BITUND, BITODER, BITXODER, BITLVERSCHIEB, BITRVERSCHIEB, DELTA, GGANZZAHL, SUMMEX2MY2, SUMMEX2PY2, SUMMEXMY2, POLYNOMIAL, KOMBINATIONEN2, STANDARDISIERUNG, FISHER, FISHERINV, PEARSON.
- Import von Word (.docx) und Excel (.xlsx) liegt jetzt hinter den Schaltflächen „Neues Dokument“ bzw. „Neue Tabelle“ (Auswahlblatt: leer anlegen oder Datei importieren, bei Dokumenten auch Vorlagen). Die Einträge im Drei-Punkte-Menü der Listen entfallen.
- Menüs entschlackt: Das Drei-Punkte-Menü des Tabelleneditors hat 10 statt 24 Einträge (Untermenüs: Zoom, Ausfüllen, Schutz, Löschen, Spaltenbreite/Zeilenhöhe, Drucken/Exportieren). Im Dokumenteditor sind „Exportieren“ und „Mehr“ ein Menü. Funktionen unverändert, nur eine Ebene tiefer.

### 45.y Nachbesserungen, zweite Runde (30.11.2026)

- Ausgeblendete Zeilen: Sie haben keine Höhe und lassen sich nicht antippen. Das Zeilenkopf-Menü hat deshalb „Angrenzende ausgeblendete Zeilen einblenden“ (wirkt auf die ausgeblendeten Nachbarn der angetippten Zeile) und „Alle Zeilen im Blatt einblenden“.
- Ausfüllen-Menü eindeutig: „Nach unten/rechts kopieren (gleicher Inhalt)“ und „Reihe nach unten/rechts fortsetzen (Zählen)“. Vorher wurden beide leicht verwechselt.
- Schutz → „Alle Blätter schützen“ (nur bei mehr als einem Blatt): ein Kennwort für alle Blätter, bereits geschützte Blätter behalten ihr eigenes Kennwort. „Schutz aller Blätter aufheben“ fragt einmal und hebt nur Blätter auf, deren Kennwort passt. Fakt: Das ist kein Schutz der Mappe als Datei (Struktur, Verschlüsselung), sondern derselbe Blattschutz für jedes Blatt.
- Rechtschreibung in Zellen: Falsch geschriebene Wörter in Textzellen (keine Zahlen, Formeln, Daten) werden rot gewellt unterstrichen, ca. 0,7 s nach der letzten Änderung geprüft, höchstens 1500 Zellen je Blatt. Menü „Rechtschreibung“ → „Rote Wellenlinien ausschalten/einschalten“ oder „Prüfen und korrigieren …“ (der bisherige Dialog). Vermutung: Auf dem Tablet ist die Prüfung bei großen Blättern merklich langsamer; nicht gemessen.
- Tabellen im Dokument: „Aus Feder-Tabelle …“ merkt sich Datei, Blatt, Bereich und Kopfzeile. Beim Öffnen des Dokuments werden verknüpfte Tabellen neu eingelesen (Hinweis „n verknüpfte Tabelle(n) aktualisiert“), im Tabellenmenü gibt es „Aus Tabellenblatt aktualisieren“ und „Verknüpfung lösen (Tabelle bleibt)“. Spaltenbreiten bleiben erhalten, wenn die Spaltenzahl gleich ist. Manuelle Änderungen in einer verknüpften Dokumenttabelle (Text, Zeilen, Spalten) werden bei der nächsten Aktualisierung überschrieben; dafür vorher die Verknüpfung lösen. Ist die Quelle gelöscht oder der Bereich ungültig, bleibt die Tabelle unverändert und es erscheint ein Hinweis. Aktualisierung läuft nur beim Öffnen und auf Knopfdruck, nicht live während das Dokument offen ist.

### 45.z Zeitstempel und Markierungsfehler (30.11.2026)

- **Zeitstempel** (Tagebuch und alle Notizbücher): Werkzeug „Text-Stempel und Zeitstempel“ (Stempel-Symbol in der Leiste). Oben im Dialog stehen drei Chips mit der aktuellen Zeit: Uhrzeit (`21:35`), Datum (`30.11.2026`) oder beides. Ein Tipp legt sie als schlichten Text ohne Rahmen in die Bildmitte, schwarz (nicht das Stempel-Rot, außer du wählst vorher eine Farbe). Danach wie ein Bild verschieb-, dreh- und skalierbar, also an jede Stelle im Eintrag. Es ist ein Bild, kein Text: Die Handschrift-Suche findet ihn nicht (Vermutung: nicht geprüft).
- **Fehler „Markierung läuft nach unten weg“ (Tabellen):** Beim Ziehen am Markierungsgriff scrollte das Blatt am Rand weiter und hörte nach dem Loslassen nicht auf. Fakt (Ursache im Code): Der Griff wurde nur gebaut, solange er im sichtbaren Bereich lag. Scrollte er beim Ziehen heraus, wurde er entfernt und das Ende der Geste kam nicht mehr an, der Rand-Scrolltimer lief weiter. Jetzt bleibt der Griff während des Ziehens im Baum, der Timer stoppt, sobald kein Finger mehr auf dem Blatt liegt, und das Loslassen wird zusätzlich über den Blatt-Zeiger erkannt. Test: Ziehen an den unteren Rand, loslassen, Scrollposition bleibt stehen.

## 46. Sicherheit des Repos und der Signierung (Stand 30.11.2026)

**Wer kann das Repo ändern (Fakt):** Besitzer, eingeladene Mitarbeiter mit Schreibrecht, Apps/Tokens mit Zugriff auf das Konto. Fremde Forks können nur Pull-Requests schicken; deren Workflows bekommen keine Secrets.

**Im Workflow umgesetzt:** Die drei Actions sind auf Commit-Hashes festgenagelt (`checkout` v7, `setup-flutter-submodule` v3, `upload-artifact` v7); der Job nutzt die Environment `feder-release`; ein Schritt gibt die aufgelösten Paketversionen aus (Grundlage zum Festnageln der neuen Pakete in `pubspec.yaml`).

**Einmalig auf GitHub einzurichten (nur der Besitzer kann das):**
1. Zwei-Faktor-Schutz für das GitHub-Konto aktivieren.
2. Repo → Settings → Environments → „New environment“ → Name `feder-release`.
3. In der Environment bei „Deployment branches and tags“ → „Selected branches and tags“: `feder` und `feature/textverarbeitung` (weitere Branches nur bei Bedarf ergänzen; ein Muster wie `feature/*` ist bequemer, schützt aber weniger).
4. In dieser Environment die drei Secrets anlegen (`FEDER_KEYSTORE_BASE64`, `FEDER_KEYSTORE_PASSWORD`, `FEDER_KEY_ALIAS`) und danach die gleichnamigen Secrets auf Repo-Ebene löschen. Sonst bleiben sie für jeden Branch lesbar.
5. Settings → Branches → Regel für `feder`: Pull-Request vor dem Zusammenführen verlangen, Force-Push verbieten.
6. Settings → Actions → General: „Fork pull request workflows“: Genehmigung für alle externen Mitwirkenden verlangen.
7. Settings → Collaborators, Deploy keys und Webhooks auf Unbekanntes prüfen.

**Pakete festgenagelt (30.11.2026):** cryptography 2.9.0, xml 6.6.1, flutter_map 8.3.2, latlong2 0.9.1, local_auth 3.0.2 sind in `pubspec.yaml` exakt festgelegt (aus Build 261 ausgelesen). **Offen (Unsicher):** Indirekte Pakete dieser fünf stehen weiterhin nicht in der committeten `pubspec.lock` und werden beim Build aufgelöst.

**ML Kit (Fakt):** Die Handschrift-Erkennung lädt Sprachmodelle über Googles ML-Kit-Modellverwaltung nach; Notizinhalte werden dabei nicht übertragen. Wer keinerlei Google-Zugriff möchte, muss die Erkennung abschalten oder ersetzen.

## 47. PDF-Bibliothek – Phase 0 (Machbarkeit, Branch `feature/pdf-bibliothek`, Stand 30.11.2026)

Hinweis: Der Prompt nennt "Abschnitt 46"; der ist belegt (Sicherheit). Die PDF-Bibliothek steht deshalb hier als §47.

**Geprüft (Fakt):** Quelltext der exakt aufgelösten Versionen pdfrx 2.12.1, pdfrx_engine 0.9.2, pdfium_dart 0.4.2 (GitHub-Tags `pdfrx-v2.12.1`, `pdfrx_engine-v0.9.2`, `pdfium_dart-v0.4.2`; pub.dev ist im Build-Sandkasten gesperrt). PDFium-Binärstand: bblanchon/pdfium-binaries `chromium/8125`.

**Was die Bindung (pdfium_dart) enthält (Fakt):** `FPDFPage_CreateAnnot`, `FPDFAnnot_AddInkStroke`, `FPDFAnnot_SetAP`, `FPDFAnnot_SetStringValue`, `FPDFAnnot_SetColor/SetRect/SetFlags`, `FPDFAnnot_AppendObject` (nur Ink und Stamp), `FPDFPage_RemoveAnnot`, Formular-API (`FPDFDOC_InitFormFillEnvironment`, `FORM_*`, `FPDF_FFLDraw`, `FPDFAnnot_GetFormFieldValue/Type`), `FPDF_GetSignatureCount`, `FPDF_SaveAsCopy`/`FPDF_SaveWithVersion` mit `FPDF_INCREMENTAL`. Laut PDFium-Kommentar sind für das Anlegen unterstützt: circle, fileattachment, **freetext**, highlight, **ink**, link, popup, square, squiggly, **stamp**, strikeout, text, underline.

**Was pdfrx selbst bietet (Fakt):** `PdfDocument.encodePdf({incremental, removeSecurity})` (Flags 1/2 an PDFium). Die öffentliche Annotations-Klasse `PdfAnnotation` ist nur lesend (Titel, Inhalt, Daten). Anlegen/Ändern von Annotationen bietet pdfrx **nicht**; das geht nur über eigene FFI-Aufrufe mit einem eigenen `FPDF_DOCUMENT`-Handle (Vermutung: eigener Handle per `FPDF_LoadMemDocument` im Isolate, getrennt vom Rendering-Handle).

**Entscheidungsvorschlag Variante:** A (PDFium per FFI). Gründe: alles Nötige ist in der Bindung, keine zweite PDF-Bibliothek, GPL-3.0-verträglich (PDFium BSD-3). Variante B (PdfBox-Android, Apache-2.0) nur als Rückfall für Einzelfälle. **Unsicher:** Speicherbedarf und Inkrement-Speichern von PdfBox-Android (nicht geprüft).

**Grenzen/Risiken (Vermutung bis Gerätetest):**
1. `FPDFAnnot_SetAP` nimmt nur einen Inhalts-Stream-String; eigene Ressourcen (Schriften, Transparenz-Zustände, Bilder) sind darüber nicht setzbar. Tinte mit einfachen Pfaden geht; Stempel/Bilder über `AppendObject`; Transparenz (Textmarker) und FreeText-Schrift müssen im Test in Samsung Notes/Acrobat/Xodo geprüft werden.
2. Inkrementelles Speichern liefert über `encodePdf` die **ganze** Datei im Speicher zurück (Fakt: Rückgabe `Uint8List`). Große PDFs = hoher Speicherbedarf; Grenze im Test ermitteln.
3. SAF-Überschreiben: Modus `"wt"` kürzt die Datei zuerst. Stürzt der Schreibvorgang ab, ist das Original beschädigt. Der Prompt verbietet Zusatzdateien im Bibliotheksordner (A13), also entfällt "Temp-Datei daneben". Absicherung nur über: Sicherungskopie app-privat vor dem Schreiben, Prüfung nach dem Schreiben, Wiederherstellung bei Fehler. **Restrisiko bleibt** (Akkuausfall/Kartenentnahme genau beim Schreiben).
4. Fingerabdruck aus den ersten 64 KB (SHA-256): Kollisionen bei PDFs mit identischem Anfang (Serienbriefe/Vorlagen) möglich; Länge zusätzlich in den Schlüssel aufnehmen (Vorschlag).
5. XFA-Formulare: das Standard-PDFium-Binary hat vermutlich kein XFA (Unsicher) → Hinweis "nicht bearbeitbar", Original bleibt unverändert.
6. Signierte PDFs: jede Änderung bricht die Signatur; nur über Warnung + Speichern als Kopie (Nutzer entscheidet), nie stillschweigend.

**OCR (offen, Entscheidung erst nach Vergleich):** ML Kit Text Recognition (gebündelt, lokal, passt zum bestehenden ML-Kit-Einsatz) gegen Tesseract (Apache-2.0, Deutsch-Daten müssen mitgeliefert werden, APK deutlich größer). Fakt: Ein Vergleich auf echten Scans wurde noch nicht gemacht. Vorläufige Annahme: ML Kit gebündelt.

**Noch nicht gemacht (Fakt):** kein Gerätetest, keine Testdateien, kein Code. Dieser Sandkasten hat kein Flutter und keinen Zugriff auf SD-Karte/FolderSync.

**Nächster Schritt:** Ein verstecktes "PDF-Labor" in der App (nur Test): wählt per SAF eine PDF, legt Ink/FreeText/Stamp an, speichert inkrementell zurück, liest neu ein und zeigt Ergebnis plus Dateigröße/Dauer. Damit macht Nutzer die Gerätetests (SD-Karte, FolderSync, Sicht in Samsung Notes/Acrobat/Xodo).

### 47.a PDF-Labor (Stand 01.12.2026, Build grün)

**Was es ist (Fakt):** Einstellungen → "PDF-Labor (Test)". Reines Testwerkzeug, keine Bibliothek. Kotlin-Kanal `de.luckykvd.feder/pdflib` (`PdfLab.kt`: Auswahl/Anlegen per SAF, Lesen, Schreiben in den Modi `wt`/`rwt`/`w`, Status) plus Dart (`lib/data/pdf_lab/`, `lib/pages/pdf_lab/`). Keine neue Berechtigung, kein Netzwerk. PDFium-Zugriff über `PdfDocument.useNativeDocumentHandle` (pdfrx pausiert dabei den Worker); `pdfium_dart 0.4.2` und `ffi 2.2.0` sind jetzt direkte, festgenagelte Abhängigkeiten.

**Ablauf des Tests:** Lesen → Sicherung app-intern (letzte 3 bleiben) → Öffnen, Signaturen zählen → vier Annotationen auf Seite 1 (Ink rot, Textmarker gelb, FreeText blau, Stempel blau) mit `/NM feder:<id>:<art>` und `/Feder_Data` → `encodePdf(incremental: true)` → Prüfung "reines Anhängen" (Original-Bytes am Anfang unverändert) → Gegenprobe im Speicher → Konfliktprüfung (Größe/Änderungszeit) → Schreiben → Rücklesen mit SHA-Vergleich → Neu einlesen. Bei Abweichung wird automatisch aus der Sicherung zurückgeschrieben.

**Sicherungen im Labor:** Standardmäßig nur Arbeitskopie (Schalter "Original direkt ändern" ist aus und fragt zusätzlich). Dateien über 200 MB werden abgelehnt (Speicherschutz, Unsicher ob ausreichend). Das Labor liest und schreibt die ganze Datei über den Kanal; für die echte Bibliothek ist das bei großen Magazinen wahrscheinlich zu teuer (Vermutung) und müsste auf Datei-Deskriptoren umgestellt werden.

**Noch ungeprüft (Unsicher):** Ob PDFium bei Ink/Textmarker selbst einen Appearance-Stream erzeugt (das Protokoll zeigt "AP-Länge" je Annotation), ob FreeText ohne eigenen Stream in Samsung Notes/Acrobat/Xodo erscheint, ob `rwt`/`w` auf der SD-Karte die Datei wirklich kürzt, und das Verhalten mit FolderSync.

### 45.aa Funktionen, Stapel 6 (Stand 30.11.2026)

Neu: ARCCOSHYP, ARCSINHYP, ARCTANHYP, KOTANGENS, COSEC, SEKANS, ZSATZINVEST, ZZR2, ISPMT, ZAHLENWERT, KUMZINSZ, KUMKAPITAL (zusammen 223). **Unsicher:** Die deutschen Namen stammen aus meiner Kenntnis der Excel-Namen, nicht aus einer geprüften Liste; Abweichungen in Excel/Planmaker fallen beim Import auf. KUMZINSZ/KUMKAPITAL unterstützen bewusst nur Typ 0 (Zahlung am Periodenende), Typ 1 liefert #ZAHL!, damit keine falschen Zahlen entstehen. Testwerte stammen aus dem Excel-Hilfebeispiel (125.000 €, 30 Jahre, 9 %, Monate 13–24).

**Erster Gerätetest (01.12.2026, Fakt nach Nutzers Bericht):** Beim Test verließ die App den Vordergrund (Nutzer landete im Dateimanager), das Protokoll war weg, die Arbeitskopie enthielt keine Annotation. Vermutung: Absturz oder Speichermangel vor dem Schreiben (Schritt 8); die Datei war nur die Kopie aus Schritt 2. **Unsicher:** Ursache. Gegenmaßnahme: Das Protokoll wird jetzt zeilenweise sofort in `feder_pdf_lab/lab-log.txt` (app-privat) geschrieben und beim nächsten Öffnen des Labors wieder angezeigt, samt Hinweis "kein LAUF ENDE = App wurde beendet". Jede Annotationsart hat einen eigenen Schalter, "Nur im Speicher prüfen" schreibt nichts. Der App-Speicher (RSS) wird bei Lesen, Annotieren und Kodieren mitprotokolliert.

### 47.b Phase-0-Ergebnis aus den Gerätetests (01.12.2026)

Grundlage: Protokolle und Ergebnis-PDFs vom Nutzer (8"-Tablet; Aufsatz, 4,2 MB, 5 Seiten; Magazin, 39 MB, 136 Seiten). Die Dateien habe ich zusätzlich am Desktop mit PDFium (pypdfium2), qpdf, pikepdf und poppler nachgeprüft.

**Fakt (Protokoll + Dateianalyse):**
1. Annotationen anlegen, inkrementell kodieren, per SAF mit `wt` auf die SD-Karte schreiben, zurücklesen (SHA gleich) und neu einlesen funktionieren (Lauf 1 und 3, 4 Annotationen, Schreiben 120–150 ms bei 8 MB).
2. Die Original-Bytes bleiben am Dateianfang unverändert, die Xref-Kette (`/Prev`) ist korrekt.
3. **Der Zuwachs ist viel zu groß:** +99 % (4,2 MB → 8,5 MB) beim Aufsatz, +82 % (39 MB → 71 MB) beim Magazin. Ursache (am Desktop reproduziert): Schon das **Laden einer Seite** (`FPDF_LoadPage`) markiert in PDFium deren Inhalts- und Bildobjekte als geändert; der inkrementelle Speicherlauf schreibt sie komplett neu. pdfrx lädt alle Seiten, daher wächst die Datei um fast ihre ganze Größe. Mit nur Seite 1 geladen sind es immer noch +19 % (ein Hintergrundbild). "Seiteninhalt neu erzeugen" ändert daran nichts.
4. **Drei von vier Annotationen haben keinen Appearance-Stream** (Ink, Textmarker, FreeText). Nur der Stempel hat einen (aus `AppendObject`). poppler zeichnet alle vier selbst; Viewer, die einen Appearance-Stream verlangen, zeigen Ink/Marker/Text nicht. Das passt zu Nutzers Beobachtung "keine Annotation drin" (welcher Viewer, ist noch offen).
5. **Absturz der tiefen Prüfung:** `FPDFAnnot_GetAP` mit leerem Puffer stürzt nativ ab (letzte Protokollzeile "AP-Länge lesen" bei der Annotation mit Stream). Der Aufruf wird nicht mehr verwendet werden.
6. Das Original-Aufsatz hat beschädigte Stream-Längen (qpdf: "expected endstream"); PDFium repariert das beim Laden still. Reale Magazine/Scans sind also nicht immer sauber.

**Folgerung (Vermutung, Entscheidung bei Nutzer):** PDFium als Schreiber (Variante A) ist für "Originale auf der SD-Karte direkt ändern" ungeeignet: Der Zuwachs frisst Speicher und Schreibzeit, und die Darstellung in fremden Viewern hängt an fehlenden Appearance-Streams. Vorschlag **Variante C:** PDFium nur zum Anzeigen/Lesen; Schreiben mit einem **eigenen, rein anhängenden Schreiber** in Dart (Xref lesen, Annotationsobjekte mit eigenem Appearance-Stream anhängen, neuer Xref-Abschnitt/-Stream mit `/Prev`). Vorteile: Zuwachs im KB-Bereich, volle Kontrolle über Appearance-Streams (Transparenz, Schrift), Original-Bytes garantiert unberührt. Aufwand: PDF-Objektparser (inkl. Xref-Streams und Objekt-Streams) und Tests an vielen realen PDFs; verschlüsselte PDFs werden abgelehnt (Original bleibt unverändert).

### 47.c Variante C: anhängender PDF-Schreiber (Stand 01.12.2026, Build grün)

Entscheidung Nutzer: Variante C (eigener Schreiber nur zum Anhängen; PDFium bleibt Betrachter).

- **Fakt:** `lib/data/pdf_lab/pdf_append.dart` liest die Xref-Kette (klassische Tabelle, Xref-Streams mit PNG-Prädiktoren, Hybrid `/XRefStm`, `/Prev`, Objektströme), findet Seite 1 über den Seitenbaum und hängt Ink- und Highlight-Annotationen mit eigenem Appearance-Stream an. Die Original-Bytes bleiben unverändert; verschlüsselte oder nicht lesbare Dateien lehnt er mit `PdfAppendError` ab.
- **Fakt:** Testdateien in `test/fixtures/pdf_append/` (klassisch, Objektstrom, linearisiert, indirekte und direkte Annots, Kette, Kette mit Xref-Stream). `test/pdf_append_test.dart` prüft byte-genaue Übereinstimmung mit dem Python-Prototyp, Anhang unter 4000 Byte, Doppelanhängen und defekte Eingaben. CI-Lauf 46591289563: Analyse und Tests grün.
- **Fakt:** Labor-Test "3b Variante C (anhängend)" läuft nur auf Arbeitskopien: lesen, sichern, bauen, Gegenprobe im Speicher, Konfliktprüfung, schreiben (`wt` ganze Datei oder `wa` nur Anhang), Rücklesen per SHA, neu öffnen.
- **Unsicher:** Ob die SD-Karte den Modus `wa` unterstützt, ob Moon+ Reader und Foxit Pro die Annotationen anzeigen, und wie sich echte Magazin-Dateien verhalten.
- **Offen:** Annotationstypen FreeText und Stamp, Formulare, Signaturen.

#### 47.c.1 Große Dateien und Anhang-Prüfung (01.12.2026, Build grün)

- **Fakt (Gerätetest Nutzer):** Variante C auf der SD-Karte: Aufsatz (4,2 MB, `wt` und `wa`) und Magazin (39 MB, `wt`) erfolgreich; Anhang 2199 bzw. 3949 Byte; Welle und Marker in Foxit sichtbar. `wa` hängt auf der SD-Karte wirklich an (Größe vorher + Anhang). Marker auf rotem Grund unsichtbar ist gewollt (Multiply).
- **Fakt:** Buch mit 185 MB scheiterte schon beim Anlegen der Arbeitskopie (Ganzdatei über den Kanal; Vermutung: Speichermangel, Heap-Maximum ca. 560 MB).
- **Neu:** `PdfAppender.buildSparse` liest nur benötigte Bereiche (`PdfFdReader`, `pread64` auf Dateideskriptor aus Kotlin `openFd`), Seitengröße aus MediaBox, Prüfung mit `countPage1Annots` (eigener Parser), bei Fehler Kürzen per Kotlin `truncate`. Grenze 450 MB (ein Puffer in Dateigröße). Ab 20 MB nutzt Labor-Test 3b diesen Weg (immer Modus `wa`).
- **Neu:** Dateien mit "FEDER-TEST" im Namen gelten als Arbeitskopie (für große Dateien, die du selbst kopierst).
- **Unsicher:** `pread64` über den SAF-Deskriptor der SD-Karte; Verhalten bei 185 MB und linearisierten Büchern.

- **Entscheidung Nutzer (01.12.2026):** Verschlüsselte PDFs (z. B. ein 186-MB-Handbuch, Besitzer-Passwort vermutet) werden nur angezeigt und gelesen, aber nicht annotiert ("Ablehnen lassen"). Alle unverschlüsselten Dateien sind annotierbar. Der Schreiber meldet sie mit `PdfAppendError('verschlüsselt')`; die spätere Bibliothek zeigt dafür "Nur lesen (geschützt)" statt der Zeichenwerkzeuge. Verschlüsselung selbst unterstützen: bewusst zurückgestellt. Ein App-internes Annotationsformat für geschützte Dateien wäre eine spätere Option.

## 47.d PDF-Bibliothek Phase 1, Zwischenstand 1 (01.12.2026, Build grün)

- **Fakt (Gerätetest Nutzer, 01.12.2026):** Phase-0-Ergebnis vollständig: Aufsatz, Magazin und ein 252-MB-Heft nehmen Annotationen als Anhang (2–4 KB) an, per `wa` auf der SD-Karte, Rücklesen und Anzeige in Foxit bestätigt. Verschlüsselte PDFs: nur lesen (§47.c.1). Nutzer hat die Freigabe für die nächste Phase gegeben.
- **Neu, Menü:** Fünfter Punkt "PDF" in der Navigation (`HomePage.pdfSubpage`, `RoutePaths.pdfRead`).
- **Neu, Ordnerzugriff:** Kotlin `pickTree` (`ACTION_OPEN_DOCUMENT_TREE`, dauerhafte Freigabe) und `list` (rekursiv, nur PDF, Punktdateien ausgenommen, Tiefe 8). Kein `MANAGE_EXTERNAL_STORAGE`.
- **Neu, Bibliothek:** `lib/data/pdf_library/pdf_library.dart`: mehrere Wurzeln mit Kurzname (Annahme N2), Regale = Favoriten, Wurzel selbst, direkte Unterordner; tiefere Ordner als Ordnerkarten. Zustand lokal in `pdf_library/state.json` im App-Ordner (nicht im Sync, A2). Letzte bekannte Liste bleibt erhalten, wenn eine Wurzel nicht lesbar ist.
- **Neu, Oberfläche:** `lib/pages/pdf_library/`: Regalleiste, Buchkacheln mit Vorschau der ersten Seite (`PdfDocument.openCustom` über Dateideskriptor und `pread`, höchstens zwei gleichzeitig, kein Komplettladen), Favoriten (zunächst nur lokal), Sortierung (Name, zuletzt geöffnet, zuletzt geändert), Langdruck-Menü (Favorit, Info), Ziehen zum Aktualisieren, Neuscan beim Zurückkehren in die App.
- **Neu, Leser:** `pdf_reader_page.dart`, nur lesend: horizontal blättern oder vertikal scrollen, Zoom, Seitenregler, "zuletzt gelesene Seite" wird gemerkt.
- **Tests:** `test/pdf_library_test.dart` (Regale, Sortierung, Favoriten, Wurzel umbenennen).
- **Noch offen in Phase 1:** Umblätter-Effekt und Geräusch, Doppelblatt, Seitenübersicht, Vorschaubilder im Cache auf dem Gerät (aktuell bei jedem Anzeigen neu gerendert), Favoriten über Nextcloud (`/_PDF/favoriten.json`), Fingerabdruck der Favoriten, Eintrag "PDF" in den Einstellungen für Wurzeln, SD-Karte-fehlt-Hinweis je Regal, Prüfung, dass die neuen Ordner nicht im Sync landen (Test).
- **Unsicher:** pdfrx `openCustom` mit dem Dateideskriptor der SD-Karte bei großen Dateien; Vorschau-Last bei vielen Büchern.

## 47.e Lesestube, Startseite, Tabellen, Rechner: Stand 02.12.2026 (Branch `feature/pdf-bibliothek`, Build grün)

Jede Aussage: **Fakt** = im Code vorhanden und von CI (Analyse und Tests) übersetzt; Gerätetests stehen jeweils dabei. **Unsicher** = auf dem Gerät noch nicht bestätigt.

### Startseite (Dashboard)
- **Fakt:** Nextcloud-Termine und -Aufgaben (nur gewählte Kalender und Listen), anlegen und bearbeiten, Serientermine bearbeitbar; kleiner Monatskalender (`lib/pages/home/dashboard_month.dart`, dreibuchstabige Monatsnamen); Anrufe (READ_CALL_LOG, nur anzeigen). Der Block "Zuletzt bearbeitet" ist entfallen.
- **Fakt:** **Favoriten-Kontakte** aus dem Nextcloud-Adressbuch (`lib/data/tasks/dav_contacts.dart`, `NextcloudDav.fetchContacts`): kleines Foto, Rufnummer wählbar (eine Nummer: direkt wählen, mehrere: Auswahl). Favoriten = Kontakte mit der Kategorie starred, Favorit, Favoriten oder Favourite(s) plus von Hand gewählte (`stows.dashFavContacts`, Zwischenspeicher `dashFavCache`).
- **Unsicher:** Wie Nextcloud Kontakte als Favorit speichert (nur ein Funktionswunsch-Ticket gefunden). Bleibt die Erkennung leer, hilft ein exportierter Kontakt (vCard) zum Nachbessern.

### Einstellungen
- **Fakt:** Ausführliche **Sync-Anzeige** (`lib/components/settings/sync_detail_tile.dart`): Status, Konto, letzte Übertragung (`stows.lastSyncAt`, gesetzt in `main.dart`), offene Up-/Downloads mit Dateinamen (höchstens 8), ausstehende Löschungen, defekte Dateien, "Jetzt abgleichen".
- **Fakt:** Die Wahl der Oberfläche (Material/Apple/Ubuntu) ist entfernt. Feder zeigt immer die **Ubuntu-Ansicht (Yaru)**; `main.dart` setzt `stows.platform` beim Start auf Linux. Hell/Dunkel und Layout-Größe bleiben.

### Tabellenkalkulation
- **Fakt, Komfort:** Datenprüfung mit Auswahlliste (`sheet_validation.dart`, `validation_dialog.dart`, xlsx-Rundlauf), Suchen und Ersetzen (Blatt oder alle Blätter, Werte oder Formeln, Groß-/Kleinschreibung, ganze Zellen), Format übertragen, Inhalte einfügen (alles, Werte, Format; bei "Werte" bleibt das Zahlenformat der Quelle, wenn das Ziel keins hat), Autovervollständigung beim Tippen von Formeln. Grenzen der Datenprüfung dürfen Formeln sein, Listenquellen auch dynamisch (INDIRECT, OFFSET).
- **Fakt, Formelblöcke:** Verteilungen (`sheet_distributions.dart`), Anleihen/Wertpapiere und Abschreibung (`sheet_finance.dart`: PRICE, YIELD, DURATION, MDURATION, COUP*, DISC, INTRATE, RECEIVED, PRICEDISC/MAT, YIELDDISC/MAT, ACCRINT(M), TBILL*, AMORLINC/DEGRC, DB, DDB, VDB, DOLLARDE/FR, MIRR, XNPV, XIRR), Datenbankfunktionen (DSUM … DVARP; Kriterien: Zeilen = ODER, Spalten = UND, Text = "beginnt mit"), Text (DOLLAR, REGEXTEST/EXTRACT/REPLACE, VALUETOTEXT, SHEET). Bondrechnung ist gegen die Beispiele der Excel-Hilfe geprüft (`test/sheet_finance_test.dart`).
- **Fakt:** Die Testliste `Feder-Testliste-Alle-Formeln.xlsx` (475 Formeln, ab Zeile 494 ODDF*/ODDL* mit Rundlauf- und Fehlerfällen, dazu Blatt `TEXTTEILEN` mit 11 Fällen für die überlaufende Ausgabe; Erwartungswerte aus LibreOffice, bei DURATION/MDURATION und DOLLAR aus der Excel-Hilfe bzw. dem deutschen Format) deckt alle in Feder bekannten Funktionen ab. Ergebnisse stehen in Spalte B, Erwartetes in C, Prüfung in D; Fehler als erwartetes Ergebnis gelten als bestanden, wenn Feder ebenfalls einen Fehler liefert.
- **Offen:** Spill-Bereiche (TEXTSPLIT u. Ä.), ODDF*/ODDL*-Anleihen.

### KI (Texte prüfen/umschreiben)
- **Fakt:** Anbieterschalter (Gemini, Claude, Mistral) in `lib/pages/ai/`; Text geht nur auf ausdrücklichen Befehl an die KI; Prepaid-Guthaben beim Anbieter begrenzt die Kosten. **Unsicher:** Gerätetest mit eigenem Claude-Schlüssel steht aus.

### Lesestube (PDF)
- **Fakt:** **Umblättern wie bei den Notizen:** Nachbarseiten werden nach 250 ms Ruhe vorgerendert (höchstens 8 Bilder im Speicher), der Effekt steht ohne Wartezeit bereit, unter dem Blatt liegt das fertige Zielbild (kein leeres Aufblitzen), schnelles Tippen wird bis zu dreimal vorgemerkt.
- **Fakt:** **Korrektur Build 335 (Regression aus Build 333, vom Nutzer bestätigt behoben):** Das Umblättern wartete auf Seitenbilder und konnte hängen bleiben (Geräusch, aber kein Seitenwechsel). Jetzt wird die sichtbare Seite sofort erfasst, Bildbeschaffung hat Zeitgrenzen, ein 4-s-Notaus setzt die Zielseite immer, und der Grund eines Effektausfalls steht im Protokoll. **Unsicher:** Die eigentliche Ursache wurde nie isoliert.
- **Fakt:** **Doppelseitenansicht** (nur Querformat, ohne Anmerkungen): Seite 1 allein rechts, danach Paare; Umblättern mit dem Buch-Umschlag der Notizen (`BookFlipPainter`: Vorderseite, Rückseite, Seite darunter), Tippen am Rand und Wischen blättern ein Blatt. Beim Einschalten der Anmerkungen wechselt der Leser auf die Einzelseite.
- **Fakt:** **Zwei Dateien nebeneinander** (`pdf_split_page.dart`, Route `/pdfsplit`): Knopf im Leser, Auswahl der zweiten Datei mit Suchfeld, verschiebbarer Trenner (Doppeltippen = Mitte), jede Hälfte ein vollständiger Leser; dieselbe Datei nicht doppelt.
- **Zurückgestellt (Entscheidung Nutzer):** Eintrag "PDF" in den Einstellungen samt SD-Karte-fehlt-Hinweis.
- **Unsicher:** Die neuen Umblätter-Effekte auf dem Tablet (Speicher und Flüssigkeit bei sehr großen Seiten).

### Tischrechner (`lib/data/calc/`, `lib/pages/calc/`)
- **Fakt:** Eigener Reiter "Rechner" in der oberen Leiste. Grundrechenarten mit Punkt vor Strich, Klammern (offene werden bei "=" geschlossen), % wie an der Kasse (200 + 10 % = 220, 200 × 10 % = 20), ±, Rückschritt, C (lang: nur Eingabe), Speicher MC/MR/M−/M+. Nachkommastellen einstellbar (Gleitkomma, 0–4), Papierstreifen mit Summenzeilen.
- **Fakt:** Druckgeräusch über SoundPool (`calc_key.wav`, `calc_print.wav`, `calc_total.wav`, selbst erzeugt) plus Vibration; abschaltbar. Streifen lässt sich in eine neue oder vorhandene Tabelle (Spalte A Zeichen, Spalte B Zahl) oder in ein neues oder vorhandenes Dokument übernehmen oder als Text kopieren (`calc_export.dart`). Test: `test/calc_engine_test.dart`.
- **Unsicher:** Klang ("wie früher") und Platz der acht Reiter auf dem Handy.

### Robustheit
- **Fakt:** Fehler beim Umblättern und im Rechner werden abgefangen (Seite blättert ohne Effekt weiter, Rechner setzt sich zurück); ein Fehler beim Bauen eines Bildschirmteils zeigt dort nur einen Hinweis (`ErrorWidget.builder`). Native Abstürze von Android (z. B. Speichermangel) fängt das nicht ab.

## 48. Stand 03.12.2026 (Branch `feature/pdf-bibliothek`)

### Funktionen seit 47.e
- **Fakt:** **TEXTTEILEN/TEXTSPLIT** mit Überlauf in Nachbarzellen (`#ÜBERLAUF!` bei blockiertem Ziel); **ODDFPRICE/ODDFYIELD/ODDLPRICE/ODDLYIELD** (deutsch UNREGER.*/UNREGLE.*), Werte aus der Excel-Dokumentation getestet. **Unsicher:** Basis 1 weicht bei ODDL von LibreOffice um 0,001–0,008 ab (welche Seite Excel trifft, ist offen); lange erste Periode bei ODDF ungeprüft; Export des Überlaufs nach xlsx ohne Dynamic-Array-Kennung ungeprüft.
- **Fakt:** **Tagebuch:** Fotos stehen als Miniaturreihe über dem Blatt (Antippen = größer/kleiner), die Übersicht zeigt weiter die Vorschau.
- **Fakt:** **Startseite:** Aufgaben je Tag nach Priorität sortiert, Priorität setz- und änderbar (Nextcloud-Feld PRIORITY). **Handy (< 520 dp):** Menüleiste immer oben, Dashboard-Felder untereinander ohne Scrollen im Scrollen.
- **Fakt:** **Sicherung der letzten 7 Tage** (`Backup.create(lastDays:)`, Notiz samt Vorschau und Anhängen als Familie). **Saber-Import** nur noch in den Einstellungen (immer sichtbar, ohne Verschlüsselung mit Hinweis).

### Lehre Tresor und Schlüssel (nach Datenverlust-Beinahe am 02.12.)
- **Fakt:** Ein Tresor (`feder-vault.json`) enthält einen Hauptschlüssel, einmal mit dem Passwort und einmal mit dem Wiederherstellungsschlüssel verpackt. Der Wiederherstellungsschlüssel entsteht nur beim Anlegen des Tresors; es gibt keine Funktion, ihn für einen bestehenden Tresor neu zu erzeugen. Passwortwechsel lässt ihn gültig.
- **Fakt:** Ein neuer Tresor bedeutet einen neuen Hauptschlüssel. Lokale Sicherungen, die mit dem alten Schlüssel verschlüsselt wurden, sind dann nicht mehr lesbar. Behoben wurde das durch Zurückbenennen der Nextcloud-Ordner. **Regel:** Vor jedem Zurücksetzen Nextcloud-Ordner nur umbenennen, nie löschen, und Sicherung samt Schlüssel getrennt ablegen.

### Konfliktschutz (Build 346)
- **Fakt:** Vor dem Öffnen einer Notiz wird nur diese Datei samt Anhängen auf neueren Serverstand geprüft und bei Bedarf geholt (`SaberSyncInterface.pullIfNewer`, höchstens 4 s Wartezeit, ohne Netz oder Anmeldung ohne Wirkung).
- **Fakt:** Beim Speichern prüft der Editor, ob die Datei seit dem Laden von außen (Abgleich) verändert wurde. Dann wird diese Fassung vorher als „Name (Konflikt Datum Uhrzeit)“ gesichert und ein Hinweis gezeigt. **Unsicher:** Der Editor lädt die fremde Fassung nicht selbst nach; der letzte Speichernde gewinnt, die andere Fassung liegt daneben. Gilt nur für `.sbn2`-Notizen, nicht für Tabellen und Dokumente.

### Favoriten (Build 346)
- **Fakt:** `lib/data/favorites.dart`: Favoriten für Notizen, Tabellen und Dokumente (Pfad ohne Endung, Zeitstempel je Eintrag) in `stows.favItems`; PDFs kommen aus den Lesestube-Favoriten dazu. Abgleich über die Datei `/_PDF/start.<Gerät>.json` je Gerät (wie `PdfStateSync`): kein Schreibkonflikt, je Eintrag gewinnt die neuere Zeit. Test: `test/favorites_test.dart`.
- **Fakt:** Anzeige: Streifen über der Startseite (antippen = öffnen, lange drücken = herausnehmen), Favoriten-Regal bei den Notizen, Stern im Menü von Tabellen und Dokumenten sowie in der Fußleiste der Notizauswahl. Das bisherige Kontakte-Feld der Startseite heißt jetzt „Kontakte“. **Unsicher:** Notizen, die außerhalb von Feder umbenannt oder verschoben werden, verschwinden still aus den Favoriten.

### Editor
- **Fakt:** Zoom-, Ein-Finger- und Achsen-Sperre (früher drei schwebende Knöpfe am linken Rand, die nach 5 s verschwanden) stehen im ⋮-Menü der Werkzeugleiste; die schwebende Anzeige lässt sich in den Einstellungen zuschalten (`showGestureHud`, Standard aus).
- **Fakt:** Fingerzeichnen steht auf neuen Geräten standardmäßig aus und bleibt bewusst **je Gerät** (kein Abgleich), weil Geräte mit S-Pen und ohne Stift verschieden eingestellt sein müssen.

### Sprachnotizen (Build 350)
- **Fakt:** Aufnahmen sind eigene Dateien `/Sprachnotizen/<JJJJ-MM-TT HH.mm.ss> - <Notizname|Schnellaufnahme>.m4a` (AAC, mono, 64 kbit/s). Sie laufen durch lokale Verschlüsselung, Nextcloud-Sync und Sicherung wie jede Datei; der Ordner steht nicht als Regal in der Notizenansicht. Aufnahme und Wiedergabe nativ (`VoiceChannel.kt`: MediaRecorder und MediaPlayer, Kanal `de.luckykvd.feder/voice`, Berechtigung RECORD_AUDIO wird beim ersten Start abgefragt). Dart: `lib/data/voice_notes.dart`, Oberfläche `lib/components/voice/voice_sheet.dart`.
- **Fakt:** Einstieg: Mikrofon-Symbol in der Kopfzeile der Startseite (Schnellaufnahme, Liste aller Aufnahmen) und Eintrag „Sprachaufnahme“ im ⋮-Menü einer Notiz (Aufnahme zu dieser Notiz, Liste ihrer Aufnahmen). Wird das Fenster während einer Aufnahme geschlossen, wird sie gespeichert.
- **Unsicher:** Die Zuordnung zur Notiz läuft über den Notiznamen im Dateinamen. Wird eine Notiz umbenannt, bleiben ihre Aufnahmen in „Sprachnotizen“, gehören aber nicht mehr zu ihr; gleichnamige Notizen in verschiedenen Ordnern teilen sich die Liste. Nicht umgesetzt: Marker auf dem Blatt, Mitlaufen des Textes, Umwandlung in Text.

### Startseite: Handy-Reihenfolge und Wähltastatur (Build 352)
- **Fakt:** Im schmalen Layout (< 520 dp, z. B. schmales Handy) stehen Termine und Aufgaben oben, die Monatsübersicht ganz unten. Breite Geräte (Tablet, Tablets) unverändert.
- **Fakt:** Neben dem Plus unten rechts auf der Startseite gibt es einen Wähltasten-Knopf (`lib/pages/home/dial_pad.dart`): Zifferntastatur mit Kontaktvorschlägen nach eingetippten Ziffern, Suche in allen Nextcloud-Kontakten nach Name oder Nummer. „Anrufen“ übergibt die Nummer per `tel:` an das Telefon von Android (die Nummer ist vorausgefüllt, der Anruf wird dort mit einem Tipp gestartet). **Unsicher/Grenze:** Feder ist damit keine Telefon-App im Android-Sinn (keine Standard-Telefon-App, keine eingehenden Anrufe); direktes Anrufen ohne zweiten Tipp bräuchte die Berechtigung CALL_PHONE.

### Buchrücken in Favoriten, Besprechungs-Motiv, Direktanruf, Sprachnotizen verwalten (Build 354)
- **Fakt:** Favorisierte Notizen erscheinen in der Streifen-Leiste als Buchrücken (kompakt, `NoteSpineArt` in `shelf_files.dart`, derselbe Rücken wie im Regal). Tabellen, Dokumente und PDFs behalten Vorschaubild bzw. Platzhalter.
- **Fakt:** Neues Einband-Motiv Nr. 6 „Besprechung“ (zwei Gesprächspartner im Profil, die sich ansehen, mit Sprechblasen), dazu die Vorlage „Besprechung“ (Petrol). Motiv-Indizes 0 bis 5 unverändert, alte Einbände bleiben gültig.
- **Fakt:** Direktanruf: Berechtigung `CALL_PHONE`, Kanal `de.luckykvd.feder/phone` (`ACTION_CALL`), Dart `lib/data/phone.dart`. Beim ersten Anruf fragt Android einmal nach; bei „Ablehnen“ oder Fehler öffnet sich ersatzweise der normale Wähler (`tel:`, `#` als %23). Gilt für Wähltastatur, Kontakte und Anrufliste. **Unsicher:** Auf dem Gerät nicht getestet; Notrufnummern und Sonderfälle (Zweit-SIM-Auswahl) laufen über Android.
- **Fakt:** Sprachnotizen verwalten: Umbenennen (Dateiname `<Zeit> - <Notiz> ~ <Eigener Name>.m4a`, Zeit und Notizzuordnung bleiben), Verschieben in Unterordner, Archivieren (Ordner `Archiv`), Löschen, Ordner anlegen/umbenennen/löschen (nur leer). Notizbezogene Liste zeigt Aufnahmen aus allen Ordnern. **Unsicher:** Leere Ordner liegen nur lokal, bis eine Aufnahme darin ist; der Nextcloud-Abgleich arbeitet dateibasiert.
- **Fakt:** Großer Mikrofon-Knopf unten rechts (links von Wähltaste und Plus) startet die Aufnahme sofort; das kleine Mikrofon in der Kopfzeile entfällt.

### Lasso um Textfelder, Priorität beim Senden (Build 356)
- **Fakt:** Bisher wählte das Lasso nur Handschrift, Bilder und Formen; ein Lasso nur um Textfelder blieb leer und verschwand sofort (Doku §34). Jetzt gilt: Ist die Lasso-Auswahl leer, aber liegen Textfelder (freie Textfelder der Seite) zu mindestens der Hälfte im Lasso, erscheint ein Menü „Als Aufgabe / Als Termin / Als Kontakt“; der Text (mehrere Felder untereinander) landet im bekannten Bestätigungsfenster. Das Wolken-Symbol im Textmodus bleibt.
- **Fakt:** Das Fenster „Aufgabe an Nextcloud“ hat jetzt die Auswahl Priorität (Hoch 1, Mittel 5, Niedrig 9, Keine 0) wie in der Startseite; sie wird als PRIORITY in die Aufgabe geschrieben.
- **Unsicher/Grenze:** Das Lasso verschiebt, löscht oder kopiert Textfelder weiterhin nicht. Der seitenweite Text des alten Schreibfelds (ohne eigenen Rahmen) hat keine Lage und wird vom Lasso nicht erfasst. Mischauswahl (Handschrift und Textfeld): es zählt nur die Handschrift.

### Startseite: Knopfgrößen, schmale Rücken, Favoriten in der Wähltastatur (Build 358)
- **Fakt:** Der Mikrofon-Knopf ist wieder normal groß (wie Wähltaste und Plus).
- **Fakt:** Favoriten-Leiste 184 statt 138 dp hoch (4 statt 3 Einheiten); die Buchrücken darin sind mit 52 statt 74 dp schmaler, der Name hat in der Höhe mehr Platz (Schrift 13). Das Regal behält 74 dp.
- **Fakt:** Wähltastatur hat neben „Kontakte“ den Knopf „Favoriten“ (Stern): zeigt die Kontakt-Favoriten der Startseite (in Nextcloud markierte plus gewählte); Tippen wählt, bei mehreren Nummern fragt Feder nach.
- **Unsicher:** Aussehen auf Tablet und schmales Handy ungeprüft; ob 13 pt Schrift auf dem 52-dp-Rücken lesbar genug ist, zeigt erst das Gerät.

### Feder-Kino (Build 359, Stufe 1)
- **Zweck:** Filme und Serien aus einem lokalen Ordner (beim Nutzer: `Medien/Kino` auf der SD-Karte mit `Filme` und `Serien`) als Bibliothek mit Plakat, Beschreibung und eigenem Player. **Pro Gerät**: Ordnerwahl und Fortschritt liegen nur lokal (`<App-Support>/kino/library.json`), nichts wird kopiert oder synchronisiert. Auf Geräten ohne gewählten Ordner (schmales Handy) erscheint der Kino-Knopf nicht.
- **Einstieg:** Einstellungen → „Feder-Kino (nur dieses Gerät)“ → Ordner wählen (Android-Ordnerfreigabe wie die Lesestube, `PdfLabNative.listTree(kind: 'video')`). Danach Kino-Knopf in der Sprungleiste der Startseite.
- **Namenserkennung (`kino_parse.dart`):** Film `Name (Jahr).mp4`; Serienfolge `Serie (Jahr) – S01E02 – Titel.mp4`, Trenner ` – `, ` - ` oder `.`; fehlt der Serienname, gilt der Ordner über `Season NN`. Doppelte Filme: die größere Datei zählt.
- **Metadaten (`tmdb.dart`):** TMDB v3, Deutsch (de-DE), Suche nach Titel + Jahr (±1), Details und Plakat (w342) werden einmal geladen und lokal gespeichert (`kino/posters`). API-Schlüssel (v3-Key oder v4-Token) trägt der Nutzer im Kino-Menü ein; er bleibt lokal. Quellenangabe „TMDB“ im Menü „Über“. Manuelle Korrektur: Detailseite → ⋮ → „Anderer TMDB-Treffer“.
- **Ansicht:** Plakatwand in Reitern Filme/Serien; Sortierung Titel (ohne Artikel), Jahr, zuletzt hinzugefügt, Bewertung, ungesehen zuerst; Filter ungesehen/Favoriten; Suche; „Weiterschauen“. Detail: Film mit Abspielen/Weiter, Serie mit Staffel-Chips und Folgenliste, gesehen/ungesehen, Favorit.
- **Player (`kino_player_page.dart`):** `video_player` (ExoPlayer) über die Datei-URI der Ordnerfreigabe. Querformat: Vollbild, Steuerung per Tippen. Hochformat: Bild oben, darunter Steuerung, Titel, Beschreibung und bei Serien die Folgenliste. Fortschritt alle 5 s, Fortsetzen ab letzter Stelle, automatisch nächste Folge, Geschwindigkeit 0,75 bis 2x, Bildschirm bleibt an (Kanal `de.luckykvd.feder/screen`).
- **Unsicher/Grenzen:** MP4 (H.264/AAC) ist nach Plattform-Stand abspielbar; andere Codecs (H.265 ohne Gerätedecoder, AC3-Ton) ungeprüft. Keine Untertitel, keine Wiedergabe über Cast/HDMI-Auswahl, keine Audiospurwahl. Episodentitel kommen aus dem Dateinamen, nicht von TMDB. Ob TMDB das Zwischenspeichern der Plakate ausdrücklich erlaubt, ist nicht geprüft.

### Feder-Kino Stufe 2 (Build 360)
- **Fakt:** Kino steht im Kopfmenü (Navigationsleiste) nur auf Geräten mit gewähltem Kino-Ordner; auf einem Gerät ohne Ordner erscheint nichts. `HomePage.subpages` und `HomeRoutes.routes` sind dafür dynamisch und bleiben indexgleich.
- **Fakt:** Dritter Reiter „Eigene Filme“: Videos, die nicht `Name (Jahr)` heißen (Zahlen, Urlaubsvideos), landen automatisch dort und werden **nicht** bei TMDB gesucht. Umsortieren per langem Druck auf das Plakat oder Detailseite ⋮ („Nach Filme/Serien/Eigene Filme verschieben“); die Zuordnung ist lokal gespeichert (`cat`), Filme wandern zwischen Filme und Eigene, Serien zwischen Serien und Eigene. Wird ein Eintrag aus „Eigene“ verschoben, sucht Feder dafür bei TMDB. „Titel ändern“ ist nur in Feder (Datei bleibt unverändert) und wird als Suchbegriff genutzt.
- **Fakt:** Fehlt ein Plakat (Eigene Filme, kein TMDB-Treffer), nimmt Feder ein Einzelbild aus dem Video: nativ per `MediaMetadataRetriever` (Kanal `de.luckykvd.feder/frame`, Hintergrund-Thread, ca. 18 % der Laufzeit, 342 px, JPEG in `kino/frames`). **Unsicher:** Ob das Bild bei jedem Codec/Container gelingt, ist ungeprüft; scheitert es, bleibt der Textplatzhalter. Bei Serien dient die erste Folge.
- **Fakt:** Startseite: Streifen „Angefangen“ unter den Favoriten (nur mit Kino-Ordner). Film: Position > 0. Serie: angefangene Folge, sonst die nächste ungesehene nach der zuletzt gesehenen. Tippen spielt weiter, langer Druck: Folge/Film als gesehen markieren, ganze Serie als gesehen, Fortschritt löschen, Details. Auf der Film-Detailseite gibt es dazu den Knopf „Als gesehen markieren“.
- **Fakt:** Trakt.tv (Kino-Menü ⋮ → „Trakt.tv verbinden“): Der Nutzer legt auf trakt.tv selbst eine API-App an und trägt Client-ID und Secret ein (nur lokal). Anmeldung per Geräte-Code (`oauth/device/code`, Abfrage `oauth/device/token`, Statuscodes 400/404/409/410/418/429 behandelt). Gemeldet wird per `sync/history` (Film über TMDB-ID, Folge über Serien-TMDB-ID + Staffel + Folge), wenn eine Wiedergabe als fertig gilt oder **eine einzelne** Datei als gesehen markiert wird. Nicht gemeldet: ganze Serien/Staffeln in einem Zug, „ungesehen“, Eigene Filme, Einträge ohne TMDB-Treffer, erneutes Ansehen eines schon gesehenen Titels. Meldungen liegen bei fehlender Verbindung in einer lokalen Warteschlange und gehen beim nächsten Kino-Start oder „Jetzt senden“ raus.
- **Unsicher:** Die Request-Köpfe (`trakt-api-key`, `trakt-api-version: 2`, `Authorization: Bearer`), der Aufbau des `sync/history`-Bodys und der Token-Refresh (`redirect_uri urn:ietf:wg:oauth:2.0:oob`) stammen aus meinem Wissen, nicht aus einer abgerufenen Doku; nur der Geräte-Code-Ablauf und die Statuscodes sind aus Suchtreffern. Auf dem Gerät nicht getestet. Das 429-Verhalten („langsamer abfragen“) erhöht den Abstand nicht, es fragt im Intervall weiter.

### Feder-Kino: Mini-Fenster und Bild-in-Bild (Build 361)
- **Fakt:** Der laufende Film liegt jetzt in einem app-weiten Dienst (`kino_player_service.dart`), nicht mehr in der Wiedergabeseite; die Seite ist nur noch die Ansicht darauf.
- **Fakt (Mini-Fenster in Feder):** Knopf „Verkleinern“ (Symbol Bild-in-Bild) in der Wiedergabeseite lässt den Film in einem schwebenden, verschiebbaren Fenster über der ganzen App weiterlaufen (`kino_mini_overlay.dart`, liegt im App-Builder über dem Navigator, unter der App-Sperre). Du kannst damit Notizen machen. Knöpfe im Fenster: Play/Pause, Größe (240/340/460 px Breite), Vergrößern (öffnet die Seite wieder), Schließen. Zurück-Taste in der Seite beendet die Wiedergabe wie bisher.
- **Fakt (System-Bild-in-Bild):** Manifest `supportsPictureInPicture`, Kanal `de.luckykvd.feder/pip`. Solange ein Film läuft, tritt Feder beim Verlassen der App selbst ins Bild-in-Bild ein (Android 12+: `setAutoEnterEnabled`, Android 8 bis 11: `onUserLeaveHint`); im Bild-in-Bild zeigt Feder nur das Video. Zusätzlich Knopf „Bild-in-Bild“ in der Seite. Pausiert der Film, tritt Feder nicht automatisch ein. Wird die App ohne Bild-in-Bild verlassen, pausiert der Film nach ca. 1 s.
- **Fakt (Grenze):** Das System-Bild-in-Bild ist das ganze Feder-Fenster; währenddessen ist Feder selbst nicht bedienbar. Notizen neben dem Film gehen nur über das Mini-Fenster, Browser/Mail daneben nur über das System-Bild-in-Bild.
- **Unsicher:** Beides auf dem Gerät ungetestet. Offen: Verhalten der Hersteller-Oberfläche beim automatischen Eintreten, ob die Wiedergabe im Bild-in-Bild bei jedem Gerät ohne Unterbrechung weiterläuft, ob die Fenstergröße des Mini-Fensters auf dem Tablet passt. Die Wiedergabe läuft nur, solange Feder im Vordergrund oder im Bild-in-Bild ist.

### Trakt ohne Client-Secret (Build 362)
- **Fakt (Quelle: developer.trakt.tv/docs/authentication-oauth, /docs/pkce; trakt/trakt-api#974):** Trakt stellt seit 2026-10-01 neuen API-Apps kein Client-Secret mehr aus; es gilt als veraltet, PKCE (nur S256) ist empfohlen. Die Anmeldeadressen stehen auf `auth.trakt.tv`.
- **Fakt:** Feder verlangt nur noch die Client-ID; ein Secret ist optional und wird nur mitgeschickt, wenn eingetragen. Geräte-Anmeldung mit PKCE: `code_challenge` (S256) + `code_challenge_method` bei `oauth/device/code`, `code_verifier` bei `oauth/device/token`; Refresh ohne Secret.
- **Unsicher:** Die PKCE-Felder beim Geräte-Code stammen aus der Änderungsbeschreibung von trakt-api#974 und Fremdprojekten, die sich nicht einig sind, ob die Geräte-Anmeldung ohne Secret funktioniert. Die Trakt-Doku-Seite zum Geräte-Code konnte ich nicht abrufen. Auf dem Gerät ungetestet. `sync/history` bleibt auf `api.trakt.tv`.

### Angefangene Filme in der Favoriten-Leiste (Build 362)
- **Fakt:** Der eigene „Angefangen“-Streifen auf der Startseite entfällt. Angefangene Filme und Serien (nur mit Kino-Ordner) hängen am Ende der bestehenden, wischbaren Favoriten-Leiste (gleiche Höhe und Kachelbreite wie PDFs, Symbol Film, Fortschrittsbalken, bei Serien SxxExx). Antippen/langer Druck wie bisher. Insgesamt höchstens 15 Plätze, mindestens 3 davon für Filme.
- **Annahme:** „hin und her schieben“ heißt seitliches Wischen. Die Reihenfolge der Favoriten per Ziehen zu ändern gibt es nicht; Filme sortieren sich nach zuletzt gesehen.

### Kontakte erfassen (Build 364)
- Dashboard: Button „Neu“ in der Kontakt-Ansicht und Plus in der AppBar öffnen `NewContactDialog` (Name, Telefonnummern, E-Mail …). Gespeichert wird als vCard 3.0 per CardDAV im gewählten Nextcloud-Adressbuch (`NextcloudDav.createContact`, gibt die UID zurück).
- Wähltastatur: „Nummer speichern“ (`dial-save`) übergibt die Nummer an den Dialog.
- Grenzen: kein Bearbeiten/Löschen in Feder; ungetestet gegen echte Nextcloud (Unsicher).

### Kino: Genres und eigene Bewertung (Build 364)
- Eigene Bewertung in halben Sternen (1–10), nur lokal in `library.json` (`myr`), nicht zu Trakt synchronisiert. Eingabe: Sterne in der Detailseite, „Bewerten …“ im Long-Press-Menü.
- Genres: TMDB-Genres, überschreibbar per „Genres ändern …“ (`cgenre`; leer = zurück auf TMDB). Filter über ⋮ → „Genre wählen …“ (alle Reiter, mit Anzahl).
- Sortierung neu: „Meine Bewertung“ (unbewertet zuletzt), „Nach Genre (gruppiert)“ mit Überschriften nach erstem Genre, „Ohne Genre“ zuletzt. „Bewertung“ heißt jetzt „TMDB-Bewertung“.

### xlsx-Import: Inline-Text bleibt Text (Build 364)
- Fund aus der Formel-Testliste (476 OK, 4 FEHLER): Zellen mit `t="inlineStr"` (z. B. von openpyxl/Skripten erzeugt) wurden beim Import als Eingabe gelesen — „1234,50“ wurde Zahl, „26%“ Prozentzahl, „=…“ Formel. Shared Strings und `t="str"` waren schon geschützt. Jetzt laufen alle drei Wege durch `_text`.
- Die 4 FEHLER (TEXT „0.00“, TEXT „0%“, FIXED, DOLLAR) waren damit Fehler der Erwartungsspalte beim Import, nicht der Funktionen selbst (Vermutung, bis die neue Liste geprüft ist).

### Telefon: Annehmen/Auflegen, Kontakte bearbeiten/löschen, Bewertungen auf Covern (Build 366)
- **Anrufleiste** (`call_bar.dart`, `phone_state.dart`, `CallStateChannel.kt`): bei klingelndem oder laufendem Anruf erscheint über der ganzen App eine Leiste mit Annehmen, Auflegen/Ablehnen und Gesprächsdauer; in der Wähltastatur wird aus „Anrufen“ während eines Anrufs „Auflegen“ (bzw. „Annehmen“/„Ablehnen“). Berechtigungen `READ_PHONE_STATE` und `ANSWER_PHONE_CALLS` werden beim ersten Öffnen der Wähltastatur abgefragt. Auflegen per `TelecomManager.endCall` (ab Android 9), Annehmen per `acceptRingingCall`.
- **Grenze (Fakt):** Feder ist nicht die Standard-Telefon-App. Halten, Stumm, Lautsprecher und ein eigener Anrufbildschirm gibt es nicht; der Anrufbildschirm des Systems bleibt daneben. Name des Anrufers wird nicht angezeigt. Unsicher: Verhalten auf Hersteller-Oberflächen ungetestet, `endCall` kann auf manchen Geräten false liefern.
- **Kontakte bearbeiten/löschen:** ⋮-Menü an Kontaktzeilen (Wähltastatur: Kontakte und Favoriten; Startseite: Kontakte-Karte und „Kontakte wählen“), „Neu“ auch in der Kontaktsuche der Wähltastatur. Bearbeiten lädt die vCard, ersetzt nur Name, Firma, Nummern, E-Mail, Notiz (mit `If-Match`), Foto, Adresse, Kategorien und Faxnummern bleiben. Löschen ist endgültig auf dem Server (Rückfrage). Weitere Nummern laufen im Dialog als „Telefon“; Bezeichnungen wie „Haupt“ gehen dabei verloren.
- **Kino:** Cover zeigen unten links die TMDB-Bewertung, unten rechts die eigene.

### Kino: Fortschrittsbalken und Sortierung nach Land (Build 368)
- **Balken auf dem Cover:** Angefangene Filme zeigen unten am Cover einen Balken mit dem Stand der Wiedergabe, in der Kino-Übersicht und in der Favoritenleiste der Startseite. Serien: gesehene Folgen plus Stand der angefangenen Folge, bezogen auf alle Folgen (`KinoLibrary.progressFraction`). Ganz gesehene Einträge zeigen keinen Balken, dafür den grünen Haken. Bewertungsabzeichen rücken über den Balken.
- **Land:** TMDB-Produktionsländer (`production_countries`, deutsche Namen) werden in den Metadaten gespeichert; das erste gilt als Herkunftsland. ⋮ → „Land wählen …“ filtert (mit Anzahl), Sortierung „Nach Land (gruppiert)“ gruppiert nach dem ersten Land, „Ohne Land“ zuletzt. Bereits geladene Metadaten kennen kein Land: pro App-Start wird es einmal nachgeladen (ein TMDB-Aufruf je Eintrag, beim ersten Mal also dauert es bei großer Bibliothek). Eigene Filme ohne TMDB-Daten landen unter „Ohne Land“; Länder von Hand ändern gibt es nicht.

### Beschriftung zum Fortschritt (Build 369, Startseite Build 370)
- **Kino:** unter dem Cover „30 von 90 Min. · 33 %“ (Film) bzw. „5 von 12 Folgen · 42 %“ (Serie, gezählt werden gesehene Folgen), in der Übersicht und in der Favoritenleiste (`KinoLibrary.progressLabel`).
- **Zeitschriften/PDF-Bibliothek:** Balken unter dem Cover und „Seite 30 von 90 · 33 %“. Gemerkt wird nur die zuletzt gelesene Seite (nicht, was schon durchgeblättert wurde); die Seitenzahl wird erst beim Öffnen eines Hefts gespeichert, Hefte ohne Lesestand über Seite 1 zeigen nichts. Unsicher: ungetestet auf dem Gerät; Lesestand von anderen Geräten kommt ohne Seitenzahl an, bis das Heft hier einmal geöffnet wurde.
- **Startseite:** PDF-Favoriten in der Favoritenleiste zeigen denselben Balken und „Seite 30 von 90 · 33 %“ (nur Hefte, die einmal geöffnet wurden; die Leiste hört auf Änderungen der Lesestube).

### Startseite: Kontaktnamen wieder lesbar (Build 371)
- Fehler aus Build 366: das ⋮-Menü in jeder Kontaktzeile der Karte „Kontakte“ nahm so viel Breite, dass der Name verschwand. Jetzt steht dort wieder nur das Hörer-Symbol; **Bearbeiten/Löschen per langem Drücken** auf die Zeile (`_contactSheet`).
- Der kleine Monatskalender (unten rechts) lässt unter sich 68 px frei, damit die drei runden Buttons (Mikrofon, Telefon, Plus) ihn nicht mehr verdecken; er ist dadurch etwas kürzer und 200 px breit.

### Kontaktfotos (Build 373)
- Im Dialog „Neuer Kontakt“/„Kontakt bearbeiten“: runde Vorschau, „Foto“/„Foto ändern“ (Galerie, Kamera, Dateien … wie bei Dokumenten) und „Entfernen“. Das Bild wird mittig quadratisch zugeschnitten, auf 400 px verkleinert und als JPEG (Qualität 85, meist 20–60 KB) in die vCard geschrieben (`PHOTO;ENCODING=b;TYPE=JPEG`, bei vCard-4.0-Karten als data-URI, gefaltet auf 75 Zeichen).
- Beim Bearbeiten bleibt ein vorhandenes Foto, wenn du es nicht anfasst; ein ersetztes oder entferntes Foto überschreibt das alte (`DavContacts.rewrite(photo:/removePhoto:)`).
- Grenze: Feder liest Fotos bis 200 KB aus der vCard; größere Fotos anderer Programme zeigt Feder nicht an und behält sie beim Speichern, sofern du das Foto nicht änderst. Unsicher: gegen echte Nextcloud-/Geräte-Kontakte ungetestet.

### Kontakt speichern: 412 „Der Eintrag wurde inzwischen woanders geändert“ (Build 375)
- Beobachtet beim Speichern eines Kontakts mit Foto: Nextcloud lehnte das `PUT` mit `If-Match` ab (412). Ursache nicht bestätigt (Vermutung: ETag beim Lesen verändert, z. B. `-gzip` oder `W/` durch Proxy/Kompression).
- Maßnahmen: vCard wird ohne Kompression gelesen (`Accept-Encoding: identity`), der ETag wird normalisiert (`NextcloudDav.normalizeEtag`). Bei erneutem 412 liest Feder frisch und wiederholt; beim dritten Versuch wird ohne `If-Match` geschrieben, weil zwischen Lesen und Schreiben nur Millisekunden liegen. Ein echter Konflikt mit einem anderen Gerät im selben Moment würde dadurch überschrieben (Restrisiko, bewusst in Kauf genommen).

## Doppelte Kontakte (Build 378)

- Einstieg: Dashboard-AppBar, Symbol „Personen“ (`dup-contacts-btn`); lädt die Kontakte frisch aus Nextcloud.
- Gruppiert wird **ausschließlich nach Name** (`ContactDuplicates.nameKey`: Groß-/Kleinschreibung, Reihenfolge, Komma, Umlaute/ß/Akzente egal; reine Ziffernnamen zählen nicht). Gleiche Nummern/E-Mails bei verschiedenen Namen (Firmennummer) bilden keine Gruppe. Nummern (`phoneKey`: nur Ziffern, +49/0049→0, unter 6 Ziffern ignoriert) und E-Mails werden nur verglichen und als Chips gezeigt: „Komplett identisch“, „Nummern gleich/abweichend“, „E-Mails abweichend“.
- Mehrfachauswahl: Häkchen je Gruppe; Menü „Auswählen“: alle / nur komplett identische / nur Nummern weichen ab / aufheben. Dann „n Gruppen zusammenführen …“: je Gruppe ein Dialog (Gruppe i von n) mit Haupteintrag (Vorschlag: meiste Angaben), Häkchen „Abweichende Nummern übernehmen“, Knöpfe Abbrechen / Überspringen / Rest automatisch (Vorschlag ohne Nachfrage) / Zusammenführen. Jede bestätigte Gruppe wird sofort ausgeführt.
- Zusammenführen: Haupteintrag bekommt fehlende Nummern (optional), E-Mail (nur eine) und Foto; die anderen werden in Nextcloud gelöscht (nicht rückgängig). Notizen/Adressen der gelöschten gehen verloren. Einzeln bearbeiten/löschen über ⋮.
- Grenzen: „verschiedene Personen“ lässt sich nicht merken; gleicher Name = gleiche Gruppe, auch wenn es zwei Personen sind.

## Kontaktfotos überall (Build 378)

- `ContactAvatar` (`lib/components/tasks/contact_avatar.dart`) zeigt Foto, sonst Initialen; benutzt in Telefontastatur (Favoriten, Suche, Kontaktliste), Dashboard-Favoriten, Kontakte-wählen-Dialog, Duplikate-Seite und Merge-Dialog.
- Fotolimit beim Lesen von 200 KB auf 800 KB erhöht (größere Fotos wurden vorher verworfen; Vermutung: Ursache für fehlende Bilder bei manchen Kontakten). Größere bleiben ohne Foto.

## Kontakte bereinigen (Build 379)

- Einstieg: Duplikate-Seite → Symbol „Besen“ (`dup-cleanup`). Listet Kontakte, in denen dieselbe Nummer (gleich nach `phoneKey`) oder E-Mail (Kleinschreibung) mehrfach steht; alle vorausgewählt, „n Kontakte bereinigen“.
- `ContactDuplicates.dedupCard` entfernt nur doppelte TEL-/EMAIL-Zeilen der vCard (Rest unverändert, Fortsetzungszeilen bleiben). Von gleichen Nummern bleibt die mit Art Mobil/Arbeit/Privat/Fax statt Standard, sonst die erste. Geschrieben über `NextcloudDav.transformContactCard` (If-Match, Wiederholung wie `updateContact`).
- Fehler behoben: `DavContacts.rewrite` (Bearbeiten-Dialog, Zusammenführen) hat bisher alle E-Mails außer der einen im Dialog gelöscht. Jetzt wird nur die erste ersetzt, weitere bleiben (Wiederholungen entfallen).

## Mediathek ÖR (Build 380)

- Einstieg: Kino-AppBar → Symbol „Fernseher“ (`kino-mediathek-btn`) → `MediathekPage`.
- Daten: Community-Suche MediathekViewWeb (`POST https://mediathekviewweb.de/api/query`, Content-Type text/plain, JSON-Rumpf mit `queries` [Titel/Thema, Sender], `duration_min`, `offset`, `size`). Kein offizielles Angebot der Sender; kann sich ändern oder ausfallen. Antwort wird als UTF-8, bei Fehler als Latin-1 gelesen. Beiträge ohne Video-URL werden übergangen; `http://` wird zu `https://` (Android sperrt Klartext).
- Wiedergabe: Beitrag → `KinoFile(rel: 'mediathek:<id>', uri: https-URL)` → bestehender Kino-Player (`VideoPlayerController.networkUrl` für http-URIs), mit Fortschritt/Weiterschauen. HD vor normal vor niedrig. Keine Untertitel.
- Merkliste lokal (`kinoMediathekFavs`, JSON), nicht synchronisiert.
- Nicht umgesetzt: Altersfreigabe der Sender (Jugendschutz-Zeiten gelten hier nicht), Live-TV, TMDB-Daten.

## Live-TV und Schalter (Build 381, überarbeitet 382)

- Einstellungen: zwei Schalter „Kino: Mediathek“ und „Kino: Live-TV“ (`kinoMediathekOn`, `kinoLiveOn`, Standard aus). Sind beide aus, gibt es den Kino-Knopf (`kino-mediathek-btn`) nicht; ist nur einer an, zeigt die Seite nur diesen Bereich, sind beide an, zwei Reiter.
- Live-TV (`LiveTv`, `LivePanel`): Senderliste komplett änderbar. Nie geändert → Startliste (Das Erste, ZDF, Arte, NDR Niedersachsen/Hamburg, SWR RP, hr, WDR Köln, MDR Sachsen/Sachsen-Anhalt/Thüringen, neo, info, phoenix, 3sat, DW Deutsch; Adressen aus iptv-org und öffentlichen Senderlisten, Dezember 2026, UNSICHER, nicht abgespielt). Zum Jahreswechsel 2026/27 entfallen tagesschau24, ONE und ARD alpha; eine selbst geänderte Liste wird einmal nachgezogen (`LiveTv.upgrade`, `kinoLiveVersion`). Sobald etwas geändert wird, steht die ganze Liste in `kinoLiveCustom` (JSON, Name+Adresse): hinzufügen („Sender“), bearbeiten (Stift), löschen (Papierkorb, mit Rückfrage), „Startliste wiederherstellen“. Ganz leere Liste bleibt leer. WDR Köln = Hauptprogramm WDR Fernsehen (nicht Lokalzeit).
- Wiedergabe im Kino-Player als `live:<Name>`: kein Fortschritt, kein Weiterschauen, kein Ende-Erkennen. Keine Programmübersicht (EPG), keine Aufnahme.

## KI erstellt Tabellen und Texte (Build 385)

- Gemeinsam: Text verlässt das Gerät erst nach „Senden“; Anbieter und Schlüssel wie bisher aus den KI-Einstellungen (`AiClient`). Nichts wird ungeprüft übernommen.
- Dokument: KI-Symbol in der Kopfzeile. Mit Markierung wie bisher bearbeiten; **ohne Markierung** öffnet es „KI: Text schreiben“ (`showAiWriteDialog`): Reiter Brief / Freier Text, Auftrag eintippen, Vorschau, „Einfügen“ an der Schreibmarke. Fehlende Angaben setzt die KI als `[Platzhalter]` ein (Anweisung `AiCreate.letterSystem`); die Anweisung verbietet Erfundenes, ob sich die KI immer daran hält, ist UNSICHER, daher vor dem Versand lesen.
- Tabelle: Menü „KI: Tabelle erstellen …“ (`showAiTableDialog`). Antwort wird als Tabulator-Tabelle gelesen (Markdown-Tabellen und Zäune werden toleriert), in einer Wegwerf-Arbeitsmappe berechnet und als Vorschau gezeigt; fehlerhafte Formeln (z. B. erfundene Funktion) werden mit Zelle und Fehler aufgelistet, „Fehler korrigieren lassen“ schickt nur diese an die KI zurück (ein Versuch). Übernehmen: „Neues Blatt“ oder „Ab <Zelle> einfügen“ (Formelbezüge werden verschoben); ist dort nicht alles leer oder das Blatt geschützt, landet die Tabelle im neuen Blatt. Vorhandene Zellen werden nie überschrieben; Rückgängig geht. Markierte Zellen werden nur mitgesendet, wenn das Häkchen gesetzt ist. Grenzen: 300 Zeilen, 26 Spalten, keine Verweise auf andere Blätter, Kopfzeile fett.
- Fehler behoben: leere Antwortliste von Gemini/Mistral (z. B. Sicherheitsfilter) löste einen Absturz mit irreführender Meldung „Keine Verbindung“ aus; jetzt die richtige Meldung.

## Nachrichten (Nextcloud News) in der Lesestube (Build 385)

- Einstieg: Zeitungs-Symbol (`pdf-news-btn`) ganz rechts in der Kopfzeile der Lesestube (auch im leeren Zustand oben rechts) → `NewsPage`.
- Zugang: dieselben Nextcloud-Daten wie sonst (Basic-Auth) gegen `/index.php/apps/news/api/v1-3/…` (`NewsApi`). Nichts über Fremddienste.
- Aufbau: Ordner und Feeds kommen vom Server (Ordner aufklappbar, Feeds ohne Ordner darunter), „Alle ungelesenen“, „Mit Stern“, Ungelesen-Zähler. Artikelliste mit Titel, Quelle, Datum, Textanfang; Gelesene lassen sich einblenden; „Mehr laden“.
- Artikel: Vorschau aus dem Feed-Text (`NewsHtml`: Absätze, Listen, Bilder; keine Skripte, Bilder nur https). „Im Browser öffnen“ nur auf Knopfdruck (Standardbrowser). Öffnen markiert als gelesen, Stern und „ungelesen“ per Symbol; wird mit dem Server abgeglichen.
- Feeds: „+“ legt einen Feed an (optional in einem Ordner; der Server lädt den Feed), Menü am Feed: Webseite öffnen, löschen (mit Rückfrage, löscht auch die Artikel auf dem Server). 
- Zwischenspeicher: Datei `news_cache.json` (Ordner, Feeds, bis zu 100 Artikel je Liste, 8 Listen, Text je Artikel auf 20.000 Zeichen gekürzt). Ohne Netz erscheint der letzte Stand mit Hinweis; Anlegen/Löschen sind dann gesperrt.
- UNSICHER (nicht gegen einen echten Server getestet): genaue Antwortfelder der News-App 25 auf Nextcloud 28; die schreibenden Aufrufe (gelesen/Stern) senden PUT und weichen bei 404/405 auf POST aus, weil Doku und Routen sich widersprechen.
- Nicht dabei: Podcasts/Anhänge, Übernahme in die Merkliste.

## Nachrichten: Verwaltung und „alle gelesen“ (Build 386)

- Ordner: „Ordner anlegen“ in der Kopfleiste, Menü am Ordner: alle als gelesen markieren, umbenennen, löschen. **Die News-App löscht beim Ordner auch alle Feeds darin samt Artikeln**; der Dialog nennt die Zahl der Feeds, verschieben geht vorher.
- Feed-Menü: alle als gelesen, umbenennen, in anderen Ordner (oder „ohne Ordner“) verschieben, Webseite öffnen, löschen. Auch „Alle ungelesenen“ hat ein Menü „alle als gelesen“; die Artikelliste hat dafür das Symbol „doppelter Haken“. Alle Fälle fragen vorher nach und markieren bis zur neuesten bekannten Artikel-Id (`newestItemId` aus `/feeds`).
- Schreibende Aufrufe senden jetzt **zuerst POST** (so nennt es die aktuelle Doku für gelesen/verschieben/umbenennen/alle gelesen) und weichen bei 404/405 auf PUT aus; Ordner umbenennen zuerst PUT. Vorher war es umgekehrt. UNSICHER: nicht gegen deinen Server geprüft.
- Ungelesen-Liste: ein geöffneter, damit gelesener Artikel verschwindet nach dem Zurückgehen aus der Liste (mit „Gelesene zeigen“ bleibt er sichtbar).
- Tabelle: KI-Symbol in der Kopfleiste (Auswahl prüfen/erklären/Formel oder Tabelle erstellen).

## Build 388: KI-Formel, Tippstreifen-Blatt, News-Zähler, Text → Dokument
- Tabelle/KI: Aufgabe „Formel“ und „Fehler beheben“ liefern die Formel getrennt (kopieren oder direkt in die erste markierte Zelle einsetzen); „Erklären“ max. 5 Stichpunkte.
- Taschenrechner: Tippstreifen in vorhandener Tabelle immer in eigenem Blatt „Tippstreifen“ (bei Bedarf nummeriert).
- Nachrichten: Zähler (ungelesen) je Feed/Ordner/Gesamt, Badge am News-Symbol der Lesestube, Listenkopf „n ungelesen“ bzw. „Nichts Ungelesenes“. Die News-API liefert nur Ungelesen-Zahlen, keine Gesamtzahl je Feed.
- Artikel: Text markieren (oder nichts markieren = ganzer Artikel) → Symbol „In Dokument“ → vorhandenes oder neues Dokument, mit kursiver Quellenzeile.

## Widget-Dashboard (Startseite, Phase 1)

- Startseite = frei gestaltbares Raster (Spalten: ≥1200 dp → 12, 600–1199 → 8, <600 → 4; Zeilenhöhe 80 dp, Seite scrollt vertikal).
- Normalmodus: nur Bedienen. Bearbeiten: Langdruck auf freie Fläche/Widget oder Stift-Button. Verschieben/Größe per Raster-Einrasten, andere Widgets weichen aus (keine Überlappung). „+" öffnet die Galerie, Löschen mit 5-s-Rückgängig, „Fertig" speichert, „Auf Standard zurücksetzen" im Menü.
- Widgets Phase 1: Zuletzt geöffnet, Favoriten, Termine, Aufgaben, Monatskalender (Tag filtert Termine), Kontakt-Favoriten, Anrufe. Zentrale Registry: `lib/pages/home/dash/dash_registry.dart`.
- Speicherung lokal pro Gerät und Ausrichtung (`stows.dashLayouts`, Schlüssel `q<spalten>`/`h<spalten>`), JSON mit `schemaVersion`; defekte/unbekannte Einträge werden übersprungen. Kein Nextcloud-Sync.
- Tests: `test/dash_layout_test.dart`, `test/dash_grid_test.dart`, `test/dash_golden_test.dart`. Golden-Bilder enthalten das Tagesdatum und werden daher nicht als Referenz committet; CI legt sie im Branch `dash-goldens` ab (Artifact-Download ist aus der Agent-Umgebung gesperrt).
- Offen: Löschen-Button überdeckt im Bearbeitungsmodus den „›"-Pfeil des Monatskalenders; Phase 2 (News, Dokument/Tabelle, Tagesübersicht) und Phase 3 (Kino) warten auf Freigabe.

## Dashboard Phase 2/3 und Tagebuch-Erweiterungen

- Ziehen: Stift/Maus sofort, Finger nach ~0,2 s Halten (sonst scrollt die Seite); Größen-Griff 22 dp vom Rand, damit der Scrollbalken nicht stört (`_DragZone` in `dash_grid.dart`).
- Phase 2 Widgets (`dash_widgets.dart`): Tagesübersicht, Lesestube-News (aus dem News-Zwischenspeicher, optional Abruf), Dokument, Tabelle (optional Zellbereich, lädt bei Speichern neu).
- Phase 3 Kino (`dash_kino.dart`): nutzt die Kino-Bibliothek (SAF-Ordner, Positionen). Tippen startet stumm, Auto-Freigabe bei nicht sichtbar / Bearbeiten / Hintergrund / anderem Video, Doppeltipp Vollbild, Wischen zurück. Player: `video_player` (auf Android ExoPlayer). Formate werden nach Endung eingestuft (`kino_formats.dart`).
- Tagebuch: Zurück-Pfeil schließt nach dem Speichern direkt (`_saveThenLeave`); Frontkamera vorgewählt (Extras an die Kamera-App, Umschalten möglich); Videos bis 120 s als `<Eintrag>.videoN.mp4` neben dem Eintrag; PDF-Export Monat / komplett / je Tag (`diary_export.dart`), Fotos der Bildleiste als Fotoseite, Videos nicht im PDF.

### Nachtrag: Tagebuch-Videos sichtbar, Fotos umsortieren, News-Artikel
- Video aufnehmen: Kamera-Symbol in der Editor-Leiste jedes Tagebucheintrags und Symbol „Video aufnehmen" in jeder Kachel der Tagebuchliste (nicht mehr nur im ⋮-Menü).
- Foto-Leiste: Foto ca. 0,5 s halten, dann ziehen. Die Reihenfolge steckt in den Bild-IDs (`EditorImage.reorderStrip`); das erste Foto ist das Vorschaubild der Liste (`Diary.photoPreview` nimmt die kleinste ID).
- News-Widget: Tippen öffnet den angetippten Artikel (`NewsArticlePage`), nicht mehr nur die News-Seite.
- Größen-Griff am Widget: 68 px Trefferfläche statt 56 px.

### Nachtrag: eigene Kamera, verschlüsselte Videos, Medien-Übersicht
- **Kamera im Tagebuch** (`lib/pages/camera/`): eigene Kamera-Seite über das Paket `camera` (CameraX). Startet immer mit der Frontkamera, Umschalter vorhanden. Grund: manche Hersteller-Kameras ignorieren die Selfie-Vorgabe per Intent. Foto: 1080p ohne Ton; Video: 720p, 3 Mbit/s, höchstens 120 s (ca. 3 MB pro Minute). Außerhalb des Tagebuchs bleibt die Systemkamera.
- **Verschlüsselung**: `.mp4` und `.m4a` gehören jetzt zu den lokal verschlüsselten Dateitypen (`LocalCrypto`, Format FDL1). Die Umwandlung bestehender Dateien übernimmt `LocalMigration`.
- **Nextcloud**: Videos und Sprachnotizen gehen in der lokalen Verschlüsselung (FDL1) unverändert zum Server und zurück (`SaberSyncInterface.readLocalFile/writeLocalFile`). Das vermeidet ein zweites Ver-/Entschlüsseln im Hauptthread. Zeitgrenze für Medien 15 min statt 2 min. Grenze: Der Pfad ist an diese Dateien nicht gebunden (wie bei der lokalen Verschlüsselung); wer den Server beherrscht, könnte zwei Mediendateien vertauschen, aber nicht lesen. Ganze Datei liegt beim Übertragen im Arbeitsspeicher (bei 3 MB/min unkritisch, ältere große Videos könnten Probleme machen).
- **Wiedergabe**: Entschlüsselung in eine Zwischendatei im Cache, die beim Verlassen der Seite und beim Öffnen des Tagebuchs gelöscht wird.
- **Tagebuchliste**: unter jedem Eintrag stehen Videos und Sprachnotizen als Uhrzeit-Chips (Tippen = Abspielen). Schnellaufnahmen ohne Notiz hängen am ersten Eintrag desselben Tages.
- **Leiste im Editor** (`DiaryPhotoLayer`): Fotos, Videos und Sprachnotizen des Eintrags stehen oben in einer Leiste (Fotos zuerst, nur sie lassen sich umsortieren). Video-/Audio-Kacheln: Tippen = abspielen, kleines ✕ = löschen (mit Rückfrage, löscht auch auf dem Server). Fotos löschst du über die vergrößerte Ansicht.
- Oben in der Editor-Leiste: Video-Knopf und Mikrofon-Knopf; die Sprachaufnahme ist im Tagebuch nicht mehr im ⋮-Menü.
- **Hintergrund = Stopp**: Geht die App in den Hintergrund (`hidden`/`paused`), endet eine Sprachaufnahme sofort (wird gespeichert) und die Wiedergabe stoppt; die Kamera-Seite beendet eine laufende Videoaufnahme (das Aufgenommene bleibt) und schließt sich. Nur kurz „inaktiv" (z. B. Berechtigungsfenster) stört nicht.
- **Schnellaufnahmen** (Mikrofon der Startseite, Aufnahmen ohne Notiz) erscheinen nicht mehr im Tagebuch. Sie haben in den Notizen den Reiter „Sprachnotizen" (Leiste neben „Schnellnotiz").
- **News mit Bildern** (Lesestube und Startseiten-Widget): Vor jedem Artikel steht ein Vorschaubild. Reihenfolge: `mediaThumbnail` des Feeds, Bildanhang (`enclosureLink` mit Bild-MIME), sonst das erste Bild im Artikeltext (ohne 1-Pixel-Zählbilder). Artikel ohne Bild bleiben wie bisher. Die Bilder werden erst beim Anzeigen von der Seite des Feeds geladen (die Seite sieht deine IP-Adresse, wie beim Öffnen des Artikels); es gibt keinen Bild-Zwischenspeicher auf der Platte.

## Benachrichtigungen (Termine, Aufgaben, News)

- **Paket**: `flutter_local_notifications` + `timezone`; Android: `POST_NOTIFICATIONS`, `RECEIVE_BOOT_COMPLETED`, `USE_EXACT_ALARM` (ab Android 13) bzw. `SCHEDULE_EXACT_ALARM` (bis 12), Desugaring in `build.gradle.kts`, drei Empfänger im Manifest (geplante Meldungen, Neustart, Schaltflächen). Ohne Erlaubnis für exakte Alarme fällt Feder auf ungefähre Zeit zurück.
- **Einstellungen** (Einstellungen → „Benachrichtigungen“, alles zunächst aus): Termine (Vorlauf 5/15/30/60 Min.), Aufgaben-Fälligkeit, neue News, „Testmeldung senden“. Die Android-Erlaubnis wird beim Einschalten abgefragt.
- **Quelle** sind die Kalender und Aufgabenlisten, die auf der Startseite gewählt sind (`stows.dashCalendars`/`dashTaskLists`), also Nextcloud (CalDAV). Planung 14 Tage voraus, höchstens 60 Erinnerungen (`ReminderPlanner`). Ganztägige Termine und Aufgaben ohne Uhrzeit melden sich um 8 Uhr; überfällige Aufgaben werden nicht erneut gemeldet.
- **Neu planen**: beim App-Start, bei jedem Laden der Startseite (aus demselben Stand, ohne zweiten Abruf) und alle 30 Minuten im Hintergrund (WorkManager-Auftrag `feder-notices`, nur mit Netz; Android erlaubt mindestens 15 Minuten). Verschobene/gelöschte/erledigte Einträge nimmt der nächste Lauf zurück.
- **News**: Sammelmeldung („3 neue Nachrichten“ mit Titelzeilen). Der erste Lauf meldet nichts (Rückstand). Zustand nur lokal in `notice_state.json` (Hintergrund-Isolate dürfen keine Einstellungen schreiben).
- **Abgleich zwischen Geräten**:
  - News: „gelesen“ liegt in der Nextcloud-News-App. Auf einem Gerät gelesene Artikel verschwinden beim nächsten Lauf (höchstens ~30 Min.) aus der Meldung der anderen; Schaltfläche „Gelesen“ markiert alle gemeldeten Artikel.
  - Aufgaben: „Erledigt“ in der Meldung schließt die Aufgabe in Nextcloud (wirkt überall, andere Geräte nehmen die Erinnerung beim nächsten Lauf zurück).
  - Termine: „OK“ oder Antippen schreibt den Schlüssel in `/_Meldungen/ack.<Gerät>.json` (je Gerät eine eigene Datei, wie bei den Favoriten; läuft durch den verschlüsselten Feder-Sync). Andere Geräte lesen die Dateien beim nächsten Planen. Einträge älter als 30 Tage werden vergessen.
  - Grenze (Fakt): Beide Handys melden einen Termin zur selben Zeit, es gibt keine zentrale Abstimmung in Echtzeit. Wegwischen allein wird von Android nicht gemeldet, nur „OK“/Antippen zählt als erledigt.
- Tests: `test/notices_test.dart` (Planung, Abgleich, News-Zustände mit Attrappe für die Plattform).
- Noch offen: Kalender als „vollwertiger Kalender“ (Wochen-/Tagesansicht, Bearbeiten, Serien) und Aufgabenverwaltung folgen in den nächsten Schritten.

## Kalender (Phase 1, Branch `feature/kalender`)

Rubrik „Kalender“ in der Navigation. Alles läuft innerhalb von Feder gegen den Nextcloud-Server (CalDAV).

- `lib/data/calendar/`: `cal_model` (Kalender, Dateien, Termine, Warteschlange), `ics` (Lesen/Schreiben; beim Ändern bleiben Teilnehmer, Erinnerungen und unbekannte Eigenschaften erhalten), `recurrence` (Serien: RRULE, EXDATE, RDATE, abweichende Instanzen), `cal_store` (Zwischenspeicher `calendar_cache.fdl` im App-Ordner, mit Feder-Verschlüsselung FDL1 sobald aktiv; wird nicht synchronisiert), `cal_transport` (CalDAV; für Tests austauschbar), `cal_repo` (Abgleich per CTag/ETag, Offline-Warteschlange, Konflikte).
- Änderungen gelten sofort lokal und werden bei Netz übertragen (`If-Match` mit dem ETag der Ausgangsfassung, neue Termine mit `If-None-Match: *`). Wurde der Termin inzwischen auf dem Server geändert (412), wird nichts überschrieben: Der Nutzer entscheidet („Meine behalten“ oder „Server-Stand übernehmen“).
- Hinweis „Auf dem Server liegen Kalenderdaten unverschlüsselt“ einmalig als Dialog und dauerhaft im Kalender-Auswahlblatt.
- Neue Termine bekommen eine UUID ohne Sonderzeichen als UID und Dateinamen `<UID>.ics`.
- Tests: `test/calendar_data_test.dart` (Fake-Server im Speicher, nur Beispieldaten).

### Kalender Phase 2

- Ansichten: Monat, Woche, Tag, Jahr, Agenda (`time_grid.dart`, `year_view.dart`). Termine im Raster lange drücken und ziehen (Verschieben, 15-Minuten-Raster, in der Woche auch über Tage), unten ziehen ändert die Dauer; lange auf freie Stelle drücken legt an.
- Serien: einzelne Wiederholung ändern (`RECURRENCE-ID`-Instanz) oder löschen (`EXDATE`), jeweils mit Abfrage „Nur diese / Ganze Serie“ (`Ics.overrideOccurrence`, `Ics.deleteOccurrence`).
- Suche: `CalRepo.search` über Titel, Ort und Notizen.
- Ebenen (`overlays.dart`, nur lesbar, lokal zwischengespeichert, nicht in Nextcloud): Feiertage Rheinland-Pfalz (berechnet, Ostern nach Gauß), Gamescom (feste Liste bekannter Messewochen: 2026, 2027), FC St. Pauli (OpenLigaDB `bl1`/`bl2`/`dfb`, Saison wechselt im Juli; Ergebnis steht nach dem Spiel im Titel; bei laufendem Spiel alle 10 Minuten, sonst alle 12 Stunden neu geholt, nur wenn der Kalender geöffnet/abgeglichen wird), eigene Abos mit ICS-Adresse.

## Kalender (Phase 3: Erinnerungen, Branch `feature/kalender`)

- **Tagesansicht-Fehler (Fakt, Ursache):** Termine kurz vor Mitternacht (z. B. 23:55) ragten mit ihrer Mindesthöhe über die 24-Stunden-Fläche hinaus und waren abgeschnitten und nicht antippbar. Jetzt 64 px Luft unten (`TimeGrid.bottomPad`).
- **Erinnerungen je Termin (VALARM):** `CalEvent.alarms` / `DavEvent.alarms` = Minuten vor Beginn (negativ = danach; ganztägig: Bezug 00:00). Gelesen werden relative Auslöser (`TRIGGER`, auch `RELATED=END`); absolute Zeitpunkte werden übergangen, aber beim Ändern nicht angefasst. `EventEdit.alarms`: `null` = bestehende VALARM unverändert lassen, Liste = ersetzt alle (leer = keine).
- **Editor:** Abschnitt „Erinnerungen“ mit Voreinstellungen (zum Beginn … 1 Woche vorher; ganztägig: Uhrzeit am Tag/Vortag). Neue Termine bekommen die Standard-Erinnerung `stows.calendarDefaultAlarm` (15 Min.; -1 = keine). Eine Einstellung dafür in der Oberfläche gibt es noch nicht.
- **Planung:** `ReminderPlanner` erzeugt je VALARM eine Meldung (Schlüssel `…|a<Minuten>`); Termine ohne eigene Erinnerung verhalten sich wie bisher (globaler Vorlauf). Neu planen: App-Start, Hintergrundlauf alle 30 Min., und nach jedem Kalender-Abgleich mit Änderungen (`CalRepo.afterSync`).
- **Meldung:** Schaltflächen „OK“ und „10 Min.“ (Schlummern: gleiche Meldung in 10 Minuten, nicht bestätigt).
- **Unsicher:** ob der Server bei `c:expand` die VALARM mitliefert (sabre/dav tut das nach Kenntnis, nicht am Gerät geprüft). Fehlt sie, greift der globale Vorlauf.

## Kalender (Phase 4: Erinnerungen an Notizen, Branch `feature/kalender`)

- **Zweck:** Ein Notizbuch, eine Seite oder ein mit dem Lasso markierter Bereich bekommt eine Erinnerung (einmalig oder als Wiedervorlage: alle N Tage/Wochen/Monate/Jahre). Antippen der Meldung öffnet die Notiz an der Stelle (Seite und Höhe des markierten Bereichs). Gilt auf allen Geräten; bleibt komplett in Feder (nichts davon auf dem Nextcloud-Kalender).
- **Ablage/Abgleich:** `lib/data/notify/note_reminders.dart`. Jedes Gerät schreibt nur `/_Meldungen/rem.<Gerät>.json` (gesamter bekannter Stand), liest die der anderen; je Kennung gewinnt der Eintrag mit der neueren Änderungszeit (`t`). Löschen = Markierung `x`, 60 Tage aufbewahrt. Läuft durch den normalen verschlüsselten Feder-Sync.
- **Planung:** `Notices.planNotes()` (lokal, ohne Netz) plant bis zu 30 Auslösungen der nächsten 14 Tage; Schlüssel `r:<Kennung>|<Zeit>`; „OK“ bestätigt die Auslösung auf allen Geräten (`NoticeAck`), „10 Min.“ schiebt sie. Neu geplant bei: App-Start, Hintergrundlauf (30 Min.), Anlegen/Löschen/Ändern, Eintreffen einer Datei eines anderen Geräts.
- **Bedienung:** Glocke in der Editor-Leiste (Notizbuch/aktuelle Seite); Glocke in der Lasso-Auswahlleiste (markierter Bereich); Liste aller Erinnerungen im Kalender oben (Glocke) mit Öffnen/Löschen.
- **Umbenennen/Verschieben** einer Notiz nimmt die Erinnerungen mit (`NoteReminders.moved`), wie bei den Favoriten. Löschen einer Notiz entfernt die Erinnerung nicht; sie führt dann ins Leere.
- **Unsicher:** Das Scrollen zur Höhe (`initialY`) ist nur für „Seiten untereinander“; im seitlichen Blättern öffnet es die Seite. Genauigkeit am Gerät noch nicht geprüft. Geräte, die offline sind, erfahren Änderungen erst nach dem nächsten Abgleich.

## Navigation (Phase 4b, Branch `feature/kalender`)

- **Obere Leiste auf allen Seiten:** `lib/components/navbar/global_nav.dart` legt `TopAdwaitaNavbar` über den Navigator der App (Builder in `DynamicMaterialApp`). Auf Startseiten (`/home/…`) gilt weiter deren eigene Leiste; auf jeder anderen Seite (Notiz, Split, Suche, Dokument, Tabelle, Lesestube, PDF, Kino-Details, Rechner …) kommt die globale. **Maßgeblich ist die oberste Seite des Navigators** (`NavTopObserver`, in `GoRouter.observers`), nicht die Router-Adresse: `context.push`/`Navigator.push` ändern die Adresse nicht (Fehler in Build 437). Dialoge und Menüs zählen nicht. Der markierte Reiter folgt dem Seitennamen (`navIndexFor`, -1 = keiner, z. B. Kino ohne Bibliothek). Nicht auf Login/Protokoll, in Kamera und Film-Vollbild (`NavSuppress`) und im Editor-Vollbild.
- **Schmaler:** Höhe 46 px + Statusleiste (vorher ca. 70).
- **Einstellung** „Obere Leiste auf allen Seiten“ (`stows.navBarMode`): 0 Aus, 1 An (Pfeil unter der Leiste und Strg+Umschalt+M klappen ein/aus, `navBarCollapsed`), 2 Dauerhaft (nicht ausblendbar). Eingeklappt bleibt ein schmaler Griff oben. Standard: An. Die Einstellung betrifft nur die Seiten außer den Startseiten.
- **Speichern:** Wechsel über die Leiste ruft zuerst `NavGuard.confirmLeave()`. Der Notiz-Editor speichert dabei (`_navGuard`); misslingt es, bleibt man dort. Dokument- und Tabellen-Editor speichern beim Schließen selbst.
- **Technik (Fakt):** Die Leiste sitzt über dem Navigator, hat daher ein eigenes Overlay und Material (`_BarHost`); sonst schlagen Hinweisfenster und Tippen fehl.
- **Dashboard:** Die Reihe „Tagebuch … Rechner“ unter dem Datum ist entfernt.


## Dashboard: Notiz-Erinnerungen (Phase 4c)

- Karte `DashTypes.notizErinnerungen` (`lib/pages/home/dash/dash_note_reminders.dart`), über die Galerie hinzufügbar (nicht in den Standard-Layouts). Zeigt alle Notiz-Erinnerungen: Fälliges (einmalig, bis 14 Tage zurück) zuerst, dann nach nächster Zeit. Tippen öffnet die Notiz an der Stelle; Symbol oben rechts öffnet die volle Liste.

## Gemeinsame Erinnerungsliste und Weiter-Erinnerungen (Phase 4d / A)

- **Reiter „Erinnerungen“** (`HomePage.remindersSubpage`, `NoteRemindersPage`) und Dashboard-Karte (`RemindersCard`, Typ `notiz_erinnerungen`, wird einmalig je Layout angehängt, `stows.dashNoteRemOffered`) zeigen dieselbe Liste: `buildReminderEntries` (`lib/data/notify/reminder_entries.dart`). Arten: Notiz, Aufnahme, Termin, Aufgabe; Filter-Chips in der Seite. Fälliges (einmalig, bis 14 Tage zurück) zuerst, dann nach Zeit.
- **Aufnahmen:** `NoteReminder.kind = 'v'` (JSON `kd`), Pfad = Sprachnotiz-Datei. Menü „Erinnerung …“ in der Aufnahmenliste (`voice_sheet.dart`); Umbenennen/Verschieben/Archivieren nehmen die Erinnerung mit, Löschen entfernt sie. Tippen öffnet das Aufnahmen-Fenster der Notiz (bzw. Schnellaufnahmen).
- **Termine/Aufgaben:** nur gelesen. `Notices.planCalendar` legt die geplanten Meldungen in `notice_state.json` unter `cal` ab (`calendarCache()`); die Liste braucht kein Netz. Aufgaben ohne Fälligkeit und Termine ohne Erinnerung erscheinen nicht. Tippen öffnet den Kalender-Reiter.
- **Weiterschauen/Weiterlesen:** `ResumeReminders` (`resume_reminders.dart`): täglich 20:00 je angefangenem Film/Serie/PDF (höchstens 5 je Tag, 14 Tage voraus, Meldungsschlüssel `w:`), bis fertig oder abgeschaltet. Abschalten: Schaltfläche in der Meldung, Menü der Dashboard-Kachel, PDF-Menü; Datei `/_Meldungen/resume.<Gerät>.json` (je Schlüssel gewinnt der neuere Stand). Neuplanung nur in der laufenden App (Timer 30 s nach Änderung von Kino/PDF).
- **Kino:** `KinoProgress.isDone`: letzte 3 %, bei Filmen ab 30 Min. zusätzlich die letzten 3 Minuten (vorher galten kurze Videos sofort als gesehen). Leiste im Player nur im Querformat (Vollbild) weg.

- **Sprung zur Notizseite (Build 449):** `_jumpToY` setzt das Ziel wiederholt (bis ca. 6 s), bis die Ansicht dort steht; die Ansicht klemmt die Verschiebung sonst auf die Höhe des bisher aufgebauten Inhalts (Seite 30 -> 13). Auch Erinnerungen ohne Bereich laufen darüber.
- **Termin/Aufgabe antippen:** `CalendarFocus.pending` (Tag aus dem Meldungsschlüssel, `reminderFocusFromKey`) öffnet den Kalender an diesem Tag.
- **Schnellaufnahmen:** täglich 19:00 (`ResumeReminders.voiceHour`), nur ohne Notiz und nicht archiviert, höchstens 5 je Zeitpunkt. Schlüssel `v:<Aufnahmezeit ms>` bleibt beim Umbenennen/Archivieren gleich. Abschalten: Schaltfläche in der Meldung oder Aufnahmen-Menü.


## Aufgabenverwaltung (Phase 5a)

- **Modell:** `DavTask` (`nextcloud_dav.dart`) trägt zusätzlich UID, Beschreibung (DESCRIPTION), Beginn (DTSTART), Fortschritt (PERCENT-COMPLETE), Tags (CATEGORIES), Wiederholung (RRULE), Erinnerungen (VALARM, Minuten vor Fälligkeit/Beginn), Oberaufgabe (RELATED-TO;RELTYPE=PARENT) und Verweise (ATTACH). Lesen: `parseTasks`; Schreiben: `taskEditProps` + `editComponent` + `replaceTaskAlarms` (`saveTask`/`addTask`). Zeiten werden als schwebende Ortszeit geschrieben. Nicht angefasste Eigenschaften bleiben beim Speichern erhalten.
- **Wiederkehrende Aufgaben:** Erledigen schiebt Fälligkeit/Beginn auf den nächsten Termin (`TaskRepeat.next`, Teilmenge: täglich, wöchentlich mit Wochentagen/Intervall, monatlich, jährlich, UNTIL), statt die Aufgabe abzuschließen. Unbekannte Regeln werden normal abgeschlossen.
- **Texterkennung:** `TaskTextParser` übernimmt Datum, Uhrzeit, Dringlichkeit („dringend“, „wichtig“, „unwichtig“ …) und `#Tags` aus dem Titel in die Felder und entfernt sie aus dem Titel. Läuft im Editor beim Verlassen des Titelfelds und beim Speichern; manuell gesetzte Felder werden nicht überschrieben.
- **Editor:** `showFullTaskEditor` (`lib/components/tasks/task_editor.dart`), `showTaskEditor` im Dashboard verweist darauf. Unteraufgaben werden beim Speichern der neuen Aufgabe mit angelegt.
- **Aufgaben-Seite:** `TasksPage` (Symbol „Aufgaben“ in der Kalender-Kopfzeile): Filter Alle/Heute/Überfällig/7 Tage/Ohne Datum, Listen- und Tag-Filter, Suche, Sortierung (`TaskView`, `lib/data/tasks/task_view.dart`), Unteraufgaben eingerückt, Fortschrittsbalken.
- **Erinnerungen:** `ReminderPlanner` plant je Aufgaben-Erinnerung eine Meldung (Schlüssel `t:<Adresse>|<Fällig ms>|a<Minuten>`).
- **Feder-Verweise:** `FederLink` (`lib/data/feder_link.dart`), URI `feder://open?path=<Pfad>&p=<Seite ab 0>&y=<Höhe>`; Art (Notiz, Tagebuch, Dokument, Tabelle) ergibt sich aus dem Pfad. Auswahl: `pickFederLink`; Antippen öffnet den Inhalt in Feder. Dasselbe Format ist für Termine vorgesehen.
- **Sprache zu Aufgabe:** `SpeechChannel.kt` (Android `SpeechRecognizer`, Offline bevorzugt) → `Speech.listen` → `captureTaskByVoice`: gesprochener Text landet im Aufgaben-Editor und wird dort wie getippter Text erkannt. Einstieg: Plus-Menü der Startseite und Mikrofon in der Aufgaben-Seite.

### Aufgaben: Ergänzungen (Unteraufgaben, Anhänge, Farben)

- **Unteraufgaben:** beliebig tief (`TaskNode`-Baum in `TaskView.arrange`), Aufgaben-Seite mit Zuklappen, Zähler und Schnell-Hinzufügen (Titel, optional Datum/Uhrzeit; Datum/Zeit im Satz werden erkannt). Startseiten-Karte hängt Unteraufgaben eingerückt unter die Hauptaufgabe, auch ohne eigenes Datum. Im Editor vorgemerkte Unteraufgaben bekommen erkanntes Datum; Antippen ändert es.
- **Anhänge vom Gerät:** `Attachments` (`lib/data/attachments.dart`): Datei → `/Anhänge/<Zeit> - <Name>.fatt`, lokal verschlüsselt (`LocalCrypto`, Endung `.fatt` wie Medien: unverändert verschlüsselt zur Nextcloud). Verweis als `feder://open?path=…`. Öffnen (`openAttachment`, `lib/pages/attachment_viewer.dart`): Bilder und PDFs im eigenen Betrachter (pdfrx), `.docx`/`.xlsx` als importierte Kopie im Dokument-/Tabellen-Editor (unter `Anhänge`), sonst Android-App.
- **Farben:** `DavTask.color` / `DavEvent.color` (ICS `COLOR`, `#RRGGBB`), Listen-/Kalenderfarbe aus `calendar-color` (nur Anzeige: `listColor`, `calendarColor`, `shownColor`). `ColorDots` im Aufgaben-Editor.
- **Kalenderauswahl:** `fetchCollections(NcKind.event)` nimmt jede Sammlung vom Typ Kalender auf, deren Komponentenliste VEVENT enthält oder fehlt (Vermutung: manche Server liefern die Liste nicht); reine Aufgabenlisten bleiben draußen. Abonnierte Kalender erscheinen in der Quellenauswahl; als Ziel für neue Termine werden sie ausgelassen.
- **PDF-Anhang → Lesestube:** Im Anhang-Betrachter legt „In Lesestube übernehmen“ eine Kopie im gewählten Bibliotheksordner ab (`PdfLabNative.createIn`, Speicherzugriffsframework).

### Kalender-Umbau (Teil 1)

- **Termin-Farbe und Verknüpfungen:** `EventEdit.color/editColor/links`, `CalEvent.links`; ICS `COLOR` und `ATTACH:feder://…` (andere Anhänge bleiben beim Ändern erhalten). Im Termin-Editor `ColorDots` und `LinksSection` (Feder-Inhalte verknüpfen, Datei anhängen).
- **Startseite:** Plus-Menü: „Neuer Termin“ und „Neue Aufgabe“ (der zwischenzeitliche Kombi-Eintrag „Kalender und To-Do“ wurde wieder entfernt); „Neuer Termin“ und Termin ändern öffnen den vollen Kalender-Editor (`EventEditorPage`), solange der Kalenderspeicher einen beschreibbaren Kalender kennt, sonst der einfache Editor. Auswahldialog zeigt die Farbe je Kalender/Liste.
- **Aufgaben im Kalender:** Modus „Beides“ bzw. „To-Dos“ (Kalender/To-Do-Blatt). `TaskLayer` macht offene Aufgaben mit Datum zu Pseudo-Terminen (nur Anzeige); Antippen öffnet Aufgaben-Blatt (Ändern/Erledigt), Ziehen ändert die Fälligkeit.
- **PDF-Anhang → Lesestube:** Kopie in einen frei wählbaren Ordner der Bibliothek; Vorschlag ist der Unterordner „Anhänge“ (wird bei Bedarf angelegt), dazu Hauptordner und alle Unterordner (`listDirs`, Tiefe 4).
- **Kalender/To-Do-Zeile:** Unter der Leiste der Kalenderansicht öffnet „Kalender/To-Do · Modus“ ein Blatt: Modus (Termine / Beides / To-Dos, `calendarMode`), Kalender und Aufgabenlisten (`calendarTaskLists`, leer = alle) ein- und ausblenden, Zugang zur Aufgabenverwaltung. Das Antipp-Blatt eines Termins zeigt Farbe und Verknüpfungen (öffnen in Feder).

### Android-Widgets: Aufgaben, Termine, Agenda

- Drei Homescreen-Widgets (`TasksWidget`, `EventsWidget`, `AgendaWidget`, Datei `AgendaWidgets.kt`), je eine scrollbare Liste mit Farbbalken. Die Startseite übergibt nach jedem Abruf Titel, Zeittext und Farbe (`AgendaWidget.push` in `lib/data/agenda_widget.dart`, Kanal `de.luckykvd.feder/widget`, Methode `setAgenda`). Das Widget fragt selbst nichts ab und zeigt, was die Startseite zuletzt geladen hat.
- Agenda: Termine und Aufgaben mit Datum gemischt nach Zeit; Aufgaben-Widget: Aufgaben nach Fälligkeit, undatierte am Ende; Unteraufgaben erscheinen nicht.
- Daten liegen unverschlüsselt im privaten App-Speicher (Android-Widgets können nicht entschlüsseln). Ein Tipp öffnet Feder.

### Nachbesserungen (Widgets, Auswahl, Start, Suche, Erinnerungen, Akku)

- **Widgets:** (Stand früher: feste Zeilen, siehe unten „Scrollbare Widgets“ für den aktuellen Aufbau.) Die Startseite schickt ihren Stand auch beim Start aus dem Zwischenspeicher.
- **Kalender/To-Do-Blatt:** Aufgabenlisten: eigene Auswahl (`calendarTaskLists`, `-` = keine), sonst die der Startseite, sonst alle. Je Kalender lässt sich die Standard-Erinnerung für neue Termine einstellen (`CalAlarmDefaults`, `calendarAlarmByCal`); der Termin-Editor übernimmt sie beim Wechsel des Kalenders.
- **Termin-Editor von der Startseite:** Der Kalenderspeicher wird vorher geladen und bei Bedarf abgeglichen; der Termin wird über Pfad, sonst Titel und Beginn gefunden. Der einfache Editor greift nur noch, wenn kein beschreibbarer Kalender bekannt ist.
- **PDF → Lesestube:** ein Dialog mit allen Lesestuben-Ordnern und ihren Unterordnern (bis zwei Ebenen, höchstens 150).
- **Start:** Die volle Einblendung (Credits) kommt einmal am Tag (`splashDay`); sonst nur Logo und Name, bis entsperrt ist, danach sofort weg. Ohne Sperre und am selben Tag entfällt sie ganz.
- **Kalender-Suche:** Stichwort mit Zeitraum (von–bis), auch nur Zeitraum; mit Aufgaben-Ebene.
- **Erinnerungen (Glocke):** Neue Art „Weiterschauen/-lesen“ (angefangene Filme und PDFs, täglich 20:00) mit Abschalten. Die Meldungs-Erlaubnis wird einmalig erfragt, sobald es etwas zu melden gibt.
- **Akku-Check** (Einstellungen → Benachrichtigungen): zeigt Hintergrundaktivität von Feder und Android-Status (Optimierung, Einschränkung, Standby-Gruppe, Meldungs-/Wecker-Erlaubnis), Prüfintervall der Meldungen wählbar (30 Min. bis 12 Std.), Knöpfe zu den Android-Seiten. Den eigenen Verbrauch kann eine App nicht auslesen.

## Nachbesserungen (Anmeldung, Erinnerungen, Navigation)

- Die Startseite, die Aufgabenliste, der Kalender-Abgleich und die News warten jetzt, bis die gespeicherten Zugangsdaten gelesen sind, bevor sie „nicht angemeldet“ melden.
- „Weiterschauen/-lesen“: Der zuletzt geplante Stand wird gespeichert; ein seltener Hintergrundlauf (alle 12 Stunden, wenn keine andere Meldungsart an ist) verlängert den Vorrat, auch wenn Feder länger nicht geöffnet wurde.
- Terminmeldungen mit Ort haben die Schaltfläche „Navigation“ (öffnet die Karten-App mit dem Ort als Ziel).

## Nachbesserungen (Intervalle, Netz, Favoriten, Android-Kalender)

- Prüf- und Sync-Intervalle: 5 Min., 15 Min., 30 Min., 1, 2, 3, 5, 10 Std., einmal am Tag. Android erlaubt wiederkehrende Hintergrundarbeit frühestens alle 15 Minuten; „5 Min.“ gilt für die Meldungsprüfung nur bei geöffneter App.
- Schalter „Mobile Daten“ und „Roaming“ für die Hintergrundläufe (Sync, Meldungsprüfung), in Akku-Check.
- Favoriten-Leiste: PDFs und angefangene Filme lassen sich per langem Drücken entfernen; ganz gelesene PDFs verlassen die Favoriten automatisch, fertig geschaute Filme verschwinden aus der Leiste.
- Optional: Termine der Startseite in einen lokalen Android-Kalender „Feder“ spiegeln (Einweg, Lesen), damit Android Auto und andere Kalender-Leser sie zeigen.
- Entfernt: Kalender-Labor, PDF-Labor, Blätter- und Lesestube-Protokoll-Export (das allgemeine Protokoll bleibt).

## Nachbesserungen (Widget-Zeilen, Navigation, Leiste)

- Android-Widgets: Das Zeilenlayout nutzte eine einfache `View`; Android-Widgets (RemoteViews) erlauben nur bestimmte Klassen, daher scheiterte das Laden. Jetzt `ImageView`.
- Navigation: Im Termin-Editor (Ort-Symbol), im Antippen-Blatt des Kalenders und in der Termine-Kachel der Startseite startet das Ortssymbol Google Maps.
- Favoriten-Leiste: bis zu 20 Plätze. Intervall-Auswahl beginnt bei 15 Minuten.

## Wetter und neues Widget-Design

- Wetter: Open-Meteo (kostenlos, ohne Schlüssel, Daten CC BY 4.0). Kopfzeile der Startseite zeigt Ort, Symbol, Temperatur und Regenwahrscheinlichkeit; Standort per Handy-GPS, Ortsname über den Android-Geocoder. Bei Terminen mit Ort erscheint Symbol und Temperatur (bis 15 Tage voraus) in Kalender, Startseiten-Kachel und Android-Widgets. Gesendet werden gerundete Koordinaten bzw. nur der Ortsname aus dem Termin. Zwei Schalter in den Einstellungen („Wetter“).
- Android-Widgets: Kopf mit Datum, Wetter, „+“ (neuer Termin bzw. neue Aufgabe) und Feder öffnen; Tagesüberschriften, farbige Zeitkachel, Ort und Wetter je Termin. Aktualisierung des Datums alle 30 Minuten.

## Scrollbare Widgets, Haken, Ortszeile

- Android-Widgets: Die Zeilen kommen jetzt aus einer scrollbaren Liste (`AgendaListService`, höchstens 120 Zeilen). Ein Tipp auf eine Zeile öffnet Feder (News: den Artikel im Browser).
- Haken im Aufgaben- und Agenda-Widget: Die Aufgabe verschwindet sofort aus dem Widget. Ein Hintergrundauftrag (Workmanager, braucht Netz) erledigt sie in Nextcloud; Auftragsname `feder-done|<Adresse>`, Dart-Seite `runWidgetDone`. Wiederkehrende Aufgaben werden dabei wie sonst auf den nächsten Termin geschoben. Schlägt der Auftrag fehl, wird er wiederholt; nach 15 Minuten ohne Erfolg erscheint die Aufgabe im Widget wieder.
- Startseite: Unter der Kopfzeile steht rechts der per GPS ermittelte Ort (Antippen öffnet die Wetter-Details). Mit ausgeschaltetem Wetter ist die Zeile weg.

## Wetterzeile, feineres Raster, Tagebuch-Ort

- Startseite: Ort (GPS), Wettersymbol, Temperatur und Regenwahrscheinlichkeit stehen gemeinsam in einer kleinen Zeile unter der Kopfzeile (rechtsbündig, Antippen öffnet die Wetter-Details). Auf dem Handy ist das Datum etwas kleiner.
- Raster der Startseite: Auf schmalen Bildschirmen (unter 600 dp, Handy hochkant) gibt es doppelt so viele Spalten (8 statt 4, `DashGrid.scaleFor`), Widgets lassen sich in halben Zellen verbreitern. Die Widgets selbst sehen ihre Größe in ganzen Zellen. Das bisherige Layout wird beim ersten Start übernommen (Schlüssel `h4` → `hf8`, Lage und Breite mal 2); breitere Bildschirme sind unverändert.
- Tagebuch: Der Eintrag-Ort (`….ort`) enthält jetzt optional `place` (Ortsname) und `wx` (Tageswetter: Code, Tiefst-/Höchstwert, Regenwahrscheinlichkeit). Beim Anlegen des heutigen Eintrags werden Ortsname und Wetter gleich mitgespeichert. Im Eintragsmenü: „Ort nachtragen/ändern …“ (Ortsname per Open-Meteo-Ortssuche oder „Standort jetzt“) und „Wetter des Tages zum Eintrag speichern“ für ältere Einträge mit Ort. Wetter: bis 90 Tage zurück aus der Vorhersage-API, weiter zurück aus dem Archiv (ohne Regenwahrscheinlichkeit). Gesendet werden gerundete Koordinaten bzw. der eingegebene Ortsname.

## Kontakte: Import, Favoriten, Organizer (Builds 483–492)
- **Import** (Kontakte → Abgleich → Import): Android-Kontakte (Google, Samsung u. a.) werden mit Vorschau und Fotos in ein Nextcloud-Adressbuch übernommen. Dubletten werden erkannt, DAVx5-Quellen sind vorab abgewählt.
- **Favoriten:** Stern pro Kontakt, Filter-Chip „Favoriten“, Mehrfachauswahl. Gespeichert wird als Kategorie „Favoriten“ in der Nextcloud-Karte, damit alle Geräte dieselben Favoriten sehen. Lokale Favoriten werden beim Start einmalig übernommen.
- **Organizer:** Ein gemeinsamer Reiter mit zweiter Zeile Kalender · To-Do · Kontakte · E-Mail (E-Mail noch Platzhalter). Die Umschaltung Termine/Beides/To-Dos liegt hinter dem Regler-Symbol im Kalender.
- **Zähler:** Roter Punkt an der Lesestube (ungelesene News); für E-Mail vorbereitet.
- **Schmale Notizrücken** in Favoriten/Zuletzt (Breite 40, Schrift 11).
- **Widget:** Aufgaben, die im Android-Widget abgehakt werden, übernimmt Feder beim Start/Fortsetzen nach, falls der Hintergrunddienst es nicht geschafft hat.
- **Wetter:** Protokoll mit Uhrzeiten je Schritt; Wiederholversuche beim Start (Ursache der Startverzögerung noch in Untersuchung).

## Post, Phase 1a: Server-Check (Branch `feature/post-1`)
- Organizer → Chip „E-Mail“ → „Server prüfen“. Liest TLS-Zertifikat, IMAP-CAPABILITY vor und nach der Anmeldung, NAMESPACE, Ordnerzahl und Sonderordner (SPECIAL-USE), QUOTA, SMTP-EHLO auf 465 und 587 inkl. Anmeldung, ManageSieve-Port 4190. Es wird keine Mail geöffnet.
- Zugangsdaten werden nicht gespeichert und nicht protokolliert. „Als Text kopieren“ ersetzt Server- und Benutzernamen durch `<verborgen>`.
- Neue Abhängigkeit `enough_mail` 3.0.0 (MPL-2.0, unverändert genutzt; MPL-2.0 ist ohne den Zusatz „Incompatible With Secondary Licenses“ mit GPL-3.0 kombinierbar, die Quelltexte tragen ihn nicht). Die Lizenz erscheint automatisch auf der Lizenzseite der App.
- `encrypt` entfernt: Es band pointycastle 3, `enough_mail` braucht pointycastle 4. Die Saber-Altentschlüsselung (nur Import) läuft jetzt direkt über pointycastle (AES-SIC/CTR + PKCS7, wie zuvor). Ein Test mit unabhängig berechneten Prüfwerten sichert ab, dass alte Saber-Dateien weiter lesbar sind.

## Post, Phase 1 (Branch `feature/post-1`, in `feature/kalender` übernommen)
- Konto anlegen (Anmeldung wird vor dem Speichern geprüft), Zugangsdaten nur im sicheren Speicher des Geräts.
- Verschlüsselte Mail-Datenbank: `sqlite3` mit SQLite3MultipleCiphers (Build-Hook, `hooks: user_defines`), Schlüssel per HKDF aus dem Hauptschlüssel (`feder-post-db-v1`). Fehlt die Verschlüsselungsbibliothek, wird die Datenbank nicht geöffnet.
- Ordner mit Sonderordnern, Kopfzeilen eines Zeitraums, Abgleich von Markierungen und gelöschten Mails, Lesen als Text, rote Zahl am Organizer.

## Post, Phase 2a (Branch `feature/post-2`)
- Zeitraum in Monaten (Konto), je Ordner erweiterbar: Am Listenende „Ältere Mails laden“ (+1/+3/+6/+12 Monate oder alle).
- Wischgesten, je Richtung wählbar (⋮ → Wischgesten): Verschieben, Archiv, Papierkorb, endgültig löschen, nichts. Ausgeführt wird erst nach Ablauf von „Rückgängig“ (5 s). Im Papierkorb bedeutet „Papierkorb“ endgültig löschen, mit Rückfrage. „Papierkorb leeren“ nur mit Rückfrage.
- Suche: sofort in den geladenen Kopfzeilen (Absender, Empfänger, Betreff); zusätzlich auf dem Server im aktuellen Ordner (auch ältere Mails, optional im Mailtext, neueste 200 Treffer, nicht gespeichert).
- **Unsicher:** Groß-/Kleinschreibung bei Umlauten in der lokalen Suche (SQLite LIKE unterscheidet nur ASCII nicht).

## Post, Phase 2b (Branch `feature/post-2`)
- Kontovorlagen GMX und Gmail (Server werden eingetragen, Hinweise zu IMAP-Freischaltung bzw. App-Passwort). Die SMTP-Daten werden erst mit dem Senden (Phase 4) wirklich genutzt.
- Sammeleingang: Bei mehreren Konten „Alle Posteingänge“ in der Kontoauswahl.
- Abruf im Hintergrund (WorkManager-Auftrag `feder-mail`, ⋮ → Abruf und Meldungen: aus, 15/30/60/180 Minuten). Es werden nur Posteingänge abgeglichen. Neue ungelesene Mails seit dem letzten Lauf ergeben eine Sammelmeldung (Kanal „E-Mail“); Absender/Betreff abschaltbar, auf dem Sperrbildschirm immer verborgen (`NotificationVisibility.private`). Der erste Lauf merkt sich nur den Stand. Antippen öffnet Organizer → E-Mail.
- Ordner verwalten (⋮): anlegen (oben oder als Unterordner), umbenennen, löschen mit Rückfrage. Sonderordner sind geschützt.
- Ordnerauswahl mit Suche; beim Verschieben stehen die fünf meistgenutzten Ziele oben (Zähler je Konto in der Mail-Datenbank).
- **Unsicher:** WorkManager-Abstände sind Mindestwerte; Android verschiebt Läufe bei Akkusparmodus.

## Post, Phase 3 (Branch `feature/post-3`)
- HTML-Mails: Bereinigung mit Positivliste (`mail_html.dart`, Paket `html`), Anzeige mit `flutter_widget_from_html_core` (ohne JavaScript, ohne WebView). Externe Bilder und CSS-`url()` nur nach „Laden“, Zählpixel (≤ 2 px) werden entfernt. `cid:`-Bilder werden aus der Mail eingebettet. Umschalter Text/formatiert.
- Links: Rückfrage mit Zieladresse und Hinweis bei http, Öffnen im externen Browser.
- Anhänge: Öffnen, Speichern unter, Teilen. Zum Öffnen/Teilen liegt die Datei kurz unverschlüsselt im App-Cache und wird beim Schließen der Mail gelöscht.
- Zwischenspeicher: ganze Mails verschlüsselt (`LocalCrypto`) auf der SD-Karte (sonst intern), Obergrenze wählbar (Standard 1 GB), älteste zuerst gelöscht; Mails über 25 MB werden nicht zwischengespeichert. Schlüssel enthält UIDVALIDITY. Offline lesbar.
- Ordnerbaum zum Auf- und Zuklappen (Trennzeichen je Ordner in der Datenbank), Filter Alle/Ungelesen/Gelesen/Markiert, Suche im Sammeleingang über alle Konten, Postfächer sortieren.

## Post, Phase 3b (Branch `feature/post-3`)
- Anhänge „In Feder öffnen“: PDF und Bilder im vorhandenen Anhang-Betrachter (`AttachmentViewerPage.bytes`, PDF auch in die Lesestube übernehmbar), Word/Excel als Feder-Kopie; andere Formate an eine App.
- Geöffnete Mail: Markieren, Als ungelesen, Verschieben, Papierkorb, Archiv, endgültig löschen. Löschen/Verschieben/Archiv laufen über die Liste mit „Rückgängig“.
- Büroklammer in der Liste: BODYSTRUCTURE beim Abgleich, für ältere Kopfzeilen einmalig nachgeholt (Spalte `attach`, Datenbank-Version 5).
- Je Konto abschaltbar, ob es im Sammeleingang erscheint.
- Offline: Die neuesten Mails je abgeglichenem Ordner (Standard 100, ⋮ → Zwischenspeicher) werden komplett und verschlüsselt vorgehalten, auch beim Hintergrundabruf für die Posteingänge. Nichts wird dabei als gelesen markiert (`BODY.PEEK[]`).

## Post, Phase 3c (Branch `feature/post-3`)
- `MailService` (Hauptprogramm): gleicht die Posteingänge selbstständig ab – 4 s nach dem Start, bei jeder Rückkehr in die App und alle 3 Minuten, unabhängig von der geöffneten Seite. Aktualisiert Zähler und Liste (`changed`) und meldet neue Mails, wenn Feder nicht im Vordergrund ist.
- Hintergrundauftrag `feder-mail`: beim App-Start mit `ExistingPeriodicWorkPolicy.keep` (Wartezeit beginnt nicht bei jedem Öffnen neu), bei geänderten Einstellungen `replace`. Der Merkstand für Meldungen wird schon beim ersten Abgleich im Vordergrund gesetzt, damit der erste Hintergrundlauf bereits melden kann.
- „Abruf und Meldungen“ zeigt den letzten Hintergrundlauf (Zeit, Anzahl neu, Fehler; in der Mail-Datenbank, weil der Hintergrund keine Einstellungen schreiben darf), prüft die Meldungserlaubnis und hat eine Testmeldung.

## Post, Phase 3d: Fehlerbehebung Hintergrund
- Ursache für „Letzter Hintergrundabruf: noch keiner“: Im WorkManager-Isolate wurde `Stows.markAsOnMainIsolate()` nie aufgerufen. Alle Einstellungen waren damit „volatile“ (weder gelesen noch geschrieben, laut stow-Dokumentation), also keine Konten und kein Schlüssel – der Lauf endete sofort. Jetzt wird die Markierung am Anfang von `executeTask` gesetzt (der WorkManager-Isolate hat Plugin-Zugriff). Betrifft auch den Meldungs-Lauf für Termine/Aufgaben/News.
- Meldungen über neue Mails kommen auch bei geöffnetem Feder, außer die Mail-Liste ist gerade sichtbar.

## Post, Phase 3e: Sofort-Abruf und Mehrfachauswahl
- Sofort-Abruf (⋮ → Abruf und Meldungen, Schalter): Vordergrunddienst über `flutter_foreground_task` 11 (MIT), Typ `remoteMessaging` (kein 6-Stunden-Limit wie `dataSync`, Start nach Neustart erlaubt). Je Konto eine dauerhafte IMAP-Verbindung auf den Posteingang mit IDLE (alle 25 Minuten erneuert; ohne IDLE alle 2 Minuten abfragen). Bei Ereignis: Abgleich, Offline-Kopien, Meldung, Nachricht an die App (Zähler/Liste). Wächter alle 60 s, Neuverbindung mit wachsender Wartezeit (15 s bis 5 min). Start nach Geräte-Neustart und App-Update. Dauerhafte Statusmeldung „E-Mail wird überwacht“ (eigener Kanal, ausblendbar). Läuft der Dienst, meldet der App-interne 3-Minuten-Abgleich nicht zusätzlich.
- Mehrfachauswahl: lang drücken; danach Antippen wählt aus. Leiste: Alle, gelesen/ungelesen, markieren, verschieben (nur innerhalb eines Postfachs), Papierkorb, Archiv, endgültig löschen (mit Rückfrage). Ausführung nach „Rückgängig“ (5 s), gebündelt je Konto und Ordner.

## Post, Phase 4 (Branch `feature/post-4`): Schreiben
- Schreiben (Knopf „Schreiben“), Antworten, Allen antworten, Weiterleiten (mit Originalanhängen). Editor: `flutter_quill` (Fett, Kursiv, Unterstrichen, Farbe, Größe, Listen, Zitat, Ausrichtung, Link); Umwandlung in mailtaugliches HTML (`deltaToHtml`) plus Textfassung (`multipart/alternative`).
- Empfänger mit Vorschlägen aus Nextcloud-Kontakten und bekannten Absendern; Kopie/Blindkopie (Bcc nur im Versandumschlag, nicht im Kopf).
- HTML-Signatur je Konto: gestalten (Editor + Bild/Logo oben/unten/rechts, Breite) oder HTML-Quelltext einfügen (bereinigt). Verschlüsselt in der Mail-Datenbank. Eingebettete Bilder werden beim Senden zu `cid:`-Teilen.
- Anhänge: Datei vom Gerät, Feder-Notiz (PDF), Feder-Dokument (Word/PDF), Feder-Tabelle (Excel/PDF), PDF aus der Lesestube; News-Artikel als Link oder ganzer Text in den Mailtext.
- Senden mit 10 Sekunden „Rückgängig“ (öffnet die Mail wieder). Danach Kopie in „Gesendet“ (außer Gmail), Original als beantwortet/weitergeleitet markiert. Fehler beim Senden: Mail bleibt als Entwurf.
- Entwürfe lokal in der verschlüsselten Mail-Datenbank (ohne Anhänge), ⋮ → Entwürfe.

## Post, Phase 5 (Branch `feature/post-4`): Ordner-Seitenreiter, Favoriten, Übernahme nach Feder
- Ordner-Seitenreiter: „Alle Posteingänge“, Favoriten und je Konto der Ordnerbaum (auf-/zuklappbar) mit Zähler ungelesener Mails. Ab 840 px Breite dauerhaft links, sonst über den Knopf in der Kopfzeile als Überlagerung.
- Favoriten: Stern bei einem Ordner; gespeichert in der Mail-Datenbank (`kv`-Schlüssel `fav`, Liste „konto|pfad“), konto-übergreifend.
- Verschieben per Ziehen: Mails auswählen (lang drücken), eine ausgewählte Mail lang drücken und auf einen Ordner ziehen. Nur innerhalb eines Kontos (IMAP kann nicht zwischen Konten verschieben). Auf schmalen Bildschirmen öffnet das Ziehen den Seitenreiter.
- Mail → Feder: Menü der geöffneten Mail „In Feder: Aufgabe / Termin / Dokument anlegen“. Aufgabe und Termin öffnen den normalen Editor mit Betreff, Mailtext als Beschreibung und optional den Anhängen (verschlüsselt in Feder abgelegt und verknüpft). Dokument: neues Feder-Dokument mit Betreff, Kopf und Text.

## Post, Phase 6 (Branch `feature/post-4`): Anhänge/Tabellen nach Feder, Anheften, Stufen, Planung, KI
- Anhang → Dokument/Tabelle: docx (als Dokument mit Formatierung), xlsx (als Tabelle), pdf (Text, nur Text-PDFs), txt, csv, html. Mail → Tabelle: HTML-Tabellen (ohne Layout-Tabellen) oder Spalten im Text; Zellen mit `=`/`@` am Anfang bekommen ein Leerzeichen (kein Formellauf aus Mailinhalt).
- Mails anheften: stehen im Ordner (bzw. im Sammeleingang für Posteingänge) ganz oben (`kv`-Schlüssel `pins`, „konto|pfad|uid“).
- Seitenreiter: drei Stufen (Symbole / schmal mit kleiner Schrift / breit) und Anheften (fester geteilter Bildschirm) – Einstellungen `mailPanelStage`, `mailPanelPin`.
- Zeitversetztes Senden: ⋮ → „Später senden …“; geplante Mails in `kv` (`sched:<id>`), Versand durch den Abgleich im Vordergrund (alle 3 Min) und im Hintergrund (WorkManager, ca. 15 Min). Verwaltung: ⋮ → „Geplante Mails“.
- KI beim Schreiben: Knopf in der Mail (Rechtschreibung/Grammatik, mit Emojis, professionell, locker, frei). Der Text verlässt das Gerät erst bei „Senden“ im KI-Dialog.
- Anzeigen mit Aktion (Rückgängig …) verschwinden nach der eingestellten Zeit (`persist: false`).
- Telefonleiste fragt den echten Anrufstatus beim Telefon nach (beim Zurückkehren in die App und alle 3 Sekunden, solange sie sichtbar ist).

## Post, Phase 7 (Branch `feature/post-4`): neue Startseiten-Widgets, Android-Widget E-Mail, Mail-Rechtschreibung

- **Startseite (`lib/pages/home/dash/dash_extra.dart`)**: neue Widget-Typen `agenda` (Termine und Aufgaben gemischt, nach Tagen gruppiert,
  Überfälliges zuerst), `mail` (neueste Mails aus dem Sammeleingang, Anzahl und „nur ungelesen“ einstellbar, liest nur die lokale
  Mail-Datenbank), `wetter` (aktuell plus 3 Tage mit Symbol, Höchst-/Tiefstwert, Regen; Tageswerte aus den Stundendaten über `WxForecast.day`)
  und `wechsel` (zeigt reihum gewählte Widgets, Wechselzeit 5–60 s, Berührung hält 30 s an, im Bearbeitungsmodus Pause).
- **Kontakte-Symbol** aus der Dashboard-Leiste entfernt; die Kontaktseite (Abgleich, Favoriten) bleibt im Menü „⋮“.
- **Android-Widget „Feder E-Mail“** (`MailWidget` in `AgendaWidgets.kt`): nutzt Layout und Liste der Agenda-Widgets. Daten liegen als Datei
  `mail_widget.json` im privaten App-Speicher und werden nur geschrieben, solange ein Mail-Widget existiert (Marke `mail_widget_on`, angelegt
  in `onEnabled`, mit den Daten gelöscht in `onDisabled`). Inhalt: Absender, Betreff, Zeit – unverschlüsselt wie bei den anderen Widgets.
  Aktualisierung sofort, wenn Feder im Vordergrund ist (Kanal `refreshMail`); nach Hintergrundabrufen beim nächsten Android-Update (ca. 30 Min.).
  Antippen öffnet Organizer → E-Mail.
- **Mail-Rechtschreibung** (`lib/pages/mail/mail_spell.dart`): Hunspell wie in Dokumenten, Wellenlinien über `QuillEditorConfig.textSpanBuilder`,
  Vorschlagsleiste unter dem Textfeld, im Menü abschaltbar. Prüft nur Deutsch.
- **Mail-KI**: „Rechtschreibung und Grammatik prüfen, mit vielen Emojis anreichern“ (mehrere Emojis je Absatz, Anrede und Gruß ohne).
- Tests: `test/dash_phase7_test.dart`, `test/mail_spell_test.dart`, `test/nav_opencontainer_test.dart`.

## Phase 8: Übersetzer, Feder-Browser, Lesezeichen

- **Übersetzer** (`lib/data/translate/translator.dart`): DeepL-API mit Schlüssel aus dem Keystore (`deeplKey`). Schlüssel auf `:fx` → `api-free.deepl.com`, sonst `api.deepl.com`. Ohne Schlüssel übersetzt die konfigurierte KI. Einstellungen: Kachel „Übersetzer (DeepL)“ mit Test und Automatik-Schalter (`translateAuto`, Standard aus).
- **Mail**: Menüpunkt „Übersetzen“ auf der Leseseite (Umschalten Original/Übersetzung). Automatik nur für Mails, die nicht deutsch aussehen (einfache Wortlisten-Erkennung).
- **Feder-Browser** (`lib/pages/browser/feder_browser.dart`, `webview_flutter`): Adressleiste (Adresse oder Suche über DuckDuckGo), Seitenübersetzung (Textknoten per JS, DeepL/KI), Lesezeichen speichern, extern öffnen. Schalter „Links im Feder-Browser öffnen“ (`linksInFeder`) gilt für News, Mails und Lesezeichen (`openLink`).
- **Nextcloud-Lesezeichen** (`lib/data/bookmarks/bookmarks_api.dart`, `lib/pages/browser/bookmarks_page.dart`): REST v2 der Bookmarks-App mit dem App-Passwort: lesen, suchen, Ordner und Tags filtern, anlegen, ändern, löschen, Ordner und Tags verwalten. Einstieg: Dashboard ⋮ → „Lesezeichen (Nextcloud)“ bzw. „Browser“.
- Datenschutz: Text geht nur auf Befehl (oder bei eingeschalteter Automatik) an DeepL bzw. KI-Anbieter.


## Dokumente: Word-Funktionen (Phase 9, Teil 1)

- **Harter Seitenumbruch:** eigener Absatz mit der Einbettung `fbreak`; danach beginnt im Layout eine neue Seite.
  Im Editor als gestrichelte Linie „Seitenumbruch“ sichtbar, Schaltfläche in der Formatleiste. Word-Import:
  `<w:br w:type="page"/>` und `pageBreakBefore`; Export: `<w:br w:type="page"/>`.
- **Hoch-/Tiefgestellt:** Quill-Attribut `script`. Ziffern und `+ - = ( )` werden als Unicode-Hoch/Tief-Zeichen
  gesetzt (gleiche Länge), alle anderen Zeichen nur verkleinert (62 %), ohne Grundlinienverschiebung. Word: `vertAlign`.
- **Textmarker:** Quill-Attribut `background`. Word-Import: `highlight` (benannte Farben) und `shd fill`; Export: `shd`. PDF: gefülltes Rechteck.
- **Inhaltsverzeichnis:** Zeile mit Einbettung `ftoc` (Wert = Zahl der Eintragszeilen) + Eintragszeilen `Titel .... 12`
  (Punkte per Textmessung bis zum rechten Rand). Menü ⋮ → „Inhaltsverzeichnis einfügen / aktualisieren“ baut es aus den
  Überschriften (Ebene 1–3) neu auf; Seitenzahlen aus dem echten Layout (bis zu 4 Durchläufe, da das Verzeichnis selbst Platz braucht).
  Word-Export: rechter Tabstopp mit Punktführung. Word-Import: Absatzformate `toc N`/`Verzeichnis N` werden zum Verzeichnis.
  Das Verzeichnis ist statisch (wie in Word nach „Aktualisieren“): nach Änderungen neu aktualisieren.
- **Offen:** Fußnoten (Seitenfuß-Layout), Stichwortverzeichnis.

## Dokumente: Fußnoten und Stichwortverzeichnis (Phase 9, Teil 2)

- **Fußnoten:** Einbettung `ffn` (Wert = Text) im Fließtext; die Nummer ergibt sich aus der Reihenfolge im Dokument und wird beim Aufbau gesetzt (`DocLayout.build`, `LaidPara.fnNos`). Der Platzhalter hat feste Breite (`fnMarkW`), damit zwischengespeicherte Absätze gültig bleiben. Die Paginierung reserviert je Seite den Fußnotenblock (`PageLayout.notes/noteH`, Trennlinie `fnSep`); Zeile und Fußnote bleiben auf einer Seite. Malen: `DocLayout._paintNotes`, PDF: `PdfExport` (Notizen als gesetzte Absätze). Word: `word/footnotes.xml` samt `footnoteReference`, Import liest den Text zurück.
- **Stichwortverzeichnis:** unsichtbare Marke `fidx` (Wert = Stichwort) an der Fundstelle, Verzeichnis mit Marke `fidxl` und Zeilen `Stichwort ..... 3, 7` (`DocIndex` in `doc_toc.dart`, Seitenzahlen aus dem echten Layout, bis zu 4 Durchläufe). Sortierung ohne Groß-/Kleinschreibung und Umlaute. Word: Marke wird zum Indexfeld `XE`, beim Import zurück zur Marke.
- **Bedienung:** Leiste: „Fußnote einfügen“, „Stichwort markieren“; Auswahlleiste: „Stichwort“ (markierter Text als Vorschlag); ⋮-Menü: Stichwortverzeichnis erstellen/aktualisieren, Fußnoten verwalten, Stichwörter verwalten (ändern, löschen).
- **Grenzen:** Fußnoten in Absätzen, die um frei platzierte Bilder fließen, und in Tabellenzellen werden nicht am Seitenende gesetzt; im Umfluss-Absatz fehlt die hochgestellte Nummer im Text. Eine Fußnote, die länger als eine Seite ist, wird nicht auf die nächste Seite fortgesetzt.

## Browser und Bedienung (Stand Build 529 ff.)

- Browser: Zurück/Vor in der Leiste, Downloadseite mit Verlauf (`DownloadLog`, `BrowserDownloadsPage`), Ladebalken ohne Neuzeichnen der Seite, PDF-Adresse wird direkt gedruckt, Teilen, Drucken, Desktop-Ansicht mit Zoom nach unten.
- Datum und Uhrzeit: überall Drehräder (`lib/components/wheel_picker.dart`); über das Tastatur-Symbol bleibt die Direkteingabe erreichbar.
- Navigationsleiste: Office-Menü wird unter der Leiste gezeichnet (`GlobalNav._officeMenu`), nicht im schmalen Overlay. (Überholt: siehe „Office-Reiter“ unten, das Menü gibt es nicht mehr.)
- Inhaltsverzeichnis: Umbruch langer Titel und rechtsbündige Seitenzahlen aus dem echten Textumbruch (`DocToc.entryTextS`).
- App-Sperre: Intervall (sofort, 5, 15, 60 Minuten, einmal am Tag), Build-Nummer auf dem Sperrbildschirm. RSS: Tippen auf einen Ordner zeigt alle Nachrichten, der Pfeil klappt die Feeds auf.

## Kontakte: Felder und Auflösen externer Konten (Branch `feature/post-4`)

- **Felder:** Geburtstag, mehrere Adressen, Web-Adresse und freie Felder werden als vCard 3.0 gelesen und geschrieben; unbekannte Zeilen bleiben beim Speichern erhalten.
- **Auflösen-Assistent** (`lib/pages/home/contact_dissolve_page.dart`): Ziel ist, Kontakte nur noch in Nextcloud zu führen. Ablauf: Konten ankreuzen (nur eigene Konten, die die App löschen darf) → Sicherung als Datei → Übertragen nach Nextcloud → Prüfen, dass jeder Kontakt dort vorhanden ist → Bestätigung durch Eintippen von „LÖSCHEN“ → Löschen. Gelöscht werden nur Kontakte, die nachweislich in Nextcloud liegen.
- **Technik:** Kotlin-Brücke `ContactsBridge`; Löschen nur für die Kontotypen `com.google`, `com.osp.app.signin`, `com.samsung.android.mobileservice`. Neue Berechtigung `WRITE_CONTACTS`. Sicherungsdateien älter als 1 Tag räumt `ContactBackup.cleanOld` vor dem nächsten Schreiben auf.
- **Test:** `test/contact_cleanup_test.dart` (Attrappe für das Backend, Warteschleife mit `pump`, weil `pumpAndSettle` bei laufendem Fortschrittsbalken nicht endet).

## Post: Erweiterungen bis 1.0.1

- **Zurückstellen, Regeln, Verschieben zwischen Konten, Glockenliste** sind eingebaut (Details im Quelltext unter `lib/data/mail/` und `lib/pages/mail/`).
- **Absendername (1.0.1):** `MailAccount.senderName` ist neu. Das Feld „Bezeichnung“ ist nur noch der Name in der Kontenliste; im Absender steht allein der Absendername (leer = nur Adresse). Grund: Mehrere Konten tragen meist denselben Namen, die Bezeichnung muss sich aber unterscheiden.
- **Konto bearbeiten:** Gibt es mehr als ein Konto, kommt zuerst eine Auswahl (`mail-edit-pick-<id>`). Vorher wurde im Sammeleingang immer das erste Konto geöffnet.

## Office-Reiter

- Der Office-Reiter öffnet kein Menü mehr, sondern springt zum zuletzt benutzten Bereich. Unter der Leiste stehen drei Chips: Dokumente, Tabellen, Rechner (`lib/components/navbar/office_tabs.dart`, Tasten `office-tab-<Name>`), umgesetzt wie beim Organizer. `GlobalNav._officeMenu` entfällt.
- Tests: `test/office_tabs_test.dart`, angepasst `test/global_nav_test.dart`.

## Browser: privater Modus und Prüfseiten

- **Privater Modus** (Menü, Taste `browser-private`; Symbol in der Adressleiste): keine Lesezeichen- oder Verlaufseinträge, Cookies von Drittanbietern aus, beim Einschalten, Ausschalten und Schließen werden Cookies, Cache und lokaler Speicher gelöscht (`_wipe`). Einschalten fragt vorher, weil laufende Anmeldungen verloren gehen.
- **Grenzen (Fakt):** Die IP-Adresse bleibt für die Gegenseite sichtbar. Tracker-Blocker sind mit `webview_flutter` nicht vorgesehen. „Nichts erfährt jemand“ ist damit nicht erreichbar, nur „nichts bleibt lokal gespeichert“.
- **„Ich bin ein Mensch“-Prüfungen:** Maßnahmen: Benutzerkennung ohne WebView-Merkmale (`federCleanUa` entfernt `; wv)` und `Version/x.y`), Cookies von Drittanbietern im normalen Modus erlaubt (`_applyCookiePolicy`). **Fakt (getestet):** Eine zuvor blockierte Prüfseite (Shadow.tech) funktioniert jetzt. **Unsicher:** Ob damit jede Prüfseite funktioniert; das hängt vom Anbieter ab.
- Test: `test/browser_ua_test.dart`.

## Kalender: Teilnehmer, Einladungen, Zu-/Absagen, Frei/belegt

- **Teilnehmer** (`lib/data/calendar/attendee.dart`, `lib/pages/calendar/attendees_section.dart`): Im Termin hinzufügen (Kontaktsuche oder Adresse), Rolle umschalten, entfernen. ICS: `ORGANIZER` und `ATTENDEE` werden gelesen und geschrieben (`ics.dart`). Die Adresse des Organisators stammt aus `calendar-user-address-set` (`NextcloudDav.userAddress()`, zwischengespeichert).
- **Einladungen versendet der Server** (iTIP/iMIP), die App setzt dafür kein `SCHEDULE-AGENT`. **Fakt (getestet):** Einladungen an Adressen außerhalb des Servers kommen an.
- **Status im Termin** (`attendee_status.dart`): Zusammenfassung „N zugesagt, …“. Eingeladene beantworten mit Zusagen/Vielleicht/Absagen (`Ics.setPartstat`, `CalRepo.respond`); die Folgenummer (SEQUENCE) bleibt dabei unverändert. Eingehende Einladungen per Mail sind nicht eingebunden.
- **Frei/belegt** (`NextcloudDav.freeBusy`, `parseFreeBusy`): Abfrage über den Kalender-Ausgang (VFREEBUSY). **Fakt (getestet):** Die Anzeige von frei/belegt funktioniert gegen den echten Server.
- Tests: `test/attendees_test.dart`, `test/attendee_status_test.dart`.

## Wetter in der Tagesansicht

- Das Wetter steht im Terminblock neben der Uhrzeit (`time_grid.dart`, ab Spaltenbreite 90, mit `Flexible`). Die Agenda-Kachel enthielt es bereits.
- **Fakt (getestet):** Das Wetter erscheint jetzt auch in der Agenda. **Unsicher:** Warum es vorher fehlte, ist nicht geklärt (vermutlich ein Anzeigefehler, der mit dem Umbau der Tagesansicht verschwunden ist). Voraussetzungen sind ein Termin innerhalb von 15 Tagen und ein auffindbarer Ort.

## Sicherheitsprüfung (Stand 1.0.1)

- Funde und Korrekturen: Sicherungsdateien von Kontakten werden nach einem Tag gelöscht; Steuerzeichen in Teilnehmerzeilen und im Organisator werden entfernt (verhindert eingeschleuste ICS-Zeilen); Kontakt-Adressen werden vor dem Hinzufügen als Teilnehmer geprüft.
- Löschen von Kontakten geschieht nur in der App, mit Sicherung und Texteingabe.

## Versionierung

- Angezeigt wird „Feder X.Y.Z – Beta · Build N (Commit)“. Der Text kommt aus der Workflow-Variable `FEDER_BUILD` (`--dart-define`), Versionsname `--build-name=X.Y.Z-beta`, interne Build-Nummer = 200000 + Lauf-Nummer; die angezeigte Nummer ist die Lauf-Nummer minus 746 (Neustart der Zählung bei Version 1.1.1).
- Die interne Saber-Version (`lib/data/version.dart`, `pubspec.yaml`) bleibt unverändert, damit der Dateiformat-Stand von Saber nicht berührt wird.

## Wähltastatur, Favoriten, Auswahlräder, Kalender-Wischen (Build 544)

- **Wähltastatur** (`dashboard.dart`, `dial_pad.dart`): öffnet sofort. Die Kontakte laden im Hintergrund nach und erscheinen über `liveContacts` (ValueListenable) in der geöffneten Tastatur. Vorher wartete sie bis zu 8 s auf das Laden und startete einen zweiten, parallelen Komplettabruf.
- **Favoriten auf der Startseite:** Der Zwischenspeicher (`stows.dashFavCache`) wird beim Start sofort angezeigt, erst danach folgt die Aktualisierung vom Server. Das Laden läuft als Einzelflug (`_favsFlight`), parallele Aufrufe teilen sich einen Abruf. **Fakt (getestet):** deutlich schneller.
- **Auswahlräder** (`wheel_picker.dart`): Stunde und Minute laufen endlos (23 → 00). Das Jahr läuft nicht endlos (`loop: false`).
- **Kalender: Wischen** (`calendar_page.dart`, `time_grid.dart`): Wischen nach links/rechts wechselt in Tages-, Wochen-, Monats- und Jahresansicht den Zeitraum (Geschwindigkeit über 300). Während eines Verschiebens, Aufziehens oder Anlegens ist die Geste aus. **Fakt (getestet):** Das Wischen funktioniert, auch in der Wochenansicht.
- Tests: `test/dial_pad_test.dart`, `test/wheel_picker_test.dart`.

## Rufnummern überall wählen (Build 545)

- **Erkennung** (`lib/data/phone_number.dart`): `PhoneNumber.findAll/clean/contains`. Gilt als Nummer: mit `+` oder `0` am Anfang ab 6 Ziffern, sonst ab 7 Ziffern, höchstens 15. Daten, Postleitzahlen, Jahreszahlen und Uhrzeiten werden ausgeschlossen. `fixHandwriting` und `fromHandwriting` korrigieren typische Verwechslungen der Handschrifterkennung.
- **Anruf-Knopf** (`lib/components/phone_call_button.dart`): `callNumbers` (bei mehreren Nummern Auswahl), `PhoneCallSuffix` und `withPhoneCall` hängen den Knopf an Textfelder, sobald der Text eine Nummer enthält.
- **Eingebaut in:** Kontakt anlegen (Telefon- und Sonstige-Felder), Termin (Titel, Ort, Notizen), Aufgabe (Titel, Beschreibung), Aufgabe aus Kontakt anlegen, Kontaktsuche und jede Zeile der Kontaktliste (`call-<uid>`).
- **Lasso in Notizen:** Auswahlleiste mit Knopf `selection-call`. Ablauf: Handschrift erkennen (ML Kit, `InkRecognition.recognize`), Nummer ableiten, Dialog mit bearbeitbarer Nummer, dann Anruf. So lässt sich eine Fehlerkennung vor dem Wählen korrigieren.
- **Nicht abgedeckt (Fakt):** Word-Dokumente (Quill), Mailtext, Tagebuch und Notiztext-Felder. Dort gibt es noch keinen Wähl-Knopf.
- Test: `test/phone_number_test.dart`. **Fakt (getestet):** Die Handschrift-Erkennung beim Wählen per Lasso funktioniert auf dem Gerät.

## Erinnerungsfenster in der App (Build 545)

- Wird ein Termin oder eine Aufgabe fällig, während Feder offen ist, erscheint mittig ein Fenster (`lib/components/notify/due_dialog.dart`, gesteuert von `lib/data/notify/due_popup.dart`). Ein Zeitgeber prüft alle 20 s und beim Zurückkehren in die App.
- **Aufgaben:** Erledigt, OK, Verschieben. **Termine:** OK, Verschieben. Verschieben: 10, 30, 60 Minuten oder bis morgen früh. Das Fenster schließt sich nicht durch Tippen daneben.
- **Logik** (`notices.dart`): `dueNow()` liefert Fälliges im Fenster von 6 Stunden (`Notices.dueWindow`), `answerDue` erledigt oder bestätigt, `snoozeDue` merkt sich die Verschiebung unter dem Zustandsschlüssel `snz` und plant die Erinnerung neu. Das Fenster erscheint nur, wenn Meldungen eingeschaltet sind und der Kalender geladen ist.
- **Einstellung:** Schalter „Erinnerungsfenster in der App“ (`stows.noticeDialog`, Standard an).
- Test: `test/due_popup_test.dart`.

## Android-Widget: schneller Abgleich (Build 545)

- **Fakt:** Das Widget bekommt seine Daten nur, wenn die Startseite der App geladen wird (`AgendaWidget.push`). `updatePeriodMillis` (30 Minuten) zeichnet nur lokale Daten neu.
- **Abhaken im Widget:** Der Auftrag läuft als beschleunigter Arbeitsauftrag (`setExpedited`, ab Android 12) statt als gewöhnlicher.
- **Abhaken in der App:** Nach jeder Erledigung einer Aufgabe (`NextcloudDav.onTaskCompleted`) wird die Zeile im Widget sofort ausgeblendet (`AgendaWidget.hideDone`, Kanalmethode `confirmDone`). Gilt nicht für Wiederholungen.
- **Offen (Fakt):** Änderungen, die auf einem anderen Gerät oder direkt in Nextcloud entstehen, erreichen das Widget erst, wenn die Startseite lädt. Dafür wäre ein eigener Hintergrundabgleich nötig. **Unsicher:** Samsung/Android kann Widget-Aktualisierungen zusätzlich verzögern (Energiesparen).

## Mail: breite Tabellen

- HTML-Mails mit schmaler Tabelle (feste Breite) erschienen als schmale Spalte. `MailHtml._widenTables` setzt in den ersten zwei Tabellenebenen ohne Breitenangabe `width:100%`. Test: `test/mail_tables_test.dart`.
- **Unsicher:** Nur durch Test belegt; die ursprüngliche Mail war nicht mehr verfügbar.

## Build und Artefakte

- Der APK-Workflow (`feder-android.yml`) startet bei jedem Push auf `feature/post-4`. Grund: Nach dem Löschen der Läufe war der Workflow nicht mehr startbar, weil er nicht auf dem Standardzweig liegt. **Vor einem Zusammenführen prüfen, ob dieser Auslöser bleiben soll.**
- Artefakte (APK, Golden-Bilder) haben `retention-days: 1` und verfallen nach einem Tag.
- **Fakt:** Artefakte öffentlicher Repositories kann jeder angemeldete GitHub-Nutzer herunterladen. Fork-Läufe erhalten keine Geheimnisse (Signaturschlüssel). Läufe starten nur bei Push auf `feder`/`feature/post-4` oder von Hand durch Schreibberechtigte.
- Die Läufe heißen auf GitHub „Feder <Version> Beta · Lauf N“ (APK) und „Feder Prüfung (<Version> Beta) · Lauf N“ (Prüfung). GitHub kann im Laufnamen nicht rechnen, deshalb ist N dort die GitHub-Laufnummer. Das APK-Artefakt heißt `Feder-<Version>-Beta-Build-M` mit M = Laufnummer minus 746, also genau die Build-Nummer, die die App anzeigt.

## Android-Widgets: genau den Eintrag öffnen, sofort aktualisieren

- **Antippen öffnet genau den Eintrag** (Aufgaben-, Termine-, Agenda- und News-Widget): Die Widget-Daten tragen die Adresse des Termins bzw. der Aufgabe (`h`) und die Kennung der Nachricht (`i`). `WidgetRowActivity` startet Feder mit `WIDGET_OPEN` und dem Ziel (`open:event:<Adresse>|<Beginn>`, `open:task:<Adresse>`, `open:news:<Kennung>`). Die Startseite liest es über `consumeWidgetAction` (`WidgetTarget.parse`) und öffnet den Editor bzw. den Artikel (`_openFromWidget`). Ist der Eintrag nicht mehr da, steht eine Meldung. Ohne Kennung (alte Widget-Daten) öffnet eine Nachricht weiter im Browser.
- **Feder läuft schon (z. B. in der Lesestube):** `MainActivity` meldet das Antippen zusätzlich per Kanalmethode `widgetOpen` an Dart (`QuickNote.onWidgetOpen` → `App.showDashboardForWidget`). Feder schließt aufgesetzte Seiten, wechselt zur Startseite und lässt sie das Ziel auswerten (`AgendaWidget.dashboardPoke`). Vorher wertete nur die Startseite selbst das Ziel aus und nur, solange sie sichtbar war. Das gilt auch für „+“ und das Mail-Widget.
- **Änderungen erreichen das Widget sofort:** Jeder Schreibzugriff auf Termine und Aufgaben (`NextcloudDav`, Kalenderspeicher nach erfolgreichem Abgleich) meldet `AgendaChanges.agendaChanged()`. `WidgetSync.request()` holt nach 2 s Wartezeit (mehrere Änderungen = ein Abruf) Termine und Aufgaben der gewählten Kalender und Listen und schickt sie an die Widgets. Nachrichten: Schreibt jemand den Zwischenspeicher (gelesen, Stern, Aktualisierung), zieht die News-Kachel der Startseite nach und gibt die Liste an das Widget weiter.
- **Grenzen (Fakt):** Das gilt für Änderungen in der App. Änderungen auf einem anderen Gerät oder direkt in Nextcloud erreichen das Widget weiter erst beim Laden der Startseite. Das News-Widget braucht die News-Kachel auf der Startseite (sie liefert die Daten).
- Tests: `test/widget_target_test.dart`.

## Neuer Wiederherstellungsschlüssel und Passwort ändern

Einstellungen (nur wenn die Verschlüsselung entsperrt ist):

- **Neuen Wiederherstellungsschlüssel erzeugen**: Passwort eingeben, neuen Schlüssel ansehen, drucken (A4) oder kopieren (Zwischenablage wird nach 60 s geleert), zur Kontrolle zwei zufällige Fünfergruppen eintippen, dann wird gespeichert. Es werden keine Dateien neu verschlüsselt: nur die Hülle `rec` im Tresor wird ersetzt, Passwort-Hülle und Hauptschlüssel bleiben.
- **Verschlüsselungs-Passwort ändern**: altes Passwort, neues Passwort (mindestens 12 Zeichen) zweimal. Nur die Hülle `pw` wird ersetzt (neues Salz); Wiederherstellungsschlüssel und Dateien bleiben unverändert.

Sicherheit beim Speichern (für beide): Der Tresor wird mit `If-Match` geschrieben. Hat ein anderes Gerät ihn inzwischen geändert, wird abgebrochen und nichts überschrieben. Nach dem Schreiben wird der Tresor neu gelesen und das neue Geheimnis geprüft; scheitert die Prüfung, wird der alte Tresor wiederhergestellt. Bis zur erfolgreichen Prüfung gilt der alte Schlüssel bzw. das alte Passwort unverändert.

Grenze: Ältere Kopien des Tresors (Nextcloud-Versionen, Papierkorb, alte Sicherungen) enthalten noch den alten Schlüssel. Das Löschen per WebDAV ist für den Papierkorb dokumentiert, für einzelne Dateiversionen nicht belegt. Ein neuer Schlüssel macht den alten daher nicht rückwirkend unbrauchbar, solange solche Kopien existieren.

## Verschlüsselte Gesamtsicherung

Einstellungen: **Verschlüsselte Gesamtsicherung erstellen**, **Gesamtsicherung einspielen**, **Ordner für die Gesamtsicherung** (nur bei entsperrter Verschlüsselung). Format und Ablauf: `docs/gesamtsicherung-format.md`.

- Erstellen: Tresor-Kopie vom Server holen, alle Dateien (Klartext der lokal verschlüsselten Dateien) einzeln verschlüsseln, vollständig prüfen, dann im gewählten Ordner ablegen (sonst Dateiauswahl). Braucht Verbindung zur Nextcloud, nur für die Tresor-Kopie.
- Öffnen: Passwort oder Wiederherstellungsschlüssel **vom Tag der Sicherung**.
- Einspielen: erst alles prüfen, dann schreiben; Modi nur Fehlendes, Fehlendes und Neueres, Alles ersetzen; vorher lokale Sicherung des jetzigen Stands.
- Ohne App: `tool/feder_entschluesseln.dart`.
- Nicht enthalten: Kalender, Aufgaben, Kontakte, Zugangsdaten. Einstellungen: im Format vorgesehen, noch nicht befüllt.
- Die alte Sicherung (Klartext-Pfade) bleibt unverändert daneben bestehen.

## Offline-Warteschlange (Aufgaben, später Kontakte und Mail)

- Ohne Netz (oder bei Zeitüberschreitung) werden Änderungen an Aufgaben nicht verworfen, sondern lokal vorgemerkt (`lib/data/offline/offline_queue.dart`, Datei `offline_queue.fdl` im App-Ordner, mit der Feder-Verschlüsselung verschlüsselt, sobald sie aktiv ist; wird nicht mit Nextcloud abgeglichen).
- Vorgemerkt werden: erledigen/wieder öffnen, Titel/Fälligkeit/Priorität ändern, Speichern im Editor, neu anlegen, löschen. Die Liste zeigt sie sofort an (Overlay, `task_overlay.dart`) mit kleinem Wolken-Symbol „wartet auf Übertragung“.
- Übertragen wird der Reihe nach, sobald Aufgaben gelesen oder geändert werden und das Netz da ist, oder per „Jetzt übertragen“. Bei Netzproblem bleibt der Rest wartend. Lehnt der Server eine Änderung ab (z. B. Aufgabe dort gelöscht), bleibt sie als „Abgelehnt“ mit „Erneut“ und „Verwerfen“ stehen; nichts wird still verworfen.
- Änderungen werden feldweise auf den dann aktuellen Serverstand gelegt (Letzter gewinnt je Feld). Der Editor-Stand „Speichern“ überschreibt dagegen alle Felder der Aufgabe.
- Eine offline neu angelegte Aufgabe lässt sich erst nach der Übertragung ändern. Die Aufgabenlisten werden zwischengespeichert, damit man offline Aufgaben anlegen kann.

### Kontakte offline (Phase 2)

- Vorgemerkt werden: Kontakt anlegen, ändern (Name, Firma, Nummern, E-Mail, Notiz, Foto, Geburtstag, Adressen, Web, Zusatzfelder) und löschen. Overlay: `lib/data/offline/contact_overlay.dart`; Banner und Wolken-Symbol wie bei Aufgaben.
- Lesen ohne Netz: Die Kontaktlisten (mit Fotos) liegen in einer eigenen Datei `contacts_cache.fdl` (ebenfalls verschlüsselt, sobald die Feder-Verschlüsselung aktiv ist), damit die Warteschlange klein bleibt. Die vollständige Karte eines Kontakts wird beim Öffnen gemerkt; nur so lässt sich ein Kontakt ohne Netz bearbeiten.
- Nur mit Netz (nicht vorgemerkt): Favorit setzen, Gruppen ändern, Verschieben, Importieren, Aufräumen, Doppelte zusammenführen.
- Grenzen: Ein offline neu angelegter Kontakt lässt sich erst nach der Übertragung ändern (Löschen nimmt ihn einfach aus der Warteschlange). Ist für einen Kontakt schon eine Änderung vorgemerkt, wird er erst nach der Übertragung wieder bearbeitbar. Änderungen werden feldweise auf den aktuellen Serverstand gelegt (Letzter gewinnt).

## Mail-Aktionen ohne Netz (Offline-Phase 3)

- Gelesen/ungelesen, Stern, Verschieben, Archivieren, Papierkorb und endgültig Löschen werden ohne Netz vorgemerkt (`mail.flags`, `mail.move`, `mail.delete`). Die Mail verschwindet bzw. ändert sich sofort in der Liste.
- Beim nächsten Netz werden die Änderungen in der Reihenfolge übertragen, vor jedem Abgleich eines Ordners. Gleiche Markierungen derselben Mail werden zusammengefasst.
- Schutz: Hat der Server den Ordner neu aufgebaut (UIDVALIDITY anders), wird nichts ausgeführt; die Zeile erscheint als abgelehnt mit „Erneut“/„Verwerfen“.
- Postfachübergreifendes Verschieben bleibt nur online.

## Widget: Mail öffnen

- Ein Tipp auf eine Mail im Feder-Widget öffnet genau diese Mail (Ziel `open:mail:<Konto>|<Ordner>|<Nummer>`). Ist sie nicht mehr lokal vorhanden, öffnet sich der Mail-Reiter.

## Sprachnotizen: Abschrift offline (Whisper), Titel, Länge

- **Abschrift:** Sprachnotizen lassen sich abschreiben (⋮ → „Abschreiben“ oder der Knopf rechts in der Zeile). Die Abschrift liegt verschlüsselt neben der Aufnahme (`.ftxt`) und wandert mit Verschieben, Umbenennen und Löschen mit. Anzeige mit „Kopieren“ und „Neu abschreiben“.
- **Erkennung (Einstellungen → Spracherkennung):** „Android-Dienst“ (Systemerkennung, auf manchen Geräten bei Aufnahmen unzuverlässig) oder **Whisper** offline (`whisper.cpp`, MIT-Lizenz, verträglich mit GPL-3.0). Die Modelle `base` (ca. 60 MB) und `small` (ca. 190 MB) sind quantisiert (q5_1), werden einmalig auf Wunsch von Hugging Face geladen (MIT-Lizenz laut Modellseite), liegen nur lokal im App-Speicher (nicht im Repo, nicht in der Sicherung) und lassen sich dort löschen. Beim Abschreiben mit Whisper verlässt nichts das Gerät.
- **Technik:** Quelltext von `whisper.cpp` liegt zugeschnitten unter `android/app/src/main/cpp/whisper`, Anbindung über JNI (`feder_whisper.cpp`, `WhisperNative.kt`), nur für arm64 gebaut. Die Aufnahme wird mit `MediaCodec` zu 16-kHz-Mono dekodiert. Gemessener Richtwert: 2 Minuten Sprache mit `small` brauchen auf einem Tablet etwa 30 bis 40 Sekunden.
- **Titel:** Beim Aufnehmen gibt es ein Feld „Titel (optional)“. Der Titel ersetzt in der Liste das Datum; nachträglich über ⋮ → „Umbenennen“.
- **Länge:** Die Liste zeigt die Länge jeder Aufnahme (m:ss). Sie wird einmal bestimmt und gemerkt (`voiceDurations`).
- Das Erfassungsmenü (Mikrofon-Knopf) heißt „Sprachnotizen“ und öffnet dasselbe Fenster wie die Rubrik „Sprachnotizen“ bei den Notizen.

## Schiebbare Knopfleisten (schmale Geräte)

- Die Knopfleisten oben in Notiz/Tagebuch, Lesestube, Dokument und Tabelle (`ScrollActions`) lassen sich seitwärts schieben und beginnen am rechten Ende, damit das ⋮-Menü immer im Bild ist. Auf breiten Geräten sieht es aus wie vorher.

## Tagebuch: gemeinsames Papierbild

- Das zarte Papierbild (⋮ → Papier) gilt im Tagebuch für alle Einträge zugleich, einmal gewählt, bis man es entfernt. Es steht in den Einstellungen (`diaryPaperImage`, `diaryPaperOpacity`), nicht in den Einträgen. Notizen außerhalb des Tagebuchs behalten ihr eigenes Papierbild.

## PDFs von außen, Mail drucken, Drucken allgemein

- **PDF von außen** (WhatsApp, andere Apps): Beim Öffnen fragt Feder „In Lesestube ablegen“ (Ordner wählen, Kopie) oder „Nur ansehen“. Beim Teilen an Feder gilt „In Lesestube ablegen“ oder „Als Notiz bearbeiten“. Mail-Anhänge und der Leser haben ebenfalls „In Lesestube ablegen …“.
- **Drucken:** Notizen, Lesestube-PDFs und PDF-Anhänge drucken über den Android-Druckdialog mit Seitenauswahl (alle, aktuelle, Bereich). Mails drucken über ⋮ → „Mail drucken …“ (bereinigte Fassung, Fremdbilder nur wenn geladen). Bearbeitete PDFs lassen sich teilen oder per Mail senden.
- **Mail-Darstellung:** Kleine Raster (3 bis 8 Spalten, kurzer Text, z. B. Wochenübersichten mit Symbolen) bleiben bei tief verschachtelten Newslettern Tabellen und werden nicht mehr gestapelt.

## Schwebende Fenster, Knopfleiste, Spiele (Stand 1.1.1)

- Die Knopfleiste (Dock) lässt sich am rechten oder linken Rand ablegen (lang auf den Griff drücken und loslassen).
- Datums- und Zeitwahl in schwebenden Fenstern öffnet im Fenster, nicht dahinter.
- Backgammon: Bei zwei Würfeln darf der Stein beide Reihenfolgen laufen. Schebulon: Behaltene Würfel lassen sich frei anordnen.
- Excel-Hyperlinks (extern und innerhalb der Mappe) werden gelesen, bearbeitet und geschrieben.

## Diktat und Abschrift in Dokumenten, Tagebuch und Notizen (1.2.0)

- **Versionsregel:** Neue Funktion → zweite Zahl hoch (dritte auf 0). Kleine Reparatur → dritte Zahl hoch. Gesetzt wird sie in `.github/workflows/feder-android.yml` (`--build-name` und Text `FEDER_BUILD`).
- **Dokumente:** Mikrofon-Knopf in der Leiste. Aufnahme starten, sprechen, Stopp: Der Text wird automatisch abgeschrieben (Wartefenster mit Fortschritt und Abbrechen) und an der Schreibmarke eingefügt (eine Markierung wird ersetzt). Die Aufnahme startet nie von selbst und wird nicht als Sprachnotiz abgelegt.
- **Tagebuch:** Knopf „Diktieren“: der Text erscheint als verschiebbares Textfeld unten auf der Seite, in Schreibschrift (nur im Tagebuch).
- **Notizen und Tagebuch, Aufnahmen:** Im Sprachfenster einer offenen Notiz gibt es zu jeder Aufnahme „Abschrift an die Notiz hängen“ (und im Abschrift-Fenster „An Notiz hängen“). Das passiert nur auf Wunsch, nie automatisch. Im Tagebuch wird das Textfeld in Schreibschrift gesetzt, in normalen Notizen in der Standardschrift. Das Textfeld ist frei verschiebbar.
- Es gilt die in den Einstellungen gewählte Erkennung (Android-Dienst oder Whisper offline).

## Version 1.2.1: schiebbare Leisten überall, Anhängen an der sichtbaren Stelle

- Alle Leisten oben mit mehreren Knöpfen (Mail, Kalender-/Aufgaben-, Browser, Spiele, EPUB, Kontakte und weitere) lassen sich wie in Editor und Dokumenten seitwärts schieben und beginnen am rechten Ende. Im Tagebuch stehen Video und Sprachaufnahme jetzt am rechten Ende, also auch auf schmalen Geräten sofort sichtbar.
- Der Direkt-Diktier-Knopf im Tagebuch entfällt. Diktieren geht im Tagebuch und in Notizen über das Sprachfenster: aufnehmen, dann „Abschrift an die Notiz hängen“. In Dokumenten bleibt das Mikrofon.
- „An Notiz hängen“ setzt das Textfeld an die Stelle der Seite, die gerade im Bild ist, nicht mehr ans Seitenende. Beim Blättern wie im Buch oder in der Zwei-Seiten-Ansicht oben auf die Seite.

## Version 1.3.0: Tagebuch-PDF für einen frei gewählten Zeitraum

- Beim PDF-Export des Tagebuchs gibt es neu „Zeitraum wählen (von – bis)“. Ein Kalender-Fenster fragt Start- und Endtag ab (beide Tage zählen mit, die Auswahl reicht vom ersten Eintrag bis heute; vorbelegt ist der angezeigte Monat). Exportiert werden alle Einträge dazwischen, chronologisch, als ein PDF, bei sehr vielen Seiten als mehrere PDFs in einer ZIP. Der Dateiname enthält den Zeitraum.

## Version 1.3.1: Mailsuche auf dem Server in allen Ordnern

- Die Serversuche durchsucht jetzt standardmäßig alle Ordner des Kontos (Archiv, Gesendet, Unterordner …), nicht nur den geöffneten Ordner oder die Posteingänge. Das Häkchen „In allen Ordnern suchen“ lässt sich abschalten. Im Sammeleingang gilt es für alle Konten.
- Unter den Treffern steht, wie viele Ordner durchsucht wurden und welche der Server nicht durchsuchen ließ (mit Fehlertext). Treffer zeigen ihren Ordner.
- Lehnt ein Server „CHARSET UTF-8“ bei Umlauten ab, wird die Suche ohne diese Angabe wiederholt.

## Version 1.3.2: Lizenzhinweise für Spracherkennung und Argon2id

- Neu in der Lizenzseite (Einstellungen → Lizenzen) und in den Danksagungen: whisper.cpp/ggml (MIT), Whisper-Modelle (OpenAI, MIT), Bouncy Castle (MIT) und der Hinweis auf Google ML Kit Digital Ink Recognition (eigene Nutzungsbedingungen, kein freier Quelltext). Die Lizenztexte liegen unter `assets/licenses/`. Nativer und Java-Code wird von Flutter nicht automatisch erfasst und muss hier von Hand gepflegt werden. **Regel:** Wer ein Paket oder eine native Bibliothek hinzufügt, trägt es in `lib/data/credits.dart` und im Lizenzregister in `lib/main.dart` ein.
- **Unsicher:** Die Lizenzen der Whisper-Gewichte in der Umwandlung auf Hugging Face stehen laut Modellseite unter MIT; ein eigener Lizenztext der Umwandlung liegt dort nicht vor.

## Version 1.4.0: Mail-Zeitraum je Ordner frei einstellbar, Suche mit Zeitlimit je Ordner

- Menü ⋮ in der Mailliste → „Zeitraum dieses Ordners (Monate laden)“ (auch unter „Ältere Mails laden“ → „Genau festlegen …“): beliebige Monatszahl bis 1200 oder leer für alle. Gilt nur für diesen Ordner; die übrigen behalten die Kontoeinstellung. Geladen werden Kopfzeilen (Absender, Empfänger, Betreff, Markierungen), der Mailtext erst beim Öffnen. Ein kleinerer Wert entfernt ältere Mails nur lokal.
- Die lokale Suche deckt damit den gewählten Zeitraum ab; die Serversuche ist weiter nur auf Wunsch. Sie hat jetzt ein Zeitlimit von 40 Sekunden je Ordner. Ein zu langsamer Ordner meldet „Zeitüberschreitung“ im Bericht, die übrigen Ordner werden trotzdem durchsucht.
- Lizenzliste: PDFium steht als Apache-2.0 (Quelle: LICENSE im PDFium-Repository) mit dem Hinweis, dass das Binärpaket von bblanchon/pdfium-binaries (MIT) kommt. Der Zusatz „nicht einzeln geprüft“ entfällt.
- **Unsicher:** PDFium bringt eigene Fremdbibliotheken mit (z. B. Schriften-, Bild- und Farbbibliotheken). Deren Lizenzhinweise sind in Feder nicht einzeln aufgeführt. Die Prüfung steht aus.

## Version 1.5.0: kleiner Drache

- Ein kleiner, selbst gezeichneter Drache (aus Kreisen und Linien, kein Bild, kein Fremdwerk) läuft ab und zu über alle Seiten von Feder. Er kommt vom Rand, läuft ein Stück, schaut dich von vorn an (streckt die Zunge raus), speit manchmal Feuer, setzt sich oder rennt wieder aus dem Bild. Danach ist er 25 bis 90 Sekunden weg. Beim Laufen schlängelt sich der Körper.
- Er fängt keine Berührungen ab, alles lässt sich wie immer bedienen. Er liegt unter der Sperre (App-Sperre) und läuft nur, solange Feder im Vordergrund ist.
- Akku: Gezeichnet wird nur, wenn er im Bild ist, ca. 15-mal pro Sekunde. Während er weg ist, läuft nur ein Zeitgeber. Einstellungen → „Kleiner Drache“: Schalter und Größe. **Unsicher:** Der echte Akkuverbrauch ist nicht gemessen.
- Code: `lib/components/dragon/` (Logik `dragon_brain.dart`, Zeichnung und Einbau `dragon_overlay.dart`), Einstellung in `lib/components/settings/dragon_settings_tile.dart`. In Tests läuft er nie.

### 1.5.1: Drache schneller und mit Statuszeile

- Der Drache lief mit 1.5.0 sehr langsam (ca. 35 Pixel pro Sekunde) und kam erst nach 4 Sekunden, danach lange nicht. Jetzt etwa doppelt so schnell, Pause zwischen den Auftritten 15 bis 50 Sekunden, Standardgröße 1,3.
- Einstellungen → „Kleiner Drache“ zeigt eine Statuszeile (z. B. „Wartet … noch 12 s“ oder „Im Bild“) und den Knopf „Jetzt rufen“, der ihn sofort auftreten lässt. Damit lässt sich prüfen, ob er läuft.

## Version 1.6.0: Drache mit eigenen Bildern, kurze Abwesenheit

- Der Drache wird jetzt aus drei Bildbögen gezeichnet (`assets/dragon/gehen.png`, `blick.png`, `feuer.png`; je 3 mal 2 Bilder zu 300 mal 254 Pixel, Blick nach links, für rechts gespiegelt). Die Bilder hat der Besitzer von Feder bereitgestellt; sie enthalten nichts Persönliches. Der selbst gezeichnete Drache aus 1.5.x entfällt.
- Ablauf: läuft herein (Laufzyklus aus 6 Bildern), bleibt stehen, schaut an (blinzelt, am Ende Zunge), speit Feuer (6 Bilder: Maul auf, Flamme wächst, verglimmt, Rauch), steht kurz, läuft weiter oder aus dem Bild.
- Er verlässt den Bildschirm nur 1,2 bis 2,8 Sekunden und kommt auf der gegenüberliegenden Seite wieder herein. Läuft er rechts hinaus, erscheint er links.
- Der Feuerbogen lag nur in 512 mal 288 Pixeln vor und ist hochgerechnet, also etwas weicher als die anderen. Ein größerer Bogen lässt sich einfach austauschen (gleiche Anordnung 3 mal 2).

## Version 1.6.1: Größenregler beim Drachen

- Reparatur: Der Regler wirkte erst nach einem Neustart, weil die Größe nur beim Layout gelesen wurde. Jetzt gilt sie sofort. Der Bereich ist größer (0,4 bis 3,0 statt 0,7 bis 1,6).

## Version 1.7.0: Drache schläft, lässt sich verscheuchen und zeigt Schilder

- Neue Bildbögen in `assets/dragon/` (vom Besitzer von Feder bereitgestellt, nichts Persönliches): Gähnen/Aufwachen, Schlafen, Flucht (Laufen mit Flügelschlag), Schilder „Pause“, „Hopp Hopp“, „Trink was“. Der Feuerbogen ist jetzt in hoher Auflösung.
- Schlafen: Nach dem Hinsetzen legt er sich manchmal hin (gähnt erst), schläft 25 bis 60 Sekunden und wacht von selbst wieder auf.
- Antippen: Schlafend wird er aufgeweckt (gähnt, reibt sich das Auge). Sonst läuft er schnell aus dem Bild und bleibt 8 bis 15 Sekunden weg. Nur die Fläche des Drachen reagiert auf Berührung; überall sonst gehen Berührungen unverändert an die App.
- Schilder (Schalter „Schilder“ in den Einstellungen, nur zwischen 7 und 21 Uhr): „Pause“ einmal täglich zwischen 12 und 13 Uhr (15 Sekunden), „Hopp Hopp“ etwa alle 90 bis 150 Minuten (10 Sekunden), „Trink was“ alle 15 Minuten (10 Sekunden). Mit Schild wird der Drache fast doppelt so groß gezeichnet, damit man die Schrift lesen kann. Ein Schild kommt erst, wenn er gerade nichts anderes tut; ein verscheuchtes Schild zählt als gezeigt.
- Läuft ein Film oder Live-TV im Vollbild, ist der Drache ausgeblendet; danach kommt er nach ein paar Sekunden wieder. Im kleinen Mini-Fenster darf er bleiben (Änderung in 1.7.1); im System-Bild-in-Bild ist er ausgeblendet.
- Die Zeiten laufen nach der Uhr des Geräts. War Feder lange nicht im Vordergrund, erscheinen fällige Schilder beim nächsten Mal nacheinander.

## Version 1.7.2: Wetter hing an altem Ort fest

- Fehler: Fand die Ortung nichts Neues (z. B. GPS drinnen), lieferte sie die letzte bekannte Position, auch wenn sie Stunden alt und kilometerweit weg war. Das Wetter blieb dann am alten Ort stehen.
- Reparatur: Ortung versucht zuerst „fused“ und Netzwerk (klappt auch drinnen), je 6 Sekunden. Für das Wetter werden nur Positionen bis 30 Minuten Alter akzeptiert; sonst bleibt der gespeicherte Ort. Im Protokoll steht pro Abruf Alter, Genauigkeit und Abstand zum gespeicherten Ort.
- Das Tagebuch nimmt weiter auch ältere Positionen (wie bisher).

## Version 1.7.3: Wetter zeigt nie mehr einen alten Ortsnamen

- Fehler: Scheiterte die Namenssuche für den neuen Standort (Android-Geocoder), blieb der alte Ortsname stehen und wurde zum neuen Standort gespeichert. Danach wurde er nie mehr erneuert.
- Reparatur: Der Name wird zusammen mit den Koordinaten gespeichert, für die er ermittelt wurde, und neu gesucht, sobald man mehr als 3 km davon entfernt ist. Scheitert die Suche, steht „Aktueller Standort“ statt eines alten Namens. Alte gespeicherte Namen werden einmal neu ermittelt.
- Neu in der Wetterkarte: Eine kleine Zeile zeigt, wie die letzte Ortung ausging (Alter und Genauigkeit der Position, Abstand zum vorher gespeicherten Ort) oder warum keine Position kam (z. B. Berechtigung fehlt, Android liefert nichts). Fehlt die Berechtigung, gibt es einen Knopf zu den Android-Einstellungen.

## Version 1.8.2: Suche in den Einstellungen

- Suchfeld ganz oben in den Einstellungen. Es sucht in allen sichtbaren Texten der Einträge (Titel, Beschreibung, Werte) und im Abschnittsnamen; alle Suchwörter müssen vorkommen. Umlaute werden vereinfacht („groesse“ findet „Größe“). Passt der Abschnittsname, erscheint der ganze Abschnitt. Die Texte werden beim Suchen aus der Seite gelesen, neue Einstellungen sind also automatisch suchbar. Nicht gefunden werden Texte, die erst in Auswahlfenstern stehen.
- Abschnitt „Netzwerk“ ganz oben: die beiden Schalter für Hintergrundläufe (mobile Daten, Roaming) sind jetzt dort leichter zu finden. Mobile Daten und Roaming für ganz Feder gehören in die Android-Einstellungen.
- Eine globale Netzsperre in Feder (1.8.0) wurde wieder entfernt: Nutzen gering gegenüber den Systemeinstellungen, und sie stand im Verdacht, den Start zu stören.

## Version 1.9.0: Datensparmodus und Zeitgrenzen im Netz

**Datensparmodus (Einstellungen, Abschnitt „Netzwerk“):**
- Ein Schalter. Ist er an und die Verbindung Mobilfunk oder Roaming, warten große Dinge auf WLAN: Filme und Live-TV beim Start, Speichern aus der Mediathek (auch Fortsetzen), Browser-Downloads und das Laden der Sprachmodelle. Kleines läuft weiter: Mail-Kopfzeilen, Kalender, Aufgaben, Wetter.
- Statt zu laden zeigt Feder einen Hinweis. Mit „1 Stunde erlauben“ (nur solange Feder läuft) lässt sich der Modus aussetzen.
- Das ist keine Sperre: Er schränkt nur die genannten Dinge ein. Mobile Daten und Roaming für ganz Feder gehören in die Android-Einstellungen (Apps, Feder, Mobile Daten).
- Die zwei Schalter für Hintergrundläufe stehen jetzt ebenfalls im Abschnitt „Netzwerk“.
- Nicht erfasst (Fakt): der Abgleich der Bildersammlung mit Nextcloud, Update-Downloads und alles, was Android-Bausteine selbst laden. Die Verbindungsart wird alle 5 Sekunden erkannt, im Moment des Wechsels kann also kurz noch das alte gelten.

**Zeitgrenzen im Netz:**
- Jede Verbindung, die Feder aufbaut, hat jetzt eine Grenze von 20 Sekunden für den Aufbau (zentral in der HTTP-Verbindung). Die Update-Prüfung wartet höchstens 25 Sekunden auf eine Antwort. Browser-Downloads und das Laden der Sprachmodelle brechen ab, wenn 45 Sekunden gar nichts mehr ankommt, mit einer Meldung statt eines endlosen Wartens.
- Der Start von Feder wartet nicht auf das Netz (geprüft im Code, nur lokale Dinge). 
- Unsicher: Nicht jeder Nextcloud-Zugriff hat eine Grenze für das Warten auf die Antwort; der Verbindungsaufbau hat eine (10 Sekunden).

## Version 1.10.0: Wächter

- Zweck: Hängt die Oberfläche von Feder (besonders als Startbildschirm), soll Feder sich selbst neu starten, damit das Gerät nicht neu gestartet werden muss.
- Arbeitsweise: Dart erzwingt im Vordergrund alle 4 Sekunden ein Bild und meldet es an einen Wächter in Kotlin (eigener Thread). Fehlt die Meldung 25 Sekunden lang, beendet der Wächter den Prozess. Als Startbildschirm startet Android Feder dann von selbst neu; sonst genügt der nächste Start. Beim nächsten Start steht „Wächter hat Feder neu gestartet“ im Protokoll.
- Bremse: höchstens zwei Neustarts in zehn Minuten, danach gibt der Wächter in diesem Lauf auf (keine Schleife). Schalter „Wächter“ in den Einstellungen (Standard: an).
- Nur im Vordergrund aktiv (nicht bei Hintergrund, Bildschirm aus, Bild-in-Bild).
- Grenzen (Fakt): Er erkennt nur, dass nicht mehr gezeichnet wird. Er erkennt nicht, wenn gezeichnet wird, der Inhalt aber falsch ist (zum Beispiel ein leerer Bildschirm mit laufendem Drachen). Ungespeicherte Eingaben der letzten Sekunden können beim Beenden fehlen. Der Absturzschutz beim Start (Notfall-Startbildschirm) bleibt unabhängig davon bestehen.
- Unsicher: Der Schwellenwert 25 Sekunden ist geschätzt. Eine sehr lange Rechenarbeit im Hauptthread (länger als 25 Sekunden) würde fälschlich als Hängen gewertet. Auf dem Gerät ungetestet.

## Version 1.11.0: Foto in der Kalenderkachel des Tagebuchs

- Hat ein Eintrag ein Foto, zeigt die Tageskachel im Tagebuch-Kalender dieses Foto (zugeschnitten, Tageszahl oben links auf dunklem Grund) statt der gelben Kachel mit Punkt. Ohne Foto bleibt es bei Gelb und Punkt. Die Kacheln sind etwas höher (64 statt 52).
- Welches Foto: das erste Foto der Leiste, dasselbe wie das Vorschaubild in der Liste. Bei mehreren Einträgen an einem Tag zählt der erste mit Foto.
- Erkennung: Das Vorschaubild eines Eintrags ist bei einem Foto höchstens 360 Pixel breit, bei einer Textseite immer 720. Daran erkennt der Kalender, ob es ein Foto ist. Es gibt keine neuen Dateien, und es gilt auch für ältere Einträge, sofern ihr Vorschaubild schon nach dieser Regel gespeichert wurde (Unsicher bei sehr alten Einträgen: dann einmal öffnen und schließen).
- Fakt: Stempel zählen nicht als Foto (wie bei der Liste).

## Version 1.11.1: Wetterzeile unter dem Datum (schmale Bildschirme)

- Auf schmalen Bildschirmen (Breite unter 600, also Handy hochkant) steht die Zeile mit Ort, Wettersymbol, Temperatur und Regen klein, aber lesbar unter dem Datum in der Kopfzeile der Startseite. Vorher teilte sie sich mit Datum und Netz-Symbol eine Zeile und war auf dem Handy zu kurz.
- Auf breiten Bildschirmen (Tablet) bleibt alles in einer Zeile.

## Version 1.11.2: Widgets von Apps ohne Startsymbol

- Fehler: Eine App, die nur Widgets bietet (kein Startsymbol), erschien nicht in der Widget-Auswahl. Vermutung: Seit Android 11 sieht Feder nur Apps, die im Manifest als sichtbar eingetragen sind (bisher nur Apps mit Startsymbol).
- Reparatur: Im Manifest sind jetzt auch Widget-Anbieter (Aktionen für Widget-Aktualisierung und Widget-Einrichtung) sichtbar eingetragen. Es gibt weiterhin keine Berechtigung „alle Apps sehen“.
- Unsicher: Auf dem Gerät ungetestet. Bleibt die App trotzdem unsichtbar, ist der nächste Schritt eine Prüfung, was `installedProviders` auf deinem Gerät liefert.

## Version 1.12.0: Wechsel-Widget in halber Höhe

- Das Wechsel-Widget lässt sich auf der Startseite jetzt auf eine Zeile verkleinern (vorher mindestens zwei). Die gezeigten Widgets kennen die Ein-Zeilen-Ansicht schon („tiny“).
- Braucht ein gezeigtes Widget (zum Beispiel ein Android-Widget) mehr Platz als eine Zeile, wird es abgeschnitten statt überzulaufen.
- Unsicher: Wie gut jedes einzelne Widget in einer Zeile aussieht, ist auf dem Gerät ungetestet.

## Version 1.13.0: Große PDFs im Notizbuch

- Fakt: Beim Einfügen eines PDFs wird jede PDF-Seite eine eigene Notizseite, alle Seiten liegen im Arbeitsspeicher, und bisher bekam jede Seite einen eigenen Rückgängig-Eintrag. Bei Tausenden Seiten macht das das Notizbuch langsam.
- Neu: Hat das PDF mehr als 200 Seiten, fragt Feder nach dem Seitenbereich (Vorschlag 1 bis 200). Weitere Seiten lassen sich danach mit demselben PDF und dem nächsten Bereich anhängen.
- Ab mehr als 30 neuen Seiten zeigt ein Fenster den Fortschritt, die Oberfläche bleibt dabei bedienbar.
- Bei mehr als 50 neuen Seiten gibt es keinen Rückgängig-Eintrag pro Seite mehr (spart Speicher). Das Einfügen lässt sich dann nicht mit einem Schritt rückgängig machen.
- Im Protokoll steht pro Import: Seitenzahl, Dauer und Speicherverbrauch davor und danach. Damit lässt sich auf dem Gerät messen, ab wann es zäh wird.
- Unsicher: Die Wirkung ist ungemessen. Das Notizbuch hält weiterhin alle angelegten Seiten im Speicher; der Bereich begrenzt nur, wie viele es sind. Ein Notizbuch, das Seiten erst beim Blättern anlegt (Stufe 2), würde das Dateiformat ändern und ist nicht gebaut.

## Version 1.13.1: Seitenübersicht bei vielen Seiten, Sprung zur Seitenzahl

- Fakt: Die Seitenübersicht hat bisher alle Seiten auf einmal gebaut, jede mit einer eigenen Vorschau samt PDF-Seite. Bei einer Notiz mit 480 Seiten führte das zu langem Laden und zum Absturz.
- Neu: Das Raster baut nur die sichtbaren Kacheln. Beim Öffnen springt es zur aktuellen Seite.
- Neu: „Zu Seite springen" (Seitenzahl eingeben) in der Kopfleiste des Notizbuchs und in der Seitenübersicht.
- Unsicher: Auch sichtbare Kacheln rendern die PDF-Seite noch in voller Seitengröße. Ob das beim schnellen Scrollen genug entlastet, ist auf dem Gerät zu messen.

## Version 1.14.0: Feder neu starten (erster Punkt in den Einstellungen)

- Neu: „Feder neu starten" ganz oben in den Einstellungen, mit Nachfrage. Feder speichert zuerst alle offenen Notizen (je höchstens 15 Sekunden). Klappt das bei einer Notiz nicht, nennt Feder sie und fragt, ob trotzdem neu gestartet werden soll.
- Danach beendet sich Feder. Als Startbildschirm startet Android Feder sofort neu; als Reserve plant Feder zusätzlich einen Start über den Wecker.
- Der Neustart zählt nicht zur Bremse des Wächters. Im Protokoll steht beim nächsten Start „Neustart über die Einstellungen".
- Unsicher: Gespeichert werden offene Notizen im Editor. Andere Daten (Mail, Aufgaben, Einstellungen) liegen schon beim Ändern auf dem Gerät. Der Reserve-Start über den Wecker ist auf neueren Android-Versionen möglicherweise gesperrt; ohne Wirkung auf den Neustart als Startbildschirm.

## Version 1.14.1: Halber Bildschirm nach Rückkehr aus einer anderen App

- Beobachtung: Nach dem Öffnen einer anderen App und der Home-Taste zeigte Feder den Inhalt nur zu etwa drei Vierteln der Höhe; eine Drehung ins Querformat und zurück behob es.
- Vermutung: Android meldet Feder nach der Rückkehr einen veralteten Rand unten, die Tastatur ist es nicht. Nicht bewiesen.
- Neu: Feder prüft im Vordergrund alle 3 Sekunden. Steht ein Rand unten zweimal hintereinander ohne Eingabefeld mit Fokus, fordert Feder die Fensterränder neu an (wie nach einer Drehung), höchstens drei Versuche. Läuft mit dem Schalter des Wächters.
- Neu: Nach jeder Rückkehr in den Vordergrund schreibt Feder die gemessenen Maße ins Protokoll (sofort und nach 1,5 s). Beim nächsten Fehler lässt sich daran ablesen, ob die Vermutung stimmt.
- Unsicher: Hilft die Neuanforderung nicht, bleibt der Fehler; das Protokoll zeigt dann, was Android gemeldet hat.

## Version 1.15.0: Rechner als schwebendes Fenster

- Neu: Der Tischrechner öffnet wie E-Mail, Kalender, To-Do und Kontakte als schwebendes Fenster (verschiebbar, in der Größe änderbar, auf eine Blase verkleinerbar). Es gibt einen fünften Fenster-Knopf mit Rechner-Symbol; er erscheint wie die anderen über den Plus-Knopf der Knopfleiste.
- Der Rechner im Fenster ist derselbe wie auf der Rechner-Seite (gleicher Papierstreifen und Speicher). Gespeicherte Knopf-Lagen bleiben erhalten, der neue Knopf bekommt eine Standardlage unter den anderen.
- Unsicher: Auf kleinen Bildschirmen ist das Fenster knapp; die Mindestgröße der Fenster gilt auch für den Rechner.

## Version 1.16.0: Animationsfiguren aus ZIP-Paketen

- Neu: Neben dem eingebauten Drachen gibt es vier Plätze für zusätzliche Animationsfiguren. Sie stecken nicht im Programm, sondern werden als ZIP eingelesen (Einstellungen → Kleiner Drache → Figur → „ZIP laden“). Gewählt wird per Auswahlknopf; Ersetzen und Löschen im Menü am Platz.
- Ablage: Ordner `/_Animationen` (verschlüsselt, mit Nextcloud abgeglichen wie die Bildersammlung). Es liegt immer nur die gewählte Figur im Arbeitsspeicher; Bögen werden auf höchstens 1260 Pixel Breite verkleinert geladen.
- Paketformat: Bildbögen mit 3 × 2 Bildern (png, webp oder jpg): `gehen` (Pflicht), `blick`, `feuer`, `flucht`, `gaehnen`, `schlafen`, `sitzen`, `pause`, `hopp`, `trink` (englische Namen `walk`, `look`, `fire`, `flee`, `yawn`, `sleep`, `sit`, `hop`, `drink` gehen auch). Optional `figur.json` mit `name`, `blick` („links“ oder „rechts“, Blickrichtung des Gehbilds) und `huepfen` (true: Figur hüpft beim Gehen leicht). Das Seitenverhältnis wird aus dem Bogen „gehen“ berechnet.
- Fehlt ein Bogen, bleibt das Verhalten aus: ohne `feuer` kein Feuer, ohne `gaehnen` und `schlafen` kein Einschlafen, ohne `pause`/`hopp`/`trink` das jeweilige Schild nicht, ohne `blick` bleibt die Figur im Gehbild stehen, ohne `flucht` läuft sie beim Verscheuchen schnell im Gehbild weg, ohne `sitzen` bleibt sie im ersten Gehbild stehen.
- Das Verhalten (Auftritte, Wartezeiten, Schilder, Berührung) ist unverändert.

## Version 1.17.0: Feder als Telefon-App (eingehende Anrufe, eigener Anrufbildschirm)

- Neu: Einstellungen → Startbildschirm → „Feder als Telefon-App“. Ein Tipp, Android fragt nach der Bestätigung (Rolle „Telefon“). Danach laufen Anrufe über Feder statt über die Telefon-App des Herstellers. „Telefon-App zurückgeben“ öffnet Androids Standard-Apps, dort lässt sich die alte Telefon-App wieder festlegen.
- Der Anrufbildschirm ist nativ (Kotlin, ohne Flutter) und läuft in einem eigenen Prozess. Er ist sofort da, auch wenn Feder nicht läuft, und ein Absturz von Feder beendet kein Gespräch.
- Eingehender Anruf: Benachrichtigung mit Vollbild-Anzeige (auch über dem Sperrbildschirm) und den Tasten Annehmen/Ablehnen. Klingelton und Vibration kommen vom System. Name aus den Kontakten, sonst die Nummer; bei mehreren SIM-Karten steht die SIM dabei.
- Im Gespräch: Stumm, Halten/Fortsetzen, Auflegen sowie die Audio-Wege, die das Telefon gerade anbietet (Hörer, Lautsprecher, Bluetooth, Kabel-Headset). Der Näherungssensor schaltet den Bildschirm beim Ohr-Halten aus (nur über den Hörer).
- Fragt Android bei einem ausgehenden Anruf nach der SIM, zeigt der Bildschirm die SIM-Karten zur Auswahl.
- Noch nicht in dieser Version: Wähltöne während des Gesprächs, Nummer aus „Wählen“-Links in die Wähltastatur übernehmen, Anrufliste, Mailbox-Taste.
- Unsicher (nur am Gerät prüfbar): ob Android den Bildschirm bei gesperrtem Gerät ohne die Vollbild-Berechtigung zeigt, ob Android Auto und die Bluetooth-Freisprecheinrichtung im Auto unverändert funktionieren, ob Samsung-Zusätze (z. B. Anrufaufzeichnung) fehlen.

## Version 1.18.0: Telefon ausgebaut (Anrufbildschirm, Mini-Leiste, Anrufliste, SIM, Mailbox)

- Neu: Anrufbildschirm überarbeitet. Kreis mit Anfangsbuchstaben, runde Symbol-Knöpfe mit Beschriftung (Stumm, Tasten, Halten, Hörer, Lautsprecher, Bluetooth, Headset), rotes rundes Auflegen, grünes Annehmen. Beim Bluetooth-Weg steht der Gerätename dabei (braucht die Bluetooth-Freigabe, sonst nur „Bluetooth“). Symbole: Material Icons (Apache-2.0).
- Neu: Wähltöne im Gespräch (Knopf „Tasten“, Ton solange die Taste gedrückt ist).
- Neu: Mini-Leiste über allen Apps (auch über Feder): Name, Zeit, Stumm, Lautsprecher, Auflegen. Ziehen verschiebt sie, Tippen öffnet den Anrufbildschirm. Sie erscheint nur im Gespräch (nicht beim Klingeln) und wenn der große Bildschirm nicht vorn steht. Braucht die Freigabe „Über anderen Apps einblenden“ (Einstellungen → Startbildschirm → „Mini-Leiste über anderen Apps“). Mit Mini-Leiste zeigt Feders eigene Anrufleiste nur noch klingelnde Anrufe.
- Neu: Wähltastatur mit Anrufliste (Symbol Uhr): letzte Anrufe mit Name (aus dem Anrufprotokoll, sonst aus den Feder-Kontakten, sonst Nummer), Zeit, Dauer und SIM; Filter „Verpasst“; Tippen ruft zurück.
- Neu: SIM-Wahl für Anrufe aus Feder: bei zwei SIM-Karten Auswahl „Standard / SIM-Name“ über dem Anrufen-Knopf; die Wahl wird gemerkt. „Standard“ heißt: Telefon entscheidet.
- Neu: Mailbox-Knopf in der Wähltastatur: ruft die Mailbox der gewählten SIM an (Anbieter-Mailbox, kein Abspielen in Feder).
- Unsicher (nur am Gerät prüfbar): ob die SIM-Namen in der Anrufliste bei allen Anrufen erscheinen (hängt vom Anrufprotokoll ab), ob Android die Mini-Leiste als eingeschränkte Einstellung meldet, ob die Mailbox-Nummer der SIM hinterlegt ist, ob Samsung verpasste Anrufe selbst meldet.

## Version 1.19.0: Anruferfoto, Gitter für die Fenster-Knöpfe, Wetter-Fenster mit Frost- und Regenwarnung

- Neu: Das Kontaktfoto des Anrufers erscheint rund im Anrufbildschirm und in der Mini-Leiste. Es kommt aus dem Android-Kontaktspeicher (nur dort, nichts wird kopiert oder gespeichert) und wird klein geladen (höchstens etwa 400 Pixel). Ohne Foto bleibt der Kreis mit Anfangsbuchstaben. Unsicher: ob die Kontakt-Synchronisation Fotos in den Kontaktspeicher bringt.
- Neu: Die schwebenden Fenster-Knöpfe rasten beim Loslassen auf ein Gitter ein (Knopfgröße plus kleiner Abstand, links/rechts und oben/unten gleicher Rand). Belegte Zellen werden übersprungen; der losgelassene Knopf bekommt seine Wunschzelle zuerst. Gilt auch, wenn alle Knöpfe zusammen gezogen werden (dann rasten alle einzeln ein).
- Neu: Wetter-Fenster (sechster schwebender Bereich). Zeigt den letzten Standort und bis zu fünf gemerkte Orte: aktuelle Temperatur, Tagesbereich, Regenwahrscheinlichkeit, die nächsten 24 Stunden und drei Folgetage. Orte werden per Namenssuche (Open-Meteo, es geht nur der eingetippte Name hinaus) hinzugefügt und mit dem Papierkorb entfernt. Hinweisplaketten bei Frost und Regen.
- Neu: Frost- und Regenwarnung (Einstellungen → Wetter, Schalter). Hintergrundprüfung etwa alle 3 Stunden für den letzten Standort und alle gemerkten Orte. Frost: Lufttemperatur in den nächsten 24 Stunden mindestens einmal 2 °C oder kälter, Meldung ab 14 Uhr, einmal am Tag je Ort. Regen: mindestens 40 % Wahrscheinlichkeit in den nächsten 3 Stunden, höchstens alle 6 Stunden je Ort. Von 22 bis 7 Uhr keine Meldung. Alle Orte stehen in einer gemeinsamen Meldung. Respektiert die Mobilfunk-/Roaming-Einstellung der Synchronisation.
- Unsicher: Android führt Hintergrundaufträge nicht auf die Minute genau aus (Energiesparmodus kann sie verzögern); die Schwellen sind fest eingebaut.

## Version 1.20.0: Telefon-Hintergrundbild, Wetter-Fenster per Tipp, Warnsymbole, Warnfenster

- Neu: Einstellungen → Telefon → „Hintergrundbild für Anrufe“. Das gewählte Bild wird auf höchstens 1400 Pixel verkleinert, als JPEG in den Dateien der App abgelegt und liegt zart (30 %) über der ganzen Fläche des Anrufbildschirms hinter allen Elementen. Entfernen im selben Abschnitt. Das Kontaktfoto des Anrufers bleibt rund davor.
- Neu: Tipp auf das Wetter-Widget öffnet das schwebende Wetter-Fenster mit allen gemerkten Orten. Dort lassen sich Orte anlegen und löschen; je Ort zeigt „14 Tage“ die Vorschau bis zu 14 Tage mit Stundenansicht.
- Neu: Warnsymbole (❄️ Frost, ☔ Regen) für den Standort in der Wetter-Karte, in jeder Ortskarte des Wetter-Fensters, als Punkt an der Glocke in der Kalender-Leiste und als Hinweisstreifen oben in „Erinnerungen“ (Tipp öffnet das Wetter-Fenster).
- Neu: Kommt eine Warnung für den Standort, erscheint zusätzlich ein Fenster in der Mitte über allen Apps (mit OK, schließt sich nach 10 Minuten). Nur für den Standort, nicht für gemerkte Orte. Braucht „Über anderen Apps einblenden“ (wie die Mini-Leiste).
- „Nicht stören“: Bei aktivem Nicht-stören (jede Stufe) erscheint das Fenster nicht; die Meldung in der Leiste kommt, wird von Android aber stumm gehalten, weil der Kanal keine Ausnahme bei „Nicht stören“ hat.
- Unsicher: ob Android das Fenster aus dem Hintergrundlauf immer zulässt (Hersteller-Akkusparmodi); das Fenster hängt am Prozess „:call“ und verschwindet, wenn Android ihn beendet.

## Version 1.20.1: Dialoge und Hinweise bleiben im schwebenden Fenster, 14 Tage je Ort

- Behoben: „14 Tage“ in einer Ortskarte zeigt jetzt den gewählten Ort (Name und Vorhersage dieses Orts), nicht mehr den Standort.
- Behoben: Dialoge, Auswahlblätter, Datums- und Zeitwahl, die aus einem schwebenden Fenster starten (neuer Ort, Papierstreifen leeren, Mail, Kalender, To-Do, Kontakte …), öffnen im selben Fenster statt dahinter. Technisch: alle Aufrufe nutzen den nächsten Navigator statt des Wurzel-Navigators; außerhalb der Fenster ändert sich nichts. Hinweise („Gespeichert“ …) erscheinen ebenfalls im Fenster (eigener Meldungsbereich je Fenster).
- Geändert: Tageswerte (höchste/niedrigste Temperatur) in der 14-Tage-Liste und in der Ortskarte sind größer und fett.
- Unsicher: Dialoge, die mit dem Kontext einer Seite außerhalb des Fensters gestartet werden, bleiben dort; Systemfenster (Dateiauswahl, Berechtigungen) liegen naturgemäß über allem.

## Version 1.21.0: Logo mit Telefon

- Neu: Das Feder-Logo (goldene Feder auf Marineblau) trägt unten rechts ein kleines Abzeichen mit Telefonhörer (goldener Ring, Hörer aus Material Icons, Apache-2.0). Damit ist Feder als Telefon-App auch für Dritte erkennbar, z. B. in Android Auto. Gilt für das Startbild-Symbol (Vordergrund, einfarbige Variante für Android-13-Themensymbole, altes Launcher-Bild) und die Vorlage `assets/icon/icon.svg`.
- Unsicher: Android Auto und manche Launcher zwischenspeichern Symbole; nach dem Update kann es einen Neustart des Telefons oder des Launchers brauchen, bis das neue Symbol erscheint. Die anderen Icon-Dateien unter `assets/icon` (iOS, macOS, Linux, Web) sind unverändert.

## Version 1.22.0: Erinnerung an verpasste Anrufe, Newsletter mit Float-Hülle

- Neu: Wird ein Anruf verpasst, merkt Feder ihn sich (Nummer und Zeit, nur in den privaten Einstellungen der App auf dem Gerät) und meldet ihn sofort in der Leiste („Verpasster Anruf“ mit Name oder Nummer) mit den Tasten Anrufen, Löschen und Verschieben. Danach erinnert Feder jede Stunde (ungefährer Alarm, keine Sonderfreigabe nötig), bis der Eintrag gelöscht oder die Nummer zurückgerufen wurde.
- Neu: Zur vollen Stunde erscheint zusätzlich ein Nachrichtenfenster in der Mitte über allen Apps: je verpasstem Anruf Name und „vor x Std.“, Tasten Anrufen und Löschen, dazu „Verschieben (3 Std.)“ (nächste Erinnerung erst in drei Stunden) und „Schließen“ (Erinnerung bleibt wie geplant). Kein Fenster bei „Nicht stören“ (jede Stufe) oder ohne „Über anderen Apps einblenden“; die Meldung in der Leiste bleibt.
- Einstellungen → Telefon → „Verpasste Anrufe: jede Stunde erinnern“ schaltet die stündliche Erinnerung ab (Marker-Datei in den App-Dateien). Aus bedeutet: nur die einmalige Meldung.
- Rückruf (auch von einer anderen App aus) oder ein später angenommener Anruf derselben Nummer löscht den Eintrag; Vergleich über die letzten neun Ziffern. Nach einem Neustart plant ein Empfänger den Alarm neu (nach rund fünf Minuten).
- Behoben (Newsletter): Mails, die ihren ganzen Inhalt in einen Container mit `float` und `width:0` stecken (Beispiel: Benachrichtigungsmails sozialer Netzwerke), wurden zu einem schmalen Streifen mit einem Buchstaben je Zeile. `float` und `width:0` werden jetzt aus Inline-Stilen entfernt.
- Unsicher: Das Newsletter-Ergebnis ist am Testbeispiel nachgebaut, am echten Gerät noch nicht gesehen. Die stündliche Erinnerung kann durch Akkusparmodi der Hersteller verspätet kommen, weil ungefähre Alarme gebündelt werden dürfen.
- Datenschutz (Stand des Codes): Der Anrufteil nutzt kein Netz. Fehlerberichte an einen Server sind in Feder fest abgeschaltet, App-Backup ist ausgeschaltet. Das Gespräch selbst läuft über das Telefonsystem von Android, nicht durch Feder.

## Version 1.22.1: Liste verpasster Anrufe verschlüsselt

- Geändert: Die Liste der verpassten Anrufe (Nummer und Zeit) wird mit AES-256-GCM verschlüsselt abgelegt. Der Schlüssel liegt im Android-Schlüsselspeicher und verlässt ihn nicht. Er ist unabhängig vom Master-Schlüssel der Notizen, weil der Anrufteil ohne entsperrte Feder arbeiten muss. Eine alte, unverschlüsselte Liste aus 1.22.0 wird beim ersten Lesen verschlüsselt übernommen und der Klartext gelöscht. Lässt sich nicht verschlüsseln, wird nichts gespeichert.
- Grenze (Fakt): Die vollständige Anrufliste (wer angerufen hat, wen du angerufen hast) führt Android selbst im System-Anrufprotokoll; Feder liest sie nur und kann sie nicht verschlüsseln. Feder legt davon keine Kopie ab.
- Unsicher: Deinstallation oder gelöschter Schlüsselspeicher macht die Liste unlesbar (sie gilt dann als leer).

## Version 1.22.2: Mail-Widget-Datei verschlüsselt

- Geändert: Die Datei, aus der das Mail-Widget liest (Absender, Betreff, Zeit, Mail-Kennung der neuesten Mails), liegt nur noch verschlüsselt im privaten App-Speicher (AES-256-GCM, Schlüssel im Android-Schlüsselspeicher). Dart gibt die Daten an Android weiter, das verschlüsselt und schreibt. Eine alte Klartext-Datei wird nicht mehr gelesen und gelöscht.
- Nachteil (Fakt): Im Hintergrund-Lauf der App gibt es den Kanal zu Android nicht. Dort wird nichts mehr geschrieben; das Widget zeigt den Stand vom letzten Öffnen der App, bis sie wieder offen war.
- Geprüft (Fakt): Mail-Datenbank (inkl. Entwürfe), Mail-Zwischenspeicher und Konto-Zugangsdaten sind verschlüsselt. Anhänge liegen nur kurz als Datei im Cache, solange sie extern geöffnet werden.

## Version 1.23.0: Nummer aus der Anrufliste kopieren und teilen

- Neu: In der Anrufliste (Wähltastatur → Anrufliste) öffnet langes Drücken auf einen Eintrag ein Blatt mit der Nummer (markierbar), „Nummer kopieren“ und „Nummer teilen“ (Mail, Messenger …). Antippen ruft weiter an.
- Unsicher: Ohne Gerät nicht mit einem Widget-Test abgedeckt, weil die Anrufliste über Android geladen wird; die Prüfung stellt nur sicher, dass der Code übersetzt und die übrigen Tests laufen.

## Version 1.23.1: Zweiter Anruf sichtbar und bedienbar

- Behoben: Bei zwei gleichzeitigen Anrufen zeigte die Anrufoberfläche nur „Weitere Anrufe: 1“, ohne Name und ohne Bedienung. Jetzt steht für jeden weiteren Anruf eine Zeile „Zweiter Anruf: Name (wartet/klingelt/läuft)“.
- Neu: Läuft ein Gespräch und ein weiterer Anruf wartet oder läuft, gibt es „Wechseln“ (aktuelles halten, anderes fortsetzen), „Auflegen“ (nur diesen Anruf) und, wenn das Netz es erlaubt, „Zusammen“ (Konferenz).
- Neu: Klingelt ein zweiter Anruf, stehen „Ablehnen“, „Halten + annehmen“ (das laufende Gespräch wird gehalten) und „Auflegen + annehmen“ (das laufende Gespräch wird beendet) bereit.
- Unsicher: Nicht am echten Gerät mit Netz getestet. „Wechseln“ und „Zusammen“ hängen davon ab, was Anbieter und SIM erlauben; ohne Halten-Fähigkeit des Netzes fehlen die Tasten. Die kleine Leiste (Mini-Leiste) zeigt den zweiten Anruf noch nicht.

## Version 1.24.0: Männchen beim Anruf, Konferenz, Zweitanruf in der Leiste, Kontakt aus der Anrufliste

- Neu: Animationsfigur auf dem Anrufbildschirm. Es ist keine Figur in der App eingebaut. Sie kommt aus den Animationsfiguren (Einstellungen → Kleiner Drache → Figur → „ZIP laden“, verschlüsselt in `/_Animationen`, mit Nextcloud abgeglichen) und läuft nur, wenn eine Figur (Platz 1 bis 4) gewählt ist. Ohne gewählte Figur oder mit dem eingebauten Drachen zeigt der Anrufbildschirm keine Figur.
- Paketformat: zusätzlicher Bogen `anruf` (auch `telefon`, `call`, `phone`), 3 × 2 Bilder wie die anderen. Bild 1 = Anruf kommt, Bilder 2 bis 5 = telefoniert (Laufzyklus), Bild 6 = Ruhe. Fehlt `anruf`, wird `gehen` genommen. Liegt im ZIP nur `anruf`, wird er auch als `gehen` abgelegt (das Paket ist sonst unvollständig).
- Ablauf: Klingelt es, wippt die Figur unten in der Mitte (Bild 1). Im Gespräch läuft sie groß (42 % der Bildschirmhöhe) in etwa 12 Sekunden über den Bildschirm, wartet etwa 40 Sekunden und läuft in Gegenrichtung zurück. Berührungen gehen durch sie hindurch. Ein weißer Hintergrund des Bogens wird von den Rändern her durchsichtig gemacht.
- Technik: Feder legt den Bogen der gewählten Figur als Datei in den App-Dateien ab (`phone_figure.img`, entschlüsselt, wie das Telefon-Hintergrundbild; wird gelöscht, wenn keine Figur gewählt ist). Der Anrufteil in Kotlin liest sie dort.
- Neu: Konferenz. Läuft ein Gespräch und ein zweites wartet, gibt es „Konferenz“ (beide zusammenschalten). Ob das Netz es erlaubt, entscheidet der Anbieter; meldet er es nicht, kommt ein Hinweis, der Versuch wird trotzdem gemacht. Teilnehmer einer Konferenz erscheinen als „Konferenz (n)“.
- Neu: Die schmale Anruf-Leiste zeigt „2. Anruf: Name“ und hat einen Umschalt-Knopf (halten und fortsetzen).
- Neu: In der Anrufliste hat eine Nummer ohne Kontakt ein Symbol „Kontakt zuordnen oder anlegen“ (auch im Blatt bei langem Drücken): neuer Kontakt mit der Nummer, oder zu einem vorhandenen Kontakt hinzufügen (Auswahl mit Suche; der Kontakt öffnet mit der neuen Nummer zum Bestätigen).
- Zurückgenommen: Die Mail-Widget-Datei (1.22.2) wird wieder unverschlüsselt geschrieben, damit sich das Widget auch im Hintergrund aktualisiert. Sie enthält Absender, Betreff, Zeit und Mail-Kennung der neuesten Mails (keine Mailtexte).
- Entfernt: „Freiform-Fenster“ im App-Menü des Launchers.
- Unsicher: Das Aussehen (Größe, Abstände, Bild 6 als Ruhebild) und das Verhalten bei Anrufen habe ich nicht am Gerät gesehen. Die Figur kann die Tasten unten verdecken (sie ist nicht klickbar, die Tasten bleiben bedienbar). Die Konferenz und das Halten hängen am Netz.

## Version 1.25.0: Telefon-Männchen als eigene Figur, Bildersammlung in den Einstellungen

- Geändert (ersetzt die Figurenwahl aus 1.24.0): Das Telefon-Männchen ist eine eigene Figur nur fürs Telefonieren, unabhängig von Drache, Familie und der Wahl der Animationsfiguren. Der Bogen `anruf` gehört nicht mehr zu den Animationspaketen. Es erscheint nur auf dem Anrufbildschirm, solange telefoniert wird oder es klingelt.
- Ablage: eigener Ordner `/_Telefon`, verschlüsselt und mit Nextcloud abgeglichen (wie `/_Animationen`). Einlesen per ZIP in Einstellungen → Bildersammlung → „Telefon-Männchen“. Die Bilder stecken nicht in der App. Für den Anrufbildschirm (Kotlin, eigener Prozess) legt Feder die Bögen entschlüsselt in den App-Dateien ab, wie das Hintergrundbild.
- Format: Bogen `anruf` (Pflicht; auch `telefon`, `call`, `phone`): Bild 1 = Anruf kommt, Bilder 2 bis 5 = telefoniert, Bild 6 = Ruhe. Bogen `szene` (optional; auch `scene`, `drama`): sechs Bilder, die der Reihe nach gespielt werden (z. B. Kopf fassen, Telefon werfen, drauftreten, lachen, Daumen hoch). Beide Bögen 3 × 2 Bilder.
- Ablauf: Klingeln = wippen unten in der Mitte. Im Gespräch läuft das Männchen groß über den Bildschirm, wartet etwa 40 Sekunden, läuft zurück. Jeder zweite Lauf bleibt in der Mitte stehen und spielt die Szene (sechs Bilder zu je gut einer Sekunde), dann läuft es weiter. Ohne Bogen `szene` läuft es nur.
- Neu: Schieberegler „Größe des Männchens“ (20 bis 80 % der Bildschirmhöhe, Standard 42), wirkt beim nächsten Anruf.
- Geändert: Einstellungen: Der Abschnitt heißt „Bildersammlung“ und enthält Bildersammlung, Animationsfiguren (Drache) und die neue Kachel „Telefon-Männchen und Hintergrundbild“ (das Hintergrundbild für Anrufe ist von „Telefon“ dorthin gezogen). Die übrigen Telefon-Einstellungen bleiben unter „Startbildschirm“.
- Unsicher: Aussehen, Tempo und Szenenablauf nicht am Gerät gesehen. Beim Verschieben der Einstellungen ändern sich die Tasten-Schlüssel `phone-bg-set` und `phone-bg-remove` nicht.

## Version 1.26.0: Telefon-Männchen streift über den ganzen Bildschirm, auch über der Telefonleiste

- Im Anrufbildschirm läuft das Männchen nicht mehr unten entlang, sondern in Etappen zu zufälligen Zielen im ganzen Bild (Pausen von 1,5 bis 4 s dazwischen). Es verlässt den Bildschirm nie und bleibt das ganze Gespräch sichtbar. Klingeln: wippt oben mittig. Jede zweite Pause spielt die Szene.
- Pause = Bild 6 des Bogens „anruf“ (ist es leer, Laufbild 2). Berührungen gehen durch die Figur hindurch.
- Neu: `PhoneFigureOverlay` zeigt die Figur in einem nicht berührbaren Vollbild-Fenster über allen Apps, solange die Telefonleiste zu sehen ist. Größe: halbe Einstellung, mindestens 16 % der Höhe. Läuft nur, solange das Gespräch aktiv ist (nicht gehalten). Braucht „Über anderen Apps einblenden“ und geladene Bilder.
- Unsicher: Tempo, Größe und Aussehen sind nur im Code gebaut, nicht am Gerät gesehen.

## Version 1.27.0: Schritte-Widget (Health Connect)

- Neues Widget „Feder Schritte“: eine schmale Zeile (kleinste Höhe, eine Zelle) mit den Schritten von heute, einem Balken und dem Ziel. Die Balkenlänge ist die Zahl der Schritte im Verhältnis zum Ziel. Tippen liest sofort neu.
- Einstellungen → Startbildschirm → Schritte-Widget: Zugriff auf Health Connect erlauben, Schrittziel, Quellen (die Apps, die Schritte in Health Connect schreiben) und Zählweise (höchster Wert, Durchschnitt, Summe, niedrigster Wert). Ohne Quellenauswahl zählen alle gefundenen Quellen; empfohlen ist „Höchster Wert“, damit dieselben Schritte aus zwei Apps nicht doppelt zählen.
- Die Mindestversion von Android steigt auf 8.0 (API 26), weil die Health-Connect-Bibliothek das verlangt.
- Technik: `HealthSteps.kt` liest je Quelle `StepsRecord.COUNT_TOTAL` von Mitternacht bis jetzt (Aggregation mit Filter auf die Quell-App). `StepsWidget.kt` zeichnet das Widget und liest alle 30 Minuten per WorkManager. Berechtigungen: `READ_STEPS`, ab Android 14 `READ_HEALTH_DATA_IN_BACKGROUND`. Health Connect verlangt eine Erklärungsseite: `HealthRationaleActivity`.
- Datenschutz: nur Schritte, nur lesen, kein Netz, nichts in Protokollen. Zahlen und Einstellungen liegen in den privaten App-Einstellungen dieses Geräts.
- Grenzen: Health Connect liegt pro Gerät. Das Widget zeigt Schritte nur auf dem Gerät, auf dem die Uhren-App in Health Connect schreibt. Ein Abgleich zwischen Geräten (verschlüsselt über Nextcloud) ist nicht gebaut.
- Unsicher: Lesen im Hintergrund und die Paketnamen der Quellen sind nur im Code, nicht am Gerät geprüft.

## Version 1.28.0: Gesundheits-Widget auf der Feder-Startseite

- Neuer Startseiten-Widget-Typ „Gesundheit“ (Widget hinzufügen, wie die anderen Feder-Widgets; nicht das Android-Widget aus 1.27.0): in einer Zeile Schritte mit Balken zum Ziel, letzter Blutdruck (letzte 7 Tage, mit Uhrzeit oder Wochentag), durchschnittlicher Puls von heute und letzter Blutsauerstoff (letzte 7 Tage). Läuft in der kleinsten Größe (eine Zeile) und wächst mit.
- Fehlt ein Wert in Health Connect oder ist er nicht erlaubt, erscheint er nicht. Gibt es Health Connect nicht oder gar keinen Wert, bleibt das Widget leer (nur beim Bearbeiten steht ein Hinweis). Fehlt noch die Erlaubnis, steht ein Hinweis; Tippen fragt sie an.
- Neue Berechtigungen (nur lesen): Blutdruck, Herzfrequenz, Sauerstoffsättigung. Beim ersten Mal fragt Health Connect erneut.
- Datenschutz: die Werte werden bei jedem Öffnen und alle 5 Minuten frisch aus Health Connect gelesen und nur im Arbeitsspeicher gehalten; keine Datei, kein Netz, keine Protokolle.
- Schritte-Quellen und Ziel stellst du wie bisher unter Einstellungen → Startbildschirm → Schritte-Widget ein. Blutdruck, Puls und Sauerstoff nehmen alle Quellen (Health Connect ordnet doppelte Daten selbst).
- Unsicher: nicht am Gerät gesehen. Ob Hilo und die Uhr Werte in Health Connect ablegen, zeigt Health Connect unter den jeweiligen Datentypen.

## Version 1.29.0: Diagramme aus Excel übernehmen, KI überarbeitet Dokumente und Tabellen

- **Excel-Import mit Diagrammen** (`xlsx_io.dart`, `_readCharts`): Säulen, Balken, Linie, Fläche (als Linie) und Kreis werden gelesen und als Feder-Diagramm angelegt, verbunden mit den Zellen (aktualisieren sich bei Änderungen). Lage und Größe kommen aus der Verankerung (ein-/zweizellig/absolut); Spaltenbreiten und Zeilenhöhen des Blatts werden eingerechnet. Titel und Legende werden übernommen.
- Grenzen: nur Daten vom selben Blatt, zusammenhängend (Rubrikenspalte direkt links der Werte, optional Kopfzeile mit Reihennamen; auch Reihen in Zeilen). Streu-, Netz-, Kombi- und Blasendiagramme, Daten von anderen Blättern oder aus verstreuten Zellen werden nicht übernommen und im Importhinweis gezählt. Farben, Achsenformate und Datenbeschriftungen des Originals gehen verloren (Feder zeichnet mit eigenen Farben). Der Excel-Export enthält weiterhin keine Diagramme.
- **KI überarbeitet das ganze Dokument** (Dokument → KI-Symbol ohne Markierung → „Ganzes Dokument überarbeiten“; `lib/data/ai/ai_rework.dart`, `ai_rework_dialog.dart`): Absätze werden nummeriert gesendet, die KI liefert nur geänderte Absätze (ändern, entfernen, neue dahinter). Vorschau mit Alt/Neu, Übernehmen als **ein** Schritt (ein Delta, ein Rückgängig). Absätze mit Bildern oder Tabellen sind gesperrt. In geänderten Absätzen gehen Zeichenformate verloren, Überschriften und Listen bleiben (der Zeilenumbruch bleibt). Grenze 40 000 Zeichen. Wird das Dokument während des Wartens geändert, wird nichts übernommen.
- **KI arbeitet die Tabelle um** (Tabelle → Menü → „KI: Tabelle umarbeiten …“): bei mehreren markierten Zellen die Auswahl, bei einer Zelle das ganze Blatt (höchstens 300 Zeilen, 26 Spalten, 3000 Zellen). Gesendet werden die Zellen wie eingegeben (Formeln bleiben Formeln); die Anweisung verlangt Formeln statt fester Werte, angepasste Bezüge und unveränderte Verweise auf andere Blätter. Das Ergebnis wird in einer Kopie der Arbeitsmappe berechnet; Vorschau zeigt geänderte Zellen mit berechnetem Ergebnis und neue Formelfehler („Fehler korrigieren lassen“, ein Versuch). Übernehmen: „Als neues Blatt“ (Blatt „KI-Überarbeitung“, gleiche Zellpositionen) oder „Auswahl/Blatt ersetzen“ (nur wenn Platz frei und Blatt nicht geschützt; rückgängig über den Pfeil). Formate bleiben an den Zellen, Breiten ändern sich nicht. Verweise aus anderen Blättern auf dieses Blatt werden nicht angepasst.
- Datenschutz: Text bzw. Zellinhalt verlässt das Gerät erst nach „Senden“ an den gewählten Anbieter; der Dialog sagt das vorher.
- Unsicher: ob die KI Nummern und Tabulatoren immer sauber einhält (Absatznummern, Spaltenzahl) und ob Formelverschiebungen bei eingefügten Zeilen immer stimmen. Deshalb Vorschau und Prüfung. Nicht am Gerät mit echtem Schlüssel getestet.
- Tests: `test/ai_rework_test.dart`, Diagramm-Fälle in `test/xlsx_test.dart`.

## Aufräumen: Plattformen ohne Android entfernt

- **Fakt:** Entfernt wurden die Ordner `ios`, `macos`, `windows`, `linux`, `flatpak`, `snap` und `installers` sowie die zwei Tests `i18n_platform_files_test` und `version_test`, die nur diese Dateien prüften. Feder wird nur für Android gebaut.
- **Fakt:** Unverändert bleiben `android`, `lib`, `test`, die Workflows `feder-*.yml`, `patches` (vom Android-Build gebraucht), `LICENSE.md` und die Saber-Urhebervermerke (GPL-3.0).
- **Bewusst nicht angefasst:** Plattformabfragen in `lib` und die Paket-Einträge in `pubspec.yaml` (z. B. `platform_linux`), weil sie als Abhängigkeiten anderer Pakete gebraucht werden können.

## Version 1.30.0: Skat

- **Fakt (Code):** Neues Spiel „Skat“ in der Spieleübersicht (`lib/pages/games/skat_page.dart`). Dreiertisch, du gegen zwei Computerspieler, Wertung nach der Internationalen Skatordnung (Turnierregeln).
- **Fakt (Code):** Regeln und Abrechnung in `lib/data/games/skat.dart` (Reizwerte, Spitzen, Bedienpflicht, Stichgewinner, Spielwert, Überreizen, Schneider/Schwarz, Null; Gewinn +50 + Spielwert, Verlust −50 − 2 × Spielwert, Gegenspieler je +40 bei verlorenem Spiel; eingepasst zählt als Spiel ohne Punkte). Computerspieler in `lib/data/games/skat_ai.dart` (Faustregeln, keine Suche).
- **Fakt:** Die Spielliste läuft über mehrere Spiele, der Geber wechselt. Stand und laufendes Spiel werden gemerkt (`skatSave`, nur dieses Gerät).
- **Fakt:** Bestenliste zeigt Spiele, Siege als Alleinspieler und Gegenspieler, Punkte, bestes gewonnenes Spiel, beste Serie und die letzten Spiele mit Spielart, Wert und Punkten.
- **Nicht enthalten (bewusst):** Ouvert, Ramsch, Kontra/Re, Bockrunden, Vierertisch. Der Computer spielt nie Hand.
- **Unsicher:** Spielstärke des Computers (einfache Faustregeln) ist nur in Simulationen geprüft (gültige Spiele, 120 Augen), nicht auf Stärke.
- **Fakt (Code):** Spieleübersicht als Kachelraster (2 bis 4 Spalten je nach Breite) mit eigenem, selbst gezeichnetem Symbol und eigener Farbe je Spiel (`lib/pages/games/game_icons.dart`: Karten-Kaskade, Fächer, Skat mit verdecktem Skat, Bauer, Damebrett, Ludo-Kreuz, Würfel, Backgammon-Brett). Schlüssel `game-<name>` bleiben gleich.

## Version 1.31.0: Skat ausgebaut, Spielernamen und Bilder, Trainer

- **Fakt (Code):** Neue Spielarten: **Ouvert** (Farbe und Grand nur mit Hand, zählt als Schwarz angesagt und eine Stufe mehr; Null ouvert 46, mit Hand 59, auch nach dem Drücken) und **Ramsch** (Menü → „Ramsch statt Einpassen“, standardmäßig aus). Ramsch einfach gehalten: Grand-Regeln, der Skat zählt für den letzten Stich, wer die meisten Augen hat, bekommt sie als Minuspunkte, Durchmarsch +120. Kein Schieben, keine Jungfrau, kein Kontra/Re, keine Bockrunden. Der Computer spielt nie Ouvert.
- **Fakt (Code):** Stärkerer Computer (`skat_ai.dart`): Beim Kartenspielen rechnet er pro Karte Probespiele (zufällig verteilte, unbekannte Karten, bekannte Fehlfarben werden beachtet), beim Reizen, Hand-Entscheid und Spielwahl ebenfalls. Die Faustregeln bleiben als Grundlage und für Tests (`SkatAiConfig.fast`).
- **Unsicher:** Wie stark der Computer wirklich spielt, ist nicht gemessen, nur dass die Spiele gültig zu Ende laufen. Auf älteren Geräten kann das Rechnen den Zug des Computers etwas verzögern.
- **Fakt (Code):** Spieler festlegen (Menü → „Spieler festlegen …“, beim ersten Öffnen automatisch): Namen und Bilder aus der Bildersammlung für alle drei Plätze; der Mensch ist immer Platz 1. Gespeichert wird nur lokal (`skatPlayers`: Namen und Bildnummern). Bilder gehören in die Bildersammlung, nicht in den Code.
- **Fakt (Code):** Trainer (`skat_trainer.dart`, `skat_trainer_page.dart`): Nach dem Spiel „Stiche & Trainer“. Zeigt alle zehn Stiche mit Karten, Gewinner und Augen. Zu jeder eigenen Karte rechnet der Computer nach, welche erlaubte Karte im Schnitt die meisten Wertungspunkte bringt, und bewertet (Beste Karte, Gut, Ungenau, Fehler) mit kurzer Erklärung. Dazu Hinweise zu Spielwert, Überreizen und Drücken.
- **Unsicher:** Die Bewertung ist eine Schätzung aus Probespielen (je Karte 48), bei knappen Unterschieden kann sie schwanken. Die Erklärungen sind Regeln des Programms, keine Spielanalyse eines Menschen.
- **Fakt (Code):** Die Symbole der Spieleübersicht sind halb so groß. Die Bestenliste zählt Ramsch getrennt.
- Tests: `test/skat_trainer_test.dart` (Ouvert, Ramsch, Verlauf und Kopie, KI mit Probespielen, Trainer).

## Version 1.32.0: Skat mit Kontra/Re, Bockrunden, Ouvert für den Computer; Gesundheitszeile auf der Startseite

- **Fakt (Code):** **Kontra und Re** (Menü → „Kontra und Re“, standardmäßig aus): Nach der Ansage, vor der ersten Karte, darf jeder Gegenspieler Kontra sagen, danach der Alleinspieler Re. Kontra verdoppelt, Re vervierfacht den Spielwert bei der Abrechnung (Gewinn +50 + Spielwert × Faktor, Verlust −50 − 2 × Spielwert × Faktor, Gegenspieler weiter +40). Das ist eine Vereinsregel, nicht Teil der ISkO.
- **Fakt (Code):** **Bockrunden** (Menü → „Bockrunden“, standardmäßig aus): Ein Spiel mit Kontra/Re, ein Ramsch oder ein Einpassen löst drei Bockspiele aus (eine Runde am Dreiertisch), in denen der Spielwert (Ramsch: die Punkte) doppelt zählt. Das Stapeln mehrerer Auslöser ist erlaubt. Die Spielliste zeigt „Bock ×2 (noch n)“. Auch dies ist eine Vereinsregel.
- **Fakt (Code):** **Computer spielt Ouvert**, aber nur mit erdrückender Hand und nur, wenn die Rechnung in jeder Probe aufgeht: Farbe mit allen vier Buben und dem Trumpf-Ass sowie Grand mit allen vier Buben (jeweils nur aus der Hand), Null nur mit lauter Karten von Sieben bis Zehn. Seine Karten liegen dann offen oben auf dem Tisch. Das kommt selten vor.
- **Fakt (Code):** **Computer sagt Kontra/Re** nach Probespielen: Kontra, wenn der Alleinspieler fast nie gewinnt, Re, wenn er fast immer gewinnt. Mit den schnellen Faustregeln (Tests) nie.
- **Unsicher:** Wie gut diese Entscheidungen sind, ist nicht gemessen. Die Probespiele spielen die Gegner nach einfachen Regeln, das schätzt eher zu optimistisch für den Alleinspieler ein.
- **Fakt (Code):** Die Bilder der Spieler sind größer (Gegner 56, du 44, im Dialog 64).
- **Fakt (Code):** **Startseite:** Die Kopfzeile ist etwas höher (48 statt 44). Unter dem Datum stehen klein Schritte, Puls (Durchschnitt heute), Blutdruck und Blutsauerstoff aus Health Connect (`lib/pages/home/health_strip.dart`, gleiche Quelle wie das Gesundheits-Widget). Fehlende Werte erscheinen nicht; ohne Health Connect oder ohne Werte bleibt die Zeile weg. Aktualisierung alle fünf Minuten, solange die Startseite offen ist. Schalter: Einstellungen → Startseite → „Gesundheitswerte in der Kopfzeile“ (standardmäßig an). Die Werte bleiben auf dem Gerät.
- **Nicht gebaut:** Vierertisch (von dir gestrichen).
- Tests: `test/skat_kontra_test.dart`, `test/health_strip_test.dart`, Ergänzungen in `test/skat_ui_test.dart`.

## Version 1.32.1: Mail-Anzeige (dunkle Newsletter, Statusleisten, Logos)

- **Fakt (Bibliothekscode gelesen):** Die HTML-Anzeige wertet das alte Attribut `bgcolor` nicht aus, nur CSS. Dunkle Newsletter (weiße Schrift, Farbe nur über `bgcolor` an Body, Tabellen und Zellen) erschienen deshalb mit unsichtbarer Schrift auf hellem Grund.
- **Fix:** `bgcolor` wird bei allen Elementen in `background-color` umgewandelt (nur gültige Farbwerte). Die Farbe des Mail-Körpers geht auf einen Umschlag, weil der Körper selbst nicht ausgegeben wird.
- **Fix:** Beim Umwandeln tief verschachtelter Tabellen in Blöcke bleiben feste Breiten (`width="18"`) erhalten; Kreise und Ikonen wurden sonst zu Balken. Statusleisten mit Prozentspalten (vier Schritte zu je 25 %) bleiben nebeneinander.
- **Fix:** Bilder mit nur einer Höhe (Logos) verlieren die Höhenangabe und behalten so ihr Seitenverhältnis; alle Bilder bekommen `max-width:100%`.
- **Unsicher:** Das Rendering selbst lässt sich ohne Gerät nur über die Widget-Tests prüfen; wie die echten Mails aussehen, muss auf dem Tablet geprüft werden.
- Tests: `test/mail_render_fix_test.dart`.

## Version 1.32.3 (vormals 1.32.2): Mail-Anzeige allgemein angeglichen, Skat-Spielerbilder doppelt so groß

- **Fakt (Bibliothekscode gelesen):** Die Anzeige kennt `bgcolor` an Tabellen, Zeilen und Zellen, aber nicht am Mail-Körper und nicht an Blöcken; sie kennt kein `position`, `float` (ausgenommen), `text-transform`, `letter-spacing`, `word-break`, kein `overflow`-Beschneiden und versteht `width="100%"` an Bildern nicht (hängt „px“ an).
- **Neu in `mail_html.dart` (einmal für alle Mails):** (1) einfache Regeln aus `<style>` (Klassen, Tags, IDs, Nachfahren; ohne `@media`, Pseudoklassen, Attributwähler, `var()`) werden als `style` an die Elemente geschrieben, eigener `style` gewinnt, `!important` überstimmt; (2) `text-transform` wird auf die Texte angewendet; (3) versteckte Vorschautexte (`max-height:0;overflow:hidden`, `visibility:hidden`) bekommen `display:none`; (4) VML (`<v:…>`) entfällt, Office-Hüllen (`<o:p>`) lösen sich auf; (5) Bildattribute `width="100%"`, `NNpx`, `auto` werden zu etwas, das die Anzeige versteht; (6) `cellpadding` und `align` an Zeilen überleben das Umwandeln in Blöcke; (7) der Hintergrund des Mail-Körpers wird beim Anzeigen (nicht beim Antwort-Zitat) übernommen.
- **Bekannte Grenzen:** `@media`-Regeln (Spaltenbreiten für breite Bildschirme, Handyanpassungen) werden nicht ausgewertet; Dunkelmodus-Regeln der Absender ebenfalls nicht. Schriften aus dem Netz fehlen. Was die Anzeige sonst nicht kann, bleibt Näherung. Ein Browser-Engine-Leser (WebView ohne JavaScript) wäre die vollständige Lösung; das ist eine Grundsatzentscheidung und liegt als Vorschlag bei dir.
- **Skat:** Spielerbilder doppelt so groß (Gegner 112, eigenes Bild 88, Einstellungsdialog 128); gestaffelt nach Bildschirmhöhe (ab etwa 860 dp voll doppelt, bei 700 dp und weniger wie bisher). Die Gegner stehen mit Bild über dem Namen. Die Bedienknöpfe stehen jetzt fest unter dem Tisch, damit sie nicht aus dem scrollenden Bereich rutschen.
- Tests: `test/mail_render_fix_test.dart` (erweitert).

## Version 1.33.0: Sperrstein (neues Brettspiel für 1 bis 4)

- **Fakt (Code):** Neues Spiel „Sperrstein“ in der Spieleübersicht (eigenes Brett, eigener Name; `lib/data/games/sperrstein.dart`, `lib/pages/games/sperrstein_page.dart`). Es ist ein Wettlauf zum Ziel oben auf dem Brett mit Sperrsteinen als Hindernissen. Wer als Erster mit **einer** von vier Figuren das Ziel erreicht, gewinnt.
- **Brett:** 96 Felder aus sechs Bahnen mit Querwegen, oben ein Tor und das Ziel. Die vier Startfelder liegen in der untersten Reihe und sind gleich weit vom Ziel entfernt. Neun Sperrsteine stehen am Anfang auf dem Brett.
- **Regeln:** Würfeln, dann genau so viele Felder ziehen (Richtung an Kreuzungen frei, kein Feld im selben Zug zweimal). Figuren darf man überspringen, Sperrsteine nicht. Landen auf einer fremden Figur schickt sie ins Haus, auf einer eigenen ist es verboten. Landet man genau auf einem Sperrstein, nimmt man ihn mit und setzt ihn auf ein freies Feld (nicht unterste Reihe, nicht Ziel). Ziel nur mit genauer Zahl, kein Extrawurf bei der 6. Der Regeltext steht in der App unter Menü → Regeln.
- **Tisch-Modus** („Tablet liegt zwischen den Spielern“, im Dialog „Neues Spiel“): Bei mindestens zwei Menschen dreht sich das Brett samt Würfel, Namen und Hinweiszeile sanft zum Spieler am Zug (zu zweit gegenüber, zu dritt unten/links/rechts, zu viert rundum; kürzester Drehweg). Bei Computerzügen bleibt es stehen. Im Drehmodus ist das Brett im Hochformat etwa 30 Prozent kleiner, weil es in jede Richtung passen muss.
- **Computer:** drei Stufen, bis zu drei Computergegner. Zugwahl nach Fortschritt, Schlagen und Sperrstein-Nehmen; Stufe 3 meidet zusätzlich Felder, die Gegner in sechs Schritten erreichen. Der genommene Sperrstein wird auf den kürzesten Weg der vordersten gegnerischen Figur gesetzt (Stufe 1 setzt zufällig).
- **Messung (Fakt, Simulation mit 600 bis 1500 Partien je Einstellung, Python-Nachbau der Regeln):** Alle Partien gehen zu Ende (im Mittel etwa 170 Züge für alle zusammen, die längste knapp 1200). Mit gleich starken Computern und zufälligem Startspieler gewinnt jede Farbe 24 bis 27 Prozent. Beim ersten Entwurf mit Startfeldern in den Spalten 1, 3, 7, 9 gewannen die äußeren Farben etwa doppelt so oft wie die mittleren; deshalb liegen die Startfelder jetzt ganz außen versetzt (Spalten 0, 2, 8, 10), und der Startspieler wird zugelost. Stufe 1 gewinnt gegen Stufe 2 und 3 fast nie.
- **Unsicher:** Ob das Spiel am Tisch Spaß macht und ob die Regeln so gewollt sind, zeigt nur das Spielen auf dem Gerät. Die Simulation misst nur Fairness und Spiellänge.
- **Bilder:** Die Figuren sind die Ludo-Steine (gleicher Figurensatz). Der Sperrstein kommt als `sperr_stein.png|webp|jpg` im Figuren-ZIP (Figuren-Dialog → ZIP einlesen); ein ZIP nur mit diesem Bild genügt. Ohne Bild zeichnet die App einen rot-weiß gestreiften Stein selbst.
- **Statistik:** „Sperrstein gegen den Computer“ und „Sperrstein: Spieler“ in der Bestenliste; Partien werden wie bei Ludo gemerkt und können fortgesetzt werden.
- Tests: `test/sperrstein_test.dart` (Brett, Regeln, Speichern, Computer spielt vier Partien je Stufenmix zu Ende, Statistik, Bildimport), `test/sperrstein_ui_test.dart` (Ziehen, Sperrstein setzen, Drehung zum Spieler, Neues-Spiel-Dialog, Regeln).

## Version 1.33.1: Sperrstein größer, mit eigenem Start

- Das Brett wird in fester Größe gebaut und nur skaliert und gedreht. Die Größe richtet sich nach der Drehung: quer oder hochkant bekommt es jeweils den größten Platz, den der Bildschirm hergibt (am Tisch ohne das frühere Quadrat, daher deutlich größer).
- Die Namen stehen oben in den Häusern, der Würfel liegt in der Lücke zwischen den Häusern auf dem Brett. Die Hinweiszeile am Tisch ist nur noch eine Reihe hoch.
- Ohne laufende Partie fragt Sperrstein beim Öffnen zuerst nach den Mitspielern. Vor „Starten“ läuft nichts und es wird nichts gespeichert; „Abbrechen“ führt zurück zur Spieleübersicht.
- Tests: Startdialog, Abbrechen, Fortsetzen eines Spielstands.

## Version 1.34.0: Schnellnotiz-Fenster und Figuren-Schalter

- Neues schwebendes Fenster „Schnellnotiz“ (wie E-Mail, Kalender, To-Do …): zeigt dieselbe feste Notiz wie das Widget und der Reiter „Schnellnotiz“ im Notizregal. Die Taste dafür lässt sich wie die anderen frei setzen; das Plus in der Knopfleiste schaltet sie ein und aus.
- Neuer Knopf in der Knopfleiste: Tippen schaltet die laufenden Figuren (Drache oder zugeladene Figur) ein oder aus, lang drücken öffnet ihre Einstellungen (Figur, Größe).
- Tests: Figuren-Knopf, Fenster „Schnellnotiz“.

## Version 1.34.1: Sperrstein mit Brettbild

- Sperrstein nimmt wie die anderen Spiele ein Brettbild aus dem Figuren-ZIP: Datei `brett_sperrstein.webp` (Seitenverhältnis 11 : 15,4, hochkant). Der Schalter „Bildbretter statt Standardbrett“ gilt auch hier; Bretter zählen jetzt „von 5“.
- Mit Bild bekommen die Wege einen dunklen Rand und eine hellere Füllung, die Häuser sind kräftiger, damit alles auf dem Stein gut zu erkennen ist. Ohne Bild bleibt das Standardbrett unverändert.
- Test: ZIP mit `brett_sperrstein.webp` wird als Brett erkannt.

## Version 1.34.2: Sperrstein findet unterbrochene Partien wieder, Icon kleiner

- Beim Öffnen von Sperrstein wird die zuletzt offene Partie fortgesetzt. Ist die zu Ende gespielt, öffnet sich die zuletzt gespielte unfertige Partie aus der Liste. Nur ohne jede unfertige Partie kommt der Startdialog. Vorher war eine unterbrochene Partie in diesem Fall nur über „Gespeicherte Spiele“ erreichbar, das Menü gab es aber hinter dem Startdialog nicht.
- Das Sperrstein-Icon in der Spieleübersicht ist etwas kleiner gezeichnet.
- Test: nach einer beendeten Partie öffnet sich die unterbrochene.

## Version 1.34.3: Spieleübersicht kompakter

- Alle Kacheln sind gleich hoch (112) und das Icon nur noch halb so groß (22 statt bis zu 43). Die Untertitel sind kürzer und auf zwei Zeilen begrenzt; vorher machte eine dritte Zeile (Sperrstein, Skat) die Kachel höher als die anderen.
- Das Sperrstein-Icon ist wieder in voller Größe gezeichnet, weil es nun wie alle anderen im gleichen Kreis steht.

## Version 1.34.4: Mails mit `display:block` an Tabellenzellen

- Benachrichtigungs-Mails (z. B. von sozialen Netzwerken) setzen `display:block` an Tabellenzellen, auch an reine Abstandszellen. Im Browser bleiben das Zellen einer Zeile, die Anzeige stellte sie untereinander und die Kopfleiste mit Logo und Symbolen zerfiel in eine Spalte mit großen Lücken.
- Der Mail-Aufbereiter ignoriert `display` an `td`/`th` jetzt allgemein (`display:none` bleibt).
- Test mit einer nachgebauten Zeile (erfundene Werte).

## Version 1.34.5: Kopfleisten in tief verschachtelten Mails, Spielkacheln noch kleiner

- Der Mail-Aufbereiter löste tief verschachtelte Tabellen in untereinander stehende Blöcke auf, auch eine Kopfleiste mit Logo und Symbolen nebeneinander. Reine Abstandszellen (`&nbsp;`) und eine Abstandszeile mit `colspan` verhinderten die Ausnahme für kompakte Raster. Jetzt bleibt eine Tabelle ohne Unter-Tabellen mit kurzen Zellen und mindestens einer Zeile mit zwei Bildzellen eine Tabelle; Abstandszellen zählen dabei nicht.
- Spielkacheln: Höhe 90 statt 112, Icon 18, Schrift etwas kleiner.
- Test: Kopfleiste mit drei Symbolen in vierfach verschachtelter Mail bleibt eine Zeile (erfundene Werte).

## Version 1.35.0: Pyrojet, Schritt 1

- Neues Spiel „Pyrojet“ in der Spiele-Übersicht: ein Flugspiel mit Zwangs-Scrolling von links nach rechts in fester Pixelauflösung (320 × 200, 16 Farben des C64).
- Spielkern ohne Oberfläche in `lib/data/games/pyrojet.dart`, Seite und Zeichnung in `lib/pages/games/pyrojet_page.dart`. Sprites sind Zeichen-Matrizen im Code, es gibt keine Bilddateien.
- In diesem Schritt: Gelände der sechs Abschnitte, Laser, Bomben (höchstens zwei), Treibstoff, ruhende Ziele (Rakete, Tank, Geheimbasis, Hauptbasis), drei Leben, Extraleben ab 10 000 Punkten, Runden mit höherem Verbrauch.
- Steuerung: Touch-Tasten, Tastatur und Controller-Tasten (Steuerkreuz, A, B, Start). Modus „eine Taste“ oder „zwei Tasten“ im Menü.
- Hoch- und Querformat; der Spielstand bleibt beim Drehen erhalten.
- Bestwerte in der Bestenliste (Flüge, beste Punktzahl, weitester Abschnitt, Basen).
- Spiele-Übersicht jetzt immer zwei Spalten (2 × 5), Kacheln 84 hoch, Icons 14.
- Noch offen: Gegner (UFOs, Feuerbälle, startende Raketen), Ton, Feinschliff des Controllers.

## Version 1.36.0: Pyrojet, Schritt 2 (Gegner, Ton, Musik, Rüttler)

- Schiff, Ziele und Explosionen größer; Explosionen sind runde Kugeln mit Ring und Funken statt Vierecken.
- Neue Gegner: UFO-Wellen (Sinusflug, abschießbar), unzerstörbare Feuerbälle von rechts, manche Raketen starten, wenn das Schiff nah kommt. Mit jeder Runde werden sie schneller.
- Töne: Laser, Bombe, Explosion, Tankexplosion (dumpf, danach Zwei-Ton-Signal), Feuerball, UFO-Warble (solange ein UFO im Bild ist), Warnton bei wenig Treibstoff, Absturz, Extraleben, Basis/Stage-Clear. Sie werden mit `tools/pyro_sounds.py` selbst berechnet (Rechteck, Dreieck, Rauschen) und liegen als WAV in `assets/sounds/`.
- Musik: eine mitgelieferte, selbst berechnete Chiptune-Schleife; im Menü „Ton, Musik und Rüttler …“ lässt sich eine eigene Audio- oder Videodatei wählen (wird kopiert und in Schleife gespielt). Eigene Musik liegt nur auf dem Gerät, nicht im Repo.
- Rüttler: Android-Seite spricht die Vibration des verbundenen Controllers an (Absturz, Explosionen, Basis). Ob ein Controller das annimmt, hängt vom Gerät ab.
- Einstellungen: Musik, Geräusche (je mit Lautstärke) und Rüttler lassen sich getrennt aus- und einschalten.
- Tests: UFO-Welle, Abschuss, Feuerball, Raketenstart, Tank-Ereignis, Warnton.

## Version 1.36.1: Knopfleiste öffnet jedes Blatt nur einmal, Pyrojet schneller und mit mehr Tanks

- Die Tasten für Apps, Telefon (Wähltasten und Favoriten) und Sprache öffnen ihr Blatt nur noch einmal. Noch einmal drücken schließt es wieder. Auch schnelles Doppeltippen während des Ladens öffnet nur eines (`DockToggle`).
- Pyrojet: Bild und Schiff laufen schneller (Bildlauf 52 statt 32, Schiff 115 statt 85). Unter jedem Ziel liegt ein ebenes Stück Boden, sodass nun alle Ziele erscheinen; dadurch gibt es viel mehr Tanks, und spätestens nach etwa 600 Pixeln steht einer da. Ein Tank füllt 40 statt 35 auf.
- Tests: Tankabstände, ebener Boden unter allen Zielen, Dock-Blatt öffnet und schließt.

## Version 1.37.0: Pyrojet Schritt 3 – 12 Abschnitte, Schwierigkeitsgrade, neue Gegner, Sieg, HD-Darstellung

- 12 statt 6 Abschnitte: Gebirge, Höhle, Meteorfeld, Hochhäuser, Labyrinth, Raffinerie, Eisfeld, Vulkan, Schlucht, Megastadt, Tiefes Labyrinth, Festung. Beim Eintritt wird der Name kurz eingeblendet.
- In den Städten stehen Hochhäuser, über denen es eng wird; in den niedrigen Lücken dazwischen sitzen Raketen, Geschütze und Tanks.
- Das Spiel wird mit jedem Abschnitt und jeder Runde schneller; Gegnerdichte, Schussfolge und Raketentempo steigen mit.
- Vier Schwierigkeitsgrade (Leicht, Normal, Schwer, Extrem): mehr Gegner, weniger Tanks, höheres Tempo und höherer Verbrauch. Auswahl im Start- und Endbild und im Menü, wird gemerkt. Ein Test prüft für jede Stufe, dass der Treibstoff zwischen zwei Tanks reicht.
- Neue Gegner: Räuber (schießt gezielt), Jäger (verfolgt das Schiff in der Höhe), Meteor (3 Treffer), Mine; Feuerbälle lassen sich jetzt abschießen. Am Boden: Geschütz (schießt gezielt) und Flammenauslass (brennt im Takt, nicht zerstörbar).
- Sieg: Fällt die Basis der Festung, erscheint „SIEG!“ mit Punktestand und Rekord. „Weiterspielen“ startet die nächste, schnellere Runde mit Punkten und Leben, „Neuer Flug“ beginnt von vorn. Bestenliste zeigt „x von 12“.
- Rüttler: beim Absturz lang und mit voller Stärke, kräftig bei eigenen Treffern, leicht beim Aufschlag von Bomben.
- Darstellung: Pixel-Stil (neues Schiff, eigene Bilder je Gegner) oder „Hochauflösend (HD-Retro)“ mit Verläufen, Leuchten und Vektorformen; Umschalter im Menü.
- Tests: Abschnitte und Tempo, Stufen, Hochhaus-Abschnitt, neue Gegner, Geschütz, Flammenauslass, Sieg und Weiterspielen, Pixelbilder, Seite mit Stufenwahl und HD.

## Version 1.38.0: Pyrojet – Power-Ups, Labyrinth als Geschicklichkeits-Abschnitt, Korrekturen

- Satelliten (harmlos, fliegen langsam) tragen Power-Ups; wer sie abschießt, bekommt: Streuschuss (20 s, drei Schüsse im Fächer), Raketen (8 Stück, steuern auf das nächste Ziel), Flächenbomben (3 Stück, reißen im Umkreis alles mit), Steilbomben (25 s, fallen gerade nach unten) oder ein Extraleben. Die aktiven Waffen stehen oben in der Anzeige. Beim Absturz gehen sie verloren, beim Weiterspielen nach dem Sieg bleiben sie.
- Hochhaus-Abschnitte: die Lücken sind flacher und doppelt so breit, der Flugraum über den Türmen ist größer; Ziele stehen in den Lücken und sind mit Bomben erreichbar. Normale Bomben fallen steiler.
- Labyrinth (Abschnitt 5): offene Stücke mit Zielen und Tanks, dazwischen Tore, die abwechselnd oben und unten liegen. Das Spiel läuft dort langsamer (80 %, im Tiefen Labyrinth 85 %), Gegner sind seltener.
- Mindest-Flugraum in den engen Abschnitten erhöht, damit alle Abschnitte schaffbar sind.
- „GAME OVER“ statt „Flug beendet“; Bild und Schiff etwas schneller (Bildlauf 62, Schiff 122).
- Tests: Power-Ups (alle fünf), Satelliten harmlos, Labyrinth-Tore, Verlust beim Absturz.

## Version 1.39.0: Pyrojet-Korrekturen, Mail: Übersetzen-Symbol mit KI-Nachfrage

- Pyrojet: Power-Up-Satelliten je Stufe unterschiedlich oft (Leicht mehr, Normal wie bisher, Schwer und Extrem seltener).
- Pyrojet: Gegner, die im Gelände stecken, sind unsichtbar und wirkungslos (kein Treffer, kein Schuss, keine Kollision); sie explodieren nicht mehr im Fels.
- Pyrojet: Nach einem Absturz startet das Schiff in der Mitte des freien Raums vor ihm und ist knapp zwei Sekunden geschützt (blinkt), damit man nicht sofort wieder an einer Wand stirbt.
- Mail: Oben in der Lese-Ansicht gibt es ein Übersetzen-Symbol. Übersetzt wird nur beim Drücken (nie von allein, außer die Automatik ist ausdrücklich eingeschaltet). Ist das DeepL-Kontingent aufgebraucht, fragt Feder, ob diese Mail stattdessen mit der KI übersetzt werden soll; erst nach „Mit KI übersetzen“ geht der Text an die KI. Ein zweiter Druck blendet zwischen Original und Übersetzung um.
- Tests: Power-Up-Häufigkeit, Gegner im Fels, Neustart im freien Raum, DeepL-Kontingent-Ausnahme.

## Version 1.40.0: Mail übersetzen auf dem Gerät

- Dritter Übersetzer neben DeepL und KI: ML Kit übersetzt auf dem Gerät (kein Schlüssel, kein Kontingent, der Text bleibt auf dem Gerät).
- Nur das Sprachpaket wird einmalig je Sprache aus dem Internet geladen. Die Ausgangssprache wird aus dem Text erkannt.
- Ist das DeepL-Kontingent erschöpft, fragt die Mail-Ansicht: „Auf dem Gerät“ oder „Mit KI“. Nie automatisch.
- Ist weder DeepL noch KI eingerichtet, übersetzt das Übersetzen-Symbol auf dem Gerät.
- Die Qualität ist laut Anbieter für einfache Übersetzungen gedacht; ML Kit ist wie die Handschrift-Erkennung eine Google-Komponente (nicht quelloffen).

## Version 1.41.0: Übersetzen auf dem Gerät im Browser, Fortschrittsanzeige, Aufgaben-Antippen

- Browser: im KI-Menü gibt es „Seite übersetzen (auf dem Gerät)“. Es übersetzt den Bereich um den Bildschirm.
- Die Anzeige nennt den Schritt: Sprache wird erkannt, Sprachpaket wird geladen (einmalig), Übersetze auf dem Gerät.
- Lädt das Sprachpaket nach vier Minuten nicht fertig, bricht Feder mit einer Meldung ab (statt endlos zu drehen).
- Startseite: in den Listen „Heute“ und „Agenda“ öffnet das Antippen einer Aufgabe die Aufgabe. Erledigt wird sie nur über das Häkchen davor.

## Version 1.42.0: KI-Funktionen für Mails und Tagesbriefing (nur auf Tastendruck)

- Alle KI-Funktionen laufen ausschließlich nach Tipp auf einen Knopf. Nichts startet von selbst, nichts wird ungefragt gesendet oder angelegt.
- Mail lesen: neues KI-Menü (Stern) neben dem Übersetzen-Symbol.
  - Zusammenfassen: Kernsatz, Stichpunkte, Fristen und offene Fragen.
  - Antwort entwerfen: optional ein Wunsch in einem Satz; der Entwurf öffnet das Schreibfenster, gesendet wird erst, wenn du es tust. Fehlende Angaben stehen als [Platzhalter].
  - Termine und Aufgaben finden: Vorschlagsliste. „Anlegen“ öffnet den Termin- bzw. Aufgaben-Editor mit Vorgaben (Titel, Zeit, Ort, Frist); gespeichert wird nur dort.
- Startseite, Widget „Tagesübersicht“: Stern-Knopf für das Tagesbriefing aus heutigen Terminen, fälligen Aufgaben und verpassten Anrufen.
- An die KI gehen nur der jeweilige Mailtext (höchstens 12 000 Zeichen) bzw. die Briefing-Zeilen. Anbieter und Schlüssel stehen unter Einstellungen → KI.

## Version 1.42.1: Agenda-Widget mit Kalenderfarben

- Das Agenda-Widget zeigt bei Terminen einen Farbstreifen in der Farbe des Kalenders und bei Aufgaben das Kästchen in der Farbe der Aufgabenliste (wie bisher im Aufgaben-Widget).

## Version 1.42.2: Korrektur Agenda-Zeile

- Die Zeitangabe bei Aufgaben im Agenda-Widget hat jetzt genug Platz (kein Überlauf); Tests auf das neue Antippen angepasst.

## 1.43.0 – Briefing in der Kopfzeile der Startseite

- Neuer Stern-Knopf in der Kopfzeile der Startseite (neben Stift, Aktualisieren und Menü). Antippen öffnet die Wahl **Tag, Woche oder Monat**.
- Das Briefing fasst zusammen: Wetter (Standort; hat ein Termin einen Ort, zusätzlich das Wetter dort), Termine, Aufgaben (überfällige zuerst), verpasste Anrufe, ungelesene Mails (Anzahl und nur die Betreffzeilen, ohne Absender) sowie angefangene Filme, Serien und Lesestücke.
- Ablauf: erst ein Fenster mit dem Text (mit „Kopieren“), danach liegt derselbe Text als ausklappbare Meldung in der Statusleiste. Sie bleibt, bis ein neues Briefing abgerufen wird, und wird dann ersetzt. Sie aktualisiert sich nie selbst.
- Nur auf Tastendruck; es läuft nichts automatisch. Vor dem Senden steht im Fenster, welche Angaben an den KI-Anbieter gehen.
- Termine für Woche und Monat nur, soweit sie in Feder geladen sind (nächste 7 Tage und der angezeigte Monat); die Wettervorhersage reicht etwa 14 Tage.
- Der Stern-Knopf im Widget „Tagesübersicht“ entfällt (das Briefing liegt nur noch in der Kopfzeile).
- Neuer Meldungskanal „Briefing“ (leise, ohne Ton).

## 1.44.0 – Briefing gegliedert, gespeichert unter Erinnerungen

- Die Übersicht baut Feder selbst und zeigt sie gegliedert: Wetter mit Symbol (Jetzt und Heute, bei Woche und Monat je Tag), Termine, Aufgaben (überfällige rot), verpasste Anrufe, Mails (Anzahl und Betreffzeilen), Angefangenes mit 🎬 und 📖. Jeder Abschnitt ist eine Tabelle mit Zeit, Text und Zusatz (Ort, Temperatur, Fortschritt).
- Die KI schreibt nur noch eine kurze Einschätzung (zwei bis fünf Sätze) obendrauf. Fällt sie aus oder ist keine KI eingerichtet, gibt es die Übersicht trotzdem, mit Hinweis.
- Gespeichert: Das jeweils letzte Briefing von Tag, Woche und Monat liegt unter „Erinnerungen“ (Glocke) im Abschnitt „Briefings“ und lässt sich dort wieder öffnen. Es liegt nur lokal in den Einstellungen des Geräts. Tippen auf die Briefing-Meldung in der Statusleiste öffnet die Erinnerungen.
- Gemini: Das Antwortlimit der Anfrage liegt mindestens bei 4096 Zeichen-Token, weil das Modell seine Denkphase mitzählt; zu knappe Grenzen führten zu leeren Antworten. Leere Antworten nennen jetzt den Grund (Sicherheitsfilter, Limit, Abbruch), soweit der Anbieter ihn liefert.

## Version 1.45.0 – Netz-Prüfstelle und Roaming nur in EU/EWR

- **Zentrale Prüfstelle** (`lib/data/net/net_policy.dart`): eine reine Entscheidungsfunktion (`NetPolicy.decide`) und die Abfrage `darfJetztUebertragen`. Eingaben: Verbindungsart, getaktet (Hotspot), Land der Daten-SIM, Schalter, Größe, Vorder-/Hintergrund, Einmal-Freigabe.
- **Neue Auskunft vom System** (lokales Plugin `packages/feder_net`, läuft auch in WorkManager-Läufen): Art (WLAN/Mobilfunk/Roaming), getaktet, Ländercode des Mobilfunknetzes der Daten-SIM.
- **Schalter „Roaming nur in EU/EWR“** (Standard an) mit bearbeitbarer Länderliste (Standard: EU, Island, Liechtenstein, Norwegen, Schweiz, Vereinigtes Königreich). Außerhalb der Liste (oder bei unbekanntem Land) wartet alles; im Vordergrund fragt Feder nach und gibt auf Wunsch 15 Minuten frei, im Hintergrund wird nie nachgefragt.
- **Grenze für große Dateien** (Standard 50 MB) für den Datensparmodus; Hotspot/getaktetes WLAN zählt wie Mobilfunk.
- **Wartende Übertragungen** erscheinen unter „Wartende Aufgaben“ mit Status und „Einmal jetzt erlauben“.
- **Testseite „Netz simulieren“** (Einstellungen → Netzwerk): ändert nur, was die Prüfung sieht; greift nie aufs Netz zu; Hinweis im Verbindungs-Symbol; schaltet sich nach 30 Minuten und beim Neustart ab.
- **Angeschlossen:** Mail (IMAP/SMTP, große Mails), Browser-Download, Film-Wiedergabe (Kino), Speichern aus der Mediathek (auch der native Dienst), Sprachmodell-Download, alle WorkManager-Läufe (Meldungen, Mail, Wetter, Sync, Widget-Haken).
- **Noch nicht angeschlossen (Fakt aus dem Code):** Nextcloud-WebDAV (Aufgaben/Kalender/Kontakte), Wetter, KI, Übersetzung, News, Update-Prüfung – sie laufen über viele eigene HTTP-Aufrufe; WebView des Browsers.

## Version 1.46.0 – Ablage: Speicherort, Verschlüsselung, Import (Phase 2)

- **Einstieg:** Einstellungen → „Ablage“ (noch kein eigener Reiter in der Navigationsleiste).
- **Speicherort:** per Android-Ordnerwahl, gilt je Gerät; Feder legt darin den Unterordner „Feder-Ablage“ an. Nicht der App-Ordner `Android/data`.
- **Aufbau (Fakt aus dem Code):** Je Dokument eine Inhaltsdatei `<ID>.fab` und eine Meta-Datei `<ID>.<Fassung>.fam`, beide verschlüsselt, Zufallsnamen, flach, nie überschrieben. Die Meta-Datei (Name, Ordner, Größe, Zeit, SHA-256) wird zuletzt geschrieben; erst damit gilt das Dokument als angelegt. Kein Gesamtindex.
- **Verschlüsselung:** eigener abgeleiteter Schlüssel (`feder-ablage-v1`), XChaCha20-Poly1305 in Blöcken zu 1 MiB; Kopf, Blockzähler und „letzter Block“ gehen in die Authentifizierung ein. Vertauschte, fehlende, abgeschnittene oder fremde Blöcke und ein falscher Schlüssel fallen beim Entschlüsseln auf. Ein Vergleichswert aus einer unabhängigen Implementierung (libsodium) ist im Test hinterlegt.
- **Import:** Quellordner wählen → Übersicht → jede Datei wird verschlüsselt, zurückgelesen, entschlüsselt und mit der Prüfsumme der Quelle verglichen → Bericht. Quellen bleiben unverändert; Löschen nur nach Bericht und Eingabe von „LÖSCHEN“, nur für geprüft kopierte Dateien. Erneuter Import überspringt Vorhandenes (Pfad, Größe, Zeit).
- **„Alles prüfen“:** entschlüsselt jedes Dokument und vergleicht Größe und SHA-256. Unvollständige Reste (Inhalt ohne Meta) lassen sich löschen.
- **Grenzen:** Ansehen/Öffnen, Nextcloud-Abgleich, Papierkorb, Dauerdienst folgen in den nächsten Phasen. Anhängen an SAF-Dateien (Modus „wa“) ist nicht bei jedem Speicheranbieter gleich zuverlässig; die Rücklesung fängt Abweichungen ab (Unsicher, ob alle Anbieter es können).

## Version 1.47.0 – Ablage: Nextcloud-Abgleich, Konflikte, Papierkorb (Phase 3)

- **Server-Ordner:** `Feder-Ablage` im Nextcloud-Dateibereich. Dort liegen nur die verschlüsselten Dateien mit Zufallsnamen (keine Namen, Ordner, Vorschaubilder). Alle Dateien sind unveränderlich und eindeutig benannt; der Abgleich ist deshalb ein Vergleich der Dateinamen.
- **Meta-Namen:** `<ID>.<Fassung>.<Marke>.fam` (Marke = 8 Zufallszeichen). Umbenennen, Verschieben, Löschen und Wiederherstellen schreiben eine neue Meta-Fassung (Fassung + 1). Ältere Metas ohne Marke bleiben lesbar.
- **Konflikte:** Schreiben zwei Geräte dieselbe Fassung, bleiben beide Dateien. Die jüngere (bei Gleichstand die mit der größeren Marke) gilt als Dokument, die andere erscheint als Kopie „Name (Konflikt Gerät TT.MM.JJJJ).ext“. Auf allen Geräten dieselbe Auswahl, ohne Absprache. Löschen gegen Umbenennen: die Umbenennung gewinnt, nichts geht verloren.
- **Reihenfolge:** Inhalt wird vor der Meta-Datei hochgeladen und geladen. Heruntergeladene Dateien liegen als `.part`, werden Block für Block entschlüsselt und geprüft und erst dann umbenannt. Angefangene Downloads werden fortgesetzt; falsche Dateien werden verworfen.
- **Löschen:** „In den Papierkorb“ (Standard 30 Tage). Danach löscht der Abgleich Inhalt und Metas endgültig, lokal und auf dem Server; andere Geräte ziehen beim nächsten Abgleich nach. Fehlen auf dem Server auf einmal sehr viele bekannte Dateien (mehr als 20 %, mindestens 5), stoppt Feder und fragt nach, bevor es lokal löscht. Fehlt nur ein Inhalt, dessen Meta noch da ist, wird die lokale Kopie neu hochgeladen.
- **Modi je Gerät:** „Alles lokal vorhalten“ oder „Nur bei Bedarf laden“ (nur Meta-Dateien; das Öffnen folgt in Version 1.48).
- **Große Dateien:** ab 16 MiB in Teilen (Nextcloud-Teile-Upload, 8 MiB je Teil, Wiederaufnahme nach Abbruch); darunter ein einzelner PUT ohne Überschreiben.
- **Netz:** jede Übertragung geht durch die zentrale Netz-Prüfstelle. Gesperrt → Eintrag unter „Aufträge“ mit „Einmal jetzt erlauben“. Während des Laufs hält ein Vordergrunddienst (Typ Datensynchronisierung) Feder am Leben.
- **Grenzen (Unsicher):** Teile-Upload, Bereichsabruf und PROPFIND-Auswertung sind nur gegen simulierte Antworten getestet, nicht gegen einen echten Nextcloud-Server. Einbindung in die Gesamtsicherung folgt noch. Ein automatischer Abgleich im Hintergrund ist nicht eingebaut; der Abgleich startet von Hand.

## Version 1.47.1 – Ablage-Abgleich: Zeitgrenzen

- Fehler in 1.47.0: Antwortete der Server nicht, blieb „Verbinde mit dem Server …“ unbegrenzt stehen. Jetzt gibt es Zeitgrenzen (60 s für Anfragen, 20 s für die Nutzerkennung, 5–10 Minuten für Datenstücke) und eine Fehlermeldung mit dem betroffenen Schritt. Neue Statuszeile „Lese die Dateiliste vom Server …“.

## Version 1.47.2 – Ablage-Abgleich: Fehlertexte sichtbar

- Die Fehler des letzten Abgleichs (bis 50, mit Dateiname und Grund) erscheinen unter „Fehler des letzten Abgleichs“ im Abgleich-Abschnitt und lassen sich markieren und kopieren. Dateinamen sind Zufallsnamen, keine Klartextnamen.

## Version 1.47.3 – Ablage: automatischer Abgleich

- Ist „Mit Nextcloud abgleichen“ an, gleicht Feder von selbst ab: 20 Sekunden nach dem Start, bei Rückkehr in die App, 20 Sekunden nach einer eigenen Änderung (Import, Umbenennen, Löschen, Wiederherstellen) und alle 5 Minuten, solange die App läuft. Mindestabstand 4 Minuten (außer nach Änderungen). Läuft ein Abgleich schon, startet keiner zweiten.
- Netz: wie ein Hintergrundlauf (Mobilfunk- und Roaming-Schalter, Datensparmodus, EU/EWR-Regel). Gesperrt → still überspringen, kein Dialog.
- Der Vordergrunddienst (Benachrichtigung) startet erst, wenn wirklich hoch- oder heruntergeladen wird.
- Grenze (Fakt): Bei geschlossener App läuft kein Abgleich. Die Hintergrund-Jobs von Android haben keinen Zugriff auf den gewählten Ordner (der Ordnerzugriff hängt am Hauptteil der App); das wäre ein eigener Umbau.

## Version 1.47.4 – Ablage-Abgleich: Teile-Upload, Fehleranzeige

- Fehler in 1.47.0–1.47.3: Der Teile-Upload wertete die Serverantwort 200 (Teil überschrieben, z. B. nach einem abgebrochenen Lauf) als Fehler. Jetzt zählen 200, 201 und 204 als Erfolg.
- Bei Fehlern ohne Übertragung steht „Nichts übertragen · N Fehler“ statt „Alles auf dem neuesten Stand“.
- Die Fehlertexte lassen sich über „Fehler kopieren“ in die Zwischenablage legen (kein Markieren mehr, dadurch kein verdeckendes Auswahlmenü).

## Version 1.47.5 – Ablage: eindeutiger Gerätename

- Fehler: Der Standard-Gerätename wurde aus dem Namen des Speicherordners abgeleitet; heißt der Ordner auf zwei Geräten gleich, bekamen beide denselben Namen. Jetzt wird beim ersten Bedarf ein Zufallsname erzeugt und gespeichert (änderbar). Bereits geschriebene Dokumente behalten den alten Namen im Meta; das betrifft nur die Beschriftung von Konflikt-Kopien.

## Version 1.47.6 – Ablage-Abgleich: Fortschrittsanzeige

- Fehler: Der Text „Lade herunter (x von y)“ und der Balken wurden nicht aktualisiert; der Balken zählte nur innerhalb einer Datei und meldete bei kleinen Dateien nichts.
- Jetzt: Dateizähler („x von y“), Gesamtfortschritt in MB und Prozent und ein Balken über den ganzen Lauf, getrennt für Hochladen und Herunterladen. Die Anzeige aktualisiert sich bei jedem Schritt.

## Version 1.47.7 – Ablage-Abgleich im Hintergrund

- **Hintergrund-Job:** Ist „Mit Nextcloud abgleichen“ an, plant Feder einen WorkManager-Job (frühestens alle 15 Minuten, Android entscheidet nach Akku und Energiesparregeln). Er nutzt dieselben Netzregeln wie ein Hintergrundlauf (Mobilfunk, Roaming, EU/EWR, Datensparmodus) und fragt nie nach.
- **Ordnerzugriff im Hintergrund:** Der Hintergrund-Motor hat die Kanäle der Hauptaktivität nicht. Das Plugin `feder_net` hängt deshalb bei jedem Flutter-Motor den Zusatzkanal `de.luckykvd.feder/ablagebg` der App an (Reflexion auf `AblageBg`, nur Ablage-Methoden, nur App-Kontext).
- **Laufzeit:** Ein Hintergrundlauf hört nach 8 Minuten sauber auf (Android erlaubt etwa 10); der nächste setzt fort.
- **Sperre:** Eine Sperrdatei verhindert, dass Vordergrund und Hintergrund gleichzeitig abgleichen. Sie veraltet nach 5 Minuten ohne Lebenszeichen; ein laufender Abgleich erneuert sie.
- **Reparatur:** Dem Aufruf, der die Benachrichtigung „Feder-Ablage“ startet, fehlte die Ordneradresse, die der Kanal bei jedem Aufruf verlangt; die Benachrichtigung kam dadurch nie. Behoben.
- **Unsicher:** Ob Android aus dem Hintergrund-Lauf die Benachrichtigung zulässt (ab Android 12 für Dienste im Hintergrund eingeschränkt); ohne sie läuft der Abgleich trotzdem. Ob der Hintergrund-Motor den Schlüssel liest, ist nur für Mail und Nextcloud belegt, nicht für die Ablage.

## Version 1.47.8 – Ablage: schnelles Einlesen

- Fehler: Beim Öffnen der Ablage wurde jede Beschreibungsdatei (`.fam`) einzeln vom Speicher gelesen, mit zwei Zugriffen je Datei (Größe, Inhalt), nacheinander und bei jedem Öffnen und nach jeder Aktion neu. Mit mehreren hundert Dokumenten dauerte das auf langsamem Speicher sehr lange.
- Jetzt: Beschreibungsdateien ändern sich nie (jede Änderung ist eine neue Datei), deshalb merkt sich Feder gelesene Dateien in einem lokalen Merkzettel (`ablage_index.fai`). Er ist mit dem Ablage-Schlüssel verschlüsselt (wie die Beschreibungsdateien selbst), enthält also keine Klartext-Namen, und lässt sich bei Fehlern gefahrlos neu aufbauen. Gelesen werden nur noch neue Dateien der jeweils jüngsten Fassung, sechs gleichzeitig, mit der Größe aus der Ordnerliste.
- Der Inhalt der Dokumente wird dabei nie angefasst; Prüfungen beim Öffnen, Hochladen und Laden bleiben unverändert.

## Version 1.48.0 – Ablage als Dateimanager (Phase 4, Teil 1)

- **Office → Ablage:** Die Ablage ist der vierte Knopf in der Office-Zeile (Dokumente, Tabellen, Ablage, Rechner). Der Eintrag in den Einstellungen bleibt für Speicherort, Abgleich und Prüfung. Die alte Gesamtliste dort ist entfallen (sie baute alle Zeilen auf einmal auf und war bei vielen Dokumenten zäh).
- **Ordneransicht:** Ordner stehen vor den Dateien, Brotkrumen-Zeile, „Eine Ebene höher“ und die Zurück-Taste gehen eine Ordnerebene hoch. Ordner gibt es in der Ablage nur als Pfad im verschlüsselten Meta; ein Ordner entsteht, sobald etwas darin liegt, und verschwindet, wenn er leer wird. Ausnahme: der feste Ordner „Eingang“ steht oben immer da.
- **Sortieren:** nach Name, Typ, Geändert (Datum der Originaldatei), Abgelegt am und Größe, auf- und absteigend; Gleichstand entscheidet der Name. „Abgelegt am“ ist neu im Meta (`added`, bleibt bei Umbenennen und Verschieben gleich). Ältere Metas ohne diese Angabe zeigen die Zeit ihrer ältesten bekannten Fassung. Die Dateiendung bestimmt den Typ (Bild, PDF, Textdokument, Tabelle, Feder-Dokument/-Tabelle, Audio, Video, Archiv, …).
- **Suchen:** in Namen und Ordnerpfaden der ganzen Ablage, ohne Groß/Klein.
- **Auswählen:** langes Tippen startet die Auswahl; verschieben und in den Papierkorb für mehrere Dateien. Ordner lassen sich umbenennen, verschieben und in den Papierkorb legen (jede Datei darin bekommt eine neue Meta-Fassung; Inhalte werden nie angefasst). Beim Verschieben bekommt eine Datei „name (2).ext“, wenn der Zielordner den Namen schon hat – nichts wird überschrieben.
- **Dateien hinzufügen:** wählt eine oder mehrere Dateien des Geräts und legt sie in den geöffneten Ordner. Jede Datei wird verschlüsselt, zurückgelesen und geprüft (wie beim Import). Die Quelldateien werden nie verändert; nur von der Dateiauswahl angelegte Zwischenkopien werden gelöscht.
- **Teilen mit Feder:** Feder erscheint jetzt beim Teilen für jeden Dateityp (einzeln und mehrere). Notizen (`.sbn`, `.sbn2`, `.sba`, `.fba`) und Dateien ohne Endung gehen wie bisher ihren Weg; bei PDFs gibt es zu „Lesestube“ und „Notiz“ die dritte Wahl „In die Ablage (Eingang)“. Alles andere (Bilder, Word, Excel, Archive …) landet im Ablage-Ordner „Eingang“, verschlüsselt und geprüft; der Hinweis bietet „Zeigen“.
- **Öffnen:** Der Inhalt wird Block für Block entschlüsselt und geprüft, mit Größe und SHA-256 des Metas verglichen und erst dann als gewöhnliche Datei im privaten Zwischenspeicher der App abgelegt (nie im Ablage-Ordner). Bilder und PDFs öffnen im Feder-Betrachter, Word und Excel als importierte Kopie (wie bei Mail-Anhängen), alles andere in der zuständigen App. Zwischendateien werden nach einem Tag beim nächsten Besuch der Ablage gelöscht.
- **„Nur bei Bedarf laden“:** Liegt der Inhalt nur auf dem Server (Wolken-Symbol), lädt Feder ihn beim Öffnen unter den Netzregeln (Mobilfunk, Roaming, Datensparmodus) nach, geprüft und mit Fortschritt; läuft gerade ein Abgleich, kommt eine Meldung, es in einer Minute noch einmal zu versuchen.
- **Noch nicht in 1.48.0:** `.fdoc`/`.ftab` aus der Ablage öffnen und bearbeiten, Dokumente/Tabellen/PDFs aus Feder in die Ablage legen und zurück, Word-/Excel-Kopie beim Ablegen, Gesamtsicherung mit Ablage (alles 1.48.1).
- **Unsicher:** Wie schnell die Ansicht bei sehr vielen Dateien auf dem Tab Active 5 bleibt (die Liste baut nur die sichtbaren Zeilen auf); ob jede Dateiauswahl-App Mehrfachwahl anbietet; ob alle Apps beim Teilen die Dateien als Datei (nicht als Text) liefern.

## Version 1.48.1 – Dokumente und Tabellen in der Ablage (Phase 4, Teil 2)

- **In die Ablage verschieben:** Im Menü eines Feder-Dokuments und einer Feder-Tabelle gibt es „In die Ablage verschieben“. Zielordner wählen (auch neu anlegen), bestätigen. Das Dokument wird unverändert (`.fdoc` / `.ftab`, keine Umwandlung) verschlüsselt abgelegt, dabei sofort wieder entschlüsselt und mit der Prüfsumme verglichen. Erst danach wird die lokale Datei gelöscht. Schlägt etwas fehl, bleibt das Original unverändert.
- **Word/Excel-Kopie:** Schalter in Einstellungen → Ablage („Beim Ablegen Word/Excel-Kopie dazulegen“, Standard aus). Wenn an, liegt neben dem Feder-Dokument eine `.docx` bzw. `.xlsx`. Die Kopie ist nur Zugabe; scheitert sie, ist das Original trotzdem sicher abgelegt.
- **Bearbeiten aus der Ablage:** Tippen auf ein `.fdoc` / `.ftab` in der Ablage legt eine geprüfte Arbeitskopie in Feder an (Ordner „Aus der Ablage“ im jeweiligen Bereich) und öffnet den Editor. Nach dem Schließen:
  - keine Änderung → Arbeitskopie wird verworfen, die Ablage bleibt, wie sie war;
  - geändert → neue Fassung (gleiches Dokument, neue Version); die vorherige Fassung bleibt als verschlüsselte Datei erhalten (Liste `prev` im Meta) und wird erst beim endgültigen Löschen des Dokuments entfernt;
  - auf einem anderen Gerät wurde inzwischen auch geändert → die eigene Fassung wird als eigene Datei „Name (Bearbeitung TT.MM.JJJJ)“ abgelegt, nichts wird überschrieben;
  - Dokument in der Ablage nicht mehr vorhanden → Fassung kommt in den Eingang.
- **Absturz oder Neustart während der Bearbeitung:** Ein kleiner Merkzettel (nur Pfade und Kennungen, kein Inhalt) merkt offene Bearbeitungen. Beim nächsten Öffnen der Ablage werden Änderungen automatisch zurückgeschrieben. Schlägt das fehl, bleibt die Arbeitskopie in Feder stehen.
- **Bekannte Grenzen:** Arbeitskopien liegen kurz im normalen Feder-Bereich und werden dort wie jede Feder-Datei mit Nextcloud abgeglichen; nach dem Zurückschreiben werden sie gelöscht. Eine Ansicht für frühere Fassungen gibt es noch nicht (sie sind nur gesichert). Die Ablage ist noch nicht Teil der Gesamtsicherung; dafür kommt in Phase 5 die unverschlüsselte Kopie auf SD/USB.
- **Tests:** `test/ablage_feder_test.dart` (Ablegen, Namensschutz, Bearbeiten mit und ohne Änderung, mehrere Fassungen, Konflikt mit anderem Gerät, gelöschtes Dokument, Fehler beim Zurückschreiben, Merkzettel).

## Version 1.48.2 – Neu anlegen, Konflikte lösen, Meldungen (Phase 4, Teil 3)

- **Hinzufügen mit Vorfrage:** Der Knopf in der Ablage heißt jetzt „Hinzufügen“ und fragt: externe Dateien, neues Dokument oder neue Tabelle. Neues Dokument bzw. neue Tabelle wird direkt im Ordner angelegt, in dem man gerade steht, und öffnet den Editor (Arbeitskopie wie bei 1.48.1).
- **Konflikt lösen:** Im Menü eines Konflikt-Dokuments (Hauptfassung oder Konflikt-Kopie) gibt es „Diese Fassung übernehmen“. Die gewählte Fassung wird die gültige und trägt den ursprünglichen Namen. Die andere Fassung wird nicht gelöscht, sondern kommt in die früheren Fassungen.
- **Meldungen:** Fehler und Fälle mit Folgen (Zwei Fassungen, Dokument war nicht mehr da, nicht zurückgeschrieben, nicht verschoben, nicht kopiert) erscheinen jetzt in einem Fenster in der Mitte. Erfolg bleibt eine kurze Meldung unten.
- **Lesestube → Ablage:** Im Menü eines Buchs (PDF/EPUB) gibt es „Kopie in die Ablage“ (bis 200 MB). Das Original, der Lesestand und die Favoriten bleiben unberührt. Verschieben gibt es bewusst noch nicht: Das Original liegt in einem fremden Ordner, und der Lesestand hängt am Pfad.
- **Noch offen:** Aufräumregel für frühere Fassungen (braucht eine Entscheidung zum Löschen im Abgleich).
- **Tests:** `test/ablage_feder_test.dart` um Konflikt-Lösung erweitert.

## Version 1.48.3 – Ordner, Abgleich-Knopf, Umwandeln, Vorlagen (Phase 4, Teil 4)

- **Ordner-Verwaltung sichtbar:** Oben gibt es „Neuer Ordner“ (auch im Hinzufügen-Menü). Jeder Ordner hat ein Drei-Punkte-Menü (Umbenennen, Verschieben, In den Papierkorb); das Lang-Drücken geht weiter.
- **Leere Ordner bleiben bestehen:** Ein neuer Ordner enthält eine unsichtbare leere Markierungsdatei `.feder-ordner`. Sie wird nie angezeigt, nicht mitgezählt und in der Suche und im Papierkorb ausgeblendet, zieht aber beim Umbenennen, Verschieben und Löschen des Ordners mit und wird wie jede andere Datei abgeglichen. Es ändert sich nichts am Format.
- **Abgleich-Knopf:** In der Kopfzeile der Ablage steht ein Knopf „Jetzt mit Nextcloud abgleichen“ (nur wenn der Abgleich eingeschaltet ist), während des Abgleichs ein Fortschrittsring.
- **Umwandeln über das Menü einer Datei:** Feder-Dokument/-Tabelle → „Als Word-/Excel-Kopie ablegen“ und „Als OpenOffice-Kopie ablegen“. Word, Excel, ODT, ODS → „In Feder-Format umwandeln (Kopie)“. Es entsteht immer eine Kopie daneben, das Original bleibt. Hinweise des Imports (nicht übernommene Teile) werden angezeigt.
- **Vorlagen:** „Neues Dokument“ in der Ablage bietet die Dokument-Vorlagen aus „Dokumente“ an (Ordner „Vorlagen“) oder ein leeres Dokument.
- **Tests:** `test/ablage_browse_test.dart` (Ordner-Markierung).

## Version 1.48.4 – Office öffnet die Ablage, Rechner im Organizer

- **Office:** Der Reiter heißt „Office“ und öffnet direkt die Ablage. Dokumente und Tabellen stehen nicht mehr in der Leiste, es gibt keine Schaltflächenzeile mehr.
- **Rechner:** Der Rechner ist jetzt ein Bereich im Organizer (neben eMail, Kalender, To-Do, Kontakte; langes Drücken öffnet ihn weiterhin als Fenster).
- **Noch nicht abgelegte Dateien:** Die bisherigen Listen sind weiter erreichbar: Ablage → Menü (drei Punkte) → „Alte Dokumente“, „Alte Tabellen“, „Dokument-Vorlagen verwalten“. Es wird nichts gelöscht oder verschoben. Alte Adressen (Dokumente, Tabellen, Rechner) führen in die Ablage bzw. den Organizer. Beim Bearbeiten eines Dokuments hebt die Leiste „Office“ hervor.
- **Tests:** office_tabs_test, global_nav_test und phone_navbar_test angepasst.

## Version 1.48.5 – Organizer: Reihenfolge der Bereiche

- Im Organizer gibt es hinter den Bereichen ein Symbol „Reihenfolge ändern“. Dort lassen sich eMail, Kalender, To-Do, Kontakte und Rechner per Ziehen beliebig anordnen; „Zurücksetzen“ stellt die Standardreihenfolge her. Die Einstellung gilt für dieses Gerät.
- Test: `test/organizer_test.dart` (Reihenfolge aus gespeichertem Text).

## Version 1.49.0 – Ablage: Sicherung auf SD / USB und Zurückholen

- Auf der Ablage-Seite gibt es „Sicherung auf SD / USB“. Dort legst du Ziele an (SD-Karte, USB-Stick, Ordner im Gerät) und wählst **je Ziel**:
  - **Verschlüsselt:** Die schon verschlüsselten Ablage-Dateien werden 1:1 in den Unterordner „Feder-Ablage-Sicherung“ kopiert. Große Dateien in Stücken, fertig erst nach Größenprüfung und Umbenennen (angefangene `.part`-Dateien zählen nicht). „Zurückholen“ lädt, was hier fehlt; jede Datei wird vollständig geprüft (Schlüssel, Blöcke, ID), falsche oder beschädigte Dateien werden abgewiesen.
  - **Unverschlüsselt:** Jede Datei liegt mit echtem Namen im echten Ordner unter „Feder-Ablage-Klartext“ (bewusste Entscheidung, um auch ohne Feder an die Dateien zu kommen; deutliche Warnung beim Anlegen). Gleich große Dateien werden übersprungen, geänderte erst ersetzt, wenn die neue vollständig geschrieben ist. Zurückholen: „Ordner importieren“ und den Klartext-Ordner wählen.
- Sicherung und Zurückholen **löschen nie etwas**, weder auf dem Ziel noch hier. Was in Feder gelöscht wird, bleibt auf dem Ziel liegen. Dokumente, deren Inhalt nur auf dem Server liegt, werden bei der Klartext-Sicherung übersprungen und gemeldet.
- Technik: `AblageSync` hat die Betriebsart `backupOnly` / `restoreOnly` (ohne Löschen, ohne Papierkorb-Lauf, ohne Merkliste); `BackendRemote` macht einen Ordner zum Gegenüber. Der Android-Teil kann jetzt verschachtelte Unterordner.
- Laufen sperrt sich mit dem Nextcloud-Abgleich (nie gleichzeitig). Tests: `test/ablage_target_test.dart`.

## Version 1.49.1 – Papierkorb leeren, Hinweis beim Zurückholen

- Im Ablage-Papierkorb gibt es oben „Alles leeren“ (mit Rückfrage und Anzahl). Gelöscht wird einzeln und mit Fehlerliste, nichts bleibt halb liegen.
- „Zurückholen“ und die Klartext-Sicherung sagen jetzt, wie viele Dokumente im Papierkorb liegen und wo man sie wiederherstellt (Ablage → Papierkorb → „Wiederherstellen“).
- Tests: Sichern, endgültig löschen, Zurückholen; nur Papierkorb → nichts zu tun.

## Version 1.49.2 – Solitär und Skat im Querformat

- Solitär: Die Kartenbreite richtet sich im Querformat nach der Höhe, nicht nur nach der Breite. Ablagereihe und Anfang der Spalten passen auf den Bildschirm; der Tisch steht mittig. Im Hochformat ändert sich nichts.
- Skat: Stichkarten und Hand werden nach der Höhe begrenzt (nie unter 36 Pixel Breite), auf niedrigen Bildschirmen sind die Spielerbilder kleiner.
- Tests: `test/games_landscape_test.dart`.

## Version 1.49.3 – Skat: Reizwert groß, Sprachausgabe, Ramsch-Fehler

- **Reizwert groß:** Beim Reizen steht der aktuelle Wert groß in der Tischmitte (mit „Name sagt“); die Protokollzeilen sind beim Reizen größer.
- **Sprachausgabe (Menü, standardmäßig aus):** „Ansagen per Sprachausgabe“ spricht über die Android-Sprachsynthese jede Reizansage (alle Werte), „ja“/„weg“, Spielansage, Kontra/Re. Drei Tonhöhen für die drei Sitze, damit sie unterscheidbar sind (echte Männer-/Frauenstimmen hängen von den Stimmen ab, die das Gerät mitbringt; Feder wählt sie nicht). „Kleine Sprüche dazu“ (an, solange die Sprachausgabe läuft) streut gelegentlich einen kurzen Spruch ein (Schneider, Schwarz, Grand, Null, Ramsch, Kontra, Gewinn/Verlust). Keine eigenen Aufnahmen, kein Netz durch Feder.
- **Ramsch-Fehler:** Passen Mittel- und Hinterhand sofort, wird Vorhand jetzt immer gefragt, ob er mit 18 spielt; erst wenn er passt, beginnt Ramsch (bei ausgeschaltetem Ramsch: Einpassen wie bisher). Die Computer-Vorhand spielt mit 18, wenn ihre Hand dafür reicht.
- Tests: `test/skat_voice_test.dart`.
## Version 1.49.4 – Kleine Textauswahl-Leiste in ganz Feder

- Die Leiste beim Markieren von Text ist jetzt klein (34 statt 44 hoch): Ausschneiden, Kopieren, Einfügen und „Alles auswählen“ als Symbole, alles andere (Übersetzen, Suchen, Teilen …) hinter „⋮“. Sie sitzt etwas höher über der Markierung und lässt die Anfasser frei.
- 15 Dateien mit Textfeldern, die noch das lange Systemmenü zeigten (Ablage, Mail, News, Telefon, Wetter, Skat …), benutzen jetzt dieselbe Leiste.
- Tests: `test/context_menu_test.dart` (Größe, Kopieren legt in die Zwischenablage).

## Version 1.49.5 – Textauswahl-Leiste: richtige Position in eingebetteten Seiten

- Die Leiste rechnet ihre Position jetzt relativ zum Overlay, in dem sie liegt. Vorher saß sie in Seiten unterhalb der oberen Navigationsleiste (z. B. Mail-Suche) verschoben, teils darüber, teils verdeckt.
- Passt sie nicht über die Markierung, erscheint sie darunter.
- Test: `test/context_menu_test.dart` (eingebetteter Navigator unter einer 90 hohen Leiste).

## Version 1.50.0 – Ablage: Suche in Inhalten, Aufräumen alter Fassungen

**Suche in den Inhalten (verschlüsselter Index)**
- Die Suchzeile in der Ablage findet jetzt auch Wörter im Inhalt: Feder-Dokumente und -Tabellen, Word (docx), Excel (xlsx), Präsentationen (pptx), OpenDocument (odt, ods, odp), Text, CSV, HTML und PDF mit Textebene. Bilder und gescannte PDF ohne Textebene werden nur über den Namen gefunden (keine Texterkennung).
- Alle Wörter müssen vorkommen (UND). Groß-/Kleinschreibung und Umlaute sind egal (ä = a, ß = s; „ae“ und „ä“ sind nicht gleich). Treffer im Namen zählen mehr; unter dem Namen steht ein Ausschnitt um die Fundstelle.
- Der Index liegt nur auf dem Gerät (`ablage_search.fai`), ist mit dem Ablage-Schlüssel verschlüsselt und wird nie hochgeladen oder gesichert. Ist er beschädigt oder gehört zu einem anderen Schlüssel, wird er neu aufgebaut. Er wird im Hintergrund aktualisiert, wenn die Ablage geöffnet wird; gelesen werden nur Dokumente, deren Inhalt auf dem Gerät liegt, und nur neue oder geänderte.
- Grenzen: 600.000 Zeichen und 80 MB je Datei.

**Alte Fassungen aufräumen (60 Tage)**
- Ablage-Einstellungen → „Alte Fassungen aufräumen“: zeigt, wie viele frühere Fassungen seit mehr als 60 Tagen ersetzt sind, und löscht sie erst nach Bestätigung.
- Die Zeit des Ersetzens kommt aus den älteren Meta-Dateien; ist sie nicht lesbar, bleibt die Fassung. Aktuelle Inhalte, Konflikt-Kopien und der Papierkorb (bleibt bei 30 Tagen) sind nie betroffen.
- Gelöscht wird zuerst auf dem Server, dann auf dem Gerät, und der Abgleichstand wird angepasst, damit nichts wieder heruntergeladen wird. Schlägt es auf dem Server fehl, bleibt die lokale Datei. Andere Geräte entfernen die Datei beim nächsten Abgleich selbst. Ist der Server nicht erreichbar und wurde schon einmal abgeglichen, wird nichts gelöscht.
- Tests: `test/ablage_search_test.dart`.

## Version 1.50.1 – Textauswahl-Leiste unter der Funktionsleiste, unscharfe Suche

- Die oberste Funktionsleiste meldet ihre Unterkante; die Textauswahl-Leiste bleibt darunter und verschwindet nicht mehr dahinter (Mail-Suche, alle Felder am oberen Rand). Ist die Unterkante unbekannt, gilt ein fester Streifen.
- Suche: Umlaute und ihre Umschreibung gelten als gleich (ä = ae = a, ö = oe = o, ü = ue = u, ß = ss = s), dazu Akzente (é = e). „Müller“, „Mueller“ und „Muller“ finden einander; ebenso „Straße“ und „Strasse“.
- Unscharfe Suche: Findet die genaue Suche weniger als 8 Treffer, werden Treffer mit Tippfehlern ergänzt (ein Fehler ab 5, zwei ab 9 Buchstaben; Einfügen, Weglassen, Ersetzen, Vertauschen). Kurze Wörter (bis 4 Buchstaben) werden nur genau gefunden. Genaue Treffer stehen immer vor unscharfen.
- Tests: `test/ablage_search_test.dart`, `test/context_menu_test.dart`.

## Version 1.50.2 – Textauswahl-Leiste: Unterkante der Funktionsleiste wird gemessen

- Die oberste Funktionsleiste misst ihre Unterkante nach jedem Bauen selbst (`FederHeaderReporter`), in beiden Einbauweisen (Ubuntu-/Adwaita-Ansicht und schwebende Leiste). Vorher kam der Wert nur aus einer der beiden; in der anderen galt ein zu kleiner Ersatzwert, und die Leiste lag hinter der Funktionsleiste.
- Test: `test/context_menu_test.dart`.

## Version 1.51.0 – Gesamtsuche, Lesestube „Verschieben“, Leiste unter der Kopfzeile

- **Gesamtsuche (Stufe 1):** Lupe in der obersten Leiste (bei Bildschirmen unter 380 dp Breite ausgeblendet, dort fehlt der Platz). Sucht gleichzeitig in der Ablage (Namen und Inhalte über den verschlüsselten Index), in Terminen, offenen Aufgaben, Kontakten und den Kopfzeilen der Mail (Betreff, Absender, Empfänger). Ergebnisse stehen gruppiert nach Quelle. Umlaut-Schreibweisen (ä = ae), Groß-/Kleinschreibung und kleine Tippfehler (ab 5 Buchstaben je Wort) sind egal; Tippfehler-Treffer kommen erst, wenn die genaue Suche zu wenig findet, und sind als „ähnlich“ markiert.
- Gelesen wird nur, was schon lokal liegt (Zwischenspeicher von Aufgaben und Kontakten, Kalender-Speicher, Mail-Datenbank, Ablage-Index). Das Netz wird nicht berührt; eine nicht lesbare Quelle stoppt die anderen nicht.
- Antippen: Ablage → Ablage mit dem Suchtext, Mail → Lesefenster, Termin/Aufgabe/Kontakt → Einzelheiten zum Lesen.
- **Lesestube → „In die Ablage verschieben“:** kopiert in die gewählte Ablage-Mappe, liest die Kopie zurück und vergleicht sie Byte für Byte; erst danach wird das Original gelöscht. Erlaubt der Ordner das Löschen nicht, bleibt das Original liegen und du bekommst den Hinweis.
- **Textauswahl-Leiste** (Aus­schneiden/Kopieren): Die oberste Leiste meldet ihre Unterkante; die Auswahl-Leiste sitzt darunter (gilt auch für die Ubuntu-/Adwaita-Leiste).
- Aufräumregel „Alte Fassungen“ (60 Tage) und Inhaltssuche der Ablage aus 1.50.x sind in diesem Stand enthalten.
- Noch nicht enthalten: Suche im Mailtext, KI-Suche, Auslagerung des Index auf die SD-Karte.
- 

## Version 1.52.0 – Suche in Dokumenten und Tabellen, Mailtext-Suche, KI-Suche, Index auf SD-Karte

- **Dokumente:** Lupe in der Kopfzeile öffnet eine Suchleiste: Trefferzähler („2/5“), vor/zurück, Groß-/Kleinschreibung, Ersetzen und „Alle“. Treffer werden im Text markiert. Gesucht wird im Haupttext; Text in eingebetteten Tabellenzellen gehört nicht dazu.
- **Tabellen:** Lupe in der Kopfzeile (das Menü „Suchen und Ersetzen“ gab es schon). Der Dialog zählt die Treffer beim Tippen. Gesucht und ersetzt wird jetzt auch ohne Rücksicht auf Umlaut-Schreibweisen (ä = ae, ß = ss), außer bei „Groß-/Kleinschreibung beachten“.
- **Mailtext-Suche:** Ein lokaler, verschlüsselter Index über den Text der Mails, die schon im Mail-Zwischenspeicher liegen (keine Anhänge, nichts vom Server). Er wächst beim Öffnen der Gesamtsuche und im regelmäßigen Mail-Hintergrundlauf. Mails, die nie geöffnet oder vorgeladen wurden, sind nur über die Kopfzeile auffindbar.
- **KI-Suche (Knopf in der Gesamtsuche):** Feder wählt aus deiner Frage lokal Suchwörter und bis zu 12 Treffer, zeigt dir Titel und Ausschnitte mit Häkchen und sendet erst nach „Senden“ nur die angehakten Ausschnitte (höchstens ca. 6000 Zeichen) an den eingestellten KI-Anbieter. Nie der ganze Bestand, nie ohne Knopfdruck.
- **Index auslagern:** In der Gesamtsuche unter „Suchindex“ lässt sich der (verschlüsselte) Index in den App-Ordner der SD-Karte verschieben und zurückholen. Es wird erst kopiert und die Größe geprüft, dann umgestellt, dann das Original gelöscht; bei Fehlern bleibt alles am alten Ort. Ein frei gewählter Ordner ist unter Android für normale Dateizugriffe nicht möglich.

## Version 1.53.0 – KI-Suche mit Nachfrage, Filme und Lesestube in der Gesamtsuche, mehr Treffer aus alten Mails

- **KI-Suche:** Unter der Antwort steht ein Feld „Nachfrage oder genauer suchen“. Feder wählt die Ausschnitte neu (Frage plus Nachfrage), zeigt sie wieder zur Bestätigung und schickt die bisherige Antwort (gekürzt) als Kontext mit. Die KI soll keine Rückfragen mehr ans Ende der Antwort setzen.
- **Alte Mails:** Die Trefferlisten schnitten bei vielen Treffern die ältesten ab (50 je Quelle, Mailtext 100 nach Index-Reihenfolge). Jetzt bis zu 500 je Quelle, Mailtext-Treffer nach Datum sortiert (neueste zuerst).
- Unverändert: Gesucht wird nur, was lokal liegt. Mail-Kopfzeilen reichen so weit zurück, wie du den Zeitraum je Ordner geladen hast (Voreinstellung 6 Monate), der Mailtext-Index nur für Mails im Mail-Zwischenspeicher.
- **Filme und Lesestube in der Gesamtsuche:** Filme und Serien (Titel, Originaltitel, Inhaltsangabe, Genre, Jahr, Dateinamen) aus der Filmbibliothek und PDFs/EPUBs der Lesestube (Name und Ordner). Antippen öffnet die Filmseite bzw. den Leser. Der Inhalt der Lesestube-PDFs wird nicht durchsucht, nur ihr Name; wer den Inhalt braucht, verschiebt das PDF in die Ablage.

## Version 1.54.0 – Auswahl-Leiste in der Mail-Suche (Ursache gefunden), Notiz-Taste im Telefonvollbild

- Die Leiste (Ausschneiden/Kopieren) rechnete mit dem Overlay des Textfelds, lag aber in einem anderen Overlay. Dessen Ursprung liegt in Feder unter der obersten Kopfzeile. Die Leiste wurde dadurch um die Höhe der Kopfzeile nach oben versetzt und dort abgeschnitten; sichtbar blieb nur ihr Schatten. Jetzt wird das Overlay gemessen, in dem die Leiste tatsächlich liegt, und sie bleibt darunter (über der Markierung, sonst darunter).
- **Telefonvollbild:** Neue Taste „Notiz“ neben Stumm, Tasten und Halten. Sie öffnet Feder in der Schnellnotiz (wie das Widget); das Gespräch läuft weiter. Zurück zum Gespräch geht über die Mini-Leiste bzw. die Anrufmeldung. Die Taste erscheint bei laufendem Gespräch, nicht beim Klingeln oder Wählen.

## Version 1.55.0 – Notizen zu Telefongesprächen (Notizbuch „Anrufnotizen“)

- **Ablauf:** Während eines Gesprächs die Taste „Notiz“ drücken, im Telefonvollbild oder in der Mini-Leiste. Feder öffnet das Notizbuch „Anrufnotizen“, das Gespräch springt dabei in die Mini-Leiste, als hättest du die Home-Taste gedrückt, und läuft weiter.
- **Eine Seite je Gespräch:** Oben steht ein Textfeld „Anruf von Name (Nummer) · Datum Uhrzeit“, darunter schreibst du von Hand. Jede Seite hat ein Lesezeichen („Anruf 21.12. 14:05 Name“), das Inhaltsverzeichnis des Notizbuchs ist also eine Anrufliste. Drückst du „Notiz“ im selben Gespräch noch einmal, springt Feder zur vorhandenen Seite. Ist das Notizbuch schon offen, wird die Seite dort angelegt.
- **Verbindung zum Anruf:** In der Anrufliste (Wähltastatur) und in der Kachel „Anrufe“ zeigt ein Notiz-Symbol, dass es zu diesem Anruf eine Seite gibt. Tippen öffnet das Notizbuch an dieser Seite. Die Zuordnung läuft über die letzten 9 Ziffern der Nummer und den Beginn des Gesprächs (±5 Minuten). Sie liegt in `/_Anrufe/anrufe.<Gerät>.json` (lokal verschlüsselt, normaler Abgleich). Das Notizformat bleibt unverändert.
- **Laufendes Gespräch:** Der Anrufprozess legt Nummer, Name und Beginn des laufenden Gesprächs in eine kleine Datei im App-Ordner (ohne Sicherung) und löscht sie, wenn das Gespräch endet. Der Hauptprozess liest sie nur beim Druck auf „Notiz“.
- **Grenzen:** Verschiebst oder löschst du Seiten im Notizbuch, kann der Sprung aus der Anrufliste danebenliegen (die Seite erkennt Feder am Lesezeichen nur beim erneuten „Notiz“ im selben Gespräch). Ohne erkennbare Nummer (unterdrückt) gibt es die Seite, aber keine Verknüpfung in der Anrufliste, wenn die Zuordnung nicht passt. Nicht auf dem Gerät getestet.

## Version 1.55.1 – Auswahl-Leiste in der Mail-Suche (dritter Anlauf, Ursache am Bild nachgemessen)

- Am Bild vom Tablet ließ sich die Lage nachrechnen: Die Leiste saß genau über der Markierung (wie vorgesehen), aber so hoch, dass sie hinter der Funktionsleiste lag; sichtbar blieb nur ihr Schatten. Die Prüfung „passt die Leiste über die Markierung?“ rechnete mit einer Unterkante der Funktionsleiste, die auf dem Tablet nicht ankam (Wert 0), und mit einem Overlay, das ganz oben beginnt. Beides ergab „passt“. Der Test von 1.54.0 baute die Lage mit bekannter Unterkante nach und konnte das nicht aufdecken.
- Jetzt gilt immer eine feste Untergrenze (Statusleiste plus Streifen der Funktionsleiste), zusätzlich zur gemeldeten Unterkante und zum Anfang des Overlays. Liegt die Markierung so weit oben, dass die Leiste darüber nicht mehr passt, sitzt sie unter der Markierung.
- Zusätzlich misst die Leiste nach dem Zeichnen ihre eigene Lage. Sitzt sie trotzdem oberhalb der Untergrenze, wird sie sofort unter die Markierung gesetzt.
- Neuer Test mit dem Aufbau vom Tablet (Overlay beginnt ganz oben, Funktionsleiste liegt darüber, keine gemeldete Unterkante).
- Offen: Warum die Funktionsleiste ihre Unterkante auf dem Tablet nicht meldet, ist nicht geklärt; die Untergrenze macht die Anzeige davon unabhängig.

## Version 1.56.0 – Telefonhörer als Einband-Motiv, Einband für „Anrufnotizen“

- Neues Einband-Motiv „Telefon“ (Telefonhörer, geprägt wie die anderen Motive). Es steht hinten in der Liste (Nummer 8), damit bereits gespeicherte Einbände ihre Motive behalten. Wählbar im Einband-Dialog jedes Notizbuchs.
- Neuer fertiger Einband „Anrufnotizen“ (Waldgrün, glatt, Telefonhörer).
- Das Notizbuch „Anrufnotizen“ bekommt beim ersten Mal, wenn ein Gespräch dort eine Seite anlegt, automatisch diesen Einband. Hat es schon einen Einband (z. B. von dir geändert), bleibt er unverändert.
- Grenze: Das Aussehen des Hörers ist nur gerechnet und in einem Test gezeichnet, nicht angesehen. Wenn die Form nicht gefällt, ändere ich sie nach einem Bild von dir.

## Version 1.56.1 – Mail-Suche: feste Bearbeiten-Zeile statt schwebender Leiste

- Die schwebende Auswahl-Leiste war in der Mail-Suche trotz drei Korrekturen verdeckt; die Ursache ließ sich ohne Messung auf dem Gerät nicht sicher klären.
- Im Suchfeld der Mail-Suche gibt es die schwebende Leiste jetzt nicht mehr. Solange das Suchfeld den Fokus hat, steht direkt darunter eine feste Zeile: Ausschneiden, Kopieren, Einfügen, Alles. Ausschneiden und Kopieren sind ohne Markierung ausgegraut.
- Die weiteren Einträge der alten Leiste (hinter „⋮“, z. B. Übersetzen) gibt es in diesem Feld nicht. Alle anderen Textfelder sind unverändert.

## Version 1.57.0 – Telefonate im Kontakt

- „Kontakt bearbeiten“ zeigt oben den Abschnitt „Telefonate“: die letzten drei (mit „Alle … zeigen“ die übrigen, höchstens 200), jeweils Datum, Richtung und Dauer. Gibt es eine Anrufnotiz, steht rechts ein Notiz-Symbol; Tippen öffnet die Seite, „Zurück“ führt wieder in den Kontakt.
- Zugeordnet wird über die letzten neun Ziffern der Rufnummer. Anrufe ohne Nummer und Nummern unter fünf Ziffern bleiben außen vor.
- Die Anrufliste kommt nur vom jeweiligen Gerät. Anrufnotizen anderer Geräte erscheinen trotzdem, sobald sie abgeglichen sind.
- Notizen, deren Anruf nicht mehr in der Anrufliste steht, bleiben als eigene Zeile sichtbar.

## Version 1.57.1 – Anrufjournal auf allen Geräten

- Feder hält jeden Anruf mit Nummer selbst fest (Zeit, Richtung, Dauer; keine Tonaufnahme, keine Namen) und gleicht das verschlüsselt zwischen den Geräten ab. Keine Obergrenze.
- Je Gerät und Monat eine Datei unter `/_Anrufe/`. Beim ersten Start wird die vorhandene Android-Anrufliste übernommen, danach bei jedem Start und bei jeder Rückkehr in die App.
- Der Abschnitt „Telefonate“ im Kontakt zeigt das Journal aller Geräte; „Weitere zeigen“ holt je 50 dazu.
- Ein Tipp auf eine Notiz sucht die Seite am Lesezeichen, auch wenn Seiten verschoben wurden.
- Löschen in der Android-Anrufliste löscht nichts im Journal. Eine Löschfunktion für das Journal gibt es noch nicht.

## Version 1.57.2 – Gelöschte Anrufnotizen

- Wurde eine Notizseite (oder das ganze Notizbuch) gelöscht, zeigt der Kontakt dort kein Notiz-Symbol mehr; der Anruf selbst bleibt stehen.
- Ein Tipp auf eine inzwischen gelöschte Notiz springt nicht mehr ins Leere, sondern meldet „Diese Notiz wurde gelöscht.“

## Version 1.58.0 – Telefonate je Kontakt löschen

- Im Abschnitt „Telefonate“ eines Kontakts löscht „Telefonate löschen“ nach Eingabe von LÖSCHEN alle bisherigen Einträge zu seinen Nummern, samt Verknüpfungen zu Notizen. Die Notizseiten und die Android-Anrufliste bleiben; spätere Anrufe werden wieder festgehalten.
- Gilt für alle Geräte: eine Löschmarke (`/_Anrufe/loeschen.<Gerät>.json`, letzte neun Ziffern und Zeitpunkt) wird abgeglichen. Jedes Gerät entfernt die Einträge beim nächsten Öffnen aus seinen eigenen Dateien; angezeigt werden sie sofort nach dem Abgleich nicht mehr.
- Grenzen: Geräte mit älterem Stand beachten die Marke nicht. Ältere Dateiversionen auf dem Server und Gesamtsicherungen können die Einträge noch enthalten.
- Notiz nachträglich: Im Kontakt ein Telefonat ohne Notiz antippen → „Notiz anlegen“. Feder öffnet „Anrufnotizen“ mit neuer Seite, Kopfzeile mit Datum und Uhrzeit des Gesprächs und Verbindung zum Anruf. Die Seite kommt ans Ende des Notizbuchs.
- Die Kopfzeile neuer Anrufseiten ist rot, fett und größer. Vorhandene Seiten bleiben, wie sie sind.
- Audiosymbol: Jede Aufnahme, die aus einer offenen Notiz gemacht wird, setzt ein rotes Mikrofon-Symbol mit Datum und Uhrzeit oben rechts auf die aktuelle Seite. Ziehen verschiebt es, Antippen bietet „Anhören“ und „Symbol entfernen“ (die Aufnahme bleibt). Aufnahmen aus der Schnellerfassung außerhalb einer Notiz bekommen kein Symbol, ältere Aufnahmen auch nicht.

## Version 1.58.1 – Anrufnotiz im schwebenden Fenster

- Aus dem schwebenden Kontaktfenster erscheinen die Abfragen („Notiz erfassen?“, „Telefonate löschen?“) im Fenster; vorher lagen sie unsichtbar darunter.
- „Notiz anlegen“ und das Antippen einer Notiz öffnen „Anrufnotizen“ im Kontaktfenster. Das Fenster wird dabei bildschirmfüllend; der Zurück-Pfeil führt zum Kontakt, das Fenster hat dann wieder seine alte Größe.
- Ist „Anrufnotizen“ dahinter schon geöffnet, wird das Fenster verkleinert und dort zur Seite gesprungen.

## Version 1.58.2 – Anrufnotiz nicht doppelt

- Eine Notizseite erscheint beim Kontakt nur noch einmal, auch wenn mehrere Verbindungen auf sie zeigen (vorher: am Anruf und zusätzlich als eigene Zeile „Anrufnotiz“).
- Beim Anlegen einer Notiz werden ältere Verbindungen dieses Geräts auf dieselbe Seite ersetzt. Notizseiten werden dabei nicht verändert.

## Version 1.59.0 – Kontaktsuche in allen Feldern

- Gesucht wird in Name, Firma, Abteilung, Titel, Nummern, Fax, E-Mail, Straße, PLZ, Ort, Land, Geburtstag, Gruppen, Webadresse, Notiz und eigenen Feldern.
- Gilt in der Kontaktverwaltung, der Gesamtsuche, der Wähltastatur, der Favoritenwahl, beim Einladen zu Terminen und bei den Empfänger-Vorschlägen der Mail (dort nur Kontakte mit E-Mail-Adresse).
- Mehrere Wörter müssen alle vorkommen, auch in verschiedenen Feldern.

## Version 1.59.1 – Diktat nach einem Punkt, Listenwahl oben

- Diktierter Text nach einem Punkt („Dr. …“, „am 20. …“) soll nicht mehr verloren gehen: Feder gleicht Endergebnis und Zwischenstände ab und fordert beim Live-Diktat keine automatische Zeichensetzung mehr an.
- Aufgaben: Die Listenwahl steht direkt unter dem Titel. Einfacher Termin-Dialog: Die Kalenderwahl steht direkt unter dem Titel (der große Termin-Editor hatte sie dort schon).

## Version 1.59.2 – „Dr.“ und „Prof.“ im Diktat

- Diktiertes „dr“ und „prof“ vor einem weiteren Wort bekommen den Punkt und werden großgeschrieben.
- Hauptwörter werden beim Diktat nach dem eingebauten deutschen Wörterbuch großgeschrieben (lokal, ohne KI). Wörter werden nicht ausgetauscht.

## Version 1.60.0 – Präsentationen: Vollbild und zweiter Bildschirm (Test)

- Im Präsentations-Betrachter startet das Präsentations-Symbol den Vollbildmodus: rechts antippen weiter, linkes Drittel zurück, Wischen, Pfeiltasten, Bild auf/ab und Leertaste.
- Das Übertragen-Symbol schickt nur die Folie auf einen zweiten Bildschirm (vorher z. B. per Smart View verbinden). Auf dem Gerät bleiben aktuelle und nächste Folie, Notizen und Blättern.
- Gelingt das nicht, zeigt Feder an, welche Bildschirme Android meldet.
- Beim Wechsel in eine andere App bleibt die letzte Folie auf dem zweiten Bildschirm stehen, bis die Präsentation beendet wird.
- Übertragen wird ein Standbild je Folie; Videos, Übergänge und Animationen gibt es noch nicht.

## Version 1.61.0 – Feder-Präsentationen (Stufe 2)

- Ablage → Plus → „Neue Präsentation“. Eigenes Format `.fpres`, verschlüsselt und mit Abgleich wie Dokumente und Tabellen.
- Editor: Folien anlegen, duplizieren, verschieben, löschen; Textfelder und Bilder (Galerie, Kamera) einfügen, ziehen und in der Größe ändern; Schriftgröße, fett, kursiv, Farbe, Ausrichtung, Füllung, Folienhintergrund; Notizen; Rückgängig; Speichern von selbst; Vollbild und zweiter Bildschirm.
- Eine .pptx-Datei in der Ablage: Antippen öffnet sie direkt in Feder (keine App-Auswahl mehr). Langes Drücken bzw. Menü → „In Feder-Format umwandeln (Kopie)“ macht sie bearbeitbar; das Original bleibt.
- Präsentation → Menü → „Als .pptx-Kopie ablegen“.
- Beim Umwandeln entfallen Animationen, Übergänge, Videos, Diagramme und Folienvorlagen. Die Formatierung gilt je Textfeld.
- Tabellen werden angezeigt, aber noch nicht bearbeitet; Aufzählungen ebenso (Stufe 3).
- Alle Geräte auf denselben Stand bringen, bevor Präsentationen abgeglichen werden.

## Version 1.62.0 – Präsentationen: Tabellen, Aufzählungen, Übergänge (Stufe 3 und 5)

- Tabelle einfügen (Zeilen/Spalten wählen), antippen und nochmal antippen: Zellen schreiben, Zeilen und Spalten ergänzen oder löschen. Schriftgröße, fett, kursiv, Farbe und Ausrichtung wirken auf die ganze Tabelle. Bei verbundenen Zellen nur Text.
- Aufzählung und Nummerierung je Textfeld; im Textdialog rücken zwei Knöpfe die Zeile mit dem Cursor ein oder aus.
- Übergänge je Folie: Überblenden, Schieben, Wischen; „Auf alle Folien anwenden“. Sie laufen im Vollbild und auf dem zweiten Bildschirm.
- .pptx: Übergänge werden übernommen (andere Arten als Überblenden) und mitgeschrieben.
- Masterfolie: Symbol in der Werkzeugleiste; Hintergrund, Texte und Bilder darauf liegen hinter jeder Folie. Folien ohne eigenen Hintergrund erben ihn. In der .pptx-Kopie sind die Inhalte in jede Folie übernommen.
- Vorlagen: Symbol „Als Vorlage speichern“; bei „Neue Präsentation“ wählbar und dort löschbar.
- Folien links (am Handy unten) lang drücken und ziehen verschiebt sie; lang drücken und loslassen öffnet das Menü.
- Schriftarten je Textfeld oder Tabelle (in Feder enthaltene Schriften), auch „für alle Folien“.
- Dateien mit Masterfolie, Schriftarten oder Übergängen öffnet ein Stand vor 1.62.0 nicht (statt Teile zu verlieren).
- Kino: Die Bibliotheksdatei wird nacheinander und absturzsicher geschrieben, mit Sicherung des vorherigen Stands. Eine beschädigte Datei wird aufgehoben und nach Möglichkeit gerettet (sonst verschwand der Kino-Knopf).

## Version 1.64.0 – Verknüpfungen, Export, Import und Vortrag

- Feder-Dokumente und Feder-Tabellen lassen sich verknüpft auf eine Folie setzen (Kettenglied in der Leiste). Feder holt den aktuellen Stand beim Öffnen, vor dem Vortrag, vor Export und Druck und auf Knopfdruck. Ist die Quelle nicht erreichbar, bleibt der letzte Stand stehen. Quellen: die Bereiche „Dokumente“ und „Tabellen“ sowie die Ablage (nur auf dem Gerät vorhandene Dateien). Bei Dokumenten wird der Text übernommen, keine Bilder, Tabellen oder Zeichnungen; bei Tabellen die angezeigten Werte (höchstens 30 Zeilen und 12 Spalten), keine Diagramme.
- Drucken sowie Export als PDF, .pptx und OpenDocument (.odp). Folien aus .pptx, .odp oder PDF lassen sich einfügen; in der Ablage lassen sie sich in eine Präsentation umwandeln. PDF-Seiten werden zu Bildern.
- .odp enthält keine Animationen; Übergänge werden auf Überblenden, Schieben und Wischen vereinfacht.
- Vortrag: Wischen auch in der Vortragsansicht, Anzeige der Dauer (Antippen beginnt neu), Antippen der Seitenzahl springt zu einer Folie.
- Bearbeiten: Folienzähler mit Sprung, Wischen auf der Folie, Suche in Texten, Tabellen und Notizen.
- Würfel-Übergang räumlicher, neue Animation „Pixel-Aufbau“.
- Kino: Eine Serie erscheint nicht mehr doppelt, wenn ihre Dateinamen voneinander abweichen (mit und ohne Jahr, andere Satzzeichen). Favorit, Bewertung und eigener Titel ziehen beim Neueinlesen mit um.
- Ordnerlisten werden nicht mehr nach 150 Einträgen abgeschnitten.

## Version 1.63.0 – Text auf der Folie, mehr Übergänge, Animationen

- Text wird direkt auf der Folie bearbeitet (Objekt antippen, noch einmal antippen). Schrift, Größe, Fett, Kursiv und Farbe gelten für die Markierung, ohne Markierung für das als Nächstes Getippte. Ausrichtung, Aufzählung, Nummerierung und Einrücken gelten für die berührten Absätze.
- Neue Übergänge: Würfel, Umblättern, Reinfallen, Rausfallen.
- Einfache Animationen je Objekt (Erscheinen, Einblenden, von links, von unten, Vergrößern): beim Vortrag erscheint je Antippen ein Objekt, in der Reihenfolge von hinten nach vorne. Auf dem zweiten Bildschirm wird jeder Schritt eingeblendet.
- `.pptx`-Kopie: Würfel und Umblättern mit Ersatzübergang für ältere Programme; Animationen werden mitgeschrieben und wieder eingelesen.
- `.fpres` Fassung 3 nur, wenn Animationen oder neue Übergänge vorkommen.
- Mediathek: Die Suche mit Begriff zeigt auch Folgen, die schon abrufbar sind, aber erst später im Fernsehen laufen.
- Zweiter Bildschirm (Smart View, Kabel): Cast-Symbol in Dokumenten, Tabellen, PDFs der Lesestube, Foto-/PDF-Ansicht von Anhängen, Notizbüchern (nur Schreibfläche), Kalender, Sperrstein und Schebulon. Es wird gespiegelt, was im Ansichtsbereich zu sehen ist, bei jeder Änderung; das Gerät bleibt Steuerpult. EPUB und Videos sind noch nicht dabei.

## Version 1.65.0 – Alles in die Ablage, Auswahl mit dem Finger, Seitenwahl

- Fehler behoben: Beim Bearbeiten aus der Ablage konnten Konflikt- und Bearbeitungs-Kopien entstehen, weil schon zurückgeschrieben wurde, während der Editor noch speicherte.
- Vor dem Drucken und beim PDF-Export: alle Seiten, aktuelle Seite oder Bereich (von–bis, ab, bis, einzelne), auf Wunsch zwei Seiten je Blatt (dann als Bild gesetzt). Bei Präsentationen gilt die Folienwahl auch für .pptx und .odp.
- Tippstreifen, Mail, Anhänge, News und Vorlagen legen ihre Dateien in der Ablage an (Ordner „Tippstreifen“, „Mails“, „Anhänge“, „News“).
- Die Menüpunkte für alte Dokumente und Tabellen entfallen. „Alte Bereiche leeren …“ löscht die Reste nach Rückfrage.
- Tabellenteile für Präsentationen und Dokumente werden mit dem Finger markiert; bei Dokumenten in Präsentationen tippt man Absätze an.
- Präsentationen: Die Schriftfarbe wirkt jetzt auch ohne Markierung (ganzes Textfeld).

## Version 1.66.0 – Konflikte, Präsentationen, alter Bereich entfernt

- Dateien mit zwei Fassungen werden vor dem Bearbeiten aufgelöst; dabei entsteht keine weitere Kopie.
- Umgewandelte Präsentationen mit Zeilenumbrüchen lassen sich bearbeiten (vorher Fehlerbildschirm).
- Objekte und Tabellen bleiben beim Verschieben, Vergrößern und Einfügen auf dem Blatt.
- Schriftgröße in Tabellen: Die Zeilenhöhe wächst mit.
- Dauer für Übergänge und Animationen einstellbar (0,3 bis 3 Sekunden). Beim Export nach .pptx/.odp wird die Dauer nicht mitgegeben.
- Die früheren Bereiche „Dokumente“ und „Tabellen“ sind entfernt. Verknüpfungen, Dashboard-Kacheln und Mail-Anhänge greifen auf die Ablage zu. Vorhandene Kacheln bitte neu wählen.

## Version 1.67.0 – Speichern, zweiter Bildschirm, Tabellen-Gestaltung

- Nach dem Schließen eines Editors wird „wird gespeichert“ angezeigt; wer dieselbe Datei sofort wieder öffnet, wartet darauf. So entsteht dabei keine zweite Fassung.
- Arbeitskopien aus der Ablage werden nicht mehr zusätzlich zur Nextcloud hochgeladen. Große Präsentationen werden nebenher gelesen und geschrieben.
- Zweiter Bildschirm: eingestellte Dauer für Übergänge und Animationen gilt auch dort; die Folie wird unabhängig von der Haltung des Geräts erzeugt; ohne verbundenen Bildschirm öffnet sich die Auswahl des Systems.
- Beim Start der Präsentation: ab dieser Folie oder von Anfang an.
- Tabellen auf Folien: Gestaltungen mit abwechselnden Zeilen oder Spalten.
- Die Dashboard-Kacheln „Dokument“ und „Tabelle“ sind entfernt.

## Version 1.68.0 – Schnelleres Speichern, Home-Taste merkt sich die Stelle

- Ver- und Entschlüsseln (lokale Dateien und Ablage) läuft über die Krypto von Android. Aufbau und Dateiformat bleiben byte-gleich (XChaCha20-Poly1305). Vor der ersten Benutzung wird gegen die Dart-Fassung verglichen; passt etwas nicht, rechnet Feder wie bisher.
- Nach dem Speichern in die Ablage nennt die Meldung Dauer und Größe.
- Home-Taste (Feder als Startbildschirm): Aus einer anderen App führt der erste Druck dorthin zurück, wo man Feder verlassen hat. Der zweite Druck geht zur Startseite. Hat Android Feder inzwischen aus dem Speicher entfernt, startet es auf der Startseite.

## Version 1.69.0 – Video auf dem zweiten Bildschirm

- Kino, Mediathek, Live-TV, Mini-Fenster, Kino-Kachel auf der Startseite und Tagebuch-Videos haben ein Fernseher-Zeichen. Damit läuft das Video allein auf dem zweiten Bildschirm (Smart View, Kabel), das Gerät ist die Fernbedienung.
- Noch nicht verbunden: Das Zeichen öffnet die Bildschirmauswahl; nach dem Verbinden noch einmal tippen.
- Zurück auf das Gerät oder Verbindung getrennt: weiter an derselben Stelle (nach Trennung angehalten).
- Der Player dafür läuft direkt in Android (Media3, Apache 2.0, dieselbe Fassung wie im Video-Plugin).
- Nicht dabei: Videos im Browser und in fremden Apps.

## Version 1.70.0 – Fernbedienung, lauterer Ton, kleineres Dateiformat

- Läuft ein Video auf dem zweiten Bildschirm, zeigt das Gerät eine Fernbedienung (Hoch- und Querformat): Wiedergabe, Spulen, Lautstärke, Folge oder Sender wechseln, Stopp (zurück zum gewohnten Bild).
- Der Ton wird dabei angehoben („Ton: laut“, umschaltbar: normal, laut, sehr laut).
- Dokumente und Präsentationen speichern Bilder unverändert als Binärdaten (vorher Base64, rund ein Drittel größer). Alte Dateien bleiben lesbar. **Ältere Feder-Versionen können neu gespeicherte Dateien mit Bildern nicht öffnen.**
- Ablage: Beim Schreiben auf Gerätespeicher und SD-Karte wird der Ordner nicht mehr vorab durchsucht.

## Version 1.71.0 – Favoriten in der Ablage

- Jede Datei der Ablage hat einen Stern. Favoriten stehen oben auf der ersten Ebene der Ablage (einklappbar); die Datei bleibt in ihrem Ordner, es entsteht keine Kopie.
- Der Stern hängt an der Datei: Umbenennen, Verschieben und Bearbeiten ändern nichts. Er wird wie die übrigen Favoriten über Nextcloud abgeglichen.

## Version 1.72.0 – Favoriten für Ordner

- Ordner der Ablage lassen sich wie Dateien mit einem Stern oben anheften.
- Der Stern zieht beim Umbenennen und Verschieben in Feder mit.

## Version 1.73.0 – Archiv für PDFs (Phase 1)

In der Ablage gibt es den Eintrag „Archiv“. Es ist technisch getrennt: eigener Ordner („Feder-Archiv“ im gewählten Ordner), eigener Zufallsschlüssel, eigener Katalog im internen App-Speicher. Kein Abgleich, nicht in Sicherungen.

- **Zugang:** Fingerabdruck (nur starke Biometrie, Schlüssel im Android-Schlüsselspeicher), danach eigene 6-stellige PIN. Wartezeit ab dem 5. Fehlversuch, nach dem 10. nur noch Wiederherstellungsschlüssel. Nichts wird gelöscht.
- **Wiederherstellungsschlüssel:** eigener des Archivs; nötig bei vergessener PIN oder neuem Fingerabdruck.
- **Sperren:** Bildschirm aus oder Feder verlassen sofort, sonst nach 5 Minuten ohne Bedienung (einstellbar). Ein laufender Import läuft weiter.
- **Import:** Ordner mit Unterordnern oder einzelne PDFs, nur als Kopie. Vorschau, Prüfsummen gegen Doppelte, neue Fassung bei geändertem Inhalt, Bericht, fortsetzbar.
- **Anzeige:** direkt aus den verschlüsselten Blöcken, ohne Klartextdatei. Bildschirmfotos gesperrt.
- **PDFs ohne Text:** vier Gruppen mit Anzahl, Seitenzahl, Liste und Textdatei.

Noch nicht enthalten: Suche im Archiv, Export und Zurückholen aus dem Speicher auf einem neuen Gerät, ZIP, Übernahme aus Ablage, Lesestube und Mail.

Neue Bibliothek: androidx.biometric 1.1.0 (Apache 2.0).

## Version 1.74.0 – Archiv: Suche

- Volltextsuche im geöffneten Archiv (Lupe): Name, Ordner und Inhalt während des Tippens; alle Wörter im Dokument (auch auf verschiedenen Seiten), Wortteile, „genaue Folge“, Ausschluss mit Minus, Umlaute, Tippfehler. Filter nach Ordner, Zeitraum und „ohne durchsuchbaren Text“; Sortierung.
- Treffer mit Textausschnitt und Seite; das Dokument öffnet auf der Fundstelle, markiert und mit Vor/Zurück.
- Index in der verschlüsselten Katalog-Datenbank (FTS5, ein Eintrag je Dokument, dazu eine Wortliste), Aufbau und Suche in einem eigenen Isolate. Vorhandene Bestände werden ohne neuen Import aufgenommen. Fehlt FTS5, wird abgebrochen.
- Gesamtsuche: eigene Gruppe „Archiv“. Gesperrt nur Name und Ordner (verschlüsselte Namensliste, Schlüssel aus dem Feder-Schlüssel, abschaltbar im Archiv-Menü), Inhalte nach Fingerabdruck und PIN. Die KI-Suche bekommt nichts aus dem Archiv.

## Version 1.75.0 – Archiv: Weitergeben, Wetter

- Archiv: Auswahl durch langes Antippen (Dokumente und Ordner). Teilen, unverschlüsselt exportieren, in die Lesestube oder (einzeln) in die Notizen übernehmen; auch aus dem Dokument und aus Suchtreffern. „Alles exportieren“ im Menü.
- Jede unverschlüsselte Ausgabe geht durch eine zentrale Freigabe (Übersicht, Fingerabdruck, PIN; gilt für einen Vorgang). Export überschreibt und löscht im Ziel nichts. Zwischendateien zum Teilen verfallen nach 10 Minuten, alles spätestens beim nächsten Start.
- Lange Übertragungen: CPU bleibt wach, das 6-Stunden-Limit von Android 15 führt nicht mehr zum Absturz (der Import ist dann fortsetzbar).
- Startseite: Wetter in der Kopfzeile größer. Symbol und Werte antippen spielt das aktuelle Wetter kurz über den Bildschirm, bei Gewitter mit Blitz und Donner (nicht, wenn das Gerät stumm oder auf Vibration steht). Der Ortsname öffnet die Vorhersage.
- Noch offen: verschlüsselter Export und Zurückholen, ZIP, gemerkte Quellen.

## Version 1.75.1 – Archiv: Importfortschritt

- Der Fortschritt eines laufenden Imports bleibt sichtbar, auch nach dem Sperren oder nach dem Verlassen der Importseite (nur Zahlen, keine Dateinamen): im Archiv, auf dem Sperrbild und in der Benachrichtigung.

## Version 1.76.0 – Archiv: Löschen, Suche verknüpfen, Teilen ins Archiv

- Import: Die Ordnerstruktur bleibt vollständig. Übersprungen wird nur gleicher Inhalt mit gleichem Namen im selben Ordner. Ein erneuter Import desselben Ordners ergänzt nur Fehlendes.
- Löschen: ausgewählte Dokumente und Ordner in den Papierkorb, dort zurückholen oder endgültig löschen. „Archiv leeren“ im Menü (Wort LÖSCHEN, Fingerabdruck, PIN); PIN und Wiederherstellungsschlüssel bleiben.
- Suche: Leerzeichen, + oder UND = alles muss vorkommen; ODER oder | = eines genügt; -Wort oder NICHT Wort schließt aus. Schlüsselwörter in Großbuchstaben, keine Klammern.
- „Teilen → Feder“ bietet für PDFs auch „Ins Archiv“.
- Suchtreffer zeigen ganzen Ordnerpfad, Datum aus dem Dateinamen (falls vorhanden), Dateidatum und Größe; acht Sortierungen.
- Importberichte zeigen Fehler zuerst.
- Wetter-Animation dauert 6 Sekunden.

## Version 1.77.0 – Archiv: verschlüsselter Export, Zurückholen, schnelleres Leeren

- „Verschlüsselt exportieren“ (Auswahl, Ordner oder alles) kopiert in den Unterordner „Feder-Archiv-Export“ eines gewählten Ordners. Jede Datei wird nach dem Schreiben geprüft; Vorhandenes wird übersprungen, im Ziel nichts gelöscht. Der Papierkorb und alte Fassungen sind nicht dabei.
- „Aus Export zurückholen“ braucht den Wiederherstellungsschlüssel, der beim Export galt, und ergänzt nur Fehlendes. Das geht auch auf einem anderen Gerät mit eingerichtetem Archiv.
- „Archiv leeren“ löscht ordnerweise, läuft mit Hintergrunddienst, zeigt den Stand auch auf dem Sperrbild und lässt sich nach einem Abbruch wiederholen.

## Version 1.78.0 – Termine, Kontakte und Wallet-Karten

- .ics- und .vcf-Dateien zeigen eine Vorschau und werden auf Knopfdruck in einen Nextcloud-Kalender bzw. ein Adressbuch übernommen. Teilnehmer und Organisator werden nicht übernommen, damit nichts verschickt wird.
- .pkpass-Dateien: „Öffnen mit …“ oder „Senden an …“ mit freier Wahl der App.
- „Zu Google Wallet“-Links im Browser werden erst nach Rückfrage geöffnet.

## Version 1.79.0 – Archiv-Ordner, Anhängen beim Teilen, Wettergeräusche

- Archiv: Ordner anlegen; Ordner und Dokumente umbenennen, verschieben, löschen (Papierkorb). Der nächste verschlüsselte Export übernimmt Namen und Ordner.
- Beim Teilen von PDFs ins Archiv wird zuerst der Zielordner gewählt.
- Geteilte Dateien lassen sich an einen Termin oder eine offene Aufgabe hängen.
- „Feder Kalender“ und „Feder Kontakte“ stehen eigens im Teilen- und Öffnen-Fenster.
- Wetter: bauschigere Wolken, Geräusche für Regen, Wind, Schnee, Hitze, milde Nächte (selbst erzeugt), nur bei normalem Klingelmodus.

## Version 1.80.0 – Kalender und Liste wechseln, Suchoperatoren

- Vorhandene Termine lassen sich in einen anderen Kalender verschieben (nur online; bei Serien die ganze Serie; nicht bei Terminen mit Teilnehmern).
- Vorhandene Aufgaben lassen sich samt offenen Unteraufgaben in eine andere Liste verschieben (nur online).
- Gesamtsuche und Ablage: UND, ODER, NICHT, Minus und Anführungszeichen.

## Version 1.80.1 – Meldung beim Verschieben ohne Netz

- Ohne Verbindung wird gespeichert, nicht verschoben, und ein Fenster sagt das. Alle Netzschritte haben Zeitgrenzen.

## Version 1.80.2 – Verschieben ohne Netz, Termine vorhalten

- Vor dem Verschieben eines Termins wird die Verbindung geprüft; ohne Verbindung wird nichts geändert.
- Die Startseite gleicht den Kalenderspeicher mit ab, damit Termine ohne Netz vorhanden sind.

## Version 1.81.0 – App-Regale in Spiele, Kino und Lesestube

- Spiele, Kino und Lesestube haben unten ein festes App-Regal (höchstens drei Reihen, dann scrollt es); oben scrollt der Inhalt für sich.
- Lesestube: Regale lassen sich durch langes Drücken und Ziehen umordnen (Favoriten bleiben vorn).
- Feder selbst lässt sich nicht mehr teilen oder als Freiformfenster öffnen.

## Version 1.82.0 – Videofenster und Verschieben
- Das Videofenster über anderen Apps läuft als eigene Aufgabe (VideoWindowActivity). Feder selbst bleibt groß, auch als Startbildschirm. Großziehen führt zurück in Feders Mini-Fenster, Schließen merkt die Stelle.
- Als Startbildschirm geht Feder beim Verlassen nicht mehr selbst ins Bild-in-Bild; das Videofenster gibt es per Knopf.
- Lang drücken und ziehen ordnet um: App-Regale, Knopfleiste rechts, Widgets der Startseite, Spiele-Übersicht, obere Hauptleiste.
- Die Fenstersperre aus 1.81.0 ist wieder entfernt, sie wirkte am Freiformfenster nicht.

## Version 1.82.1 – Videofenster wieder wie vor 1.81.0
- Das eigene Videofenster aus 1.82.0 und die Fenstersperre aus 1.81.0 sind zurückgenommen; das Bild-in-Bild arbeitet wieder wie in 1.80.2.
- Das Umordnen durch Halten und Ziehen bleibt.

## Version 1.82.2 – Home-Taste beim Videofenster
- Ist Feder gerade das kleine Videofenster und du drückst Home, wird Feder wieder groß und der Film läuft in Feders Mini-Fenster weiter.

## Version 1.83.0 – Ein Videofenster-Knopf
- Der Knopf verkleinert das Video innerhalb von Feder; Feder bleibt stehen.
- Startest du aus Feder eine andere App (Knopfleiste, Regale, Alle Apps, Kamera), geht der laufende Film ins Android-Videofenster darüber. Home holt ihn zurück ins kleine Fenster in Feder.
- Der zweite Knopf für das Bild-in-Bild entfällt.

## Version 1.83.1 – Videofenster vor dem App-Start
- Läuft ein Film, öffnet Feder erst das Videofenster und startet dann die App. Lehnt Android das Fenster ab oder schließt es wieder, meldet Feder das unten am Bildschirm.

## Version 1.84.0 – App-Menü mit „Verschieben“, Symbolpakete
- Langes Drücken auf eine App öffnet auch in den Regalen (Spiele, Kino, Lesestube) das App-Menü.
- „Verschieben“ im Menü (Regale und Favoriten in „Alle Apps“), dann den Zielplatz antippen.
- „Alle Apps“: über das Paletten-Symbol ein installiertes Symbolpaket wählen; es gilt für alle App-Symbole in Feder. Apps ohne passenden Eintrag behalten ihr Original.
- Das Ändern einzelner Symbole ist entfallen.

## Version 1.85.0 – Feder-Stil für App-Symbole
- In der Symbolauswahl gibt es „Feder-Stil“: runder cremegelber Grund. Apps mit einfarbiger Symbol-Ebene (ab Android 13) erscheinen dunkelbraun, alle anderen mit verkleinertem Originalsymbol.

## Version 1.85.1 – Verschieben im Favoriten-Fenster
- Im Favoriten-Fenster am Apps-Knopf öffnet langes Drücken jetzt das App-Menü, mit „Verschieben“.

## Version 1.86.0 – „Bewegung“: Grunddaten und Geräteabgleich (Phase 1)
- Neuer Bereich „Bewegung“ im Organizer: Einrichtung in fünf überspringbaren Schritten (Arbeit, Ruhe, geschützte Zeiten, Kalender, Vorhaben), Seite „Abgleich“, „Alle Bewegungsdaten löschen“.
- Speicher: eigener Stand verschlüsselt im App-Ordner; je Gerät eine Datei `_Bewegung/bewegung.<Gerät>.json`, die wie andere Abgleichdateien lokal und unterwegs verschlüsselt ist. Je Eintrag gewinnt der jüngste Stand; der Änderungsstempel ist immer größer als alles bisher Gesehene (falsche Geräteuhren).
- Hintergrundlauf (frühestens alle 15 Minuten, eingestellt 30) lädt wartende Änderungen hoch. Stände anderer Geräte holt Feder beim Öffnen.

### Lückenfinder, Woche, Widget (Phasen 2 und 3)
- Lückenfinder (`lib/data/move/gap_finder.dart`): reine Rechnung je Tag in Uhrzeit-Minuten. Belegt sind Arbeit samt Fahrt, blockierende Termine mit Puffer, geschützte und Ruhezeiten, Geplantes. Höchstens ein Vorhaben je Tag, höchstens die Hälfte der freien Zeit (einstellbar), freie Abende bleiben frei.
- Kalender wird ohne die Anzeige-Einstellungen gelesen (`CalRepo.allEventOccurrences`). Abgesagte, abgelehnte und „frei“-Termine blockieren nicht; Abos blockieren erst nach Wahl.
- Wochenansicht: Übernehmen (Fitnesskalender, auch offline), andere Zeit, diese Woche nicht, als Aufgabe, Haken bis sieben Tage rückwirkend, Ersatzzeit nur auf Tipp. Neues Widget „Bewegung“.
- Tageslicht ist eine grobe Monatstabelle für Mitteleuropa; Regen kommt aus der gespeicherten Vorhersage.
- Noch nicht enthalten: Health-Connect-Erkennung, Briefing, KI-Schutz dienstlicher Termine, Benachrichtigungen.

## Version 1.86.1 – Termine vor der KI geschützt
- Eine Prüfstelle (`lib/data/move/ai_calendar_guard.dart`) für Briefing und KI-Suche. Grundsatz: gesperrt, solange nichts freigegeben ist. Ohne Freigabe gehen nur Zeiten an die KI; „Titel an KI“ (Bewegung → Einrichtung → Kalender) gibt einen Kalender frei.
- „dienstlich“ sticht jede Freigabe: „dienstlicher Termin“, Zeit und höchstens der bereinigte Ort (ohne Links, Adressen, Einwahlnummern, Kennungen). Beschreibung, Teilnehmer, Anhänge und Kalendername gehen nie mit.
- Steht derselbe Termin in mehreren Kalendern, gilt die strengste Regel.
- Das Briefing zeigt vor dem Senden den genauen Text („Senden“ oder „Nur Übersicht“).
- Nicht erfasst: Aufgabentitel, Betreffzeilen ungelesener Mails (auch Einladungen) und die Titel angefangener Filme und Bücher.

## Version 1.87.0 – „Bewegung“: Health Connect und Briefing (Phasen 4 und 5)
- Tageswerte je App aus Health Connect (nur lesen): Schritte, Spaziergänge mit Strecke, Schlaf, Gewicht und Waagenwerte, Blutdruck, Puls, Sauerstoff. Zusätzliche Rechte fragt „Bewegung → Quellen“ an.
- Quellenwahl je Datenart als Rangfolge; je Tag zählt genau eine Quelle, nie die Summe. Widget, Kopfzeile und „Bewegung“ zeigen dieselbe Schrittzahl; Gewicht und Körperfett stehen in der Kopfzeile.
- Runden ab 90 % der Strecke zählen selbst, darunter wird nachgefragt.
- Briefing: Abschnitt „Bewegung“ und eingeklappt „Gesundheit“. Gesundheitswerte werden weder im gespeicherten Briefing noch in der Meldung abgelegt. An die KI gehen Bewegungs- und Gesundheitsangaben nur mit je eigenem Schalter (Vorgabe aus) und nach Vorschau.
- Gelesen wird beim Öffnen von Feder, nicht im Hintergrundlauf.

## Version 1.88.0 – Gesundheit

* „Bewegung → Gesundheitsbriefing“ (auch im Briefing-Dialog): Ziele, Werte, Nachtragen, Coach, ältere Werte laden.
* Ziele (Schritte, Gewicht, Blutdruck) liegen im Bewegungs-Stand und gelten auf allen Geräten. Gewichtskorridor: 5 % in 12 Monaten bis 10 % in 6 Monaten.
* Nachgetragene Werte gelten an ihrem Tag vor allen Messungen.
* Health Connect wird bei jedem Öffnen gelesen (höchstens einmal je Minute), zusätzlich Körpertemperatur.
* Hintergrund: Der Android-Lauf liest die letzten drei Tage in eine Datei im nicht gesicherten App-Speicher (unverschlüsselt durch Feder); der nächste Feder-Lauf übernimmt sie in den verschlüsselten Stand und löscht sie.
* Kopfzeile: kleine Zielanzeige; Werte ein- und ausblendbar.
* Coach: Vorschau vor dem Senden. Wochenresümee nur nach Einschalten, ohne Vorschau.

## Version 1.89.0 – Befunde, Fenster für Einschätzungen, Hauptschalter

* Gesundheit ganz oben: Schalter „Gesundheitswerte anzeigen“ (je Gerät; blendet Kopfzeile und Dashboard-Werte aus, nicht das Android-Schritte-Widget) und Auswahl der einzelnen Werte.
* Einschätzungen öffnen sich als Fenster mit Kurven für Gewicht, Blutdruck und Schritte; gespeicherte lassen sich erneut öffnen und einzeln löschen.
* Befunde (Blutwerte, EKG): PDF bis 10 MB einlegen, Vorschau prüfen, ablegen. Beurteilung erst nach Tipp; die ganze PDF geht an Claude oder Gemini.
* Ablage in `/_Gesundheit/` (`<Kennung>.fbef` = PDF, `<Kennung>.json` = Angaben): lokal verschlüsselt, verschlüsselter Feder-Abgleich, Teil der Gesamtsicherung, im Dateibrowser ausgeblendet.
* Abgelesene Laborwerte werden mit Verlauf gezeigt und fließen in den Coach ein.
* KI-Anfragen an Claude: Grenze mindestens 8000, weil das Nachdenken des Modells mitzählt.


## Version 1.90.0 – Pokale, Tagesbilanz, Befund-Ordner

* Ton: Coach und Befund-Beurteilung schreiben freundlich und motivierend; Auffälliges wird weiter klar benannt.
* Kurven farbig mit Flächenverlauf und Mutmacher; Zielbalken farbig.
* Pokale (Bronze bis Diamant) für Schritte, Serien, Blutdruck, Gewicht, Lesen und Filme. Feier beim Öffnen der Startseite; gestern wird immer mit mindestens einem Pokal abgeschlossen. Keine Benachrichtigung im Hintergrund.
* Tagesbilanz in `/_Tagesbilanz/<Tag>.<Gerät>.json`: Wetter (am Heimatort, einmal je Tag festgehalten), Werte, Filme, Lesefortschritt, Pokale. Fortgeschrieben werden nur heute und gestern. Anzeige in der Tagebuch-Liste, im Kalender und über dem Eintrag.
* Befunde: je ein Ordner für Blutwerte und EKG (je Gerät gewählt). Neue PDFs bis 15 MB werden beim Öffnen übernommen (Dubletten per Prüfsumme) und ohne Nachfrage von der KI beurteilt (höchstens fünf je Lauf, nach drei Fehlversuchen nicht mehr von selbst). Die Dateien im Ordner bleiben unverändert. Gelöschte Befunde werden nicht erneut übernommen.

## Version 1.90.1 – Platz für die Navigationstasten

* Geräte mit eingeblendeten Navigationstasten: Alle Feder-Seiten enden oberhalb der Leiste. Die Leiste hat einen ruhigen Hintergrund in der Farbe des Designs.
* Geräte mit echten Tasten, Gestensteuerung und Vollbild: unverändert.

## Version 1.91.0 – Medikamente, Blutwerte im Vergleich, Trakt im Tagebuch

* Medikamente: bis zu zehn Einträge mit Dosis, Wochentagen und Tageszeit, dazu ein Wochenplan. Teil des verschlüsselten Abgleichs; geht mit jeder KI-Beurteilung an den gewählten Anbieter (auch beim automatischen Wochenresümee).
* Blutwerte im Vergleich: Tabelle der letzten sechs Untersuchungen (auffällige Werte rot, Trendpfeil) und je Wert eine Kurve. Damit die Namen zusammenpassen, bekommt die KI die bisherigen Namen mit.
* Gesamtbild Blutwerte: per Knopf und von selbst, wenn neue Laborwerte dazukommen. Steht bei den Einschätzungen.
* Tagebuch: Das Gerät mit verbundenem Trakt-Konto übernimmt, was dort für heute und gestern als gesehen eingetragen ist.
* „Über dich“: Geburtsdatum, Größe, Geschlecht. Feder zeigt Alter und BMI und bittet freundlich um fehlende Angaben. An die KI gehen Alter, Größe, Geschlecht und BMI, nicht das Geburtsdatum.
* PDF-Export des Tagebuchs: Die Tageszeile steht je Tag unter der ersten Seite des ersten Eintrags, in einem eigenen Streifen. Zeichen außerhalb der westeuropäischen Schrift erscheinen als „?“. Tage ohne Eintrag kommen nicht in die PDF.

## Version 1.92.0 – Gesundheitsgeschichte, Gesamtbeurteilung, Bericht

* „Über dich“: freies Feld für die eigene Gesundheitsgeschichte.
* Medikamente: Menge und Einheit zum Antippen (mg, µg, g, ml, IE, Tabletten, Tropfen, Hübe).
* Gesamtbeurteilung: Person, Geschichte, Medikamente, Messwerte, Runden, alle Blutwerte und die letzten Einordnungen der Befunde in einem Text. Die Vorschau zeigt genau, was gesendet wird.
* Bericht als PDF: verschlüsselt in die Ablage (Ordner „Gesundheit“) oder unverschlüsselt über „Teilen“.
* Live-TV: eingeklappte Rubrik „Parlamente“ (Bundestag, 16 Landtage, US-Häuser). Streams laufen im Kino-Player, der Rest als Seite im Feder-Browser. Adressen sind änderbar.

## Version 1.93.0 – Arztberichte, jeder Bericht als PDF

* Dritter Befund-Ordner für Arzt- und Klinikberichte; Ablauf wie bei Blutwerten und EKG, die Zusammenfassungen gehen in die Gesamtbeurteilung.
* „Als PDF“ bei Coach-Berichten (auch früheren), bei jedem beurteilten Befund und im Blutwerte-Vergleich.
* Gesamtbeurteilung mit mehr Tipps und fröhlicherem Ton.
* Befunde zeigen auch die Uhrzeit, wenn sie auf dem Dokument steht.
* Ordner werden beim Öffnen (höchstens alle 10 Minuten), alle 3 Stunden solange Feder läuft, und direkt vor der Gesamtbeurteilung gelesen.
* Der Reiter „Bewegung“ im Organizer heißt jetzt „Gesundheit“.
* Aus Health Connect kommen alle Aktivitäten (Sportart, Dauer, Strecke); die Gesamtbeurteilung gleicht sie mit Berichten und Empfehlungen ab.

## Version 1.94.0 – Gesundheitsakte und neuer Gesamtbericht

* Gesundheitsakte: Notfalldaten, Diagnosen, Operationen, Impfungen, Vorsorgetermine; Medikamente mit „Wofür“.
* Aus Arztberichten und Impfpässen (PDF) liest die KI Vorschläge, die erst nach Bestätigung übernommen werden.
* Gesamtbericht neu: Kennzahlen, Was zu tun ist, Notfalldaten, Kurven mit Grenzen, Blutwerte mit Bereichsbalken, EKG mit Originalseiten, Aktivität, Schlaf, Vorsorge.
* Aus Health Connect zusätzlich Ruhepuls, Herzfrequenzvariabilität, VO2max, Atemfrequenz und Schlafphasen, soweit die Geräte sie liefern.

## Version 1.95.0 – Gesundheit übersichtlicher und verständlicher

* Vier Reiter: Überblick, Befunde, Meine Akte, Berichte. Schalter hinter dem Zahnrad.
* Berichte an einem Ort: Gesamtbericht (auf Wunsch mit neuer KI-Einschätzung), Blutbericht, EKG-Bericht, Impfbericht; Einzelberichte am Befund.
* Feste Erklärungen in Alltagsdeutsch für häufige Blutwerte, EKG-Begriffe und Impfungen; die KI schreibt in erwachsenem Deutsch ohne unnötige Fremdwörter.
* Fällige und überfällige Termine aus Akte und Befunden werden als Vorschlag gezeigt: als Aufgabe übernehmen oder löschen.

## Version 1.96.0 – Gesundheitstermine verbindlich

* Terminvorschläge: übernehmen (mit Wahl der Aufgabenliste), verschieben oder löschen; Entschiedenes kommt nicht wieder, Verschobenes erst am neuen Datum.
* Gesamtbericht und KI-Einschätzung nennen eingetragene und verschobene Termine mit Datum, gelöschte nicht.
* Gleiche Art von Termin im selben Monat wird nur einmal vorgeschlagen.
* Links in Mails: „Öffnen“ (Feder-Browser), „Externer Browser“ oder „Abbrechen“.

## Version 1.97.0 – Sport in Live-TV, Vollbild für Webvideos

* Unter „Parlamente“ steht die Rubrik „Sport“ mit drei Streams (Kampfsport, Extremsport, Motorsport). Wischen bleibt innerhalb der Rubrik, Adressen sind änderbar.
* Die Stream-Adressen sind Teil fremder Angebote und können ausfallen.
* Videos auf Webseiten lassen sich im Feder-Browser im Vollbild ansehen; „Zurück“ beendet zuerst das Vollbild.

## Version 1.97.1 – Ort auf der Startseite

* Der Ortsname wird ab etwa 300 m Ortswechsel neu gesucht (vorher erst ab 3 km).
* Bleiben die ersten beiden Ortungsquellen leer oder ungenau, wird zusätzlich per GPS geortet.
* Geortet wird bei jeder Rückkehr und alle 10 Minuten; eine Position, die älter als 30 Minuten ist, steht mit „Stand …“ beim Ort.

## Version 1.98.0 – Gesundheitsberichte verständlicher

* Jeder Bericht beginnt mit genau einer gestalteten Seite „Auf einen Blick“ (Ampel, Kennzahlen, Grafiken, wichtigste Befunde mit Bedeutung, nächste Schritte).
* Den Text der Seite 1 schreibt auf Wunsch (Schalter beim Weitergeben) die KI; er wird gespeichert, bis sich der Berichtsinhalt ändert. Ohne KI entsteht eine einfache Fassung.
* Neue Beurteilungen erklären jede Feststellung mit „Das heißt:“; am Ende jedes Berichts steht eine Begriffsliste.
* „Fragen zu deinen Berichten“: Frage und Antwort mit der KI, nichts wird gespeichert.

## Version 1.99.0 – PDF direkt in die Gesundheit

* Beim Teilen oder Öffnen einer PDF mit Feder und bei PDF-Anhängen in Mails: „Als Blutwerte / EKG / Arzt- oder Klinikbericht ablegen“.
* Danach auf Wunsch gleich von der KI beurteilen lassen. Schon vorhandene PDFs werden nicht doppelt abgelegt.
* „Ziel auswählen“ speichert eine Kopie in einen selbst gewählten Ordner (Hauptspeicher oder SD-Karte).

## Version 1.99.1 – Pokale auch auf dem Tablet

* Die Pokal-Feier erscheint jetzt auch auf Bildschirmen ab 600 dp Breite; vorher nur im schmalen Layout.

## Version 1.100.0 – Neue Pokale

* 13 neue Erfolge (Schritte, Training, Schlaf, Kultur) und eigene Formen: Kelch oder Medaille mit Sinnbild, bei Gold mit Lorbeer, bei Diamant mit Funkeln.
* Jeder Pokal lässt sich als Bild (1080 × 1350) teilen: in der Feier, in der Gesundheitsseite und in der Tagesbilanz antippen. Das Bild zeigt nur Pokal, Titel, Spruch und Datum.

## Version 1.101.0 – Pokalregal

* Gesundheit → Pokalsymbol oben (oder Kachel „Pokalregal“): alle Erfolge nach Monaten im Regal, mit Datum und, soweit bekannt, Ort. Antippen öffnet den Pokal mit „Als Bild teilen“.
* Quelle ist die Tagesbilanz, die über den Abgleich auf allen Geräten gleich ist. Der Ort ist der Ort, an dem der Pokal festgestellt wurde, ersatzweise der Ort des Tagebucheintrags. Er erscheint nicht auf dem geteilten Bild.
* Jedes Pokalbild lässt sich auch direkt in die Galerie speichern; ein Fehler beim Teilen wird angezeigt.

## Version 2.0.0 Beta – Spielpokale und „Alle Erfolge“

* 161 Spielpokale für alle zehn Spiele, automatisch aus der Bestenliste. Feier nach der Partie (beim Flugspiel nach dem Flug), Teilen und Speichern wie bei den Gesundheitspokalen.
* Spiele → Medaillensymbol: eigenes Pokalregal mit Datum und, soweit bekannt, Ort; abgeglichen über alle Geräte.
* Beide Regale haben den Reiter „Alle Erfolge“: erreicht und offen, mit Bedingung.
* Was beim ersten Start schon erreicht war, steht ohne Feier mit dem heutigen Datum im Regal. Die Bestenliste zählt je Gerät.
* Dazu viele weitere Gesundheits- und Spielpokale in vier Schwierigkeiten, darunter Zahlenspiele (Schnapszahl, Palindrom) und besondere Tage.

## Version 2.1.0 – Meldefenster

* Einstellungen → Benachrichtigungen → „Fenster in Feder“: Hauptschalter „Nicht stören“ und je ein Schalter für E-Mail, Termine, Aufgaben, Wetter, News (von Haus aus aus) und andere Apps.
* Neue E-Mail: Fenster mit Antworten, Weiterleiten, Öffnen, Später.
* Wetter: zusätzlich Meldung bei mindestens 8° Unterschied der Höchstwerte von heute auf morgen.
* Die Fenster erscheinen nur bei offener, entsperrter Feder (Wetter am Standort auch über anderen Apps).
* Spielpokale zeigen den Namen des Spiels direkt an der Medaille (Regal, Übersicht, Fenster und Bild zum Teilen).

## Version 2.2.0 – Fenster im Hintergrund und auf dem Sperrbildschirm

* „Nicht stören“ steht ganz oben in den Einstellungen.
* Meldefenster erscheinen auch, wenn Feder nicht vorn ist oder das Gerät gesperrt ist. Nötig: Benachrichtigungszugriff und „Über anderen Apps einblenden“.
* Auf dem gesperrten Bildschirm ohne Absender und Text, abschaltbar („Sperrbildschirm: Inhalt zeigen“). Antworten, Weiterleiten und Öffnen erst nach dem Entsperren.
* „Nicht stören“ von Android unterdrückt diese Fenster ebenfalls.
* Geburtstage der Kontakte: Meldung zur gewählten Uhrzeit, Fenster mit Konfetti (auch im Hintergrund und auf dem Sperrbildschirm) und das Widget „Feder Geburtstage“. Name und Datum liegen dafür im privaten App-Speicher.

## Version 2.3.0 – Widgets der Startseite

* Neues Widget „Geburtstage“: die nächsten fünf mit Torte, Datum und, wenn bekannt, Alter.
* Widget „Gesundheit“: Kacheln im Raster statt einer langen Zeile; am schönsten ab zwei Zeilen Höhe.
* Mail-Fenster: „Löschen“ legt die Mail in den Papierkorb (ohne Netz über die Warteschlange). Aus dem Hintergrund oder Sperrbildschirm öffnet sich Feder und fragt vorher mit Absender und Betreff nach.

## Version 2.4.0 – Wochenplan

* Bereich „Gesundheit“: Karte „Wochenplan“ mit KI-Plan, Rückblick auf die vorige Woche und Schalter „KI-Wochenplan automatisch“ (Vorgabe aus; derselbe Schalter wie das bisherige Wochenresümee).
* Die KI bekommt Aktivitäten, Gesundheitsdaten, Vorhaben und freie Zeitfenster, keine Terminnamen. Der Plan entsteht beim ersten Öffnen von Feder in der Woche.
* Montags eine Meldung (Uhrzeit wählbar) und ein Fenster. Die Meldung enthält nur Zeiten und Vorhaben, keine Gesundheitswerte; sie wird beim letzten Öffnen davor berechnet.
* Berichte: „Gesamtbeurteilung (1–2 Seiten)“ verknüpft Arztberichte, EKG-Einordnungen, Blutwerte über die Jahre und Messwerte, mit Auffälligkeiten und Fragen an den Arzt. Entsteht nur auf Knopfdruck nach Rückfrage.

## Version 2.5.0 – Sammelfenster

* Meldungen im Hintergrund und auf dem Sperrbildschirm stehen in einem Fenster als Liste, nach App gebündelt, neueste zuerst (bis 200).
* „Alle wegdrücken“ leert den Stapel, „✕“ einen Eintrag, „Später“ schließt nur.
* Feder-Mails stehen einzeln mit Öffnen, Antworten, Weiterleiten und Löschen. Gelöscht wird (Papierkorb) beim nächsten Öffnen von Feder.
* Gesperrt ohne Freigabe des Inhalts: nur die Anzahl je Art.
* Tagebuch als PDF (auch aus dem Editor): Seite „Tagesbilanz“ mit Pokalen, Gesundheit, Filmen, Gelesenem und Wetter, dahinter die Fotos. Videos und Sprachnotizen fehlen.

## 2.6.0

- Gesundheit neu gegliedert: Sprungknöpfe Eingaben, Befunde, Meine Akte, Berichte; darunter Woche, Körper, Einrichten.
- Die nächsten Vorschläge stehen als große Karten oben in der Woche, mit „Eintragen“ und „Andere Zeit“.
- Wochenplan einklappbar; der KI-Plan ist einfallsreicher formuliert.
- Gesamtbeurteilung mit Deckblatt (Rahmendaten, Diagnosen, Medikamente, Grundlage) und kürzeren Stichpunkten.
- Nach dem Beurteilen eines Befunds erscheint ein Fenster mit der Bewertung und dem Ablageort.
- Befunde: Antippen einer Art zeigt ihre Befunde; der Ordner wird über den Knopf rechts gewählt.
- Auch bei offener Feder gibt es nur noch ein Fenster für neue Mails und App-Nachrichten.
- Blutwerte im Vergleich: Spalte „Normal“ neben dem Wert, Legende „Wofür ist welcher Wert da?“, deutlich mehr erklärte Werte.

## 2.7.0

- Befinden-Abfrage bis zu dreimal am Tag (6, 12 und 19 Uhr, änderbar und einzeln abschaltbar): drei Gesichter und freier Text. Verlauf unter Gesundheit → „Wie geht es dir?“, ab dem ersten Eintrag, ohne Nachtragen.
- Die Meldungen werden zwei Wochen im Voraus gestellt und kommen auch ohne Netz. Eine neue ersetzt die unbeantwortete vorige. Auf einem Gerät Beantwortetes verschwindet nach dem nächsten Abgleich auch auf den anderen.
- Ohne Netz Erfasstes bleibt auf dem Gerät und geht später in die Nextcloud; dafür stößt Feder beim Zurückkehren höchstens alle 30 Minuten den Abgleich an.
- Die Angaben gehen mit in die KI-Beurteilung (Schalter im Verlauf, an).
- E-Mail: je Konto „Zähler oben“ und „Sammeleingang und Meldungen“ (Menü „Zähler und Meldungen“).
- „Später“ im Nachrichtenfenster fragt, wann es wiederkommen soll (30, 60, 100 Minuten, eigene Minuten oder Uhrzeit). Gelesene, beantwortete und gelöschte Mails sind dann nicht mehr dabei.
- Archiv → „Ordner abgleichen“: Neues kommt dazu, Geändertes wird eine neue Version (die alte bleibt), Umbenanntes und Verschobenes wird nachgezogen. Im Ordner Gelöschtes wird nur zum Ankreuzen angeboten (Papierkorb). Ein leerer oder unlesbarer Ordner ändert nichts.

## 2.8.0

- Tabellen: Bilder einfügen (Symbol in der Leiste oder Menü). Antippen zum Auswählen, dann ziehen; Punkte an Seiten und Ecken ändern Breite und Höhe, der Kreis dreht, ✕ löscht. Bilder wandern mit eingefügten Zeilen und Spalten. Excel: Bilder samt Zuschnitt, Drehung und Spiegelung sowie Säulen-, Balken-, Linien- und Kreisdiagramme stehen beim Zurückschreiben in der Datei. ODS: Bilder mit Zuschnitt und Drehung, keine Diagramme. Diagramme werden in einfacher Form geschrieben (eigene Farben und Sonderformen gehen verloren).
- Dokumente: Gedrehte Bilder werden nicht mehr abgeschnitten. Bilder lassen sich ziehen (ein Bild „im Text“ wird dabei zu „Text läuft herum“) und an den Seitenpunkten in Breite oder Höhe verzerren.
- Beim direkten Bearbeiten einer Word-/Excel-/OpenDocument-Datei steht oben ein Hinweis mit dem Knopf „In Feder-Format“: Er legt eine Kopie in die Ablage und öffnet sie.
- Ablage → „In Feder-Format umwandeln“ prüft, ob die neue Datei in der Liste steht, und nennt den Ordner.

## Office-Dateien im Original, Papierformate, Textfelder und Formen (Dezember 2026)

- Word-, Excel- und OpenDocument-Dateien lassen sich im Originalformat bearbeiten und werden in diesem Format in der Ablage gespeichert. Die Umwandlung ins Feder-Format ist ein eigener Menüpunkt.
- OpenDocument-Tabellen behalten Diagramme, Bilder, Regeln, Filter, Namen, Fixierung, Links und Blattschutz.
- Dokumente kennen A3, A4, A5, Letter, Legal und weitere Formate, hoch und quer.
- Textfelder und Formen: einfügen über die Werkzeugleiste, ändern durch Doppeltippen.

## Schnellstart-Knöpfe auf der Startseite

- „Bezahlen“ und „Kundenkarten“: beim ersten Tippen App wählen, danach startet ein Tippen sie. Langes Drücken oder Einstellungen › Startbildschirm ändert die Wahl. Die Wahl gilt je Gerät.
- Auf schmalen Bildschirmen liegen „Startseite bearbeiten“ und „Aktualisieren“ im Menü ⋮.

## Kommentare in Tabellen und Dokumenten (Dezember 2026)

- Tabelle: Menü „Kommentar …“ und „Alle Kommentare …“, rotes Dreieck an der Zelle. Erhalten in Excel und OpenDocument.
- Dokument: Leiste oder Auswahlmenü „Kommentar“, gelbe Marke im Text, Menü „Kommentare …“ zum Ändern und Erledigen. Erhalten in Word und OpenDocument, nicht im PDF.
- Grenzen: Antworten auf Kommentare werden zu einem Text zusammengefasst; Kommentare in Word-Tabellen und Kopf-/Fußzeilen werden beim Öffnen gemeldet und nicht übernommen.
- Beim Speichern in eine fremde Datei bleibt die Vorlage immer als „(Original)“ erhalten. Änderungsverfolgung und Pivot-Tabellen werden beim Öffnen gemeldet.

## Seitenlayout der Tabellen (Dezember 2026)

- Papierformat, Ausrichtung, Ränder, Skalierung, Druckbereich, Wiederholungszeilen und -spalten sowie Kopf- und Fußzeile werden aus Excel und OpenDocument übernommen, beim Drucken vorgeschlagen und wieder mitgespeichert.
- Grenzen: Schriftangaben in Kopf- und Fußzeilen und getrennte Fassungen für die erste oder für gerade Seiten werden nicht übernommen.

## Eigenschaften und Design beim Speichern (Dezember 2026)

- Beim Speichern in Word, Excel und OpenDocument werden die Dokumenteigenschaften der bisherigen Datei mitgenommen, bei Word und Excel auch das Farb- und Schriftdesign.
- Grenzen: eigene Formatvorlagen, Vorlagenbindung und Makros werden nicht mitgenommen. Das Original bleibt in der Ablage als „(Original)“ erhalten.

## Änderungsverfolgung in Dokumenten (Dezember 2026)

Nachverfolgte Änderungen aus Word- und OpenDocument-Dateien werden farbig angezeigt (eingefügt blau unterstrichen, gelöscht rot durchgestrichen) und bleiben beim Speichern erhalten. Im Menü lässt sich „Änderungen aufzeichnen“ ein- und ausschalten; unter „Änderungen prüfen“ werden sie einzeln oder gesammelt angenommen bzw. abgelehnt. Eigene Änderungen tragen den Namen „Feder“. Code: `lib/data/doc_changes.dart`, Tests: `test/doc_changes_test.dart`.

Grenzen: Reine Format- und Tabellenaufbau-Änderungen werden nicht nachverfolgt (Hinweis beim Öffnen). Änderungen in Tabellenzellen werden je Zeile angenommen oder abgelehnt. In Kopf- und Fußzeilen gelten sie als angenommen.

## Formatvorlagen in Dokumenten (Dezember 2026)

Absatzvorlagen aus Word- und OpenDocument-Dateien bleiben erhalten. Im Menü „Formatvorlagen“ lassen sie sich zuweisen, neu anlegen (aus dem Absatz an der Schreibmarke), ändern und löschen. Beim Ändern folgen alle zugeordneten Absätze; von Hand abweichend Formatiertes bleibt. Code: `lib/data/doc_styles.dart`, `lib/pages/document/style_dialog.dart`, Tests: `test/doc_styles_test.dart`.

Grenzen: Nur Absatzvorlagen (keine Zeichen- oder Tabellenvorlagen), nicht in Tabellenzellen sowie Kopf- und Fußzeilen. Überschriften laufen weiter über die Ebenen 1–3.

## Spalten in Dokumenten (Dezember 2026)

Im Menü „Spalten“: eine bis drei Spalten, Abstand, und auf Wunsch die ersten Absätze (Titel) über die ganze Breite. Gilt im Editor und beim Drucken als PDF, wird aus Word- und OpenDocument-Dateien gelesen und zurückgeschrieben. Fußnoten stehen am Fuß ihrer Spalte.

Grenzen: eine Spalteneinstellung je Dokument (keine wechselnden Abschnitte), kein Spaltenumbruch von Hand, alle Spalten gleich breit, mit Spalten läuft Text nicht um Bilder.

## Pivot-Tabellen

Tabellenmenü → „Pivot-Tabelle …“: Daten samt Überschriftenzeile markieren (oder in den Block tippen), Zeilenfelder, optional ein Spaltenfeld und Werte wählen (Summe, Anzahl, Mittelwert, Minimum, Maximum). Das Ergebnis kommt auf ein neues Blatt. Auf einer Zelle des Ergebnisses: Aktualisieren, Felder ändern, Entfernen.

- Die Werte stehen fest im Blatt; geänderte Quelldaten erscheinen erst nach „Aktualisieren“. Neue Zeilen unterhalb des Bereichs: unter „Felder ändern“ den Bereich erweitern.
- Excel (.xlsx) und OpenDocument (.ods): Pivot-Tabellen werden gelesen und zurückgeschrieben. Nicht übernommen werden solche mit Filtern, mehreren Spaltenfeldern oder Sonderberechnungen; ihre Zahlen bleiben als Werte erhalten.
- Gestaltung und Zwischenergebnisse aus der Ursprungsdatei gehen dabei verloren.

## Verbrauch (Gas, Strom, Wasser)

Bereich im Organizer. Vier Zähler (Gas, Strom Abnahme, Strom Einlieferung, Wasser); gespeichert werden nur Ablesungen und Angaben, alle Werte werden daraus berechnet.

- Erfassen: Sammelseite, Zählerfoto mit Licht (verschlüsselt, ohne Aufnahmedaten, höchstens 3 je Ablesung), Tabelle zum Nacherfassen, CSV-Import mit Vorschau und Zurücknehmen.
- Ampel: Verbrauch je Tag gegen das Vorjahr (Gelb über 5 %, Rot über 15 %, mit Bagatellgrenze; Einlieferung nie Rot). Fehlende Stände werden nur in engen Grenzen umgerechnet und als „geschätzt“ gekennzeichnet.
- Erinnerung: letzter Tag des Monats bis zum 5., nur für fehlende Zähler; eigener Meldungskanal und Fenster.
- Tarife: Preisbestandteile mit „gültig ab“, Abschläge, Boni, Rechnungsprüfung, Stand zum Stichtag, Kündigungstermine für Gas und Strom. Ohne Tarife unsichtbar.
- Export: Excel mit verknüpften Diagrammen oder PDF (A4, mit Fotos), in die Ablage oder extern.
- Abgleich: eigener Ordner `_Verbrauch`, je Gerät eine verschlüsselte Datei; in der Gesamtsicherung enthalten.
- Vertragsdaten-CSV (erkannt an der Kopfzeile, Formatversion 1): Verträge, Fristen, Preise, Umrechnung, Abschläge, Boni, Zählerwechsel und Ablesungen. Vorschau je Vertrag, Abweichungen nur auf ausdrückliche Auswahl, zweites Einlesen ohne Doppelte, Zurücknehmen im Menü (seither Geändertes bleibt). „Abrechnung JJJJ“ in der Notiz meint das Abrechnungsjahr, das in JJJJ endet. Jede Kostenposition wird auf Cent gerundet; fehlende Preise werden gemeldet statt geraten.
- Ein Vertrag ohne Beginn wird übernommen: er gilt ab dem ersten Preis oder Abschlag, die Vorschau sagt das. Notizen aus Vertrag, Fristen und Boni landen in der Vertragsnotiz.
- Auswertungen mit Preisen: Kosten je Monat und je Jahr (brutto) in der Gruppenansicht und im PDF. Ein Tarif- oder Preiswechsel teilt den Monat; fehlt Tarif, Preis oder Gas-Umrechnung, bleibt der Monat leer.
- E-Mail: „Alle E-Mails als gelesen markieren“ im Menü, für den offenen Ordner oder alle Posteingänge; mit Netz auch nicht geladene Mails, ohne Netz die geladenen (vorgemerkt).

## Tabelle: Änderungen aufzeichnen

Menü (⋮) → „Änderungen aufzeichnen“. Feder merkt sich den Stand; geänderte Zellen bekommen einen Rahmen, „Änderungen prüfen“ nimmt sie einzeln oder alle an oder lehnt sie ab. Aufgezeichnet werden Inhalte, keine Formate, ohne Autor und Uhrzeit. Gelöschte Zeilen, Spalten und Blätter werden nur vermerkt (zurück mit „Rückgängig“). Die Markierungen bleiben in Feder; Excel zeigt sie nicht.

Das Dreipunkte-Menü ist in Dokumente und Tabelle gleich geordnet: Suchen, Kommentare, Änderungen, Bearbeiten, Rechtschreibung und KI, Ausgabe.

## Datenverbindungen (Stand 2.13.0)

Feder hat keinen eigenen Server. Sentry und der Onyx-Baustein werden vor dem Bau entfernt. Eine automatische Update-Prüfung gibt es nicht.

**Von selbst, sobald eingerichtet:** Nextcloud (Sync, Kalender, Aufgaben, Kontakte, News, Talk, Ablage, Spielstände), Mailserver (IMAP/SMTP), Wetter und Warnungen (open-meteo.com, erhält die Koordinaten der gemerkten Orte), eingeschaltete Kalender-Ebenen (openligadb.de, abonnierte ICS-Adressen), KI-Anbieter nur bei den freigegebenen Automatiken.

**Nur durch eine Handlung:** KI-Anbieter, DeepL, TMDB, Trakt, Mediathek und Live-TV (Sender-Server), Browser und Suchmaschine, Kartenkacheln (openstreetmap.org), Whisper-Modelle (huggingface.co), ML-Kit-Sprachmodelle (Google).

**Android-Dienste:** Spracheingabe nutzt die Android-Erkennung; ohne Offline-Sprachpaket kann deren Anbieter die Aufnahme erhalten. Die Offline-Abschrift mit Whisper braucht kein Netz. Die WebView prüft Adressen weiter mit Safe Browsing.

**Google-Messwerte:** ML Kit will Nutzungsdaten an Google senden. Der Versandweg ist im Manifest entfernt (auf dem Gerät nicht nachgemessen).

## Lizenzstand

Feder steht wie Saber unter GPL-3.0. Google ML Kit ist kein freier Quelltext; das verträgt sich nicht mit der Weitergabe eines GPL-Programms ohne Ausnahmeerlaubnis der Rechteinhaber. Die Prüfung `scripts/license_scan.py` listet im Prüflauf die Lizenzen der Pakete.

## Telefon: Ergänzungen (2.13.0)

- Im Gespräch: „Weiteren Anruf starten“ (Nummer oder Android-Kontakt); Android hält das erste Gespräch.
- Eingehend: „Mit SMS ablehnen“ mit fünf eigenen Texten (Einstellungen), nur wenn die SMS-App das unterstützt. Die SMS verschickt Android; Feder braucht dafür keine SMS-Berechtigung.
- Anrufliste (lange drücken): Nummer sperren (nur als Telefon-App), Eintrag oder alle Einträge der Nummer löschen (Berechtigung `WRITE_CALL_LOG`, mit Rückfrage). Feders Anrufjournal bleibt.

## Gesundheit: Einzelbefunde unter „Berichte“ (2.13.0)

Alle Befunde (Blutwerte, EKG, Arztbericht), auch noch nicht beurteilte, stehen zusätzlich oben im Reiter „Berichte“. Schlägt die KI-Beurteilung fehl, erscheint ein Fenster statt nur einer Einblendung.

## Fortschritt bei KI-Berichten, Anrufe ohne Rufnummer (2.13.0)

- KI-Beurteilung und Berichte zeigen ein Fenster mit Laufbalken und Zeit; „Ausblenden“ lässt die Arbeit weiterlaufen.
- Schalter „Anrufe ohne Rufnummer annehmen“ (Einstellungen, Telefon). Aus: stumm und ohne Anrufbildschirm, nicht abgewiesen. Dafür gibt es einen CallScreeningService, der nie sperrt. Androids eigene Sperre unbekannter Anrufer liegt davor.

## Schreibmodus (2.13.0)

Solange eine Notiz offen ist, pausieren die Handschrift-Erkennung für den Suchindex und der Ablage-Abgleich im Takt. Die Bildschirm-Figur bleibt. Beim Schließen läuft alles weiter.

## Teilen oder per E-Mail (2.13.0)

- Vor dem Teilen aus Feder fragt ein Fenster: „Per E-Mail senden“ (neue Mail mit Anhang) oder „Teilen …“. Ohne Mailkonto wird nicht gefragt.
- Wird aus einer anderen App an Feder geteilt, steht „Per E-Mail senden“ in der Auswahl; ebenso beim Öffnen einer PDF mit Feder.
- Ausnahmen: die Gesamtsicherung und die Sicherung beim Auflösen der Kontakte. Beide müssen nachweislich gespeichert sein.

## Ablage: „Verwenden in …“ (2.13.0)

- In der Ablage öffnet der Eintrag „Verwenden in …“ (Datei-Menü oder Auswahl mehrerer Dateien) die Ziele E-Mail, Dokument, Tabelle, Aufgabe und Termin.
- E-Mail, Aufgabe und Termin nehmen jede Datei als Anhang. Feder-Dokumente, -Tabellen und -Präsentationen gehen per E-Mail als Word-, Excel- bzw. .pptx-Datei hinaus.
- Auch beim Schreiben einer Mail gibt es unter den Anhängen „Datei aus der Ablage“ mit Suche über alle Dateien.
- Dokument: Bilder, PDF (bis 30 Seiten als Bilder), Text, Word (.docx), OpenOffice (.odt) und Feder-Dokumente; neu oder an ein vorhandenes angehängt.
- Tabelle: Excel/OpenOffice/Feder-Tabellen als zusätzliche Blätter, CSV in Spalten, Text zeilenweise, Bilder und PDF-Seiten als Bilder. Formeln aus Textdateien bleiben Text.
- Für E-Mail und Anhänge entsteht kurz eine Klartextkopie im privaten Zwischenspeicher, die danach gelöscht wird.

## Speichern unter (2.13.0)

- Dokument und Tabelle haben im Menü „Speichern unter (Kopie) …“: Name und Zielort selbst wählen: in der Ablage (Ordner nach Wahl, verschlüsselt) oder an einem anderen Ort über den Android-Dialog (Word bzw. Excel, unverschlüsselt). Das offene Original bleibt unverändert geöffnet.

## Tabelle: Markieren, Zellen verschieben, Größen, Druck (2.13.0)

- Wischen über die Spaltenbuchstaben bzw. Zeilennummern markiert mehrere ganze Spalten/Zeilen; langer Druck auf die Markierung öffnet das Menü. Dort lässt sich nicht mehr über die Köpfe scrollen.
- Langer Druck auf eine Zelle, die markierte Fläche oder einen Kopf öffnet das Menü: Ausschneiden, Kopieren, Einfügen, selektiv löschen, Zellen bzw. Zeilen/Spalten einfügen (so viele wie markiert) und löschen, Höhe/Breite, ein-/ausblenden, Zelle …, Zeichen …. Diagramme, bedingte Formate und Datenprüfungen wandern beim Verschieben einzelner Zellen nicht mit.
- Optimale Breite/Höhe auch per Doppeltipp auf die Trennlinie im Kopf.
- Druck: „Alles auf eine Seite“ vergrößert oder verkleinert auf die ganze Seite (mittig), dazu „Alle Spalten auf eine Seite“ und „Alle Zeilen auf eine Seite“. Langer Text läuft wie am Bildschirm in leere Nachbarzellen und wird nicht mehr abgeschnitten.

## Menüband, Statuszeile, Reiter offener Dateien, Druckformat (2.13.0)

- Ab kleinem Tablet: Menüband mit Reitern in Tabellen, Dokumenten und Präsentationen. Verschiebbar (Finger, Maus, Mausrad), ganz (Pfeil bzw. aktiver Reiter) oder je Gruppe (Gruppenname) einklappbar. Schmale Geräte behalten die bisherige Leiste.
- Statuszeile: Tabelle mit Blatt, Anzahl, Summe, Mittelwert der Markierung und Zoom; Dokument mit Seite, Wörtern, Zeichen.
- Sind mehrere Dokumente oder Tabellen geöffnet worden, erscheinen Reiter zum Wechseln (bis 8, nur bis zum Neustart).
- Druck: Der Android-Dialog bekommt das Papierformat des PDFs mit, Querformat bleibt quer. Ohne Vorgabe aus der Datei schlägt Feder Ausrichtung und Größe passend vor.
- Bilder in Präsentationen werden beim Einfügen wie in Dokumenten verkleinert (höchstens 1920 px).

## Gesundheitsakte in der Ablage

- Je Jahr eine PDF „Gesundheitsakte <Jahr>“ im Ablage-Ordner „Gesundheit“: Übersicht je Monat, Befunde (Text und Werte), Befinden, Werte jedes Tages; im laufenden Jahr auch Angaben zur Person, Diagnosen, Medikamente, Impfungen. Ohne KI.
- Läuft beim Öffnen von Feder einmal im Monat (voreingestellt an, abschaltbar unter Gesundheit → Einstellungen), nur bei entsperrter Ablage; beim ersten Mal wird zuvor bis zu zwei Jahre aus Health Connect nachgelesen. Frühere Fassungen bleiben.
- Weitergeben: Gesundheit → Berichte → „Gesundheitsakte weitergeben“. Die geteilte Datei ist unverschlüsselt.
- Original-PDFs der Befunde stehen nicht in der Akte; sie bleiben bei den Befunden.

## Mindmap in Notizen

- Eigener Knopf „Mindmap“ in der Werkzeugleiste. „＋ Vorlage“: 19 Vorlagen (u. a. Mindmap, Organigramm, Flussdiagramm, Zeitstrahl, Kreislauf, Fischgräte, SWOT, Venn, Pyramide).
- Im Bearbeiten-Modus: ziehen verschiebt, „+“ legt Nachbarn verbunden an, Griffe ändern ein Kästchen oder das ganze Gebilde; Leiste: Lasso, Kopieren, Ast kopieren, Einfügen (auch auf anderer Seite), Text, Form, Füllung, Rand, Verbinden/Trennen, Löschen, Neu anordnen.
- „Linien“: Verlauf, Stärke, Strichart und Pfeile für die gewählten Kästchen, ohne Auswahl für alle.
- Das normale Lasso um Kästchen öffnet den Bearbeiten-Modus mit dieser Auswahl. Ein anderes Werkzeug beendet ihn.
- Handschrift (mindestens zur Hälfte im Kästchen) und Textfelder darin wandern beim Verschieben, Vergrößern und Anordnen mit.
- Mit „Fertig“ schreibt der Stift normal in die Kästchen. 
- Gespeichert je Seite unter `mm`. Ältere Versionen zeigen die Mindmap nicht und entfernen sie beim Speichern der Notiz: auf allen Geräten dieselbe Version installieren.
- Seitenwechsel: Kästchen oder den Griff oben links auf eine andere Seite ziehen und loslassen, oder „Seite davor/danach“. Es zieht immer alles Verbundene samt Handschrift und Textfeldern um.
- Getippter Text in Kästchen wird von der Suche nicht erfasst.

## Anrufbildschirm: Männchen und Bild des Anrufers

- Männchen: Standard 18 % der Bildschirmhöhe (Regler 8 bis 40 %, frühere Einstellung gilt nicht mehr); es bleibt unter Bild, Name und Nummer.
- Das Bild des Anrufers ist doppelt so groß (208 dp), auf niedrigen Bildschirmen kleiner, damit die Knöpfe sichtbar bleiben.

## Präsentationen auf Tablets

Menüband und Dateireiter gehen über die ganze Breite, die Folienübersicht beginnt darunter. Einfügen und Folie haben große, beschriftete Knöpfe; Schrift und Absatz sind getrennte Gruppen.

## Schritte-Übersicht (Gesundheit → Schritte)

- Balken für 14 Tage, 12 Wochen, 12 Monate, alle Jahre mit Werten und Monatsvergleich mit dem Vorjahr; Antippen eines Balkens zeigt Summe und Mittel je Tag. Im Tagesbild ist ein erreichtes Tagesziel grün.
- Je Tag zählt wie überall genau eine Quelle. „Ältere Werte nachladen (2 Jahre)“ liest aus Health Connect nach, soweit dort vorhanden.

## Editoren auf Tablets: schmales Menüband, feste Reiter, Zoom-Schieber

- **Ohne Titelzeile:** Ab 480 dp kürzerer Seite entfällt die alte Titelzeile in Dokument, Tabelle und Präsentation; zurück geht es über „Office“ in der oberen Leiste oder die Zurück-Geste. Ist die obere Leiste abgeschaltet, bleibt die Titelzeile.
- **Menüband:** Reiterzeile 30, Band 66 hoch; große Knöpfe mit Beschriftung darunter, kleine in zwei Zeilen. Rückgängig, Wiederholen, Suchen und zweiter Bildschirm stehen rechts neben den Reitern.
- **Datei:** Neu …, Öffnen, Schließen (Ablage). Tabellen zeigen Schriftart, Größe und Zahlenformat als Auswahlfelder.
- **Reiter offener Dateien:** ab der ersten Datei sichtbar, höchstens 200 breit. Ein Wechsel schließt den Editor und öffnet die andere Datei; währenddessen steht eine leere Fläche statt der Übersicht, gespeichert wird still (Meldung nur bei Problemen). Gilt auch für Präsentationen, die auch Neu …, Öffnen und Schließen haben.
- **Zoom:** Schieber in der Statuszeile von Tabelle und Dokument; Antippen der Prozentzahl stellt 100 % ein.
- **Lineale:** im Dokument oben und links in cm, Null am Rand; Antippen öffnet „Seite einrichten“. Aus- und einschalten unter Ansicht.
- **Ablage-Auswahl:** überall (Öffnen, Mail-Anhang, Einfügen, Verknüpfen) erst Ordner, darin die Dateien; die Suche geht durch alle Ordner.
- **Einpassen beim Drucken:** Als Druckbereich zählt nur Sichtbares (Text, Rahmen, farbige Flächen, Diagramme, Bilder). Weiße oder leere Zellen am Rand verkleinern das Blatt nicht mehr.

## Widget „Gesundheitsverlauf“

Feder-Widget für die Startseite (Bearbeiten → Widget hinzufügen). Vier kleine Diagramme: Schritte (Balken, 30 Tage, Ziellinie), Blutdruck (letzte zehn Messungen des Geräts, sonst Tageswerte aus „Bewegung“), Puls (Tagesmittel als Punkte, 30 Tage) und Gewicht (Balken, 30 Tage, Achse beginnt nicht bei null). Arten ohne Werte fehlen. Tippen auf die Schritte öffnet die Schritte-Übersicht. Der Schalter zum Ausblenden der Gesundheitswerte gilt auch hier.

## Dock am unteren Rand (wählbar)

Einstellungen → Startbildschirm → „Dock unten“: an = Dock unten, aus = Knopfleiste am Rand wie bisher. Voreinstellung: an.

- Angeheftet (Nadel) bekommt das Dock eigenen Platz unter der App und verdeckt nichts. Startseite und übrige Bereiche haben je eine eigene Nadel.
- Sonst bleibt nur die kleine Ecke unten rechts (lang drücken und ziehen: links). Tippen oder nach oben wischen holt das Dock darüber.
- Bei Video, Spielen, Vorführung und offener Tastatur tritt auch das angeheftete Dock zurück; die Ecke holt es jederzeit.
- Plus: auf großen Geräten eine zweite Reihe mit den Fenster-Knöpfen im Dock, auf dem Handy schweben sie frei.
- Die Lage schwebender Knöpfe wird erst beim Loslassen gespeichert.
- Eigene Apps (nur Dock unten): „App ins Dock legen“ erscheint, solange Platz ist; lang drücken nimmt eine App wieder heraus. Die Auswahl gilt je Gerät. „Favoriten“ und „Alle Apps“ bleiben wie bisher.

## Telefon-Männchen verscheuchen

Antippen: Das Männchen rennt aus dem Bild und kommt nach 8 bis 15 Sekunden wieder, im Anrufbildschirm und über anderen Apps.

## Verschieben, Handy-Wahl und Farbmischungen (2.14.0)

- Dock: Knöpfe, Apps und Fenster-Knöpfe per langem Drücken und Ziehen umordnen.
- Handy: Einstellungen → „Handy: Fenster-Knöpfe ins Dock“ (sonst schweben sie frei).
- Einstellungen → „Farbmischung“: Nachtblau und Gold, Waldgrün und Sand, Bordeaux und Creme, Schiefer und Kupfer. Gilt ohne eigene Akzentfarbe. Startbild, Anruf-Fenster und Hintergrund-Meldefenster behalten Nachtblau.

Neun weitere Mischungen haben nur ein Aussehen (hell oder dunkel, unabhängig vom Modus): Grund, Fläche, Text, Nebentext und Akzent sind fest vorgegeben, die Leistenfarbe ist daraus abgeleitet (`FederPalette.fixed`).

Symbole im „Feder-Stil“ nehmen Grund und Zeichenfarbe aus der gewählten Farbmischung (Leistenfarbe und Akzent); beim Wechsel werden sie neu erzeugt.
Aussehen: runder Knopf mit schrägem Verlauf und einfarbiges Zeichen mit langem Schatten. Apps ohne einfarbige Ebene werden aus dem Original umgerechnet (Abstand zur Hauptfarbe).

## Version 2.15.0

Feder-Stil der App-Symbole neu und an die Farbmischung gekoppelt.

## Arzt, Klinik, sonstige Berichte (2.16.0)

Die Befundart `arzt` nimmt auch sonstige Berichte auf (Auswertungen von Messgeräten und Apps). Die KI kennzeichnet sie mit `source: geraet`; sie zählen in der Gesamtbeurteilung getrennt und erzeugen keine Diagnose-Vorschläge. Gespeicherte Ordner und Dateien bleiben unverändert.

## Widget „Countdown“ (2.16.0)

Startseiten-Widget: Tage bis zu einem Anlass, danach vorwärts. Mehrere Anlässe zum Wischen, beliebige Emojis füllen die Fläche. Antippen ändert, „+“ legt an. Gespeichert je Gerät in `countdowns`.

Die Dock- und Fenster-Knöpfe (`FederKnob`) sehen aus wie die App-Symbole im „Feder-Stil“ und folgen der Farbmischung.

Dock unten auf großen Geräten: Fenster-Knöpfe fest, kein Plus; eigene Apps füllen erst die untere, dann die obere Reihe. Symbole zeigen die Zahl der Benachrichtigungen.

Befinden: Ist eine Abfrage fällig und offen, fragt Feder zusätzlich selbst mit einem Fenster (nicht bei „Nicht stören“, Video oder Spiel; nach „Später“ erneut in 30 Minuten). Unter „Abfragen und Zeiten“ gibt es zwei Probemeldungen.

Im Dock lassen sich alle Symbole (auch Nadel und Fenster-Knöpfe) per langem Drücken und Ziehen ordnen, auch zwischen den Reihen.

## Widget „Kurse“

Bis zu drei Wertpapiere per ISIN mit Kurs, Tages- und Monatsveränderung und Verlauf über einen Monat. Quelle: Yahoo Finance (ohne Anmeldung, inoffiziell, verzögert; kann ausfallen). Abruf beim Anzeigen und alle 15 Minuten, nach den Netz-Einstellungen.

## 2.18.0

- Textauswahl auf Android wie dort üblich: Anfasser an der Markierung, Leiste mit Wörtern (Ausschneiden, Kopieren, Einfügen). Das Aussehen der App bleibt.
- Befinden erscheint auch als Meldefenster (Schalter „Fenster: Befinden“).
- Video läuft direkt über eine Android-Oberfläche (statt Flutter-Textur); das behebt das Ruckeln.
- Widget „Kurse“ neu gestaltet: Karten mit Verlaufsfläche, Tief und Hoch.

Hinweis: `video_player` ist nicht in `pubspec.lock` festgehalten; die Prüfung gibt die aufgelösten Fassungen aus.

## 2.18.1

- Knöpfe zum Umschalten der Videodarstellung und für Messwerte entfernt.
- Befinden-Fenster in Feder hängt nicht mehr am Vollbild-Merker.

## Feste Paketstände

Alle drei Abläufe holen die Pakete mit `scripts/pub_locked.sh` genau nach `feder.lock` (Version, Git-Stand, Prüfsumme) und brechen bei Abweichungen ab. Neue oder neuere Pakete kommen nur durch eine bewusst erneuerte `feder.lock`; die Änderung daran ist im Verlauf sichtbar. Nicht erfasst sind Gradle-Abhängigkeiten.

## Nachtrag halber Bildschirm

Der Wächter griff nicht, solange ein Eingabefeld den Fokus behielt. Jetzt fragt Feder Android, ob wirklich eine Tastatur zu sehen ist; wenn nicht, rechnet Feder den Rand unten nach wenigen Sekunden nicht mehr ein. Nicht bewiesen ist, dass dieser Rand die Ursache ist: Die Zeilen „ViewportGuard“ im Protokoll (Einstellungen → Protokoll) zeigen es beim nächsten Mal.

## 2.18.3

- Einstellungen → Startbildschirm → „Schwebende Fenster“: je Fenster ein Schalter für seinen Knopf (Dock und schwebend).
  Ein abgeschaltetes Fenster wird geschlossen, sein Platz im Dock steht für Apps zur Verfügung.
- Gesundheit: Karte „Dein Coach“ ganz oben mit Rückfrage und „Wochenplan neu“. Nach fünf vollen Tagen in Folge mit
  erreichtem Schrittziel (ohne Ziel: 10.000) empfiehlt Feder einen Ruhetag (Karte, Wochenansicht, Briefing, KI).
  Was in der Rückfrage geschrieben wird, gilt 60 Tage als Hinweis für die KI und ist einzeln löschbar.
- KI: je Anbieter drei Modelle (klein, mittel, groß), je Aufgabe eine Stufe (E-Mail/Briefing, Übersetzen, Suche/Browser
  und KI-Fenster klein; Dokumente/Tabellen mittel; Gesundheit groß), umschaltbar auch direkt in den KI-Fenstern.
  Ein Anweisungsfeld gilt für alle KI-Funktionen (nur auf dem Gerät gespeichert, geht mit jeder Anfrage mit).

## 2.18.2

- Halber Bildschirm: Rand unten ohne sichtbare Tastatur wird nicht mehr eingerechnet.
- Paketstände in `feder.lock` festgeschrieben.
- Browser als schwebendes Fenster (Dock, obere Reihe): eigener, leerer Stand; bleibt beim Verkleinern erhalten.
- Fenster „KI“ (Dock, obere Reihe): kurze Fragen an den gewählten Anbieter, Antwort markierbar und kopierbar, nichts wird gespeichert.

## 2.19.0

- Ruhetag: richtet sich nach den Vitalwerten aus Health Connect (Ruhepuls bzw. Puls im Schlaf, Herzfrequenzvariabilität, Schlaf, Atemfrequenz, Temperatur) gegen den eigenen Schnitt der vier Wochen davor. Ein deutliches oder zwei auffällige Zeichen; ein einzelnes nur nach drei aktiven Tagen. Ohne 14 Vergleichstage sagt die Karte, dass Werte fehlen.
- Tiefenlicht, Etappe 1: neues Höhlenflugspiel mit der Motte, Seilwinde, Licht, Energie, drei Laternen in der Karte Moosgrotte (`assets/tiefenlicht/level1.txt`), Controller mit stufenlosen Sticks, getrennte Rüttlermotoren, Touch. Werte in `tl_config.dart`. Noch ohne Gegner, Speichern, Bestenliste, Pokale, Ton, Musik und Tastenbelegung.

## 2.19.1

- Tiefenlicht: heller Höhlen-Shooter mit Rettungsauftrag (Bordkanone, Bomben, Geschütze, Wachkugeln, Flatterlinge, Verschüttete per Landung oder Winde, Bohranlage mit Schild, Flucht zur Basis), Pfeil zum nächsten Ziel, eigene Geräusche. Dunkle Karten sind für spätere Level vorgesehen. Rüttler über denselben Weg wie Pyrojet.

## 2.19.2

- Verbrauch: Zählernummer je Zähler erfassen, anzeigen (Übersicht, PDF) und berichtigen; neue Nummer beim Ablesen löst den Zählerwechsel mit Übergabeangaben aus. Behoben: Ein Wechsel ohne gespeicherte alte Nummer wurde nicht erkannt.

## 2.19.3

- Tiefenlicht vereinfacht: Start über Gelände mit Panzern und Minen, Eingang freibomben, große Höhlen mit breiten Gängen und Sperren zum Wegschießen. Fels ist tödlich, Aufsetzen nur auf Tankstationen, Retten durch langsames Überfliegen, Schuss in Flugrichtung, ohne Stick wird geschwebt. Winde, Glutkerne, Türme, Wasser und Zielstrahl entfallen. Rüttler länger und kräftiger.
- Dazu: Power-Ups (Streuschuss, Schutzschild, voller Tank, Extraleben), Geisterhubschrauber, drei Schwierigkeitsgrade. Pyrojet und Tiefenlicht: Controller-Tasten bleiben im Spiel und bedienen auch Start- und Pausenanzeige.

## 2.20.0

- Tiefenlicht: acht Level (Tropfsteine, Windkamine, Hebetore, Sporenpilze, zwei dunkle Level, Endgegner), Levelwahl, drei Speicherplätze plus automatischer Stand (laufen mit den gemerkten Partien im Abgleich), Bestenliste je Level, zehn Pokale, nach dem Sieg weitere Runden. Fortgesetzt wird am Levelanfang, nicht mitten im Level. Die Bestenliste bleibt je Gerät. Noch ohne Musik und Tastenbelegung.
- Power-Ups zufällig (nach Abschüssen und frei auftauchend), je leichter desto häufiger. Schwer: mehr und zähere Gegner, bis zu zwei Geisterhubschrauber, stärkerer Endgegner. Controller-Knöpfe bleiben in den Flugspielen auch dann im Spiel, wenn der Fokus woanders liegt.

## 2.21.0

- Flugspiele: Menüs, Einstellungen und Ton per Controller (hoch/runter, A, links/rechts, B). Beide Sticks gedrückt öffnen das Cheatmenü (Godmode, alle Waffen, Sprung zu Level bzw. Abschnitt). Ein Flug mit Cheats zählt nicht in Bestenliste und Pokalen; Tiefenlicht speichert dann nicht.
- Tiefenlicht: Die Kanone schießt in Neigungsrichtung. Kanone und Bomben haben begrenzte Munition; aufgefüllt wird an der Basis, an Depots und durch Kapseln. Ohne Bomben rückt nach acht Sekunden eine nach. Feuer reagiert auch, wenn das Gerät A als Bestätigen-Taste meldet.
- Pyrojet: Power-Ups sind bei jedem Flug neu verteilt.
- Favoriten: Auf dem Telefon steht „Alle Apps“ vorn.
- Dock unten: Ist die erste Seite voll, zeigt Wischen nach links eine zweite Reihe für weitere Apps (auf allen Geräten, zwei Punkte zeigen die Seite).
- Wetter-Widget (eine Zeile): keine Lücke mehr neben „heute“, je nach Breite drei bis sieben Vorhersagetage.
- Tiefenlicht: eigene Musik. Dateien mit „Titel 1“ bis „Titel 11“ im Namen auswählen (1 Startmenü, 2–9 Level, 10 Endgegner, 11 Sieg); Überblendung 0–5 s, Stille am Rand wird übersprungen. Die Titel liegen verschlüsselt in `_Musik` und werden abgeglichen. Keine Musik in App oder Quelltext.

## 2.22.0

- Tiefenlicht: Schießen und Bomben zusätzlich auf direktem Weg vom Controller (ohne Umweg über die Tastaturbehandlung). In den Einstellungen steht der zuletzt gedrückte Knopf.
- Endgegner am Ende jedes Abschnitts (Pyrojet) und jedes Levels (Tiefenlicht: Wächter an jeder Anlage). Pyrojet: Engstelle in der letzten Stadt beseitigt, Siegesfeuerwerk.
- Beide Spiele haben dasselbe Menü; Pyrojet zusätzlich mit Abschnittwahl.
- Mediathek: Senderauswahl auf dem Stand zum Jahreswechsel. „Spielfilm“ verlangt neben der Länge einen Hinweis auf einen Film.
- Tagebuch: Der Monat erscheint sofort; Orte, Videos und Fotos werden nachgeladen. Ein Tag mit Eintrag wirkt nicht mehr leer.
- Dock unten: oben Feders eigene Knöpfe (bei Platzmangel zur Seite wischbar), unten nur die eigenen Apps mit zweiter Seite.
- Bauserver: Flutter-Pakete und Gradle werden zwischengespeichert (je Zweig; der erste Lauf füllt den Speicher).

## 2.23.0

- Dock unten: Nadel, „Nicht stören“ und Figuren stehen klein und fest unten links. Feders Knöpfe in der oberen Reihe sind etwas kleiner und passen auch auf kleinen Tablets in eine Reihe.
- Mediathek und Live: Wertungen von TMDB bei Spielfilmen und Serien. Gezeigt wird nur ein Treffer mit gleichem Titel und mindestens zehn Stimmen; gesucht wird mit dem TMDB-Schlüssel aus „Kino“. Nachrichten, Dokus und Shows bleiben ohne Wertung.

## 2.24.0

- Mediathek, Knopf „Empfehlungen“: Filme und Serien, sortiert nach den Genres der eigenen Sammlung (Favoriten, eigene Sterne, Gesehenes) und der TMDB-Wertung. Berechnet auf dem Gerät; Titel aus der Sammlung und Gesehenes fehlen.
- KI nur auf Knopfdruck und nach Rückfrage: Sie bekommt Lieblingsgenres, bis zu zehn Lieblingstitel und die Vorschläge.

## 2.25.0

- Tagebuch: Import eines Diarium-Exports (ZIP mit JSON und Medien) über „Import“ im Tagebuch. Text mit Formatierung, Fotos unverändert in der Fotoleiste, Videos, Tonaufnahmen, Ort und Temperaturen. Vorhandene Einträge werden nie überschrieben; der Import lässt sich anhalten und fortsetzen, auch auf ein Jahr begrenzen. PDF-Anhänge, Schlagwörter und Tracker werden nicht übernommen.
- Tagebuch-Karte: nahe Einträge werden als Kreis mit Anzahl gebündelt; Antippen zoomt oder zeigt die Liste der Einträge.
- Fotoleiste dekodiert Bilder nur in Anzeigegröße.
- Nextcloud-Abgleich mit sehr vielen Dateien: Serverliste wird indiziert und darf länger dauern, neue Dateien werden nicht mehr einzeln abgefragt.
- Pokale: Im Regal und unter „Alle Erfolge“ steht bei jedem Pokal, wie oft er erreicht wurde; die Glückwunsch-Meldung nennt die Zahl ebenfalls.

## 2.25.1

- Nextcloud-Abgleich: Dateien mit altem Datum (vor Dezember 2023) werden nach dem Hochladen nicht mehr wieder heruntergeladen.
- Kino: TMDB-Schlüssel und Trakt-Zugang liegen im sicheren Speicher des Geräts statt in der Bibliotheksdatei; vorhandene Werte werden beim ersten Start übernommen.
- Bauserver: Schreibrecht nur noch für den Schritt mit den Startseiten-Bildern, fremde Schritte auf feste Stände gesetzt, ungenutzte Dateien entfernt.
- Einstellungen: nach Themen in Menüs sortiert; Suchfeld, Abgleich-Stand, lokale Verschlüsselung, „Nicht stören“ und der Neustart stehen immer oben.

## 2.25.2

- Nextcloud-Abgleich: Dateien wurden bei jedem Abgleich erneut hochgeladen, wenn ihre Zeit auf dem Gerät mehr als eine halbe Sekunde über der sekundengenauen Serverzeit lag. Unterschiede unter einer Sekunde gelten jetzt als gleich.
- Protokoll: Nach jeder Prüfung steht dort, wie viele Dateien fehlen und wie viele lokal neuer sind (ohne Namen).

## 2.25.3

- Speicher: Tagebuch und Dateiübersicht laden sich bei vielen ankommenden Dateien höchstens alle zwei Sekunden neu statt bei jeder einzelnen.
- Speicher: Der Serverabgleich prüft die Dateien in kleinen Päckchen statt alle gleichzeitig.
- Speicher: Die Dateiliste des Servers wird schon beim Empfang häppchenweise ausgewertet; eine unvollständige Liste zählt nicht.

## 2.26.0

- Abgleich: Fortschritt in den Sync-Details und als Ring an der Wolke; fehlgeschlagene Übertragungen werden gezählt.
- Abgleich: Eine gescheiterte Serverabfrage gilt nie mehr als „Datei fehlt“; die Prüfung wird dann verschoben.
- Startseite: Online-Widgets (Nachrichten, Kino, Mail, Wetter, Kurse) melden fehlendes Internet.
- Tablets: Im App-Menü „Im Fenster öffnen“ (hängt davon ab, ob Android den Fenstermodus zulässt).
- Tagebuch: Umschalter Handschrift/Tippen; beim Tippen Hinweis, wenn die Seite gleich voll ist.
- Sammelfenster für neue Nachrichten neu gestaltet: Karten mit Farbe je Art, Knöpfe mit Symbolen.
- Tagebuch-Karte: eigener Heimatort (nur auf dem Gerät), gestrichelte Bögen zu den Orten mit der Luftlinie.

## 2.26.1

- Meldefenster über anderen Apps und auf dem Sperrbildschirm: gestaltet wie das Sammelfenster in Feder, in der gewählten Farbmischung (hell und dunkel).
- Dock: Lang drücken auf eine App öffnet das App-Menü, auf Tablets mit „Im Fenster öffnen“; dort auch „Aus dem Dock nehmen“.
- Ortssuche (Tagebuch-Karte und Wetter): findet Orte auch mit Region, Postleitzahl oder „Gemeinde“ im Suchtext und zeigt den Landkreis.

## 2.27.0

- Spiele: Offiziersskat gegen den Computer (drei Stufen) oder zu zweit an einem Gerät, mit Sprachausgabe, gemerkten Partien, Bestenliste und Pokalen. Wertung wie beim Skat.
- Tagebuch: „Früher heute“ zeigt den heutigen Tag aus früheren Jahren.
- Tagebuch: einmal am Tag (19 Uhr, änderbar) eine Meldung mit einem zufälligen früheren Tag; Antippen öffnet ihn.
