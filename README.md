<p align="center">
  <img src="docs/icon.png" width="176" alt="StatsView Logo">
</p>

<h1 align="center">StatsView</h1>

<p align="center">
  <strong>Leichtgewichtige macOS-Menüleisten-App für CPU, GPU, RAM, Temperatur, Lüfter, Strom und Akku.</strong>
</p>

<p align="center">
  <a href="https://github.com/Chrisfux/statsview/releases/latest">
    <img src="docs/download-button.svg" alt="Download StatsView for macOS" height="64">
  </a>
</p>

<p align="center">
  <a href="https://github.com/Chrisfux/statsview/releases/latest">
    <img alt="Latest release" src="https://img.shields.io/github/v/release/Chrisfux/statsview?style=flat-square&amp;label=Release&amp;labelColor=6D5DF6&amp;color=0F8FB0">
  </a>
  <img alt="macOS 14 or later" src="https://img.shields.io/badge/macOS-14%2B-0F8FB0?style=flat-square&amp;logo=apple&amp;logoColor=white&amp;labelColor=6D5DF6">
  <img alt="Universal Binary" src="https://img.shields.io/badge/Universal-Apple%20Silicon%20%7C%20Intel-0F8FB0?style=flat-square&amp;labelColor=6D5DF6">
  <img alt="No network connections" src="https://img.shields.io/badge/Netzwerk-keine%20Verbindungen-0F8FB0?style=flat-square&amp;labelColor=6D5DF6">
</p>

<p align="center">
  <a href="https://statsview.christianfuchs.dev/"><strong>Website</strong></a> ·
  <a href="#installation"><strong>Installation</strong></a> ·
  <a href="#funktionen"><strong>Funktionen</strong></a> ·
  <a href="#selbst-bauen"><strong>Selbst bauen</strong></a> ·
  <a href="https://github.com/Chrisfux/statsview/releases"><strong>Alle Releases</strong></a>
</p>

<p align="center">
  <a href="https://statsview.christianfuchs.dev/">
    <img src="docs/assets/screenshots/hero-scene.jpg" width="320" alt="StatsView in der macOS-Menüleiste mit geöffnetem Dashboard">
  </a>
</p>

## English

StatsView is a lightweight macOS menu bar app showing CPU, GPU, RAM, fan speed, temperature, power and battery statistics. It is a universal binary for Apple Silicon and Intel, requires macOS 14 or later, makes no network connections and collects no data.

Download the latest `StatsView-<version>.dmg` from [Releases](https://github.com/Chrisfux/statsview/releases/latest), open it, drag **StatsView.app** into **Applications**, and launch it. The app is not notarized yet, so on first launch use **Right-click → Open → Open** or allow it under **System Settings → Privacy & Security → Open Anyway**.

## Funktionen

### Überwachung

- **CPU & GPU:** Auslastung, aktive GPU und Leistungsaufnahme
- **Arbeitsspeicher:** Auslastung und Speicherdruck
- **Temperaturen:** CPU, GPU, System und weitere Sensoren über SMC
- **Lüfter & Strom:** Lüftergeschwindigkeit und Systemleistung
- **Akku:** Ø-Zeit pro Prozentpunkt, letzte Messung, Restlaufzeit, Verbrauchsrate, Tagesverbrauch und aktive Laufzeit seit dem Abstecken – auch über Neustarts hinweg

### Menüleiste & Bedienung

- **Frei konfigurierbar:** CPU, GPU, RAM, Lüftergeschwindigkeit, Temperatur und Strom als Top-Bar-Elemente
- **Eigene Reihenfolge:** Gruppen und Elemente lassen sich anordnen; Gruppen bleiben zusammen
- **Farbliche Hervorhebung (optional):** CPU/GPU ab 70 % orange, ab 90 % rot; RAM nach Speicherdruck
- **Detailansicht:** Das Dropdown zeigt immer die vollständige Detailansicht
- **Aktualisierung:** Einstellbares Intervall (Standard: 3 s)
- **Autostart:** Start beim Anmelden möglich
- **Deinstallation:** Über das Zahnrad-Menü komplett entfernen

### Technik & Datenschutz

- **Universal-Binary:** Läuft nativ auf Apple Silicon und Intel
- **Sprache:** Automatisch Deutsch oder Englisch – je nach Systemsprache
- **Lokal & privat:** Keine Netzwerkverbindungen, keine Datensammlung

## Installation

1. **[Neueste Version herunterladen](https://github.com/Chrisfux/statsview/releases/latest)** (`StatsView-1.1.0.dmg`, ca. 2,3 MB).
2. DMG öffnen und **StatsView.app** in den Ordner **Programme** ziehen.
3. StatsView per Doppelklick starten.

> [!WARNING]
> Die App ist noch nicht notarisiert. Beim ersten Start blockiert macOS sie deshalb. Einmalig bestätigen:
>
> - Rechtsklick auf die App → **Öffnen** → **Öffnen**, oder
> - nach dem ersten Doppelklick: **Systemeinstellungen → Datenschutz & Sicherheit → „Dennoch öffnen“**.

Danach startet StatsView bei jedem Doppelklick normal. Die App erscheint nur in der Menüleiste, nicht im Dock.

Das DMG ist sowohl als Release-Asset als auch direkt im Repository enthalten.

### Optional: Notarisierung

Wenn die App später ohne die einmalige Bestätigung starten soll, ist eine
**Developer ID Application**-Signatur plus Apple-Notarisierung nötig. Die Skripte dafür
sind vorbereitet (siehe unten).


## Projektstruktur

- `StatsView-1.1.0.dmg` – installierbares DMG (im Repository)
- `StatsView.app`, `StatsView.zip` – lokale Build-Artefakte
- `Project/` – Quellcode, `Info.plist`, `Package.swift`, Icon und Build-Skripte
- `docs/` – Website (GitHub Pages), Screenshots, Logo und Download-Button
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

- `StatsView-1.1.0.dmg`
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
