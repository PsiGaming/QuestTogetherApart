#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-only
# Build the release zip from a tag: apart/build-zip.sh <version>  (e.g. 10.5.3-apart.0)
# The zip holds one folder, QuestTogetherApart/, with what the game loads
# (every file in the .toc, Bindings.xml, Libs, Media) and the licence files.
# The game uses the .tga textures; the .png/.jpg screenshots and sources are left out.
# Source, tests and tools stay in the repository.
set -e
version="$1"
[ -n "$version" ] || { echo "usage: $0 <version>" >&2; exit 1; }
cd "$(git rev-parse --show-toplevel)"
tag="v$version"
git rev-parse -q --verify "refs/tags/$tag" >/dev/null || { echo "no tag $tag" >&2; exit 1; }
toc_files=$(git show "$tag:QuestTogetherApart.toc" | tr -d '\r' | grep -v '^#' | grep -v '^[[:space:]]*$' | tr '\\' '/')
out="${TMPDIR:-/tmp}/QuestTogetherApart-$version-forever.zip"
rm -f "$out"
# shellcheck disable=SC2086
git archive --format=zip --prefix=QuestTogetherApart/ -o "$out" "$tag" -- \
  QuestTogetherApart.toc Bindings.xml Libs Media LICENSE LICENSES LICENSING.md NOTICE SOURCE.md README.md $toc_files \
  ':(exclude)Media/*.png' ':(exclude)Media/*.jpg'
echo "$out"
