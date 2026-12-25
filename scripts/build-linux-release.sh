#!/usr/bin/env bash
set -euo pipefail

if [[ $# != 1 ]]; then
    echo 'Usage: scripts/build-linux-release.sh NEW_RELEASE_DIR' >&2
    exit 2
fi
destination=$(realpath -m -- "$1")
root=$(cd -- "$(dirname -- "$0")/.." && pwd -P)
cd "$root"
if [[ -n "$(git status --porcelain --untracked-files=no)" ]]; then
    echo 'Commit tracked changes before building a release.' >&2
    exit 1
fi
if [[ -e "$destination" || -L "$destination" ]]; then
    echo "Release directory already exists: $destination" >&2
    exit 1
fi

revision=$(git rev-parse --short HEAD)
prefix="ccne-linux-x86_64-$revision"
mkdir -p -- "$(dirname -- "$destination")"
stage=$(mktemp -d "$(dirname -- "$destination")/.ccne-release.XXXXXX")
trap 'rm -rf -- "$stage"' EXIT
core="$prefix.tar.gz"
git archive --format=tar.gz --prefix="$prefix/" --output="$stage/$core" HEAD \
    LICENSE README.md README.zh-CN.md INSTALL.zh-CN.md INSTALL.en.md GUIDE.zh-CN.md GUIDE.en.md docs/index.html docs/guide.en.md docs/examples/ecoli-reports.zip bin/ccne-genome bin/ccne-matrix lib/CCNE \
    scripts/install-runtime.sh config/runtime-archives.tsv binaries/linux/README.md \
    binaries/linux/licenses binaries/linux/*-runtime-linux-64.txt \
    binaries/linux/spades.py binaries/linux/spades binaries/linux/prodigal \
    binaries/linux/bwa binaries/linux/bedtools binaries/linux/faToTwoBit \
    binaries/linux/hts_SuperDeduper binaries/linux/hts_AdapterTrimmer \
    binaries/linux/hts_SeqScreener binaries/linux/hts_PolyATTrim \
    ':(exclude,glob)binaries/linux/spades/share/spades/test_dataset*/**'
git show HEAD:INSTALL.zh-CN.md > "$stage/INSTALL.zh-CN.md"
git show HEAD:INSTALL.en.md > "$stage/INSTALL.en.md"
archives=("$core")
while IFS=$'\t' read -r component archive probe; do
    source="binaries/linux/$archive"
    expected=$(awk 'NR == 1 {print $1}' "$source.sha256")
    cp --reflink=auto -- "$source" "$stage/$archive"
    (cd "$stage" && printf '%s  %s\n' "$expected" "$archive" | sha256sum -c -)
    archives+=("$archive")
done < config/runtime-archives.tsv
(cd "$stage" && sha256sum "${archives[@]}" > SHA256SUMS)
mv -T -- "$stage" "$destination"
trap - EXIT
echo "Built $destination"
