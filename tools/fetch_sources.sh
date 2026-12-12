#!/usr/bin/env bash
# Downloads the data sources tools/build_data.py reads into one folder (default: ./cache):
#
#   forever-db/   forever-db's data release (quests, NPCs, objects, spawns): GPL-3.0
#   eg-link/      EG Link's output for WoW Forever, only the datasets used: CC BY 4.0
#   pfquest/      pfQuest's items.lua and refloot.lua (classic loot tables): MIT
#   openmap/      OpenMap's dungeon maps and boss places for WoW Forever: MIT. From the branch in
#                 OPENMAP_REF (default feat/boss-markers, which has the boss places; main once
#                 they're merged): the wings of a dungeon go by them, so a build from another
#                 branch puts bosses in other wings.
#
# The game's own tables (DB2) come from wago.tools; build_data.py downloads those itself into
# <cache>/db2 the first time. Needs git, curl and python3 (gh for forever-db's release).
#
#   tools/fetch_sources.sh [cache] [forever-db release tag]
set -euo pipefail

cache=${1:-cache}
fdb_tag=${2:-data-v2026.12.1}
mkdir -p "$cache"
cache=$(cd "$cache" && pwd)

echo "forever-db $fdb_tag"
rm -rf "$cache/forever-db" "$cache/forever-db.zip.d"
mkdir -p "$cache/forever-db.zip.d"
gh release download "$fdb_tag" -R fitzforge/polestar -p 'forever-db-*.zip' -D "$cache/forever-db.zip.d"
python3 -m zipfile -e "$cache"/forever-db.zip.d/forever-db-*.zip "$cache/forever-db.zip.d/x"
mv "$cache/forever-db.zip.d/x/forever-db" "$cache/forever-db"
rm -rf "$cache/forever-db.zip.d"

echo "EG Link"
if [[ ! -d $cache/eg-link/.git ]]; then
	git clone -q --depth 1 --filter=blob:none --sparse https://github.com/JIVESCORP/eg-link-output-wowf.git "$cache/eg-link"
fi
git -C "$cache/eg-link" sparse-checkout set --no-cone \
	'/DATASETS.md' '/LICENSE*' '/data/index.json' \
	'/data/*/*/loot.json' '/data/*/*/encounters.json' '/data/*/*/vendors.json' '/data/*/*/trainers.json' \
	'/data/*/*/npcs.json' '/data/*/*/creatures.json' \
	'/data/*/*/quests.enUS.json' '/data/*/*/item_hotfixes.enUS.json' '/data/*/*/object_details.enUS.json' \
	'/data/*/*/creature_details.enUS.json'
git -C "$cache/eg-link" pull -q --depth 1 || true

echo "pfQuest"
mkdir -p "$cache/pfquest"
for f in items.lua refloot.lua; do
	curl -fsSL -o "$cache/pfquest/$f" "https://raw.githubusercontent.com/shagu/pfQuest/master/db/$f"
done
curl -fsSL -o "$cache/pfquest/LICENSE" "https://raw.githubusercontent.com/shagu/pfQuest/master/LICENSE"

openmap_ref=${OPENMAP_REF:-feat/boss-markers}
echo "OpenMap ($openmap_ref)"
if [[ ! -d $cache/openmap/.git ]]; then
	git clone -q --depth 1 --filter=blob:none --sparse --branch "$openmap_ref" https://github.com/Danpiel/openmap.git "$cache/openmap"
fi
git -C "$cache/openmap" sparse-checkout set --no-cone '/LICENSE*' '/OpenMap/Data/Forever/*'
git -C "$cache/openmap" pull -q --depth 1 || true

echo
echo "Now: python3 tools/build_data.py --cache \"$cache\""
