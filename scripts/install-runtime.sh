#!/usr/bin/env bash
set -euo pipefail

if [[ $# != 2 ]]; then
    echo 'Usage: scripts/install-runtime.sh coverage|bakta|mob-suite|panaroo RELEASE_DIR' >&2
    exit 2
fi
if [[ "$(uname -s)/$(uname -m)" != Linux/x86_64 ]]; then
    echo 'The prebuilt runtimes require Linux x86_64.' >&2
    exit 2
fi

root=$(cd -- "$(dirname -- "$0")/.." && pwd -P)
component=$1
release=$(cd -- "$2" && pwd -P)
if ! IFS=$'\t' read -r name archive probe < <(awk -F '\t' -v name="$component" '$1 == name {print}' "$root/config/runtime-archives.tsv"); then
    echo "Unknown component: $component" >&2
    exit 2
fi
test -r "$release/$archive" && test -r "$release/SHA256SUMS" || {
    echo "Place $archive and SHA256SUMS together in $release." >&2
    exit 1
}
expected=$(awk -v name="$archive" '$2 == name {print $1}' "$release/SHA256SUMS")
[[ "$expected" =~ ^[[:xdigit:]]{64}$ ]] || {
    echo "Missing or invalid checksum for $archive." >&2
    exit 1
}
(cd "$release" && printf '%s  %s\n' "$expected" "$archive" | sha256sum -c -)

base="$root/binaries/linux"
target="$base/$name"
lock="$base/.install-$name.lock"
mkdir "$lock" || { echo "An installation of $name is already in progress." >&2; exit 1; }
stage=
published=0
complete=0
cleanup() {
    if (( published && ! complete )); then
        mv -T -- "$target" "$stage/runtime"
    fi
    if [[ -n "$stage" ]]; then rm -rf -- "$stage"; fi
    rmdir -- "$lock"
}
trap cleanup EXIT
if [[ -e "$target" || -L "$target" ]]; then
    echo "Installation already exists at $target. Select a fresh CCNE directory for installation." >&2
    exit 1
fi
stage=$(mktemp -d "$base/.install-$name.XXXXXX")
mkdir "$stage/runtime"
tar -xzf "$release/$archive" -C "$stage/runtime"
test -x "$stage/runtime/bin/python"
test -f "$stage/runtime/bin/conda-unpack"
test -x "$stage/runtime/bin/$probe"
# Relocation must run at the final prefix.
mv -T -- "$stage/runtime" "$target"
published=1
unset PYTHONHOME PYTHONPATH
export PYTHONNOUSERSITE=1
export PATH="$target/bin:$PATH"
"$target/bin/python" "$target/bin/conda-unpack"
"$target/bin/$probe" --version
complete=1
echo "Installed $name in $target"
