# NOTICE

dLootTable is licensed under the GNU General Public License, version 3 (`LICENSE`). Its tables in
`Data/` are built by `tools/build_data.py` from the sources below; each keeps its own licence.

## Data sources

- **EG Link.** Loot windows, drops and drop chances seen in WoW Forever, creatures' places,
  encounters (and where they were fought: the places of the bosses OpenMap has none for; the bosses
  the client's tables don't have yet), vendors,
  trainers and creatures' looks (the bosses' portraits): EG Link output: World of Warcraft: Forever
  (https://github.com/JIVESCORP/eg-link-output-wowf). Data from Efficient Games
  (https://efficient.games), licensed under CC BY 4.0
  (https://creativecommons.org/licenses/by/4.0/). Changes: counts summed across client builds,
  reduced to each boss's items and chances, and combined with the sources below.
- **forever-db** (the Polestar quest data, https://github.com/fitzforge/polestar), GPL-3.0:
  quests, their chains, starts, ends and objectives, NPCs, objects and their places. It credits in
  turn EG Link (CC BY 4.0), CMaNGOS classic-db (GPL-3.0), VMaNGOS values through pfQuest and
  Factoruide data (GPL-2.0-or-later), ForeverTDB (GPL-2.0), QuestieDB and the game client's tables.
- **pfQuest** (https://github.com/shagu/pfQuest): the classic loot tables' chances (`items.lua`,
  `refloot.lua`, values from VMaNGOS), shown with `~` until WoW Forever's own are seen. MIT licence:

      MIT License

      Copyright (c) 2017-2021 Eric Mauser (Shagu)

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
  (`.contrib/.db/forever`, dungeons and raids, PvP): the items listed under the bosses of WoW
  Forever's own content (the new raids, the new dungeons) and the creatures it names for them, for
  the bosses no classic table has, shown without a chance until WoW Forever's are seen; the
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

- **NeedRoll** (https://www.curseforge.com/wow/addons/needroll), its map pins, as OpenMap's data
  holds them: where about 80 bosses stand on their dungeon's map picture, for the bosses neither
  OpenMap nor the game's journals place. Only those facts are used (a boss's floor and its spot on
  the picture; no code, text or pictures). NeedRoll is all rights reserved on CurseForge, so it is
  credited here and it comes out if its author asks: `tools/build_data.py --no-needroll`.

- **The game client's tables** (DB2, WoW Forever's newest build; the data's files name theirs),
  read through wago.tools: dungeons, encounters, items, item sets and their bonuses, professions
  and recipes, factions, holidays, and the names of all of them in the game's ten languages
  (`Data/Names`). The rows the server adds or changes by hotfix (encounters, items) come from a game
  install's caches and from the hotfix caches raidbots verifies and keeps
  (https://www.raidbots.com/api/dbcache/verified; `tools/read_hotfixes.py`, `tools/hotfixes.json`). Where in the world each dungeon floor's picture lies
  (`UiMapAssignment`, which WoW Forever's client lacks for dungeons): MoP Classic's tables (build
  5.5.4.71317), which frame the same pictures.

## Disclaimer

World of Warcraft and Blizzard Entertainment are trademarks or registered trademarks of Blizzard
Entertainment, Inc. in the U.S. and/or other countries. dLootTable is not made, endorsed or
supported by Blizzard Entertainment. Names, ids and numbers describe the game for players; the
game's own text (names and titles) is Blizzard's, and neither this addon's licence nor its sources'
cover it. The pictures of the dungeons' floors in `Media/Maps` are Blizzard's maps from the game's
files (the classic clients' world map tiles, fetched through wago.tools and made smaller by
`tools/build_maps.py`), there because WoW Forever's client can't draw them: they are Blizzard
Entertainment's, and neither this addon's licence nor its sources' cover them. Every other picture
the addon shows is drawn from the client.
