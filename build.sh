#!/bin/sh
# Packs dist/Nerdelandslaget_Riket-<version><suffix>.zip, ready to unpack into Interface\AddOns:
#   Nerdelandslaget_Riket/                    Riket
#   Nerdelandslaget/, Nerdelandslaget_LFG/    Hans's Nerdelandslaget suite (the Dungeon Finder),
#                                             as it stood at the commit in hans.lock, included
#                                             with his permission and left as he wrote it
# Each stays its own addon; Riket only gives the Dungeon Finder a tab in the guild window.
# First it checks that Hans's files compile and runs the offline test with his addon loaded.
# SUFFIX=auto names the zip after Hans's version and commit too (for the daily update job).
set -e
cd "$(dirname "$0")"
HANS_REPO=https://github.com/xn1k/nerdelandslaget-addons
sha=$(tr -d ' \r\n' < hans.lock)

rm -rf build
mkdir -p build/hans build/pack dist
git -C build/hans init -q
git -C build/hans fetch -q --depth 1 "$HANS_REPO" "$sha"
git -C build/hans checkout -q FETCH_HEAD
for f in $(find build/hans/Nerdelandslaget build/hans/Nerdelandslaget_LFG -name '*.lua'); do
	luajit -bl "$f" > /dev/null
done

HANS=build/hans luajit tests/riket_test.lua Nerdelandslaget_Riket >&2

version=$(sed -n 's/^## Version: *//p' Nerdelandslaget_Riket/Nerdelandslaget_Riket.toc | tr -d '\r')
hans=$(sed -n 's/^## Version: *//p' build/hans/Nerdelandslaget/Nerdelandslaget.toc | tr -d '\r')
suffix=${SUFFIX:-}
if [ "$suffix" = "auto" ]; then suffix="-nl$hans-$(echo "$sha" | cut -c1-7)"; fi

cp -r Nerdelandslaget_Riket build/hans/Nerdelandslaget build/hans/Nerdelandslaget_LFG build/pack/
zip="dist/Nerdelandslaget_Riket-$version$suffix.zip"
rm -f "$zip"
(cd build/pack && zip -qrX "../../$zip" Nerdelandslaget_Riket Nerdelandslaget Nerdelandslaget_LFG)
echo "riket $version, Hans's suite $hans ($sha)" >&2
echo "$zip"
