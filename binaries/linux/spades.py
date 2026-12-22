#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
if [ -x "$root/bakta/bin/python3" ]; then
    PATH="$root/bakta/bin:$PATH"
    export PATH
fi
unset PYTHONHOME PYTHONPATH
export PYTHONNOUSERSITE=1
export LD_LIBRARY_PATH="$root/spades/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
exec "$root/spades/bin/spades.py" "$@"
