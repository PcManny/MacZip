# MacZip

<img src="Resources/Icon-Variante-A.png" width="128" align="right" alt="MacZip-Symbol">

Ein kostenloser Archiv-Manager für den Mac: Archive öffnen und durchsehen, ohne sie auszupacken,
einzelne Dateien herausholen, Archive bearbeiten und neue erstellen – anstelle einer Bezahl-App.
Selbst gebaut, für Familie und Freunde gedacht, für alle freigegeben.

*English summary below.*

## Was MacZip kann

- **Öffnen:** ZIP, 7z, RAR (auch mit Passwort), TAR, GZ, BZ2, XZ, ISO, DMG, PKG/XAR, CAB, CPIO, LHA, ARJ, DEB, RPM, WIM, geteilte Archive (`.001`, `.002` …)
- **Durchsehen:** aufklappbare Liste mit Größe, Datum und Art, Suche, Info-Bereich mit Vorschaubild, Quick Look mit der **Leertaste**, Doppelklick öffnet eine Datei
- **Entpacken:** alles oder nur die Auswahl, mit Voreinstellungen (hierher, Schreibtisch, Downloads, „Entpacken nach …“, danach Archiv in den Papierkorb). Es wird nie etwas überschrieben. Dateien lassen sich auch direkt in den Finder ziehen.
- **Bearbeiten** (ZIP, 7z, TAR): Dateien hinzufügen (auch per Hineinziehen), löschen, umbenennen, neue Ordner. Eine geöffnete und geänderte Datei wird auf Wunsch ins Archiv übernommen.
- **Erstellen:** ZIP (mit Passwort: AES-256 oder ZipCrypto), 7z (mit Passwort, Dateinamen werden verborgen), TAR, TAR.GZ, TAR.BZ2, TAR.XZ – 4 Kompressionsstufen, Aufteilen in Teile (z. B. für E-Mail), Mac-Hilfsdateien (`.DS_Store`, `__MACOSX`) werden weggelassen
- **Testen** (ist das Archiv beschädigt?) und **Sichern unter** (in ein anderes Format umwandeln)
- **Finder:** Rechtsklick → Dienste → „Mit MacZip komprimieren“, „… entpacken“, „… öffnen“

## Installieren

Voraussetzung: **macOS 15 (Sequoia) oder neuer**, Apple-Chip oder Intel.

1. Unter **Releases** (rechts auf dieser Seite) **`MacZip.dmg`** laden und doppelklicken.
2. Im Fenster, das sich öffnet, `MacZip` auf den Ordner **Programme** ziehen.
3. MacZip aus dem Ordner Programme starten und beim Hinweis auf **„Öffnen“** klicken.

Alternativ gibt es `MacZip.zip` (praktisch zum Weiterschicken): doppelklicken, `MacZip.app` in **Programme** ziehen.
Die beiliegende **„Bitte zuerst lesen.html“** erklärt alles Schritt für Schritt.

Die App ist mit einer Apple-Developer-ID signiert und bei Apple beglaubigt (notarisiert).

## Selbst bauen

Braucht Xcode.

```bash
./build.sh --install     # bauen, nach /Applications kopieren und starten
./build.sh --public      # Weitergabe: build/MacZip.zip und build/MacZip.dmg (signiert + beglaubigt, wenn Developer ID vorhanden)
```

Selbsttest ohne Fenster (legt nur Dateien in einem temporären Ordner an):

```bash
/Applications/MacZip.app/Contents/MacOS/MacZip --selftest
```

## Technik

MacZip nutzt die in macOS eingebaute **libarchive** und das offizielle **7-Zip** von Igor Pavlov
(Version 26.00, www.7-zip.org) für 7z und RAR. Es sendet keine Daten ins Internet.

## Fragen, Fehler, Ideen

Gern unter **Issues** melden. Das ist ein Freizeitprojekt – Antworten können dauern, Verbesserungen sind willkommen.

## Lizenz

MacZips eigener Code: MIT – frei nutzbar und veränderbar, ohne Gewähr. Siehe [LICENSE](LICENSE).
Das mitgelieferte 7-Zip steht unter der GNU LGPL (mit unRAR-Einschränkung), siehe [Resources/7-Zip-Lizenz.txt](Resources/7-Zip-Lizenz.txt).
Entstanden mit Hilfe von Claude (KI-Assistent von Anthropic).

---

## English summary

MacZip is a free, open-source archive manager for macOS 15+. Browse ZIP, 7z, RAR (including encrypted), TAR, GZ, XZ,
ISO, DMG and many more without extracting, preview files with Quick Look, extract all or a selection with presets,
edit ZIP/7z/TAR archives (add, delete, rename, new folder) and create ZIP or 7z archives with passwords, split volumes
and four compression levels. Finder services for compressing and extracting are included. It uses macOS's built-in
libarchive plus the official 7-Zip (LGPL). The interface is in German.
Download `MacZip.dmg` (or `MacZip.zip`) from **Releases** and drag the app to Applications.
The app is signed with a Developer ID and notarized.
