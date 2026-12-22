#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
export LD_LIBRARY_PATH="$root/spades/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
exec "$root/spades/bin/spades.py" "$@"
