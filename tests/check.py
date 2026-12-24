import json
import os
from pathlib import Path
import plistlib
import re
import shutil
import subprocess
import sys
import zipfile


ROOT = Path(__file__).resolve().parents[1]
WORK = Path(sys.argv[1]).resolve()
CONTENTS = WORK / "unpacked release" / "Paper.app" / "Contents"
APP = CONTENTS / "MacOS" / "Paper"
OLD = ROOT / "fixtures" / "v1-note.json"
BROKEN = ROOT / "fixtures" / "v1-bad-text.json"


def read_json(path):
    return json.loads(path.read_text(encoding="utf-8"))


def command(*args, error=None, cwd=WORK, env=None):
    result = subprocess.run(args, cwd=cwd, env=env, capture_output=True, timeout=90)
    diagnostic = result.stderr.decode("utf-8", errors="replace").strip()
    expected = 0 if error is None else 1
    if result.returncode != expected:
        raise AssertionError(
            f"{Path(args[0]).name} exited {result.returncode}, expected {expected}: {diagnostic}"
        )
    if error is not None:
        assert error in diagnostic, diagnostic
        print(f"Expected failure (exit {result.returncode}): {diagnostic}")
    return result.stdout.decode("utf-8")


def build_boundaries():
    builder = ROOT / "demo" / "build.sh"
    cwd = WORK / "working directory\n"
    cwd.mkdir()
    release = cwd / "-release\n"
    other = WORK / "unrelated directory"
    other.mkdir()
    tools = WORK / "build tools"
    tools.mkdir()
    # Create a conflicting app between publication of the ZIP and of the app.
    move = tools / "mv"
    move.write_text("""#!/bin/sh
set -eu
if [ -f "$RELEASE/Paper.zip" ] && [ ! -L "$RELEASE/Paper.app" ]; then
    ln -s "$OTHER" "$RELEASE/Paper.app"
    if [ "$REPLACE_ZIP" = yes ]; then
        printf keep > "$RELEASE/replacement"
        /bin/mv "$RELEASE/replacement" "$RELEASE/Paper.zip"
    fi
fi
exec /bin/mv "$@"
""")
    move.chmod(0o755)
    env = dict(os.environ, RELEASE=str(release), OTHER=str(other), PATH=f"{tools}:{os.environ['PATH']}")
    for replacement in ("no", "yes"):
        env["REPLACE_ZIP"] = replacement
        result = subprocess.run([builder, release.name], cwd=cwd, env=env, capture_output=True, timeout=90)
        assert result.returncode == 1, (result.returncode, result.stderr)
        assert (release / "Paper.app").readlink() == other and not list(other.iterdir())
        (release / "Paper.app").unlink()
        if replacement == "yes":
            assert (release / "Paper.zip").read_bytes() == b"keep"
            (release / "Paper.zip").unlink()
        assert not list(release.iterdir())

    command(builder, release.name, cwd=cwd)
    assert {p.name for p in release.iterdir()} == {"Paper.app", "Paper.zip"}
    assert not (WORK / "working directory").exists()


def source_assets():
    theme = read_json(ROOT / "theme-assets" / "theme.json")
    assert theme["name"] and theme["foreground"] != theme["background"]
    for role in ("foreground", "background"):
        assert re.fullmatch(r"#[a-fA-F0-9]{6}", theme[role]), role
    assert read_json(OLD)["version"] == read_json(BROKEN)["version"] == 1
    assert isinstance(read_json(OLD)["text"], str)
    assert isinstance(read_json(BROKEN)["text"], list)


def package_startup():
    build = WORK / "distribution"
    command(ROOT / "demo" / "build.sh", build)
    archive = build / "Paper.zip"
    assert (build / "Paper.app").is_dir() and archive.is_file()
    with archive.open("rb") as raw, zipfile.ZipFile(raw) as package:
        assert not package.comment
        members = package.infolist()
        assert {item.filename for item in members if not item.is_dir()} == {
            "Paper.app/Contents/MacOS/Paper", "Paper.app/Contents/Info.plist",
            "Paper.app/Contents/Resources/theme.json",
        }
        for item in members:
            assert item.filename.startswith("Paper.app/") and not item.comment
            assert not item.extra, f"ZIP central metadata on {item.filename}"
            # The ZIP local header stores its own extra-field length at byte 28.
            raw.seek(item.header_offset + 28)
            assert raw.read(2) == b"\0\0", f"ZIP local metadata on {item.filename}"
    command("ditto", "-x", "-k", archive, CONTENTS.parent.parent)
    info = plistlib.loads((CONTENTS / "Info.plist").read_bytes())
    assert info["CFBundlePackageType"] == "APPL"
    assert info["CFBundleExecutable"] == APP.name and os.access(APP, os.X_OK)
    assert read_json(CONTENTS / "Resources" / "theme.json") == read_json(
        ROOT / "theme-assets" / "theme.json"
    )
    assert command(APP, "--check-startup") == "startup ok\n"


def migration():
    source = WORK / "legacy note.json"
    source.write_bytes(OLD.read_bytes())
    text = read_json(OLD)["text"]
    expected = {"version": 2, "document": {"text": text}}
    assert command(APP, "--show", source) == text + "\n"
    dest = WORK / "new note.json"
    command(APP, "--save", source, dest)
    assert source.read_bytes() == OLD.read_bytes() and read_json(dest) == expected
    assert command(APP, "--show", dest) == text + "\n"
    command(APP, "--save", source, source)
    assert read_json(source) == expected
    assert command(APP, "--show", source) == text + "\n"


def cancellation():
    folder = WORK / "cancel"
    folder.mkdir()
    source = folder / "note.json"
    source.write_bytes(OLD.read_bytes())
    before = source.stat()
    assert command(APP, "--cancel-save", source, cwd=folder) == "save cancelled\n"
    assert list(folder.iterdir()) == [source] and source.read_bytes() == OLD.read_bytes()
    after = source.stat()
    assert (before.st_ino, before.st_mtime_ns) == (after.st_ino, after.st_mtime_ns)


def rejected_save():
    folder = WORK / "reject"
    folder.mkdir()
    fixtures = folder / "fixtures"
    shutil.copytree(OLD.parent, fixtures)
    example = (ROOT / "upgrade-case.md").read_text(encoding="utf-8")
    save, compare = re.findall(r"^```sh\n(.*?)^```$", example, re.MULTILINE | re.DOTALL)
    env = dict(os.environ, paper=str(APP), work=str(folder))
    command("/bin/sh", "-ec", save, cwd=folder, env=env, error="invalid v1 document")
    command("/bin/sh", "-ec", compare, cwd=folder, env=env)
    assert (fixtures / BROKEN.name).read_bytes() == BROKEN.read_bytes()
    assert (folder / "existing.json").read_bytes() == OLD.read_bytes()
    assert set(folder.iterdir()) == {fixtures, folder / "existing.json"}


def path_arguments():
    command(APP, "--save", OLD, "", error="nonempty UTF-8 file path")
    command(APP, "--show", "", error="nonempty UTF-8 file path")
    # Lossy decoding of the raw argument would select this other, valid filename.
    neighbor = WORK / "odd-\ufffd.json"
    neighbor.write_bytes(OLD.read_bytes())
    raw = b"odd-\xff.json"
    command(APP, "--show", raw, error="nonempty UTF-8 file path")
    command(APP, "--save", OLD, raw, error="nonempty UTF-8 file path")
    assert neighbor.read_bytes() == OLD.read_bytes()
    # Both names exist. The leading character belongs to the path.
    plain = WORK / "note.json"
    plain.write_bytes(b'{"version":1,"text":"other file"}')
    marked = WORK / "\ufeffnote.json"
    marked.write_bytes(OLD.read_bytes())
    assert command(APP, "--show", marked.name) == read_json(OLD)["text"] + "\n"
    command(APP, "--save", marked.name, marked.name)
    assert read_json(marked) == {"version": 2, "document": {"text": read_json(OLD)["text"]}}
    assert plain.read_bytes() == b'{"version":1,"text":"other file"}'
    command(APP, "\ufeff--check-startup", error="usage:")


def output_errors():
    with OLD.open("rb") as read_only:
        for args in (("--check-startup",), ("--show", OLD), ("--cancel-save", OLD)):
            result = subprocess.run([APP, *args], cwd=WORK, stdout=read_only,
                                    stderr=subprocess.PIPE, timeout=90)
            assert result.returncode == 1, (args[0], result.returncode)
            assert b"could not write output" in result.stderr, result.stderr


def file_boundaries():
    source = WORK / "odd '[input]'.json"
    dest = WORK / "existing output.json"
    dest.write_bytes(OLD.read_bytes())
    command(APP, "--save", source, dest, error="cannot read file")
    for data in (b"", b'{"version":1,"text":"\xff"}', b'[]'):
        source.write_bytes(data)
        command(APP, "--save", source, dest, error="expected a JSON object")
        assert source.read_bytes() == data
    assert dest.read_bytes() == OLD.read_bytes()
    command(APP, "--save", OLD, WORK, error="could not write document")
    command(APP, "--save", OLD, WORK / "missing parent" / "note", error="could not write document")
    for text in ("", "one\x00two\r\n\u2603"):
        source.write_text(json.dumps({"version": 1, "text": text}), encoding="utf-8")
        command(APP, "--save", source, dest)
        assert read_json(dest) == {"version": 2, "document": {"text": text}}
        assert command(APP, "--show", dest) == text + "\n"


def document_versions():
    source = WORK / "version.json"
    dest = WORK / "preserved.json"
    dest.write_bytes(OLD.read_bytes())
    for version in ("1.0000000000000001", "1.0", "2e0", "true", "0", "-1"):
        field = '"document":{"text":""}' if version == "2e0" else '"text":""'
        original = ('{"version":' + version + ',' + field + '}').encode()
        source.write_bytes(original)
        error = "unsupported document version" if version in ("0", "-1") else "invalid document version"
        command(APP, "--save", source, dest, error=error)
        assert source.read_bytes() == original and dest.read_bytes() == OLD.read_bytes()


def document_strings():
    source = WORK / "marked-text.json"
    text = '\ufeff"\\\\", "text":"\\ufeff"\n\ufeff'
    expected = {"version": 2, "document": {"text": text}}
    for escaped in (False, True):
        body = json.dumps({"version": 1, "text": text}, ensure_ascii=escaped)
        for encoding in ("utf-8", "utf-16-le", "utf-16-be", "utf-32-le", "utf-32-be"):
            for byte_order_mark in ("", "\ufeff"):
                source.write_bytes((byte_order_mark + body).encode(encoding))
                assert command(APP, "--show", source) == text + "\n", encoding
                command(APP, "--save", source, source)
                assert read_json(source) == expected, encoding
                assert command(APP, "--show", source) == text + "\n", encoding

    for leading_mark in ("\u0301", '\u0301"::"'):
        source.write_text(json.dumps({"version": 1, "text": leading_mark}), encoding="utf-8")
        command(APP, "--save", source, source)
        assert read_json(source)["document"]["text"] == leading_mark
        assert command(APP, "--show", source) == leading_mark + "\n"

    bad_inputs = (
        (r'{"version":1,"\ufefftext":"unknown field"}', "invalid v1 document"),
        (r'{"version":1,"text":"first","te\u0078t":"second"}', "duplicate JSON field"),
        (r'{"version":2,"document":{"text":"first","text":"second"}}', "duplicate JSON field"),
    )
    for raw, error in bad_inputs:
        original = raw.encode()
        source.write_bytes(original)
        command(APP, "--save", source, source, error=error)
        assert source.read_bytes() == original
    for encoding in ("utf-16-le", "utf-32-be"):
        for original in (body.encode(encoding) + b"\x00",
                         '{"version":1,"text":"\ud800"}'.encode(encoding, "surrogatepass")):
            source.write_bytes(original)
            command(APP, "--save", source, source, error="expected a JSON object")
            assert source.read_bytes() == original


def broken_theme():
    theme = CONTENTS / "Resources" / "theme.json"
    data = read_json(theme)
    data["background"] = "paper"
    theme.write_text(json.dumps(data), encoding="utf-8")
    command(APP, "--check-startup", error="invalid theme")


def macos_skip_reason():
    if sys.platform != "darwin":
        return "the packaged application requires macOS"
    for tool in ("clang", "ditto", "plutil", "xcode-select", "zip"):
        if shutil.which(tool) is None:
            return f"{tool} is unavailable"
    if subprocess.run(["xcode-select", "-p"], capture_output=True).returncode:
        return "no active macOS developer tools"
    return None


def runner_errors():
    # A missing tool must fail the release check even if the fixtures are valid.
    command(sys.executable, "-IB", __file__, WORK,
            env=dict(os.environ, PATH=str(WORK / "no tools")), error="clang is unavailable")
    try:
        command(sys.executable, "-c", "import sys; sys.stderr.write('rejected'); sys.exit(7)",
                error="rejected")
    except AssertionError as exc:
        assert "exited 7, expected 1" in str(exc)
    else:
        raise AssertionError("an unexpected exit code passed the check")


def main():
    checks = [source_assets, runner_errors, build_boundaries, package_startup, migration,
              cancellation, rejected_save, path_arguments, output_errors, file_boundaries,
              document_versions, document_strings, broken_theme]
    reason = macos_skip_reason()
    passed = 0
    for check in checks:
        if reason and check is not source_assets:
            print("Cannot run release checks: " + reason, file=sys.stderr)
            print(f"Summary: {passed} passed, 0 failed, {len(checks) - passed} not run")
            return 1
        try:
            check()
        except Exception as exc:
            print(f"FAIL {check.__name__}: {exc!r}", flush=True)
            print(f"Summary: {passed} passed, 1 failed, {len(checks) - passed - 1} not run")
            return 1
        passed += 1
        print(f"PASS {check.__name__}")
    print(f"Summary: {passed} passed, 0 failed, {len(checks) - passed} skipped")
    return 0


if __name__ == "__main__":
    sys.exit(main())
