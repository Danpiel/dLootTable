#!/usr/bin/env bash
# Downloads the data sources tools/build_data.py reads into one folder (default: ./cache):
#
#   forever-db/   forever-db's data release (quests, NPCs, objects, spawns): GPL-3.0. Its newest
#                 data-v* release, unless the second argument names one.
#   eg-link/      EG Link's output for WoW Forever, only the datasets used: CC BY 4.0
#   pfquest/      pfQuest's items.lua and refloot.lua (classic loot tables): MIT
#   openmap/      OpenMap's dungeon maps and boss places for WoW Forever: MIT. From the branch in
#                 OPENMAP_REF (default feat/boss-markers, which has the boss places; main once
#                 they're merged): the wings of a dungeon go by them, so a build from another
#                 branch puts bosses in other wings.
#   att/          AllTheThings' database for WoW Forever, only its dungeons and raids and its PvP: MIT.
#                 What the bosses drop where no one has seen them die yet (the new raids), the dungeon
#                 set 2 quests' rewards, what the battlegrounds' quartermasters sell, the Premier PvP
#                 gear.
#   questie/      QuestieDB's WoW Forever item traces (foreverItemTraces.lua): which creatures and
#                 objects Questie's players saw each item drop from. No licence: build_data.py reads
#                 only those facts, credited; QUESTIE=0 skips it (build_data.py --no-questie).
#
# NO_EMULATORS=1 leaves out forever-db and pfQuest, whose data comes from private-server emulators
# (CMaNGOS, VMaNGOS, ForeverTDB): for build_data.py --no-emulators (LibForeverLoot's data).
#
# The game's own tables (DB2) come from wago.tools; build_data.py downloads those itself into
# <cache>/db2 the first time, for the newest client build wago.tools has. Needs git, curl and python3
# (gh for forever-db's release).
#
#   tools/fetch_sources.sh [cache] [forever-db release tag]
set -euo pipefail

cache=${1:-cache}
# (the newest data release; offline, or when gh can't list them, the one the data was last checked on)
fdb_tag=${2:-}
if [[ -z $fdb_tag ]]; then
	fdb_tag=$(gh release list -R fitzforge/polestar --limit 100 --json tagName \
		--jq '[.[].tagName | select(startswith("data-v"))][0] // empty' 2>/dev/null || true)
	fdb_tag=${fdb_tag:-data-v2026.12.1}
fi
mkdir -p "$cache"
cache=$(cd "$cache" && pwd)

# A checkout made by an earlier run, brought to its source's newest commit: fetched and checked out as
# it is, not pulled (EG Link rewrites its history, and a pull then refuses). Offline, it stays as it was.
update() {
	if git -C "$1" fetch -q --depth 1 origin "$2"; then
		git -C "$1" reset -q --hard FETCH_HEAD
	else
		echo "warning: couldn't fetch $1, using it as it was" >&2
	fi
}

emulators=$([[ ${NO_EMULATORS:-0} != 0 ]] && echo 0 || echo 1)

if [[ $emulators == 1 ]]; then
	echo "forever-db $fdb_tag"
	rm -rf "$cache/forever-db" "$cache/forever-db.zip.d"
	mkdir -p "$cache/forever-db.zip.d"
	gh release download "$fdb_tag" -R fitzforge/polestar -p 'forever-db-*.zip' -D "$cache/forever-db.zip.d"
	python3 -m zipfile -e "$cache"/forever-db.zip.d/forever-db-*.zip "$cache/forever-db.zip.d/x"
	mv "$cache/forever-db.zip.d/x/forever-db" "$cache/forever-db"
	rm -rf "$cache/forever-db.zip.d"
fi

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
update "$cache/eg-link" HEAD

if [[ $emulators == 1 ]]; then
	echo "pfQuest"
	mkdir -p "$cache/pfquest"
	for f in items.lua refloot.lua; do
		curl -fsSL -o "$cache/pfquest/$f" "https://raw.githubusercontent.com/shagu/pfQuest/master/db/$f"
	done
	curl -fsSL -o "$cache/pfquest/LICENSE" "https://raw.githubusercontent.com/shagu/pfQuest/master/LICENSE"
fi

openmap_ref=${OPENMAP_REF:-feat/boss-markers}
echo "OpenMap ($openmap_ref)"
if [[ ! -d $cache/openmap/.git ]]; then
	git clone -q --depth 1 --filter=blob:none --sparse --branch "$openmap_ref" https://github.com/Danpiel/openmap.git "$cache/openmap"
fi
git -C "$cache/openmap" sparse-checkout set --no-cone '/LICENSE*' '/OpenMap/Data/Forever/*'
update "$cache/openmap" "$openmap_ref"

echo "AllTheThings"
if [[ ! -d $cache/att/.git ]]; then
	git clone -q --depth 1 --filter=blob:none --sparse https://github.com/ATTWoWAddon/AllTheThings.git "$cache/att"
fi
git -C "$cache/att" sparse-checkout set --no-cone '/LICENSE*' '/.contrib/.db/forever/dungeons & raids/*' \
	'/.contrib/.db/forever/pvp/*'
update "$cache/att" HEAD

if [[ ${QUESTIE:-1} != 0 ]]; then
	echo "QuestieDB (WoW Forever's item traces)"
	mkdir -p "$cache/questie"
	curl -fsSL -A "dLootTable data build" -o "$cache/questie/foreverItemTraces.lua.new" \
		"https://raw.githubusercontent.com/Questie/QuestieDB/master/src/corrections/Forever/traces/foreverItemTraces.lua" \
		&& mv "$cache/questie/foreverItemTraces.lua.new" "$cache/questie/foreverItemTraces.lua" \
		|| echo "warning: couldn't fetch QuestieDB's traces, using them as they were" >&2
fi

echo
echo "Now: python3 tools/build_data.py --cache \"$cache\""
