#!/usr/bin/env bash
# Feder: Pakete genau wie in feder.lock holen. Weicht etwas ab (Version, Git-Stand, Prüfsumme), bricht der Lauf ab.
# Aktualisiert wird nur bewusst: neu auflösen und das Ergebnis als neue feder.lock ablegen.
set -euo pipefail
cp feder.lock pubspec.lock
flutter pub get --enforce-lockfile
