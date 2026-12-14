#!/usr/bin/env bash
# Downloads the data sources tools/build_data.py reads into one folder (default: ./cache):
#
#   eg-link/      EG Link's output for WoW Forever, only the datasets used: CC BY 4.0
#   openmap/      OpenMap's dungeon maps and boss places for WoW Forever: MIT. From the branch in
#                 OPENMAP_REF (default feat/boss-markers, which has the boss places; main once
#                 they're merged): the wings of a dungeon go by them, so a build from another
#                 branch puts bosses in other wings.
#   att/          AllTheThings' database for WoW Forever (.contrib/.db/forever, but its item list and
#                 the parts it hasn't sorted yet): MIT. What the bosses drop where no one has seen it
#                 yet, the quests (who gives them and where, the quests before them, sides, classes),
#                 vendors, what the battlegrounds' quartermasters sell, the Premier PvP gear.
#   questie/      QuestieDB's WoW Forever item traces (foreverItemTraces.lua): which creatures and
#                 objects Questie's players saw each item drop from. No licence: build_data.py reads
#                 only those facts, credited; QUESTIE=0 skips it (build_data.py --no-questie).
#
# No private-server emulator's data (CMaNGOS, VMaNGOS, TrinityCore) is fetched, nor anything built from
# it (pfQuest's database, forever-db). NO_EMULATORS=1, which LibForeverLoot's workflow still sets,
# changes nothing.
#
# The game's own tables (DB2) come from wago.tools; build_data.py downloads those itself into
# <cache>/db2 the first time, for the newest client build wago.tools has. Needs git and curl.
#
#   tools/fetch_sources.sh [cache]
set -euo pipefail

cache=${1:-cache}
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

echo "EG Link"
if [[ ! -d $cache/eg-link/.git ]]; then
	git clone -q --depth 1 --filter=blob:none --sparse https://github.com/JIVESCORP/eg-link-output-wowf.git "$cache/eg-link"
fi
git -C "$cache/eg-link" sparse-checkout set --no-cone \
	'/DATASETS.md' '/LICENSE*' '/data/index.json' \
	'/data/*/*/loot.json' '/data/*/*/encounters.json' '/data/*/*/vendors.json' '/data/*/*/trainers.json' \
	'/data/*/*/npcs.json' '/data/*/*/creatures.json' \
	'/data/*/*/quests.enUS.json' '/data/*/*/item_hotfixes.enUS.json' '/data/*/*/object_details.enUS.json' \
	'/data/*/*/creature_details.enUS.json' '/data/*/*/turn_ins.json' '/data/*/*/game_rules.json'
update "$cache/eg-link" HEAD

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
db=/.contrib/.db/forever
git -C "$cache/att" sparse-checkout set --no-cone '/LICENSE*' "$db/.config/constants/*" "$db/zones/*" \
	"$db/dungeons & raids/*" "$db/pvp/*" "$db/holidays/*" "$db/world events/*" "$db/character/*" \
	"$db/professions/*" "$db/profession db/*" "$db/crafted items/*" "$db/expansion features/*" \
	"$db/promotions/*" "$db/secrets/*" "$db/world drops/*"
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
