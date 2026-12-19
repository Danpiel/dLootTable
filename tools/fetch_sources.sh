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
#   crdata/       Chain Reaction's game data: what the guild's players' Chain Reaction Companion
#                 recorded in WoW Forever (loot windows and kills, encounters, creatures, vendors,
#                 trainers, quest givers and turn-ins, recipes, items), their own observations,
#                 collected through CR Sidekick and merged by cr.danpiel.net: MIT. Its export, laid out
#                 as EG Link's output, from CRDATA_URL (default
#                 https://cr.danpiel.net/api/gamedata/export.tar.gz); a download that fails or isn't an
#                 export leaves the last one in place. CRDATA=0 skips it (build_data.py --no-crdata).
#
# No private-server emulator's data (CMaNGOS, VMaNGOS, TrinityCore) is fetched, nor anything built from
# it (pfQuest's database, forever-db). NO_EMULATORS=1, which LibForeverLoot's workflow still sets,
# changes nothing.
#
# The game's own tables (DB2) come from wago.tools; build_data.py downloads those itself into
# <cache>/db2 the first time, for the newest client build wago.tools has. Needs git, curl, tar and
# python3.
#
#   tools/fetch_sources.sh [cache]
#   CRDATA_URL=file:///path/export.tar.gz tools/fetch_sources.sh [cache]   (another export of it)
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

# Chain Reaction's export: unpacked next to the last one and put in its place only when it is one
# (only folders and files, all under data/, and data/index.json lists products), so that a failed or
# half download never leaves the build without it.
crdata_unpack() {
	python3 -I - "$1" "$2" <<'EOF'
import json, os, sys, tarfile
src, dest = sys.argv[1:3]
with tarfile.open(src, "r:gz") as t:
    members = t.getmembers()
    for m in members:
        name = m.name[2:] if m.name.startswith("./") else m.name
        if not (m.isfile() or m.isdir()) or name not in ("", ".", "data") and not name.startswith("data/"):
            sys.exit("not an export: %s" % m.name)
    t.extractall(dest, members, filter="data")
with open(os.path.join(dest, "data", "index.json"), encoding="utf-8") as f:
    if not isinstance(json.load(f).get("products"), dict):
        sys.exit("not an export: data/index.json lists no products")
EOF
}
if [[ ${CRDATA:-1} != 0 ]]; then
	crdata_url=${CRDATA_URL:-https://cr.danpiel.net/api/gamedata/export.tar.gz}
	echo "Chain Reaction's game data ($crdata_url)"
	tmp=$(mktemp -d "$cache/.crdata.XXXXXX")
	if curl -fsSL --retry 2 --max-time 300 -A "dLootTable data build" -o "$tmp/export.tar.gz" "$crdata_url" \
		&& crdata_unpack "$tmp/export.tar.gz" "$tmp/new"; then
		rm -rf "$cache/crdata.old"
		if [[ -d $cache/crdata ]]; then mv "$cache/crdata" "$cache/crdata.old"; fi
		mv "$tmp/new" "$cache/crdata"
		rm -rf "$cache/crdata.old"
	else
		echo "warning: couldn't fetch Chain Reaction's game data, using it as it was" >&2
	fi
	rm -rf "$tmp"
fi

echo
echo "Now: python3 tools/build_data.py --cache \"$cache\""
