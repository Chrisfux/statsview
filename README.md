# StatsView

[![Latest release](https://img.shields.io/github/v/release/Chrisfux/statsview)](https://github.com/Chrisfux/statsview/releases/latest)

Leichtgewichtige macOS-Menüleisten-App für CPU-, GPU-, Temperatur- und Leistungswerte.

**Download:** [Neueste Version herunterladen](https://github.com/Chrisfux/statsview/releases/latest) (DMG, ca. 2,3 MB)

## English

StatsView is a lightweight macOS menu bar app showing CPU, GPU, RAM, fan speed, temperature, power and battery statistics. It is a universal binary for Apple Silicon and Intel, requires macOS 14 or later, makes no network connections and collects no data.

Download the latest `StatsView-<version>.dmg` from [Releases](https://github.com/Chrisfux/statsview/releases/latest), open it, drag **StatsView.app** into **Applications**, and launch it. The app is not notarized yet, so on first launch use **Right-click → Open → Open** or allow it under **System Settings → Privacy & Security → Open Anyway**.

## Funktionen

- Frei wählbare Top-Bar-Elemente: CPU, GPU, RAM, Lüftergeschwindigkeit, Temperatur und Strom
- Reihenfolge von Gruppen und Elementen anpassbar; Gruppen bleiben zusammen
- Optional farbliche Hervorhebung: CPU/GPU ab 70 % orange, ab 90 % rot; RAM nach Speicherdruck
- Das Dropdown zeigt immer die vollständige Detailansicht
- CPU- und GPU-Auslastung, Arbeitsspeicher
- Temperaturen über SMC (CPU, GPU, System und weitere Sensoren)
- Systemleistung in der Menüleiste
- Eigener Akku-Bereich: Ø-Zeit pro Prozentpunkt, letzte Messung, Restlaufzeit, Verbrauchsrate, Tagesverbrauch und aktive Laufzeit seit dem Abstecken (über Neustarts hinweg)
- Einstellbares Aktualisierungsintervall (Standard: 3 s)
- Autostart beim Anmelden
- Komplettes Deinstallieren über das Zahnrad-Menü
- Universal-Binary für Intel und Apple Silicon
- Keine Netzwerkverbindungen, keine Datensammlung

## Installation

1. `StatsView-1.0.0.dmg` von [GitHub Releases](https://github.com/Chrisfux/statsview/releases/latest) herunterladen (oder im Projektordner öffnen).
2. Das DMG öffnen.
3. **StatsView.app** in den Ordner **Programme** ziehen.
4. StatsView per Doppelklick starten.

Beim ersten Start blockiert macOS die App, weil sie nicht notarisiert ist. Einmalig bestätigen:

- Rechtsklick auf die App → **Öffnen** → **Öffnen**, oder
- nach dem ersten Doppelklick: **Systemeinstellungen → Datenschutz & Sicherheit →
  „Dennoch öffnen“**.

Danach startet StatsView bei jedem Doppelklick normal. Die App erscheint nur in der
Menüleiste, nicht im Dock.

Das DMG ist sowohl als Release-Asset als auch direkt im Repository enthalten.

### Optional: Notarisierung

Wenn die App später ohne die einmalige Bestätigung starten soll, ist eine
**Developer ID Application**-Signatur plus Apple-Notarisierung nötig. Die Skripte dafür
sind vorbereitet (siehe unten).


## Projektstruktur

- `StatsView-1.0.0.dmg` – installierbares DMG (im Repository)
- `StatsView.app`, `StatsView.zip` – lokale Build-Artefakte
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

## DMG aktualisieren

1. Optional die Version in `Project/Info.plist` (`CFBundleShortVersionString`) anpassen.
2. `./Project/Scripts/package.sh` ausführen.
3. Das neue `StatsView-<version>.dmg` committen und pushen.
4. Einen neuen GitHub-Release mit DMG und ZIP anlegen:

```bash
gh release create v<version> StatsView-<version>.dmg StatsView.zip \
  --title "StatsView <version>" --notes "Änderungen dieser Version"
```

Das DMG wird direkt im Repository und als Release-Asset bereitgestellt.

## Hinweise

- Der echte CPU-Takt ist ohne Root-Rechte nicht verfügbar. Angezeigt wird der Basis-Takt;
  auf Apple Silicon gibt es keinen öffentlichen Taktwert.
- Der erste Prozentpunkt nach dem Abziehen des Netzteils wird nicht für die
  Akku-Durchschnittsmessung verwendet, da er eine beliebig lange Ladezeit enthalten kann.
- Im Schlafmodus pausiert StatsView komplett. Für „Ø pro 1 %“ und „Zuletzt“ zählt die
  Schlafzeit nicht. Bleibt der Akkustand im Schlaf gleich, läuft die bereits gemessene
  Haltezeit weiter; fällt er im Schlaf, wird dieser Abschnitt übersprungen und erst ab
  dem nächsten Prozentpunkt wieder gemessen.
- „Seit Abstecken (aktiv)“ zählt nur die Zeit, in der das System aktiv war, ohne
  Schlafphasen und ohne die Zeit, in der der Mac ausgeschaltet war. Zusammen mit dem
  Absteck-Zeitpunkt und den verbrauchten Prozentpunkten wird der Stand gespeichert und
  nach einem Neustart fortgeführt. Die Anzeige erscheint erst, wenn StatsView das
  Abstecken beobachtet hat oder eine gespeicherte Sitzung vorliegt; startet die App
  bereits auf Akku ohne gespeicherte Sitzung, bleibt der Wert ausgeblendet.
- „Heute verbraucht“ summiert nur Prozentpunkte, die im Akkubetrieb verloren gehen;
  Ladevorgänge werden nicht gegengerechnet. Um Mitternacht beginnt die Zählung neu,
  der Stand wird über Neustarts hinweg gespeichert.
- Restlaufzeit und Verbrauchsrate sind Hochrechnungen aus dem bisherigen Durchschnitt
  und beziehen sich auf aktive Nutzungszeit ohne Schlafphasen.
- Es wird die aktive GPU angezeigt.
- Deinstallation: Zahnrad → **App deinstallieren…**. Einstellungen, Caches, Autostart und
  Login-Eintrag werden entfernt; die App wandert in den Papierkorb.
