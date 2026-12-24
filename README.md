# Desktop release matrix

English · [简体中文](README.zh-CN.md) · [Deutsch](README.de.md)

I use Paper, a small macOS text editor, to check what happens to an old note when I cancel Save As or save an upgrade. I run both checks against the app unpacked from its release ZIP. The examples use synthetic notes.

## Run Paper

I use macOS with the Command Line Tools installed. The build uses clang, Cocoa and the system ZIP tools. I run these commands in one shell from the repository root. The build and the saved document go into a new temporary directory.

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

Both reads print the same two lines. In the original note I find the text under `text`. In `saved.json` I find it under `document.text`. I use `--cancel-save` to exercise the editor's cancellation path from the terminal.

## Run the checks

I ran the checks with the system Python 3.9.6 and its standard library. I can set `PYTHON` to an interpreter path. From the repository root I run

```sh
./tests/run.sh
```

The checks unpack the ZIP into an empty directory and run the executable in a fresh process. One note has a list where Paper expects text. I check that trying to save it over an existing file returns exit code 1 and preserves the file's bytes. The suite also returns a failure if the required macOS tools are missing. [Worked example](upgrade-case.md)

## What I verified

I ran the packaged executable from a terminal on macOS 26.2 on Apple silicon. The platform matrix records the package, startup, document and theme checks individually. Empty cells mean untested. [Platform matrix](platform-matrix.csv)

The ZIP is for local use. I did not test a download through Gatekeeper, signing for distribution, notarization, a Finder launch, the native save dialog or the appearance of the window. I did not run Windows, Linux or an Intel Mac.
