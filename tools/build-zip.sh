#!/bin/sh
# Builds QuestTogetherApart's release zip from a tag, its addon folders side by side at the zip's root (WowUp
# installs them all): QuestTogetherApart/ (the repo without its companions and the export-ignore files, see
# .gitattributes), QuestTogetherApart_Quests/ and QuestTogetherApart_Debug/.
#   tools/build-zip.sh <version>    (tag v<version> must exist; run from the repo root)
# Writes /tmp/QuestTogetherApart-<version>-forever.zip and prints its path.
set -eu
version="$1"
tag="v$version"
out="/tmp/QuestTogetherApart-$version-forever.zip"
tmp=$(mktemp -d)
git archive --format=tar --prefix=QuestTogetherApart/ "$tag" -- . ':(exclude)QuestTogetherApart_Debug' \
  ':(exclude)QuestTogetherApart_Quests' | tar -x -C "$tmp"
git archive --format=tar "$tag" QuestTogetherApart_Quests QuestTogetherApart_Debug | tar -x -C "$tmp"
rm -f "$out"
(cd "$tmp" && zip -qr "$out" QuestTogetherApart QuestTogetherApart_Quests QuestTogetherApart_Debug)
rm -rf "$tmp"
echo "$out"
