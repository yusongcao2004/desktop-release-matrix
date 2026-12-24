# Desktop release matrix

[English](README.md) · [简体中文](README.zh-CN.md) · Deutsch

Mit Paper, einem kleinen Texteditor für macOS, prüfe ich, was mit einer alten Notiz passiert, wenn ich Sichern unter abbreche oder ein Upgrade speichere. Beide Prüfungen führe ich mit der App aus, die aus ihrem Release-ZIP entpackt wurde. Die Beispiele verwenden synthetische Notizen.

## Paper starten

Ich verwende macOS mit installierten Command Line Tools. Der Build nutzt clang, Cocoa und die ZIP-Werkzeuge des Systems. Diese Befehle führe ich in einer einzigen Shell im Wurzelverzeichnis des Repositorys aus. Build und gespeichertes Dokument landen in einem neuen temporären Verzeichnis.

```sh
work=$(mktemp -d)
./demo/build.sh "$work/build"
/usr/bin/ditto -x -k "$work/build/Paper.zip" "$work/unpacked"
paper="$work/unpacked/Paper.app/Contents/MacOS/Paper"
"$paper" --check-startup
"$paper" --show fixtures/v1-note.json
"$paper" --cancel-save fixtures/v1-note.json
"$paper" --save fixtures/v1-note.json "$work/saved.json"
"$paper" --show "$work/saved.json"
```

Beide Lesevorgänge geben dieselben zwei Zeilen aus. In der ursprünglichen Notiz finde ich den Text unter `text`. In `saved.json` finde ich ihn unter `document.text`. Mit `--cancel-save` teste ich den Abbruchpfad des Editors vom Terminal aus.

## Die Prüfungen ausführen

Ich habe die Prüfungen mit dem System-Python 3.9.6 und dessen Standardbibliothek ausgeführt. Ich kann `PYTHON` auf den Pfad eines Interpreters setzen. Im Wurzelverzeichnis des Repositorys führe ich aus

```sh
./tests/run.sh
```

Die Prüfungen entpacken das ZIP in ein leeres Verzeichnis und starten die ausführbare Datei in einem frischen Prozess. Eine Notiz enthält eine Liste, wo Paper Text erwartet. Ich prüfe, dass der Versuch, sie über eine vorhandene Datei zu speichern, Exit-Code 1 zurückgibt und die Bytes der Datei erhält. Die Suite schlägt auch fehl, wenn die benötigten macOS-Werkzeuge fehlen. [Durchgerechnetes Beispiel](upgrade-case.md)

## Was ich überprüft habe

Ich habe die gepackte ausführbare Datei auf macOS 26.2 auf Apple silicon aus einem Terminal gestartet. Die Plattformmatrix hält die Prüfungen für Paket, Start, Dokument und Theme einzeln fest. Leere Zellen bedeuten ungetestet. [Plattformmatrix](platform-matrix.csv)

Das ZIP ist für den lokalen Gebrauch gedacht. Nicht getestet habe ich einen Download über Gatekeeper, die Signierung für die Verteilung, die Notarisierung, einen Start aus dem Finder, den nativen Sichern-Dialog und das Aussehen des Fensters. Windows, Linux und einen Intel-Mac habe ich nicht ausprobiert.
