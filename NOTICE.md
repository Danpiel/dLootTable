# NOTICE

dLootTable is licensed under the GNU General Public License, version 3 (`LICENSE`). Its tables in
`Data/` are built by `tools/build_data.py` from the sources below; each keeps its own licence. No
private-server emulator's data (CMaNGOS, VMaNGOS, TrinityCore) is used, nor anything built from it
(pfQuest's database, forever-db).

## Data sources

- **EG Link.** Loot windows, drops and drop chances seen in WoW Forever, creatures' places and sides,
  encounters (and where they were fought: the places of the bosses OpenMap has none for; the bosses
  the client's tables don't have yet), vendors, trainers, creatures' looks (the bosses' portraits),
  and the quests: the server's records of them (titles, levels, objectives, rewards; the creature
  the objectives' text sends the player to, where no one was seen turning one in) and who players
  saw offer and take each: EG Link output: World of Warcraft: Forever
  (https://github.com/JIVESCORP/eg-link-output-wowf). Data from Efficient Games
  (https://efficient.games), licensed under CC BY 4.0
  (https://creativecommons.org/licenses/by/4.0/). Changes: counts summed across client builds,
  reduced to each boss's items and chances, and combined with the sources below.
- **Chain Reaction's game data** (https://cr.danpiel.net/api/gamedata/export.tar.gz): the players of
  the guild Chain Reaction's own observations in WoW Forever, recorded by the addon Chain Reaction
  Companion, collected through CR Sidekick and merged by cr.danpiel.net: loot windows, drops and
  kills, the encounters they fought, creatures and where they were, vendors and their prices,
  trainers, who offered and took quests, what turning them in paid, recipes as the profession window
  showed them, and items. MIT licence (the switch in CR Sidekick that sends it says so; credit:
  "Chain Reaction's players, through CR Sidekick and cr.danpiel.net"). Only WoW Forever's client
  builds that wago.tools lists are read, and only items, spells, encounters and maps the game's tables
  and hotfixes know. It changes nothing the game's tables, the hotfixes or EG Link say: its counts
  add to EG Link's, and the rest fills only what those leave out (a vendor, trainer, quest giver or
  creature's name no one else saw; a boss no one else fought, once two players have or it has died
  twice; a recipe's reagents and skill colours where the tables have none).
  `tools/build_data.py --no-crdata` builds without it.
- **OpenMap** (https://github.com/openmap-world/openmap): which of the game's dungeon map pictures belong
  to each dungeon and floor, and where its bosses stand on them (the places OpenMap set itself or
  took from the game's dungeon journals; for those it took from NeedRoll, see below). MIT licence:

      MIT License

      Copyright (c) 2026 OpenMap contributors

      Permission is hereby granted, free of charge, to any person obtaining a copy
      of this software and associated documentation files (the "Software"), to deal
      in the Software without restriction, including without limitation the rights
      to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
      copies of the Software, and to permit persons to whom the Software is
      furnished to do so, subject to the following conditions:

      The above copyright notice and this permission notice shall be included in all
      copies or substantial portions of the Software.

      THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
      IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
      FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
      AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
      LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
      OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
      SOFTWARE.

- **AllTheThings** (https://github.com/ATTWoWAddon/AllTheThings), its database for WoW Forever
  (`.contrib/.db/forever`: zones, dungeons and raids, PvP, holidays, professions, world drops): the
  items listed under each boss, its encounter's creatures, rares and chests, and the creatures it
  names for them, shown without a chance until WoW Forever's are seen; what several bosses share
  (Dire Maul's guards and books, Scholomance's crypt); which items are world drops; the quests (who
  gives them and where, the quests before them, their side and classes; their rewards where EG Link
  has no record) and where creatures and objects are that players weren't seen near; the
  battlegrounds' quartermasters and what each side's sells, the honor and marks the Premier PvP
  gear costs, the quests of dungeon set 2, and the classes it files set pieces under. MIT licence:

      MIT License

      Copyright (c) 2026 AllTheThings WoW Addon

      Permission is hereby granted, free of charge, to any person obtaining a copy
      of this software and associated documentation files (the "Software"), to deal
      in the Software without restriction, including without limitation the rights
      to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
      copies of the Software, and to permit persons to whom the Software is
      furnished to do so, subject to the following conditions:

      The above copyright notice and this permission notice shall be included in all
      copies or substantial portions of the Software.

      THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
      IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
      FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
      AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
      LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
      OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
      SOFTWARE.

- **QuestieDB** (https://github.com/Questie/QuestieDB), its WoW Forever item traces
  (`src/corrections/Forever/traces/foreverItemTraces.lua`, made by QuestieTrace from its players'
  sessions): which creatures and objects players saw each item drop from. Only those facts are used
  (that a creature dropped an item; no counts, code or text): WoW Forever's own items on the bosses
  and rares that dropped them, shown without a chance, and the dungeon loot its trash shares with
  them. QuestieDB has no licence file and its maintainers ask that it be treated as all rights
  reserved (https://github.com/Questie/Questie/issues/4447), so nothing of its files is copied, it
  is credited here, and it comes out if they ask: `tools/build_data.py --no-questie`.

- **AtlasLoot Forever** (AtlasLoot Classic for WoW: Forever, by Sliccer;
  https://www.curseforge.com/wow/addons/atlasloot-forever), its dungeon and raid loot lists
  (`AtlasLootClassic_DungeonsAndRaids`, version v1.7.1, as `tools/read_atlasloot.py` reads them into
  `tools/atlasloot.json`): which items each boss, rare, named creature and the trash of each dungeon
  and raid drop. Only those facts are used (an item ID under a creature; no code, text, layout or
  drop rates), and only to fill gaps: an item none of the other sources puts in that dungeon is
  added without a chance, one they place on another boss stays there, and the items of a list
  AtlasLoot gives no boss for go to the raid's Shared loot, unless the other sources put them on a
  boss. AtlasLoot Forever is licensed under the GNU General Public License, version
  2; it is credited here and it comes out with `tools/build_data.py --no-atlasloot`.

- **NeedRoll** (https://www.curseforge.com/wow/addons/needroll), its map pins, as OpenMap's data
  holds them: where about 80 bosses stand on their dungeon's map picture, for the bosses neither
  OpenMap nor the game's journals place. Only those facts are used (a boss's floor and its spot on
  the picture; no code, text or pictures). NeedRoll is all rights reserved on CurseForge (its
  package ships a GPL-3.0 licence file), so it is credited here and it comes out if its author asks:
  `tools/build_data.py --no-needroll`.

- **The game client's tables** (DB2, WoW Forever's newest build; the data's files name theirs),
  read through wago.tools: dungeons, encounters, items, item sets and their bonuses, professions
  and recipes, factions, holidays, and the names of all of them in the game's ten languages
  (`Data/Names`). The rows the server adds or changes by hotfix (encounters, items, recipes'
  reagents) come from a game install's caches and from the hotfix caches raidbots verifies and keeps
  (https://www.raidbots.com/api/dbcache/verified; `tools/read_hotfixes.py`, `tools/hotfixes.json`). Where in the world each dungeon floor's picture lies
  (`UiMapAssignment`, which WoW Forever's client lacks for dungeons): MoP Classic's tables (build
  5.5.4.71317), which frame the same pictures.

- **LibForeverProfessions** (https://github.com/Danpiel/LibForeverProfessions), embedded in
  `Libs/LibForeverProfessions`: the professions' recipes, made by this addon's own build from the
  sources above (without QuestieDB's traces, which `Data/Professions.lua` adds back). MIT licence,
  copyright (c) 2026 Danpiel; its NOTICE.md credits its sources.

- **LibForeverFactions** (https://github.com/Danpiel/LibForeverFactions), embedded in
  `Libs/LibForeverFactions`: the factions, their groups, what their standings reward, the
  quartermasters and the factions' names in the game's languages, made by this addon's own build
  from the sources above (without QuestieDB's traces). MIT licence, copyright (c) 2026 Danpiel; its
  NOTICE.md credits its sources.

- **LibForeverLoot** (https://github.com/Danpiel/LibForeverLoot), embedded in `Libs/LibForeverLoot`:
  the dungeons and raids, their bosses and what each drops, made by this addon's own build from the
  sources above (without QuestieDB's traces and NeedRoll's places, which `Data/Instances.lua` adds
  back). MIT licence, copyright (c) 2026 Danpiel; its NOTICE.md credits its sources.

## Disclaimer

World of Warcraft and Blizzard Entertainment are trademarks or registered trademarks of Blizzard
Entertainment, Inc. in the U.S. and/or other countries. dLootTable is not made, endorsed or
supported by Blizzard Entertainment. Names, ids and numbers describe the game for players; the
game's own text (names and titles) is Blizzard's, and neither this addon's licence nor its sources'
cover it. The pictures of the dungeons' floors in `Media/Maps` are Blizzard's maps from the game's
files (the classic clients' world map tiles, fetched through wago.tools and made smaller by
`tools/build_maps.py`), there because WoW Forever's client can't draw them: they are Blizzard
Entertainment's, and neither this addon's licence nor its sources' cover them. So are four of the
addon's own maps of WoW Forever's dungeons (`own_2959_1`, `own_2998_1`, `own_2999_1`, `own_3065_1`),
put together from the game's minimap pictures by `tools/build_own_maps.py` with OpenMap's tools, and
the two of The Barrow Deeps (`own_3052_1`, `own_3052_2`), joined by `tools/stitch_minimap.py` from the
minimap in a player's own screenshots; the
other `own_*` ones are sketches the script draws from where creatures were fought and seen in EG
Link's data (CC BY 4.0, above), made by Danpiel. Every other picture
the addon shows is drawn from the client.

## Additional encounter evidence (2026-12-18)

- [Method raid loot tables](https://www.method.gg/wow-forever/all-wow-forever-phase-1-raid-loot-hyjal-summit-the-barrow-deeps-and-onyxias-lair), [Umbral Market](https://umbralmarket.com/forever/guides/barrow-deeps/umbrinoth) and [Forever Discoveries](https://www.curseforge.com/wow/addons/forever-discoveries/files/10377457) for encounter and item IDs. [Ravus and Darlissa](https://umbralmarket.com/forever/guides/barrow-deeps/ravus-and-darlissa) share encounter 3485.
- [Zockify](https://www.zockify.com/forever/raids/onyxias-lair/) and [WoW Forever KB](https://github.com/gBlaku/wow-forever-kb) for the Onyxia quest drop. No Classic rates imported.
- Forever Drop Tables contributors, https://github.com/valcheffnet/DropTables and Everloot contributors, https://everloot.app. The two recipe associations (3670 → 252792 and 10082 → 254038) are filtered from corpse observations with counts and rates removed. These data remain under [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/). Everloot is a subset of the shared data and is never added a second time.
