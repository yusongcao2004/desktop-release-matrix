#!/bin/sh
set -eu

here=$(CDPATH= cd -P "$(dirname "$0")" && pwd -P)
scratch=$(mktemp -d)
scratch=$(CDPATH= cd -P "$scratch" && pwd -P)
trap 'find "$scratch" -depth -delete' EXIT
trap 'exit 1' HUP INT TERM

TMPDIR="$scratch" "${PYTHON:-/usr/bin/python3}" -IB "$here/check.py" "$scratch"
