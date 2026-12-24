# One note, two save outcomes

The `version` field takes a JSON integer written as `1` or `2`. A version 1 note has a top-level `text` string. Version 2 moves that same string into `document.text`. Paper reads either layout into memory and rejects repeated field names.

| Action on a version 1 note | What to look for on disk |
| --- | --- |
| Open, then cancel Save As | The original is byte-for-byte identical. The document directory contains no new file. |
| Save to a new name | The original stays at version 1. The new file has version 2 and the same text, including line breaks. |
| Save over a working copy, then reopen | The working copy has version 2. A fresh process reads the same text. |

## A rejected upgrade

In `fixtures/v1-bad-text.json`, the value of `text` is a JSON array. Joining the items would require guessing where to put line breaks. Paper reports `invalid v1 document` and exits before writing the destination.

After running the README's “Run Paper” commands, I use the same shell and unpacked app for the failed save. The destination starts as a copy of the valid fixture.

```sh
cp fixtures/v1-note.json "$work/existing.json" &&
    "$paper" --save fixtures/v1-bad-text.json "$work/existing.json"
```

The save prints `invalid v1 document` in its diagnostic and exits with status 1. I then compare the destination with the original. This command exits with status 0 and prints nothing when the files match.

```sh
cmp fixtures/v1-note.json "$work/existing.json"
```

The automatic test checks both the rejection and the preserved file. The same save code accepts the result of the native save dialog or a destination from the command line. The cancellation test supplies the result of dismissing the dialog and inspects the filesystem afterward.
