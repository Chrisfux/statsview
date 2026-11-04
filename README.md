# StatsView

Leichtgewichtige macOS-Menüleisten-App für CPU-, GPU-, Temperatur- und Leistungswerte.

## Funktionen

- Drei Ansichten: Minimal, Standard und Detailliert
- CPU- und GPU-Auslastung, Arbeitsspeicher
- Temperaturen über SMC (CPU, GPU, System und weitere Sensoren)
- Leistung: System gesamt, CPU, GPU und interner Bildschirm
- Einstellbares Aktualisierungsintervall (Standard: 3 s)
- Autostart beim Anmelden
- Komplettes Deinstallieren über das Zahnrad-Menü
- Universal-Binary für Intel und Apple Silicon
- Keine Netzwerkverbindungen, keine Datensammlung

## Installation für Kolleg:innen

1. `StatsView.zip` aus dem GitLab-Release herunterladen und entpacken.
2. **StatsView.app** in den Ordner **Programme** ziehen.
3. StatsView per Doppelklick starten.

Beim ersten Start blockiert macOS die App, weil sie nicht notarisiert ist. Einmalig bestätigen:

- Rechtsklick auf die App → **Öffnen** → **Öffnen**, oder
- nach dem ersten Doppelklick: **Systemeinstellungen → Datenschutz & Sicherheit →
  „Dennoch öffnen“**.

Danach startet StatsView bei jedem Doppelklick normal. Die App erscheint nur in der
Menüleiste, nicht im Dock.

Alternativ gibt es das DMG mit einer Programme-Verknüpfung. ZIP ist für die einmalige
Bestätigung meist der unkompliziertere Weg, weil macOS das DMG selbst ebenfalls prüfen kann.

### Optional: Notarisierung

Wenn die App später ohne die einmalige Bestätigung starten soll, ist eine
**Developer ID Application**-Signatur plus Apple-Notarisierung nötig. Die Skripte dafür
sind vorbereitet (siehe unten).


## Projektstruktur

- `StatsView.app`, `StatsView.zip`, `StatsView-1.0.0.dmg` – fertige Builds im Projektordner
- `Project/` – Quellcode, `Info.plist`, `Package.swift`, Icon und Build-Skripte
- `README.md`, `.gitignore` – Repository-Metadaten

## Voraussetzungen

- macOS 14 oder neuer
- Apple Silicon oder Intel

## Selbst bauen

Benötigt die Xcode Command Line Tools:

```bash
./Project/Scripts/build.sh
open StatsView.app
```

Die App wird als universelles Binary gebaut und liegt anschließend im Projektordner als `StatsView.app`.
Ein Release-Paket (DMG + ZIP) entsteht mit:

```bash
./Project/Scripts/package.sh
```

Ergebnis:

- `StatsView-1.0.0.dmg`
- `StatsView.zip`

## Optional: Signieren und notarisieren

Voraussetzungen:

- Apple-Developer-Programm-Mitgliedschaft
- **Developer ID Application**-Zertifikat im Schlüsselbund
- Xcode (für `notarytool`)

Notary-Zugangsdaten einmalig im Schlüsselbund speichern:

```bash
xcrun notarytool store-credentials StatsViewNotary \
  --apple-id "DEINE@APPLE-ID" \
  --team-id "DEINE_TEAM_ID" \
  --password "APP-SPEZIFISCHES-PASSWORT"
```

Release signiert und notarisiert bauen:

```bash
SIGN_IDENTITY="Developer ID Application: Dein Name (TEAMID)" \
NOTARY_PROFILE="StatsViewNotary" \
./Project/Scripts/package.sh
```

Das Skript signiert die App mit Hardened Runtime, erzeugt das DMG, notarisiert es und
stapelt das Ticket. Danach funktioniert der Doppelklick auf anderen Macs ohne Rückfrage.

## GitLab-Release

1. Version in `Project/Info.plist` (`CFBundleShortVersionString`) anpassen.
2. `./Project/Scripts/package.sh` ausführen.
3. In GitLab einen Tag (z. B. `v1.0.0`) und ein Release anlegen.
4. `StatsView.zip` (empfohlen) und optional `StatsView-1.0.0.dmg` als Release-Assets hochladen.

Ein macOS-Runner ist nur nötig, wenn der Build automatisiert in GitLab CI laufen soll.
Für die Notarisierung müssen Zertifikat und Notary-Zugangsdaten als geschützte CI-Variablen
hinterlegt werden.

## Hinweise

- Der echte CPU-Takt ist ohne Root-Rechte nicht verfügbar. Angezeigt wird der Basis-Takt;
  auf Apple Silicon gibt es keinen öffentlichen Taktwert.
- Die Bildschirmleistung ist auf Intel-Macs nicht direkt messbar und wird aus der Helligkeit
  geschätzt (im Detail-Modus als „ca.“ markiert).
- Es wird die aktive GPU angezeigt.
- Deinstallation: Zahnrad → **App deinstallieren…**. Einstellungen, Caches, Autostart und
  Login-Eintrag werden entfernt; die App wandert in den Papierkorb.
