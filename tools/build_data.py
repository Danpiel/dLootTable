#!/usr/bin/env python3
# Builds dLootTable's data, Data/*.lua, from open sources (tools/README.md lists them, NOTICE.md
# credits them):
#   - the game client's tables (wago.tools; the newest build it has, sources.newest_build, or the one
#     --build names): dungeons and their wings, bosses and their names in every language, items,
#     factions, professions, holidays;
#   - EG Link output (CC BY 4.0): loot players saw drop in WoW Forever, the creatures each boss
#     encounter is and where creatures were fought, vendors and their prices, the server's quest
#     records (titles, levels, objectives, rewards, who offered and took them), the creatures' and
#     objects' names and where players saw them, and the bosses players fought that neither the
#     client nor tools/hotfixes.json has yet;
#   - OpenMap (MIT): Blizzard's map tiles of each dungeon floor and where its bosses are, with the
#     places it took from NeedRoll's map pins (all rights reserved; the facts only, credited,
#     --no-needroll leaves them out);
#   - AllTheThings' WoW Forever database (MIT): what each boss drops (the items no one has seen drop
#     yet, chances not known), the creatures of the new raids' bosses; the quests: who gives each and
#     where, the quests before it, its classes and side; what vendors and the battlegrounds'
#     quartermasters sell, the Premier PvP gear and its honor, and the classes of the sets whose
#     pieces the client doesn't tie to one;
#   - QuestieDB's WoW Forever item traces (no licence; the facts only, credited, --no-questie leaves
#     them out): which creatures and objects players saw each item drop from, no counts;
#   - AtlasLoot Forever (GPL-2.0; the facts only, credited, --no-atlasloot leaves them out), as
#     tools/read_atlasloot.py took them into tools/atlasloot.json: the items each boss, rare, named
#     creature and instance's trash drop, chances not known (the new instances' trash above all, which
#     few players have seen drop), where the other sources have none of them; the exports leave it
#     out unless --atlasloot names the file (LibForeverLoot's workflow does, crediting it in its
#     NOTICE.md);
#   - tools/hotfixes.json (tools/read_hotfixes.py, from a game install's caches or raidbots' copy of
#     them): the encounters the server adds by hotfix, the new raids' bosses, which the client build's
#     tables lack, the items it adds or changes, and the recipes' reagents it changes;
#   - Chain Reaction's game data (MIT; cr.danpiel.net's export, laid out as EG Link's output; --crdata,
#     --no-crdata leaves it out): what the guild's players' Chain Reaction Companion recorded in WoW
#     Forever. It never takes away or changes what the client's tables, the hotfixes or EG Link say:
#     its loot windows, drops and kills add to EG Link's counts, and the rest fills in only what they
#     leave out (an encounter no one else fought, a giver or a vendor no one else saw, the reagents and
#     skill colours of a recipe the tables have none of). Only WoW Forever's builds that wago.tools
#     lists, and only items, spells, encounters and maps the client's tables and the hotfixes know.
# No private-server emulator's data (CMaNGOS, VMaNGOS, TrinityCore) goes in, nor anything built from
# it (pfQuest's database, forever-db): no classic loot tables, no classic quest database.
#
# --export FILE writes the dungeons, raids and their bosses' loot as JSON instead, and where else each
# item and recipe drops (creatures, chests: LibForeverLoot's data, github.com/Danpiel/LibForeverLoot,
# where the addon's Instances.lua takes them from: the addon's own Data/Instances.lua is only what its
# build adds to the library's, tools/instances.py);
# --export-professions FILE the professions, their recipes and where the recipes come from
# (LibForeverProfessions' data, github.com/Danpiel/LibForeverProfessions);
# --export-factions FILE the factions, what their standings give and the quests that give reputation
# (LibForeverFactions' data, github.com/Danpiel/LibForeverFactions);
# --export-quests FILE every quest: who gives and takes it, the quests before it, what it asks for and gives
# (LibForeverQuests' data, github.com/Danpiel/LibForeverQuests).
#
# usage: python tools/build_data.py --cache <dir>   (tools/fetch_sources.sh fills <dir> first)
#        python tools/build_data.py --cache <dir> --no-questie --no-needroll --export loot.json
#        python tools/build_data.py --cache <dir> --no-questie --no-needroll --export-professions professions.json
#        python tools/build_data.py --cache <dir> --no-questie --no-needroll --export-factions factions.json
#        python tools/build_data.py --cache <dir> --no-questie --no-needroll --export-quests quests.json
import argparse
import collections
import math
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import json  # noqa: E402
import instances  # noqa: E402
import luaout  # noqa: E402
from read_hotfixes import Names as names_creature  # noqa: E402
from sources import (ATT, ERA_BUILD, LOCALES, AtlasLoot, CRData, EGLink, GameCaches, OpenMapData, QuestieTraces,  # noqa: E402
                     Wago, map_frames, newest_build, on_frame)

REPO = os.path.dirname(HERE)
DATA = os.path.join(REPO, "Data")
OWN_MAPS = os.path.join(os.path.dirname(os.path.abspath(__file__)), "own_maps.json")

# (main fills in the client build)
GENERATED = "Generated by tools/build_data.py (client build %s); regenerate rather than edit."

# An item many creatures out in the open world drop is a world drop, not a boss's: left off a boss
# unless players saw it drop there often (often enough to tell it from luck: a single drop in a
# handful of kills says nothing).
WORLD_DROPPERS = 6
WORLD_KEEP_CHANCE = 10.0
WORLD_KEEP_DROPS = 3
# WoW Forever's own items have IDs from here on; the classic game's are below.
FOREVER_ITEMS = 200000
# An item an instance's trash drops is the trash's (its own list), not a boss's: left off a boss
# unless AllTheThings lists it for the boss, or players saw it drop there this often.
TRASH_KEEP_DROPS = 3
# The group loot rolls' chances replace the loot windows' once an encounter has been rolled on this often.
OBSERVED_ENOUGH = 10
# LibForeverLoot's drops (export): the creatures and objects listed for an item, those with a chance first,
# the surest of a high chance first (the lower end of the chance's 95% Wilson interval: one drop in one kill
# isn't 100%); more than that, and the item says how many drop it in all. A chance is given from this many
# loot windows of the creature or object on; below that it has been seen dropping, its chance not known (0).
DROPS_LISTED = 5
DROPS_SEEN = 10
# The server's quest flags (EG Link's quest records): daily, weekly.
QUEST_REPEATS = 0x1000 | 0x8000
# (the one of them that starts again every week)
QUEST_WEEKLY = 0x8000
# QuestInfo -> the kinds of LibForeverQuests' quests (1 Elite: the game's quest log says Group).
QUEST_KINDS = {1: "group", 41: "pvp", 62: "raid", 81: "dungeon"}
# A quest's title nobody plays: Blizzard's placeholders ("<UNUSED>", "<nyi> <TXT>...", "<TEST>...", "REUSE").
QUEST_PLACEHOLDER = re.compile(r"<(unused|nyi|txt|test)>|^reuse\b|\btest quest\b", re.I)
# What AllTheThings' authors add to a quest's title in its comment, the only title of a quest EG Link has no
# record of: one the game no longer has ("(removed)", "(Before 2015)"), and who it's for ("[Horde - Orc]").
QUEST_GONE = re.compile(r"\((removed|before \d{4})\)", re.I)
QUEST_ASIDE = re.compile(r"\s*\[[^\]]*\]\s*$")
# EG Link's quest objectives -> the kinds Quests.lua keeps.
EG_OBJECTIVES = {"monster": "kill", "item": "item", "gameObject": "object", "talkTo": "talk"}

# Encounters that are several creatures (or a chest), by the creatures' names in the game's tables.
ENCOUNTER_CREATURES = {
    "The Seven": ["Anger'rel", "Doom'rel", "Dope'rel", "Gloom'rel", "Hate'rel", "Seeth'rel", "Vile'rel"],
    "Ring of Law": ["Anub'shiah", "Eviscerator", "Gorosh the Dervish", "Grizzle", "Hedrum the Creeper", "Ok'thor the Breaker"],
    "The Vault": ["Watchman Doomgrip"],
    "Silithid Royalty": ["Lord Kri", "Princess Yauj", "Vem"],
    "Twin Emperors": ["Emperor Vek'lor", "Emperor Vek'nilash"],
    "The Four Horsemen": ["Thane Korth'azz", "Lady Blaumeux", "Highlord Mograine", "Sir Zeliek"],
    "Edge of Madness": ["Gri'lek", "Hazza'rah", "Renataki", "Wushoolay"],
    "Jarien and Sothos": ["Jarien", "Sothos"],
    "High Inquisitor Whitemane": ["High Inquisitor Whitemane", "Scarlet Commander Mograine"],
    "The Lost Dwarves": ["Baelog", 'Eric "The Swift"', "Olaf"],
    # (the loot is on the vehicle, which the encounter doesn't name)
    "Sneed": ["Sneed's Shredder", "Sneed"],
    # (the encounter's name isn't the creature's)
    "Kirtonos": ["Kirtonos the Herald"],
    "Ras Frostwhisperer": ["Ras Frostwhisper"],
    "Geilhast": ["Gelihast"],
}
# Creatures fought in another boss's encounter with a corpse and loot of their own, listed apart (a
# named entry, rares_and_trash). The encounter's group loot rolls are every corpse's, so what such a
# creature drops (its corpse, AllTheThings' list for it) isn't taken from the rolls for the boss unless
# the boss's own corpse drops it too: once Rend's encounter had been rolled on often enough, Gyth's
# loot went to Rend and Gyth's entry with it (2026-12-17).
OWN_CORPSES = {
    "Warchief Rend Blackhand": ["Gyth"],
}
ENCOUNTER_OBJECTS = {
    "Majordomo Executus": ["Cache of the Firelord"],
    "The Four Horsemen": ["Four Horsemen Chest"],
    "The Vault": ["Secret Safe"],
    "The Seven": ["Chest of The Seven"],
    "The Lost Dwarves": ["Baelog's Chest"],
}
# Chests that aren't an encounter's, listed as one more boss after the encounter they follow, by the
# objects' names in the game's tables: Dire Maul's tribute run (King Gordok killed with his guards
# alive; WoW Forever has a chest of its own for each count of them).
CHESTS = {
    "Tribute run": ("King Gordok", ["Gordok Tribute"]),
}
# The creatures of encounters the server adds by hotfix that the client's creature cache has no name
# for, so that none is found by the encounter's name: the Barrow Deeps' bosses, by their names in
# AllTheThings' data (Amethrax, Elder Tangleclaw) and in the hotfix's ruRU rows (Аметракс,
# Старейшина Чащекоготь).
HOT_ENCOUNTER_CREATURES = {
    3484: [259907],
    3486: [259904],
    3485: [259905, 259906],  # Ravus and Darlissa: Torment of the Sayaad
    3490: [259912],
    3488: [259913],
}
# The chests a raid boss's loot is in rather than on its corpse, by their object IDs, as AllTheThings
# lists them apart from the boss: Del'lynar's Effects (the object's own data in the game's cache names
# encounter 3487) and Sonya Darkhallow's Cache of the Warden (her glaive, signet and the leggings' tokens).
RAID_CHESTS = {
    3487: [665113],
    3490: [651023],
}
# Supplemental encounter-to-item evidence, 2026-12-18. IDs only, no estimated rates.
# https://www.method.gg/wow-forever/all-wow-forever-phase-1-raid-loot-hyjal-summit-the-barrow-deeps-and-onyxias-lair
# https://umbralmarket.com/forever/guides/barrow-deeps/ravus-and-darlissa
# https://umbralmarket.com/forever/guides/barrow-deeps/umbrinoth
# https://www.curseforge.com/wow/addons/forever-discoveries/files/10377457
# Onyxia: raid guide above, Zockify and the Forever KB item-source index.
# https://www.zockify.com/forever/raids/onyxias-lair/
# https://gblaku.github.io/wow-forever-kb/api/item_sources.json
RAID_DROPS = {
    1084: [18705],
    3340: [278499],
    3341: [278540],
    3342: [278223, 278323],
    3343: [278393],
    3347: [278392, 278408, 278446, 278458, 278459, 278460],
    3348: [278444, 278448, 278476, 278507],
    3349: [278478, 278486, 278487, 278488, 278495, 280205, 280208, 280209, 280210, 280211],
    3485: [278916, 278964, 278965, 278966, 278967, 278968, 278969, 279034, 279035, 279036, 279498],
    3487: [278937, 278941, 278975],
    3488: [278913, 278946, 278988, 278985, 278951, 278924],
    3490: [269027, 278977, 278981, 279037, 279038, 279039],
}

# Forever Drop Tables contributors and Everloot contributors, CC BY-SA 4.0.
# https://github.com/valcheffnet/DropTables/blob/HEAD/data/shared.json (see NOTICE.md).
# Two or more corpse reports per recipe on 2026-12-17. Raw rates intentionally omitted.
OBSERVED_RECIPES = {3670: [252792], 10082: [254038]}

# What AllTheThings lists under the wrong boss, by what players saw: (the encounter it's under, the one
# it belongs to, creatures, items). Basaltus is fought with Vaelorian in Hyjal Summit's Time-Lost Battalion,
# not in the Council of Thorns: EG Link has him dying next to Vaelorian, 860 yards from the Council, in
# raids that never killed the Council. Both items dropped from Vaelorian (Questie's traces), and
# AtlasLoot lists them for the Battalion too.
ATT_MOVED = [
    (3347, 3339, [250080], [278259, 278269]),
]
# Encounters in the game's tables that aren't a boss to show.
SKIP_ENCOUNTERS = {"The Molten Core"}
# Season of Discovery's instances, still in the group finder's tables but not in WoW Forever, and the
# group finder difficulties WoW Forever has (Season of Discovery's own are left out with them).
SOD_MAPS = {2784, 2789, 2791, 2804, 2832, 2856, 2875}
# The classic raids still in the group finder's tables that WoW Forever hasn't opened: Molten Core,
# Blackwing Lair, Zul'Gurub, the Ruins and the Temple of Ahn'Qiraj, Naxxramas (no player has fought
# there, and AllTheThings' WoW Forever database has them commented out).
CLOSED_MAPS = {409, 469, 309, 509, 531, 533}
DIFFICULTIES = {1, 9, 148}
LEVEL_CAP = 60
# The open world's raid bosses, listed as one more raid.
WORLD_BOSSES = ["Azuregos", "Lord Kazzak", "Ysondre", "Lethon", "Emeriss", "Taerar"]
# Bosses OpenMap hasn't placed on a floor, or only by NeedRoll's pin (--no-needroll leaves those out, as
# the libraries' builds do), so whose wing it can't tell, and rares fought nearer to another wing's boss
# than to one of their own: the wing they're fought in.
WING_OF = {
    "Warchief Rend Blackhand": "Upper Blackrock Spire",
    "The Beast": "Upper Blackrock Spire",
    "General Drakkisath": "Upper Blackrock Spire",
    "Gyth": "Upper Blackrock Spire",
    "Solakar Flamewreath": "Upper Blackrock Spire",
    "Skul": "Stratholme (Main Gate)",
    "Tsu'zee": "Dire Maul (West)",
    "Lord Valthalak": "Upper Blackrock Spire",
    "Mor Grayhoof": "Lower Blackrock Spire",
    "Isalien": "Dire Maul (East)",
    "Lord Hel'nurath": "Dire Maul (West)",
    "Black Guard Swordsmith": "Stratholme (Service Gate)",
    "Crimson Hammersmith": "Stratholme (Main Gate)",
    "Jarien and Sothos": "Stratholme (Main Gate)",
    "Ezra Grimm": "Stratholme (Main Gate)",
    # (fought a few yards from Pyroguard Emberseer, but by the map's yards nearer to a boss of Lower
    # Blackrock Spire: the two wings overlap on the map)
    "Jed Runewatcher": "Upper Blackrock Spire",
}

# Professions with recipes (SkillLine IDs; WoW Forever's own child lines fold into these).
PROFESSIONS = [171, 164, 333, 202, 165, 186, 197, 185, 129]
STANDING = {0: 1, 1: 2, 2: 3, 3: 4, 4: 5, 5: 6, 6: 7, 7: 8}   # ItemSparse.MinReputation -> the game's standing (1 Hated .. 8 Exalted)
NEUTRAL = 4
# The battlegrounds' factions, by the battleground's map: (the Alliance's, the Horde's).
PVP_FACTIONS = {489: (890, 889), 529: (509, 510), 30: (730, 729), 2997: (2799, 2798)}
HONOR = 1792
# The PvP ranks' titles each side's rank rewards are named by (Knight-Captain's Silk Tunic, Legionnaire's
# Silk Tunic), and the sides' own names (Insignia of the Alliance): the client's tables give those items no
# side (ItemSparse.AllowableRace is -1, the server keeps it). Sergeant is both sides' rank 3.
PVP_TITLES = {
    1: ["Private", "Corporal", "Master Sergeant", "Sergeant Major", "Knight", "Knight-Lieutenant", "Knight-Captain",
        "Knight-Champion", "Lieutenant Commander", "Commander", "Marshal", "Field Marshal", "Grand Marshal"],
    2: ["Scout", "Grunt", "Senior Sergeant", "First Sergeant", "Stone Guard", "Blood Guard", "Legionnaire", "Centurion",
        "Champion", "Lieutenant General", "General", "Warlord", "High Warlord"],
}
PVP_SIDE_WORDS = {1: "Alliance", 2: "Horde"}
# (the rank 3 cloaks, whose title both sides have: the Alliance's quartermasters sell the cape, the Horde's
# the cloak)
PVP_NAMES = {"Sergeant's Cape": 1, "Sergeant's Cloak": 2}
# (a title at the start of a word, not inside another: Champion's in Knight-Champion's isn't the Horde's)
PVP_TITLE_RE = re.compile(r"(?<![\w'-])(%s)'s\b|\b(Alliance|Horde)\b" % "|".join(
    re.escape(t) for t in sorted((t for ts in PVP_TITLES.values() for t in ts), key=len, reverse=True)))
PVP_TITLE_SIDE = dict({t: s for s, ts in PVP_TITLES.items() for t in ts}, **{w: s for s, w in PVP_SIDE_WORDS.items()})
# The class bits WoW Forever has, all of them (1 Warrior .. 1024 Druid; 32, the Death Knight's, not).
ALL_CLASSES = 1 | 2 | 4 | 8 | 16 | 64 | 128 | 256 | 1024
# (a boss fought where floors lie one over another: on the floor of a boss placed this many yards
# from it, at most)
NEAR_BOSS = 15
# The races WoW Forever's characters can be (ChrRaces IDs): the classic eight and the Skyborne, the High
# Order's (95, Alliance) and the Windshapers' (96, Horde); and its classes (ChrClasses IDs).
FOREVER_RACES = [1, 2, 3, 4, 5, 6, 7, 8, 95, 96]
FOREVER_CLASSES = [1, 2, 3, 4, 5, 7, 8, 9, 11]
# The reputation each standing starts at (1 Hated .. 8 Exalted; Exalted ends at 42999), and the names
# AllTheThings gives the standings.
STANDING_FLOOR = {1: -42000, 2: -6000, 3: -3000, 4: 0, 5: 3000, 6: 9000, 7: 21000, 8: 42000}
STANDING_NAMES = {"HATED": 1, "HOSTILE": 2, "UNFRIENDLY": 3, "NEUTRAL": 4, "FRIENDLY": 5, "HONORED": 6,
                  "REVERED": 7, "EXALTED": 8}
# Faction.Flags: a track that isn't a reputation (PvP Rank Points, the Legacy Track, test rows).
# Faction.ReputationFlags: at war, hidden from the reputation window.
FACTION_TRACK = 0x40
REP_AT_WAR, REP_HIDDEN = 0x2, 0x4
DARKMOON_TICKET = 515

# Seasonal quests (QuestSort 22) by the words of their titles and text: which holiday (HolidayNames ID).
SEASONAL_WORDS = [
    (14, r"winter veil|greatfather|smokywood|metzen|wondervolt|gaily wrapped|snowball|mistletoe|present|gift"),
    (16, r"hallow|wickerman|headless|candy bucket|masked orphan|trick or treat|costume"),
    (17, r"harvest festival|harvest"),
    (13, r"children'?s week|orphan"),
    (15, r"noblegarden|brightly colored egg|spring rabbit"),
    (9, r"love is in the air|adoration|lovely|valentine|crushing the crown|dearest|dangerous love"),
    (12, r"fireworks"),
    (6, r"extravaganza|master angler|tastyfish"),
    (11, r"midsummer|bonfire|flame of|torch tossing"),
    (18, r"lunar|elune|moonglow|elders?\b|lunar festival"),
]
SORT_HOLIDAY = {366: 18, 369: 11, 364: 1}   # QuestSort -> HolidayNames (Lunar Festival, Midsummer, Darkmoon Faire)


# The slot an enchantment goes on, from its spell's SpellEquippedItems row (the item class it
# needs, and the subclasses or inventory types as bit masks), as the game's INVTYPE name:
# INVTYPE_WEAPON for any weapon, INVTYPE_2HWEAPON for two-handed ones only, INVTYPE_RANGED for
# bows, guns and crossbows, INVTYPE_SHIELD for shields. None when the row names no slot.
INVTYPES = {1: "HEAD", 2: "NECK", 3: "SHOULDER", 4: "BODY", 5: "CHEST", 6: "WAIST", 7: "LEGS", 8: "FEET",
            9: "WRIST", 10: "HAND", 11: "FINGER", 12: "TRINKET", 13: "WEAPON", 14: "SHIELD", 15: "RANGED",
            16: "CLOAK", 17: "2HWEAPON", 18: "BAG", 19: "TABARD", 20: "CHEST", 21: "WEAPONMAINHAND",
            22: "WEAPONOFFHAND", 23: "HOLDABLE", 24: "AMMO", 25: "THROWN", 26: "RANGEDRIGHT", 27: "QUIVER",
            28: "RELIC"}
WEAPONS_1H = (0, 4, 7, 13, 15)          # one-handed axes, maces, swords, fist weapons, daggers
WEAPONS_RANGED = (2, 3, 16, 18, 19)     # bows, guns, thrown, crossbows, wands
SHIELDS = 6                             # the armour subclass


def enchant_slot(row):
    if not row:
        return None
    cls, subs, invs = int(row["EquippedItemClass"]), int(row["EquippedItemSubclass"]), int(row["EquippedItemInvTypes"])
    if cls == 2:
        if subs and not any(subs & (1 << s) for s in WEAPONS_1H):
            if all(subs & (1 << s) == 0 or s in WEAPONS_RANGED for s in range(32)):
                return "INVTYPE_RANGED"
            return "INVTYPE_2HWEAPON"
        return "INVTYPE_WEAPON"
    if cls == 4:
        for inv in sorted(INVTYPES):
            if invs & (1 << inv):
                return "INVTYPE_" + INVTYPES[inv]
        if subs & (1 << SHIELDS):
            return "INVTYPE_SHIELD"
    return None


def enchant_slots(row):
    """every slot an enchantment goes on, as enchant_slot names them: an armor kit's chest, legs, hands
    and feet, an arcanum's head and legs"""
    if not row or int(row["EquippedItemClass"]) != 4 or not int(row["EquippedItemInvTypes"]):
        slot = enchant_slot(row)
        return [slot] if slot else []
    invs = int(row["EquippedItemInvTypes"])
    out = []
    for inv in sorted(INVTYPES):
        slot = "INVTYPE_" + INVTYPES[inv]
        if invs & (1 << inv) and slot not in out:
            out.append(slot)
    return out


# What a profession's item or enchantment raises, for the groups its pages sort them into (the keys
# are Views/Common.lua's STATS): a piece of gear's own stats (ItemSparse's, by the share of its
# budget each takes), what an item does when worn, on a hit or used, or the enchantment (a weapon
# oil's too), and the spells those trigger. Auras by SpellEffect.EffectAura (and its misc value: the
# stat, the school mask); an enchantment's parts by kind (1 a proc, 2 weapon damage, 3 a spell while
# worn, 4 a resistance, 5 a stat of ItemStat's kinds).
SCHOOLS = {2: "holy", 4: "fire", 8: "nature", 16: "frost", 32: "shadow", 64: "arcane"}
STAT_OF = {0: "str", 1: "agi", 2: "sta", 3: "int", 4: "spi", -1: "stats"}
ITEM_MODS = {1: "health", 3: "agi", 4: "str", 5: "int", 6: "spi", 7: "sta", 12: "defense", 13: "dodge", 14: "parry",
             15: "block", 31: "hit", 32: "crit", 38: "ap", 39: "ap", 41: "heal", 42: "sp", 43: "mregen", 45: "sp",
             46: "hregen", 50: "armor", 51: "res_fire", 52: "res_frost", 53: "res_holy", 54: "res_shadow",
             55: "res_nature", 56: "res_arcane", 84: "sp_holy", 85: "sp_fire", 86: "sp_nature", 87: "sp_frost",
             88: "sp_shadow", 89: "sp_arcane", 90: "skill", 91: "skill", 92: "skill", 96: "skill", 98: "skill",
             112: "skill", 113: "skill", 114: "skill", 117: "skill", 127: "slay", 128: "slay", 131: "slay"}
RESISTANCES = {0: "armor", 1: "res_holy", 2: "res_fire", 3: "res_nature", 4: "res_frost", 5: "res_shadow", 6: "res_arcane"}
AURAS = {3: "damage", 8: "hp", 10: "threat", 15: "proc", 16: "stealth", 17: "detect", 18: "stealth", 19: "detect",
         20: "hregen", 21: "mregen", 24: "mp", 30: "skill", 31: "speed", 34: "health", 35: "mana", 39: "immune",
         42: "proc", 44: "detect", 45: "detect", 47: "parry", 49: "dodge", 51: "block", 52: "crit", 54: "hit",
         55: "hit", 57: "crit", 58: "water", 59: "slay", 65: "haste", 77: "immune", 82: "water", 84: "hregen",
         98: "skill", 99: "ap", 102: "slay", 104: "water", 124: "ap", 130: "speed", 131: "slay", 135: "heal",
         138: "haste", 140: "haste", 154: "stealth", 161: "hregen", 180: "slay", 192: "haste", 240: "hit",
         290: "crit", 342: "haste", 418: "mana", 674: "armor"}
TRIGGER_AURAS = (23, 226, 227)          # periodic triggers: what the spell they cast does
AURA_EFFECTS = (6, 35, 65, 119, 128, 143, 174)


def school_of(mask):
    """one school's name, or None for all of them (or none known)"""
    return SCHOOLS.get(mask) if mask & 126 != 126 else None


# What an enchantment gives, with amounts (LibForeverProfessions' "amounts"; its README lists the
# keys): SpellItemEnchantment's own stats (kind 5, by ItemStat: these, the ones WoW Forever's
# enchantments use), resistances (4) and weapon damage (2), and the auras of the spell it casts
# while worn (kind 3, as most of this client's enchantments are), by SpellEffect.EffectAura and its
# misc value. A proc (kind 1), a use spell (7) and an aura with no amount to it (a proc trigger, an
# immunity, a dummy) are not amounts: the build reports them.
STAT_KEYS = ("str", "agi", "sta", "int", "spi")
AMOUNT_MODS = {0: ("mana",), 1: ("health",), 3: ("agi",), 4: ("str",), 5: ("int",), 6: ("spi",), 7: ("sta",),
               12: ("defense",), 38: ("ap", "rap"), 39: ("rap",), 41: ("heal",), 42: ("sp",), 43: ("mp5",),
               45: ("sp", "heal"), 51: ("res_fire",), 52: ("res_frost",), 53: ("res_holy",), 54: ("res_shadow",),
               55: ("res_nature",), 56: ("res_arcane",), 84: ("sp_holy",), 85: ("sp_fire",), 86: ("sp_nature",),
               87: ("sp_frost",), 88: ("sp_shadow",), 89: ("sp_arcane",)}
AURA_AMOUNTS = {10: ("threat",), 15: ("thorns",), 31: ("speed",), 34: ("health",), 47: ("parry",), 49: ("dodge",),
                51: ("block",), 52: ("crit",), 54: ("hit",), 55: ("spell_hit",), 57: ("spell_crit",), 65: ("spell_haste",),
                99: ("ap",), 124: ("rap",), 130: ("mount_speed",), 135: ("heal",), 138: ("haste",),
                140: ("ranged_haste",), 154: ("stealth",), 158: ("block_value",), 192: ("haste", "ranged_haste"),
                274: ("block_value",), 290: ("crit",), 319: ("haste",), 342: ("haste", "ranged_haste")}
CREATURE_TYPES = {1: "beast", 2: "dragonkin", 4: "demon", 8: "elemental", 16: "giant", 32: "undead", 64: "humanoid",
                  256: "mechanical"}
SKILL_DEFENSE = 95


def aura_keys(e):
    """what an aura of an enchantment's spell raises: its keys, or None when it is no amount"""
    a, m = int(e["EffectAura"]), int(e["EffectMiscValue_0"])
    if a == 29:
        return list(STAT_KEYS) if m == -1 else ([STAT_KEYS[m]] if 0 <= m < len(STAT_KEYS) else None)
    if a == 13:
        if m & 1 or not m & 126:
            return None
        return ["sp"] if m & 126 == 126 else ["sp_" + SCHOOLS[b] for b in sorted(SCHOOLS) if m & b]
    if a in (22, 674):
        return (["armor"] if m & 1 else []) + ["res_" + SCHOOLS[b] for b in sorted(SCHOOLS) if m & b] or None
    if a == 30:
        return ["defense" if m == SKILL_DEFENSE else "skill_%d" % m] if m > 0 else None
    if a in (35, 85):
        return [{35: "mana", 85: "mp5"}[a]] if m == 0 else None
    if a == 59:
        return ["slay_" + CREATURE_TYPES[b] for b in sorted(CREATURE_TYPES) if m & b] or None
    return list(AURA_AMOUNTS.get(a, ())) or None


def number(text):
    x = float(text or 0)
    return int(x) if x.is_integer() else round(x, 2)


class Stats:
    def __init__(self, wago, spell_effects):
        self.eff = spell_effects
        self.enchants = wago.by_id("SpellItemEnchantment")

    def aura(self, e, depth):
        a, m = int(e["EffectAura"]), int(e["EffectMiscValue_0"])
        if a in (29, 137):
            return [STAT_OF.get(m)]
        if a == 13:
            s = school_of(m)
            return ["weapon" if m == 1 else ("sp_" + s if s else "sp")]
        if a == 85:
            return ["mregen" if m == 0 else None]
        if a == 22:
            s = school_of(m)
            return ["armor" if m == 1 else ("res_" + s if s else "res")]
        if a == 69:
            s = school_of(m)
            return ["res_" + s if s else "absorb"]
        if a in TRIGGER_AURAS and int(e["EffectTriggerSpell"]):
            return self.spell(int(e["EffectTriggerSpell"]), depth + 1)
        return [AURAS.get(a)]

    def spell(self, sid, depth=0):
        out = []
        if depth > 2:
            return out
        for e in sorted(self.eff.get(sid, []), key=lambda x: int(x["EffectIndex"])):
            k = int(e["Effect"])
            if k in AURA_EFFECTS:
                out += self.aura(e, depth)
            elif k in (10, 136):
                out.append("hp")
            elif k in (30, 137):
                out.append({0: "mp", 1: "rage"}.get(int(e["EffectMiscValue_0"])))
            elif k == 38:
                out.append("cure")
            elif k in (53, 54):
                out += self.enchant(int(e["EffectMiscValue_0"]), depth + 1)
            elif k == 2:
                out.append("damage")
            elif k == 64 and int(e["EffectTriggerSpell"]):
                out += self.spell(int(e["EffectTriggerSpell"]), depth + 1)
        return out

    def enchant(self, eid, depth=0):
        en = self.enchants.get(eid)
        out = []
        for k in range(3):
            if not en:
                break
            kind, arg = int(en["Effect_%d" % k]), int(en["EffectArg_%d" % k])
            if kind == 1:
                out.append("proc")
            elif kind == 2:
                out.append("weapon")
            elif kind == 3:
                out += self.spell(arg, depth + 1)
            elif kind == 4:
                out.append(RESISTANCES.get(arg))
            elif kind == 5:
                out.append(ITEM_MODS.get(arg))
        return out

    def amounts(self, eid):
        """an enchantment's effects as SpellItemEnchantment has them ([[kind, arg, points]]), what they give
        as amounts ({ key: amount }, AMOUNT_MODS and aura_keys), and the parts that are no amount (["proc
        20007", ...]); None when the game has no such enchantment"""
        en = self.enchants.get(eid)
        if not en:
            return None
        effects, amounts, rest = [], {}, []

        def add(keys, n, part):
            if not keys or not n:
                rest.append(part)
                return
            for key in keys:
                amounts[key] = amounts.get(key, 0) + n

        for k in range(3):
            kind, arg, points = int(en["Effect_%d" % k]), int(en["EffectArg_%d" % k]), int(en["EffectPointsMin_%d" % k])
            if not kind:
                continue
            effects.append([kind, arg, points])
            if kind == 2:
                add(["weapon"], points, "weapon damage %d" % points)
            elif kind == 4:
                add([RESISTANCES[arg]] if arg in RESISTANCES else None, points, "resistance %d" % arg)
            elif kind == 5:
                add(AMOUNT_MODS.get(arg), points, "stat %d" % arg)
            elif kind == 3:
                auras = sorted(self.eff.get(arg, []), key=lambda x: int(x["EffectIndex"]))
                if not auras:
                    rest.append("spell %d (no effects)" % arg)
                for e in auras:
                    keys = aura_keys(e) if int(e["Effect"]) in AURA_EFFECTS else None
                    add(keys, number(e["EffectBasePointsF"]), "spell %d: aura %s" % (arg, e["EffectAura"])
                        if int(e["Effect"]) in AURA_EFFECTS else "spell %d: effect %s" % (arg, e["Effect"]))
            else:
                rest.append({1: "proc %d", 7: "use spell %d"}.get(kind, "kind %d" % kind + " %d") % arg)
        return effects, {k: v for k, v in sorted(amounts.items()) if v}, rest

    @staticmethod
    def tidy(keys):
        """in order, once each; all stats rather than each of them, healing rather than its spell power,
        all resistances rather than three or more"""
        keys = [k for k in keys if k]
        if len({k for k in keys if k.startswith("res_")}) >= 3:
            keys = ["res" if k.startswith("res_") else k for k in keys]
        if "stats" in keys:
            keys = [k for k in keys if k not in ("str", "agi", "sta", "int", "spi")]
        if "heal" in keys:
            keys = [k for k in keys if k != "sp"]
        out = []
        for k in keys:
            if k not in out:
                out.append(k)
        return out

    def made(self, row, spells, meal=False):
        """what an item raises (row: its ItemSparse row; spells: its (trigger, spell)s), and how many
        of them, first, it's made for: its biggest own stats but stamina (or stamina, alone), all it
        does worn, on a hit or used; a meal's buff, not its eating"""
        share = {}
        for k in range(10):
            key = ITEM_MODS.get(int(row["StatModifier_bonusStat_%d" % k])) if row else None
            if key and int(row["StatPercentEditor_%d" % k]) > 0:
                share[key] = share.get(key, 0) + int(row["StatPercentEditor_%d" % k])
        if "heal" in share:
            share.pop("sp", None)
        own = sorted(share, key=lambda k: (-share[k], k))
        lead = [k for k in own if k != "sta"] or own
        main = [k for k in lead if 2 * share[k] >= share[lead[0]]]
        does = []
        for trigger, sid in spells:
            if trigger == "2":
                does.append("proc")
            elif trigger in ("0", "1"):
                does += self.spell(sid)
        does = self.tidy(does)
        eating = ("hregen", "mregen") if meal else ()
        main = self.tidy(main + ([k for k in does if k not in eating] or does))
        keys = self.tidy(main + own + does)
        return keys, sum(1 for k in keys if k in main)


def norm(s):
    return re.sub(r"[^a-z0-9]+", " ", (s or "").lower()).strip()


def compact(s):
    """a name without its spaces, signs and leading "the": "Dire Maul (East)" and "DireMaulEast" alike"""
    s = re.sub(r"[^a-z0-9]+", "", (s or "").lower())
    return s[3:] if s.startswith("the") and len(s) > 6 else s


# AtlasLoot Forever's names for instances whose name is another (compact) and no map's ID given
ATLASLOOT_NAMES = {"mounthyjal": "hyjalsummit", "barrowdeeps": "barrowdeeps", "onyxiaslair": "onyxiaslair",
                   "templeofatalhakkar": "sunkentemple"}


def words(s):
    return set(norm(s).split()) - {"the", "of", "s"}


def pl_floor(places, mid, name):
    p = places.get(mid, {}).get(name)
    return p[0] if p else None


def affine(points):
    """the map of a player's drawing: (world x, world y) -> (across, down), 0..1, as near as one stretch and
    turn puts the points known on both ([world x, world y, across, down], three or more; least squares)"""
    n = [[sum(p * q for p, q in ((r[i], r[j]) for r in rows)) for j in range(3)]
         for rows in [[(x, y, 1.0) for x, y, _, _ in points]] for i in range(3)]

    def solve(rhs):
        m = [row[:] + [v] for row, v in zip(n, rhs)]
        for c in range(3):
            k = max(range(c, 3), key=lambda r: abs(m[r][c]))
            m[c], m[k] = m[k], m[c]
            m[c] = [v / m[c][c] for v in m[c]]
            for r in range(3):
                if r != c:
                    m[r] = [a - m[r][c] * b for a, b in zip(m[r], m[c])]
        return [row[3] for row in m]

    fits = [solve([sum(r * p[k] for r, p in zip(col, points)) for col in
                   ([p[0] for p in points], [p[1] for p in points], [1.0] * len(points))]) for k in (2, 3)]
    return lambda x, y: tuple(a * x + b * y + c for a, b, c in fits)


def median(values):
    values = sorted(values)
    mid = len(values) // 2
    return values[mid] if len(values) % 2 else (values[mid - 1] + values[mid]) / 2


def race_side(mask):
    """the side a quest record's race mask (hex, EG Link) is for: 1 Alliance, 2 Horde, 0 both or not known.
    The classic races' bits: 1 Human, 4 Dwarf, 8 Night Elf, 64 Gnome; 2 Orc, 16 Undead, 32 Tauren, 128 Troll."""
    try:
        m = int(mask, 16) & 0xff if mask else 0
    except ValueError:
        return 0
    if m and not m & 0xb2:
        return 1
    if m and not m & 0x4d:
        return 2
    return 0


def quest_xp(base):
    """the experience a quest gives, rounded as the server rounds it (EG Link's turn-ins: all but a few of those
    players made near a quest's level paid this, or 3% or 5% more, a buff's)"""
    base = int(base)
    step = 5 if base <= 100 else 10 if base <= 500 else 25 if base <= 1000 else 50
    return (base + step // 2) // step * step


def sure(d, n, z=1.96):
    """how sure a chance of d drops in n loot windows is: the lower end of its 95% Wilson interval, 0..1 (one
    drop in one kill isn't 100%)"""
    if not n:
        return 0.0
    p = min(d, n) / n
    return (p + z * z / (2 * n) - z * math.sqrt(p * (1 - p) / n + z * z / (4 * n * n))) / (1 + z * z / n)


def count(v):
    """a count in Chain Reaction's data: a whole number not below 0, else 0"""
    return v if isinstance(v, int) and not isinstance(v, bool) and v > 0 else 0


def cr_costs(entry):
    """{ standing: copper } of a vendor's entry or a trainer's service in Chain Reaction's data: its costs,
    else at each standing the price its players saw most often (a tie: the higher, as discounts only lower
    a price)"""
    out = {}
    for s, c in (entry.get("costs") or {}).items():
        if str(s).isdigit() and isinstance(c, int) and c >= 0:
            out[int(s)] = c
    if out:
        return out
    for s, prices in (entry.get("prices") or {}).items():
        seen = [(count(n), int(c)) for c, n in (prices or {}).items() if str(c).isdigit() and count(n)]
        if str(s).isdigit() and seen:
            out[int(s)] = max(seen)[1]
    return out


# A recipe's colours as Chain Reaction's players saw them at each skill rank (difficulty[rank][colour]), in
# the order they come as the skill rises: optimal (orange), medium (yellow), easy (green), trivial (grey).
COLOURS = {"optimal": 0, "medium": 1, "easy": 2, "trivial": 3}


def colour_ranks(difficulty):
    """(yellow, grey): the skill rank at which a recipe turns medium and the one at which it turns trivial,
    from difficulty observations, each only where a rank seen in the colour before and one seen in that
    colour are next to each other; (None, None) unless every observation agrees (one colour a rank, never
    an earlier colour at a higher rank)"""
    seen = {}
    for rank, colours in (difficulty or {}).items():
        cs = {COLOURS[c] for c, n in (colours or {}).items() if c in COLOURS and count(n)}
        if not str(rank).isdigit() or not cs:
            continue
        if len(cs) > 1:
            return None, None
        seen[int(rank)] = cs.pop()
    ranks = sorted(seen)
    if any(seen[a] > seen[b] for a, b in zip(ranks, ranks[1:])):
        return None, None

    def turns(colour):
        below = [r for r in ranks if seen[r] < colour]
        at = [r for r in ranks if seen[r] >= colour]
        return at[0] if below and at and at[0] == below[-1] + 1 and seen[at[0]] == colour else None
    return turns(1), turns(3)


class Builder:
    def __init__(self, args):
        cache = args.cache
        self.args = args
        self.cache = cache
        self.wago = Wago(cache, args.build)
        self.build = args.build
        self.eg = EGLink(args.eg or os.path.join(cache, "eg-link"))
        # Chain Reaction's game data (cr.danpiel.net's export): beside EG Link's, never over it
        self.cr = CRData(getattr(args, "crdata", None), cache)
        for line in self.cr.summary():
            print(line)
        # (the creatures' and objects' names, ranks and places: players' game caches and sessions)
        self.caches = GameCaches(self.eg, self.cr)
        self.om = OpenMapData(args.openmap) if args.openmap else None
        self.att = ATT(args.att or os.path.join(cache, "att"))
        self.qt = QuestieTraces(None if args.no_questie else args.questie or os.path.join(cache, "questie"))
        self.questie = not args.no_questie
        self.needroll = not args.no_needroll
        # AtlasLoot Forever's loot lists (tools/read_atlasloot.py): in the addon's data, and in an
        # export only when --atlasloot names the file (LibForeverLoot's does)
        exporting = args.export or args.export_professions or args.export_factions or args.export_quests
        self.al = AtlasLoot(None if args.no_atlasloot or exporting and not args.atlasloot
                            else args.atlasloot or os.path.join(HERE, "atlasloot.json"))
        # the encounters the server adds by hotfix (tools/read_hotfixes.py): the new raids' bosses
        path = os.path.join(HERE, "hotfixes.json")
        self.hot = json.load(open(path, encoding="utf-8")) if os.path.exists(path) else {}
        self.report = []
        self.cr_vendors = set()

    def hot_encounters(self, loc=None):
        """the hotfixed DungeonEncounter rows in a language (None: every language's, English first,
        else the first one's name, its language as lang), as the wago.tools tables give them (strings)"""
        out = {}
        for l, rows in sorted(self.hot.get("DungeonEncounter", {}).items(), key=lambda t: (t[0] != "enUS", t[0])):
            if loc and l != loc:
                continue
            for r in rows:
                if r["ID"] not in out:
                    out[r["ID"]] = dict({k: str(v) for k, v in r.items()}, lang=None if l == "enUS" else l, hot_lang=l)
        return list(out.values())

    def hot_creatures(self, row):
        """the creatures (IDs) named as a hotfixed encounter is, in the creature cache of each language
        the hotfixes have both (its name in that language)"""
        if not row.get("hot_lang"):
            return set()
        out = set()
        for loc, cache in self.hot.get("creatures", {}).items():
            name = next((r["Name_lang"] for r in self.hot.get("DungeonEncounter", {}).get(loc, [])
                         if str(r["ID"]) == str(row["ID"])), None)
            if name:
                out |= {int(c) for c, n in cache.items() if names_creature(n, name)}
        return out

    def encounter_rows(self, loc=None):
        """DungeonEncounter: the client build's rows, and the hotfixed ones it lacks"""
        rows = self.wago.rows("DungeonEncounter", loc)
        have = {r["ID"] for r in rows}
        return rows + [r for r in self.hot_encounters(loc) if r["ID"] not in have]

    def note(self, msg):
        self.report.append(msg)

    # ------------------------------------------------------------------ the game's items
    def read_items(self):
        sparse = self.wago.by_id("ItemSparse")
        item = self.wago.by_id("Item")
        hot = {}
        for data in self.eg.load("item_hotfixes.enUS"):
            for iid, h in data.get("items", {}).items():
                hot[int(iid)] = h
        # (the ItemSparse rows the server sends by hotfix, tools/hotfixes.json: they win over the
        # client build's, and are the only ones of the items its table hasn't)
        fields = ("ItemSet", "MinFactionID", "MinReputation", "ItemLevel", "AllowableClass", "RequiredPVPRank",
                  "RequiredLevel", "InventoryType", "OverallQualityID", "StartQuestID", "RequiredHoliday")
        hot_sparse = {int(k): dict(zip(fields, v)) for k, v in self.hot.get("ItemSparse", {}).items()}
        self.items = {}
        for iid, r in item.items():
            s = sparse.get(iid)
            s = dict({k: int(s[k]) for k in fields}, Display_lang=s["Display_lang"]) if s else None
            if iid in hot_sparse:
                s = dict(s or {}, **hot_sparse[iid])
            h = hot.get(iid) or {}
            # (the server refuses or has removed it: not in the game, whatever the client's files say)
            if h.get("status") in ("removed", "invalid"):
                continue
            self.items[iid] = {
                "q": s["OverallQualityID"] if s else None,
                "cls": int(r["ClassID"]),
                "sub": int(r["SubclassID"]),
                "inv": int(r["InventoryType"]),
                "startQuest": s["StartQuestID"] if s else 0,
                "faction": s["MinFactionID"] if s else 0,
                "rep": s["MinReputation"] if s else 0,
                "pvp": s["RequiredPVPRank"] if s else 0,
                "holiday": s["RequiredHoliday"] if s else 0,
                "ilvl": s["ItemLevel"] if s else 0,
                "level": s["RequiredLevel"] if s else 0,
                "classes": s["AllowableClass"] if s else -1,
                "set": s["ItemSet"] if s else 0,
                "name": (s or {}).get("Display_lang") or h.get("name"),
            }
        # (Chain Reaction's players' games, a later build's over an earlier one's: the English name and the
        # quality of an item the client has a row of but neither the client nor the hotfixes name)
        cr = {}
        for data in self.cr.load("items"):
            for iid, c in (data.get("items") or {}).items():
                if str(iid).isdigit() and isinstance(c, dict):
                    cr.setdefault(int(iid), {}).update({k: c[k] for k in ("name", "quality") if c.get(k) is not None})
        named = rated = 0
        for iid, c in cr.items():
            it = self.items.get(iid)
            if it is None:
                continue
            if not it["name"] and isinstance(c.get("name"), str) and c["name"].strip():
                it["name"] = c["name"].strip()
                named += 1
            q = c.get("quality")
            if it["q"] is None and isinstance(q, int) and not isinstance(q, bool) and 0 <= q <= 7:
                it["q"] = q
                rated += 1
        if cr:
            self.note("Chain Reaction's items: %d read (%d not the client's), names for %d, qualities for %d" % (
                len(cr), sum(1 for i in cr if i not in self.items), named, rated))

    # ------------------------------------------------------------------ who drops what
    def read_loot(self):
        # EG Link: every build's counts added up, the live game's apart from the beta's. A corpse,
        # chest or encounter the live game has records of takes only those: the beta's loot tables
        # weren't all the live game's.
        def tally():
            return {"npc": collections.defaultdict(lambda: {"windows": 0, "items": collections.Counter()}),
                    "obj": collections.defaultdict(lambda: {"windows": 0, "items": collections.Counter()}),
                    "kills": collections.defaultdict(lambda: [0, 0, 0]),    # npc -> deaths, empty, unknown
                    "rolls": collections.defaultdict(lambda: collections.defaultdict(lambda: [0, collections.Counter()]))}
        def add(t, data, known=None):
            """a loot file's counts into a tally; known: the items to count (None: all)"""
            for k, s in (data.get("sources") or {}).items():
                m = re.match(r"^(npc|object):(\d+)(.*)$", k)
                if not m:
                    continue
                kind, oid, rest = m.group(1), int(m.group(2)), m.group(3)
                if kind == "npc" and "|spell:" in rest:
                    continue    # (pick pocket, skinning)
                acc = t["npc" if kind == "npc" else "obj"][oid]
                acc["windows"] += s.get("windows", 0) if known is None else count(s.get("windows"))
                for iid, d in (s.get("items") or {}).items():
                    if known is None or str(iid).isdigit() and int(iid) in known and isinstance(d, dict):
                        acc["items"][int(iid)] += d.get("drops", 0) if known is None else count(d.get("drops"))
            for k, kl in (data.get("kills") or {}).items():
                m = re.match(r"^npc:(\d+)(\|quest)?$", k)
                if m:
                    kills = t["kills"][int(m.group(1))]
                    for n, f in enumerate(("deaths", "empty", "unknown")):
                        kills[n] += kl.get(f, 0) if known is None else count(kl.get(f))
            for k, r in (data.get("rolls") or {}).items() if known is None else ():
                m = re.match(r"^encounter:(\d+)\|threshold:(\d+)$", k)
                if not m:
                    continue
                acc = t["rolls"][int(m.group(1))][int(m.group(2))]
                acc[0] += r.get("kills", 0) + r.get("unconfirmed", 0)
                for iid, d in r.get("items", {}).items():
                    acc[1][int(iid)] += d.get("drops", 0)

        products = collections.defaultdict(tally)
        for path in self.eg.files("loot"):
            with open(path, encoding="utf-8") as f:
                add(products[os.path.basename(os.path.dirname(os.path.dirname(path)))], json.load(f))
        live, beta = products["wowf"], products["wow_classic_beta"]

        def pick(name, has):
            out = {}
            for k in set(live[name]) | set(beta[name]):
                out[k] = live[name][k] if k in live[name] and has(live[name][k]) else beta[name].get(k) or live[name][k]
            return out
        self.eg_npc = pick("npc", lambda acc: acc["windows"] > 0)
        self.eg_obj = pick("obj", lambda acc: acc["windows"] > 0)
        self.eg_kills = pick("kills", lambda t: t[0] > 0)
        self.eg_rolls = pick("rolls", lambda rolls: any(kills for kills, _ in rolls.values()))
        # Chain Reaction's players' loot windows, drops and kills (the live game's; only the items the
        # client's tables and the hotfixes know), added to EG Link's live counts. Not to a corpse or chest
        # EG Link has only the beta's records of: those stay as they are. No group loot rolls.
        cr = tally()
        read = 0
        for data in self.cr.load("loot"):
            read += len(data.get("sources") or {}) + len(data.get("kills") or {})
            add(cr, data, self.items)
        got = collections.Counter()
        for name, mine in (("npc", self.eg_npc), ("obj", self.eg_obj), ("kills", self.eg_kills)):
            for k, acc in sorted(cr[name].items()):
                if not (acc[0] if name == "kills" else acc["windows"] or acc["items"]):
                    continue
                if k in mine and k in beta[name] and mine[k] is beta[name][k]:
                    got["beta"] += 1
                    continue
                if k not in mine:
                    mine[k] = acc
                    got["new " + name] += 1
                elif name == "kills":
                    mine[k] = [a + b for a, b in zip(mine[k], acc)]
                else:
                    mine[k]["windows"] += acc["windows"]
                    mine[k]["items"].update(acc["items"])
                if name == "kills":
                    got["deaths"] += acc[0]
                else:
                    got["windows"] += acc["windows"]
                    got["drops"] += sum(acc["items"].values())
        if read:
            self.note("Chain Reaction's loot: %d records read; %d loot windows (%d drops) and %d kills added, %d "
                      "creatures and %d objects no one else had seen looted, %d corpses with kills no one else "
                      "counted; %d left as EG Link has them (the beta's records only)" % (
                          read, got["windows"], got["drops"], got["deaths"], got["new npc"], got["new obj"],
                          got["new kills"], got["beta"]))
        # how many creatures drop each item: a world drop has many
        droppers = collections.defaultdict(set)
        for npc, acc in self.eg_npc.items():
            for iid in acc["items"]:
                droppers[iid].add(npc)
        for npc, items in self.qt.npc.items():
            for iid in items:
                droppers[iid].add(npc)
        self.droppers = droppers

    def eg_chance(self, npc):
        """item -> chance (percent) of one creature's corpse, and the corpses looked at"""
        acc = self.eg_npc.get(npc)
        if not acc or not acc["windows"]:
            return {}, 0
        deaths, empty, unknown = self.eg_kills.get(npc, (0, 0, 0))
        looked = deaths - unknown
        share = (looked - empty) / looked if looked >= 10 else 1.0
        return {i: min(100.0, 100.0 * share * d / acc["windows"]) for i, d in acc["items"].items()}, acc["windows"]

    def roll_chance(self, enc):
        """item -> chance (percent) from the group loot rolls of an encounter, and the kills seen"""
        out, seen = {}, 0
        rolls = self.eg_rolls.get(enc)
        if not rolls:
            return out, 0
        for threshold, (kills, items) in rolls.items():
            seen = max(seen, kills)
        for iid in {i for _, (_, items) in rolls.items() for i in items}:
            q = (self.items.get(iid) or {}).get("q") or 2
            kills = sum(k for t, (k, _) in rolls.items() if t <= q)
            drops = sum(items.get(iid, 0) for t, (_, items) in rolls.items() if t <= q)
            if kills:
                out[iid] = min(100.0, 100.0 * drops / kills)
        return out, seen

    def move_att(self, bosses):
        """puts what AllTheThings has under the wrong encounter under the right one (ATT_MOVED)"""
        by_enc = {b["enc"]: b for b in bosses if b["enc"]}
        for wrong, right, npcs, items in ATT_MOVED:
            a, b = by_enc.get(wrong), by_enc.get(right)
            if not a or not b:
                self.note("ATT_MOVED: AllTheThings has no encounter %s" % (right if a else wrong))
                continue
            for key, ids in (("npcs", npcs), ("items", items)):
                a[key] = [i for i in a[key] if i not in ids]
                b[key] = b[key] + [i for i in ids if i not in b[key]]

    def keep_item(self, iid, chance, drops=0, mid=None, listed=False):
        """Whether a creature's item belongs in its list: chance as listed, drops how often players saw it
        drop there, mid the map it's on (0 the open world), listed AllTheThings lists it for the creature"""
        it = self.items.get(iid)
        if it is None:
            return False
        q, cls = it["q"], it["cls"]
        if q == 0 or (q == 1 and cls not in (9, 12, 13) and not it["startQuest"]):
            return False
        if it["startQuest"]:
            return True
        if listed:
            return True
        # a world drop (AllTheThings' world drops; many creatures elsewhere drop it, out in the open world
        # or in other instances; recipes and quest items too, such as the Darkmoon cards): only where it's
        # this creature's own loot, seen dropping there often
        if iid in self.world_items:
            # (AllTheThings files some of WoW Forever's own recipes there too, "to sort out later": one
            # players saw drop only inside instances, never out in the open world, is the dungeons'. Not a
            # classic item: those are known world drops, and few have been seen dropping yet at all)
            if iid >= FOREVER_ITEMS and mid not in (None, 0, 1) and self.droppers.get(iid) \
                    and not self.world_droppers.get(iid):
                return True
            return drops >= WORLD_KEEP_DROPS and abs(chance or 0) >= WORLD_KEEP_CHANCE
        if self.dropped_elsewhere(iid, mid) >= WORLD_DROPPERS:
            # (an item only the creatures of dungeons drop, none out in the open world: a set the dungeons
            # of a level range share, such as their recipes; this dungeon's loot too)
            if mid not in (None, 0, 1) and not self.world_droppers.get(iid):
                return True
            return drops >= WORLD_KEEP_DROPS and abs(chance or 0) >= WORLD_KEEP_CHANCE
        return True

    def dropped_elsewhere(self, iid, mid):
        """how many creatures drop the item away from the instance on map mid: in the open world (all of
        them for the open world's own bosses), and in other instances"""
        ds = self.droppers.get(iid)
        if not ds:
            return 0
        here = self.map_creatures.get(mid, set()) if mid not in (None, 0, 1) else set()
        return self.world_droppers.get(iid, 0) + sum(1 for n in ds if n in self.in_instances and n not in here)

    def boss_loot(self, npcs, objects, encounters, mid=None, apart=()):
        """[(item, chance)] for a boss: chance > 0 observed in WoW Forever, 0 not known (Questie's players saw
        it drop, or AllTheThings lists it); the loot windows looked at; and item -> how often it was seen
        dropping. apart: items of another corpse of the encounters (OWN_CORPSES), left out of their rolls
        unless the boss's own corpses drop them."""
        seen = 0
        observed = {}
        drops = collections.Counter()
        traced = set()
        for npc in npcs:
            traced |= self.qt.npc.get(npc, set())
        for obj in objects:
            traced |= self.qt.obj.get(obj, set())
        for npc in npcs:
            ch, n = self.eg_chance(npc)
            seen = max(seen, n)
            for i, c in ch.items():
                observed[i] = max(observed.get(i, 0), c)
            for i, d in (self.eg_npc.get(npc) or {"items": {}})["items"].items():
                drops[i] += d
        for obj in objects:
            acc = self.eg_obj.get(obj)
            if acc and acc["windows"]:
                seen = max(seen, acc["windows"])
                for i, d in acc["items"].items():
                    observed[i] = max(observed.get(i, 0), min(100.0, 100.0 * d / acc["windows"]))
                    drops[i] += d
        apart = set(apart) - set(drops)
        for enc in encounters:
            ch, n = self.roll_chance(enc)
            if n >= OBSERVED_ENOUGH or n > seen:
                for i, c in ch.items():
                    if i not in apart:
                        observed[i] = c if n >= seen else max(observed.get(i, 0), c)
                seen = max(seen, n)
            # (the rolls: each threshold's kills its own; a rolled item may be on the corpse windows too)
            rolled = collections.Counter()
            for _, items in (self.eg_rolls.get(enc) or {}).values():
                rolled.update(items)
            for i, d in rolled.items():
                if i not in apart:
                    drops[i] = max(drops[i], d)
        out = {}
        for i in set(observed) | traced:
            c = observed.get(i, 0)
            if self.keep_item(i, c, drops[i] or (1 if i in traced else 0), mid):
                out[i] = round(c, 2 if abs(c) < 1 else 1)
        order = sorted(out, key=lambda i: (-(self.items[i]["q"] if self.items[i]["q"] is not None else 2),
                                           self.items[i]["cls"] in (12, 13), -abs(out[i]), i))
        why = {i: drops[i] for i in out}
        return [(i, out[i]) for i in order], seen, why

    # ------------------------------------------------------------------ dungeons and raids
    def read_instances(self):
        maps = self.wago.by_id("Map")
        gfa = self.wago.rows("GroupFinderActivity")
        enc = self.encounter_rows()
        self.npcs = {r["id"]: r for r in self.caches.table("npc")}
        # AllTheThings: the items it lists under each boss, by the boss's encounter or creature (its
        # instances' own bosses first: a creature it also lists elsewhere is that boss)
        self.att_bosses = self.att.bosses()
        self.move_att(self.att_bosses)
        self.att_chests = self.att.chests()
        self.att_common = self.att.common_drops()
        self.world_items = self.att.world_drops()
        self.hot_enc_ids = {int(r["ID"]) for r in self.hot_encounters()}
        self.att_enc, self.att_npc = {}, {}
        for a in sorted(self.att_bosses, key=lambda a: not a["top"]):
            if a["enc"]:
                self.att_enc.setdefault(a["enc"], a)
            for n in a["npcs"]:
                self.att_npc.setdefault(n, a)
        # (and by name, an instance's own bosses: for a boss no creature of ours is known for)
        # (and an encounter of several creatures by its creatures: the Ring of Law's)
        self.att_group = {}
        for a in self.att_bosses:
            for k in a.get("kids", []):
                for n in k["npcs"]:
                    self.att_group.setdefault(n, a)
        self.att_name = collections.defaultdict(list)
        for a in self.att_bosses:
            if a["top"] and a["name"]:
                self.att_name[norm(a["name"])].append(a)
        self.objects = {r["id"]: r for r in self.caches.table("object")}
        self.npc_by_name = collections.defaultdict(list)
        for i, n in self.npcs.items():
            if n.get("name"):
                self.npc_by_name[n["name"].lower()].append(i)
        self.obj_by_name = collections.defaultdict(list)
        for i, o in self.objects.items():
            if o.get("name"):
                self.obj_by_name[o["name"].lower()].append(i)

        # EG Link encounters, every build
        self.eg_enc = {}
        for data in self.eg.load("encounters"):
            for eid, e in data.get("encounters", {}).items():
                x = self.eg_enc.setdefault(int(eid), {"bosses": set(), "pos": [], "same": collections.Counter(),
                                                      "diffs": set()})
                x["bosses"].update(e.get("bosses", []))
                x["name"] = e.get("name") or x.get("name")
                x["map"] = e.get("map") if e.get("map") is not None else x.get("map")
                x["diffs"].update(int(d) for d in (e.get("difficulties") or {}))
                for p in e.get("positions", []) or []:
                    if p.get("map") is not None:
                        x["pos"].append((p["map"], p.get("x"), p.get("y")))
                for o, n in e.get("sameRun", {}).items():
                    x["same"][int(o)] += n
        # Chain Reaction's players' fights (a later build's name and map over an earlier one's): the
        # difficulties added to EG Link's, and what EG Link has none of filled in (the name, the map, the
        # bosses, where pulls began); an encounter EG Link never saw, with its kills and players
        cr_enc = {}
        for data in self.cr.load("encounters"):
            for eid, e in (data.get("encounters") or {}).items():
                if not str(eid).isdigit() or not isinstance(e, dict):
                    continue
                x = cr_enc.setdefault(int(eid), {"bosses": set(), "pos": [], "diffs": set(), "kills": 0, "sources": 0})
                x["bosses"].update(b for b in e.get("bosses") or [] if count(b))
                if isinstance(e.get("name"), str) and e["name"].strip():
                    x["name"] = e["name"].strip()
                if count(e.get("map")):
                    x["map"] = e["map"]
                x["diffs"].update(int(d) for d in (e.get("difficulties") or {}) if str(d).isdigit())
                x["kills"] += count(e.get("kills"))
                # (a build's contributors; across builds the most of any one, as they may be the same)
                x["sources"] = max(x["sources"], count(e.get("sources")))
                for p in e.get("positions") or []:
                    if isinstance(p, dict) and p.get("instance") is not None:
                        x["pos"].append((p["instance"], p.get("worldX"), p.get("worldY")))
        filled = collections.Counter()
        for eid, c in sorted(cr_enc.items()):
            x = self.eg_enc.get(eid)
            if x is None:
                x = self.eg_enc[eid] = {"bosses": set(), "pos": [], "same": collections.Counter(), "diffs": set(),
                                        "cr": c}
                filled["new"] += 1
            for k in ("name", "map", "bosses", "pos"):
                if x.get(k) in (None, "", set(), []) and c.get(k):
                    x[k] = set(c[k]) if k == "bosses" else list(c[k]) if k == "pos" else c[k]
                    filled[k] += "cr" not in x
            filled["diffs"] += "cr" not in x and bool(c["diffs"] - x["diffs"])
            x["diffs"] |= c["diffs"]
        if cr_enc:
            self.note("Chain Reaction's encounters: %d read, %d no one else fought; of EG Link's, names filled in %d, "
                      "maps %d, bosses %d, places %d, more difficulties %d" % (
                          len(cr_enc), filled["new"], filled["name"], filled["map"], filled["bosses"], filled["pos"],
                          filled["diffs"]))
        # the encounters players fought that neither the client build nor tools/hotfixes.json has
        # (the server added them since): EG Link's, English names, after the instance's known bosses;
        # one only Chain Reaction's players fought, once two of them have or it has been killed twice
        have = {r["ID"] for r in enc}
        self.eg_only = []
        for eid, x in sorted(self.eg_enc.items()):
            mid = x.get("map")
            if str(eid) in have or not x.get("name") or mid not in maps or maps[mid]["InstanceType"] not in ("1", "2"):
                continue
            if x.get("cr") and x["cr"]["sources"] < 2 and x["cr"]["kills"] < 2:
                self.note("encounter only Chain Reaction's players fought, not a boss yet (%d players, %d kills): "
                          "%s (%d) in %s (%d)" % (x["cr"]["sources"], x["cr"]["kills"], x["name"], eid,
                                                  maps[mid]["MapName_lang"], mid))
                continue
            row = {"ID": str(eid), "Name_lang": x["name"], "MapID": str(mid), "DifficultyID": "0",
                   "OrderIndex": "99", "Flags": "0"}
            enc.append(row)
            self.eg_only.append(row)
            self.hot_enc_ids.add(eid)
            self.note("boss from %s: %s (%d) in %s (%d)" % (
                "Chain Reaction's players' fights (%d players, %d kills)" % (x["cr"]["sources"], x["cr"]["kills"])
                if x.get("cr") else "EG Link's combat logs", x["name"], eid, maps[mid]["MapName_lang"], mid))
        # a hotfixed encounter's English name: as EG Link heard it, else the hotfix's own (its
        # language noted: the addon asks the game for the boss's name in the player's)
        for r in enc:
            if r.get("lang"):
                name = self.eg_enc.get(int(r["ID"]), {}).get("name")
                if name:
                    r["Name_lang"] = name
                    del r["lang"]

        # the creatures in each instance, and where (world yards): from the combat logs, and where
        # players stood when one died (the game gives no position inside an instance to loot at)
        # The creatures out in the open world (Eastern Kingdoms, Kalimdor) too, and each instance's
        # (map_creatures): for telling a world drop and a trash drop from a boss's own loot.
        self.inst_creatures = collections.defaultdict(set)
        self.inst_pos = collections.defaultdict(list)
        open_world = set()
        for data in self.eg.load("creatures"):
            for npc, c in data.get("creatures", {}).items():
                npc = int(npc)
                for p in (c.get("combatLog") or {}).get("positions", []) or []:
                    if p.get("map") in (0, 1):
                        open_world.add(npc)
                    elif p.get("map") is not None:
                        self.inst_creatures[p["map"]].add(npc)
                        self.inst_pos[(npc, p["map"])].append((p.get("x"), p.get("y")))
                for p in c.get("positions", []) or []:
                    if p.get("instance") in (0, 1):
                        open_world.add(npc)
                    elif p.get("instance") is not None:
                        self.inst_creatures[p["instance"]].add(npc)
                        self.inst_pos[(npc, p["instance"])].append((p.get("worldX"), p.get("worldY")))
        # (Chain Reaction's players' too: where a creature was looted or died adds to where it's found;
        # its places in an instance only where EG Link has none of it there)
        placed = set(self.inst_pos)
        got = collections.Counter()
        for data in self.cr.load("creatures"):
            for npc, c in (data.get("creatures") or {}).items():
                if not str(npc).isdigit() or not isinstance(c, dict):
                    continue
                npc = int(npc)
                got["read"] += 1
                for p in c.get("positions") or []:
                    inst = p.get("instance") if isinstance(p, dict) else None
                    if inst in (0, 1):
                        got["open"] += npc not in open_world
                        open_world.add(npc)
                    elif count(inst):
                        got["inside"] += npc not in self.inst_creatures[inst]
                        self.inst_creatures[inst].add(npc)
                        if (npc, inst) not in placed:
                            self.inst_pos[(npc, inst)].append((p.get("worldX"), p.get("worldY")))
        if got["read"]:
            self.note("Chain Reaction's creatures: %d read, %d more found in instances, %d more in the open world; "
                      "names for %d creatures and objects no game cache named" % (
                          got["read"], got["inside"], got["open"], self.caches.cr_named))
        self.map_creatures = collections.defaultdict(set, {m: set(ns) for m, ns in self.inst_creatures.items()})
        # (how many of them drop each item: a world drop, many)
        self.open_world = open_world
        self.in_instances = set().union(*self.map_creatures.values()) - open_world
        self.world_droppers = {i: len(ns & open_world) for i, ns in self.droppers.items()}

        # the instances: one per group finder entry of a dungeon or raid, wings apart
        inst = collections.OrderedDict()
        for r in gfa:
            cat, mid = int(r["GroupFinderCategoryID"]), int(r["MapID"])
            if cat not in (2, 114) or mid in (0, 1) or mid not in maps or mid in SOD_MAPS | CLOSED_MAPS \
                    or int(r["DifficultyID"]) not in DIFFICULTIES:
                continue
            name = r["FullName_lang"]
            k = (mid, norm(name))
            e = inst.get(k)
            if e is None:
                e = inst[k] = {"map": mid, "name": name, "gfa": [], "dungeon": False, "raid": False,
                               "min": 99, "max": 0, "sizes": set()}
            e["gfa"].append(int(r["ID"]))
            e["dungeon"] = e["dungeon"] or cat == 2
            e["raid"] = e["raid"] or cat == 114
            e["min"] = min(e["min"], int(r["MinLevel"]) or 99)
            e["max"] = max(e["max"], int(r["MaxLevelSuggestion"]))
            e["sizes"].add(int(r["MaxPlayers"]) or int(maps[mid]["MaxPlayers"]))
        # the raids the group finder doesn't list (WoW Forever's new ones, whose bosses come by
        # hotfix): for the level cap, their size the difficulty EG Link saw their bosses on
        difficulty = self.wago.by_id("Difficulty")
        listed = {e["map"] for e in inst.values()}
        for r in self.hot_encounters() + self.eg_only:
            mid = int(r["MapID"])
            if mid in listed or mid not in maps or mid in SOD_MAPS | CLOSED_MAPS or maps[mid]["InstanceType"] != "2":
                continue
            listed.add(mid)
            sizes = {int(difficulty[d]["MaxPlayers"]) for x in enc if int(x["MapID"]) == mid
                     for d in self.eg_enc.get(int(x["ID"]), {}).get("diffs", ()) if d in difficulty}
            inst[(mid, norm(maps[mid]["MapName_lang"]))] = {
                "map": mid, "name": maps[mid]["MapName_lang"], "gfa": [], "dungeon": False, "raid": True,
                "min": LEVEL_CAP, "max": LEVEL_CAP, "sizes": {s for s in sizes if s}}
            self.note("raid from hotfixes: %s (%d), sizes %s" % (maps[mid]["MapName_lang"], mid, sorted(sizes) or "?"))
        wings_of = collections.defaultdict(list)
        for e in inst.values():
            wings_of[e["map"]].append(e)
        self.atlasloot_maps(maps, wings_of)

        # each map's bosses: its encounters of the normal difficulty where it has others too
        # (Season of Discovery's leftovers: other creatures, not in this game)
        by_map = collections.defaultdict(list)
        for r in enc:
            by_map[int(r["MapID"])].append(r)
        floors = self.om.dungeon_maps() if self.om else {}
        places = self.om.boss_places() if self.om else {}
        if not self.needroll:
            places = {m: {b: p for b, p in pl.items() if "NeedRoll" not in p[4]} for m, pl in places.items()}
        self.boss_places = places
        self.frames = map_frames(self.cache) if self.om else {}
        with open(OWN_MAPS, encoding="utf-8") as f:
            self.own_maps = json.load(f)
        self.drawn = {(int(m), int(i)): affine(pts) for m, fl in self.own_maps["drawn"].items() for i, pts in fl.items()}
        self.own_places = collections.defaultdict(dict)
        # (Chain Reaction's players' looks only for creatures EG Link has none of)
        self.displays = {**self.cr.displays(), **self.eg.displays()}
        self.boss_displays = self.cr.boss_displays()
        self.instances = []
        # (creature -> the wing it was fought in, rares_and_trash: where LibForeverLoot's drops put it)
        self.npc_wing = {}
        hot_maps = {int(r["MapID"]) for r in self.hot_encounters() + self.eg_only}

        for mid, wings in wings_of.items():
            rows = by_map.get(mid, [])
            normal = [r for r in rows if r["DifficultyID"] in ("0", "1")]
            rows = sorted(normal or rows, key=lambda r: (int(r["OrderIndex"]), int(r["ID"])))
            seen = set()
            bosses = []
            for r in rows:
                name = r["Name_lang"]
                if name in seen or name in SKIP_ENCOUNTERS:
                    continue
                seen.add(name)
                b = self.make_boss(int(r["ID"]), name, mid,
                                   self.hot_creatures(r) | set(HOT_ENCOUNTER_CREATURES.get(int(r["ID"]), ())))
                if r.get("lang"):
                    b["lang"] = r["lang"]
                bosses.append(b)
                for chest, (after, objects) in CHESTS.items():
                    if after == name:
                        bosses.append(self.make_chest(chest, objects, mid))
                        bosses[-1]["after"] = b
            if mid in hot_maps:
                bosses = self.att_extra(mid, bosses)
            self.atlasloot_bosses(mid, bosses)
            pl = places.setdefault(mid, {})
            fl = floors.get(mid, [])
            for b in bosses:
                # (OpenMap's place under the name of the boss's creature, where the encounter's isn't it)
                if b["name"] not in pl:
                    alias = next((n for n in ENCOUNTER_CREATURES.get(b["name"], ()) if n in pl), None)
                    if alias:
                        pl[b["name"]] = pl.pop(alias)
                self.place_boss(mid, b, fl, pl, bosses)
            # wings: by the floor OpenMap puts each boss on, then by the runs they were fought in
            if len(wings) > 1:
                def wing_for(text):
                    best, score = None, 0
                    for w in wings:
                        s = len(words(text) & words(w["name"]))
                        if s > score:
                            best, score = w, s
                    return best

                for b in bosses:
                    w = None
                    p = pl.get(b["name"])
                    if p and 0 < p[0] <= len(fl):
                        f = fl[p[0] - 1]
                        w = wing_for(f.get("wing") or "") or wing_for(f.get("name") or "")
                    b["wing"] = w or self.known_wing(b["name"], wings)
                for b in bosses:
                    if b["wing"] is None and b.get("after"):
                        b["wing"] = b["after"]["wing"]
                    if b["wing"] is None and b.get("enc"):
                        votes = collections.Counter()
                        for other in bosses:
                            if other["wing"] is not None and other.get("enc"):
                                votes[id(other["wing"])] += self.eg_enc.get(b["enc"], {"same": {}})["same"].get(other["enc"], 0)
                        if votes and votes.most_common(1)[0][1] > 0:
                            wid = votes.most_common(1)[0][0]
                            b["wing"] = next(x for x in wings if id(x) == wid)
                    if b["wing"] is None:
                        self.note("wing unknown: %s (%d), put in %s" % (b["name"], mid, wings[-1]["name"]))
                        b["wing"] = wings[-1]
            else:
                for b in bosses:
                    b["wing"] = wings[0]
            boss_npcs = set()
            for b in bosses:
                boss_npcs.update(b["npcs"])
            self.trash_off_bosses(mid, bosses, boss_npcs)
            extra = self.rares_and_trash(mid, boss_npcs, bosses, wings)
            rares = [x for x in extra if x.get("rare")]
            extra += self.shared_loot(bosses, wings, [x for x in extra if x.get("trash")], rares,
                                      self.traced_trash(mid, boss_npcs | {n for r in rares for n in r["npcs"]}))
            extra = [x for x in extra if x["loot"] or not x.get("trash")]
            extra += self.atlasloot_unknown(mid, wings, bosses + extra)
            for b in bosses + extra:
                if b.get("rare"):
                    self.place_boss(mid, b, fl, pl, bosses + extra)
                self.place_own(mid, b)
                # its portrait: the journal's (OpenMap's place), else its creature's look in the game's cache
                p = pl.get(b["name"])
                b["look"] = (p[3] if p else None) \
                    or next((self.displays[n] for n in b["npcs"] if n in self.displays), None) \
                    or self.boss_displays.get(b.get("enc"))
            # the floors of each wing: the floors its bosses are on, and those named for it
            common = set.intersection(*[words(x["name"]) for x in wings])
            for w in wings:
                w["bosses"] = [b for b in bosses if b["wing"] is w] + [x for x in extra if x["wing"] is w]
                w["boss_npcs"] = boss_npcs
                w["floors"] = []
                for i, f in enumerate(fl, 1):
                    label = (f.get("wing") or "") + " " + (f.get("name") or "")
                    if len(wings) == 1 \
                            or any(b["wing"] is w and pl_floor(places, mid, b["name"]) == i for b in bosses + extra) \
                            or words(label) & (words(w["name"]) - common):
                        w["floors"].append(i)
                # Resolve only unassigned zero-rate rows. Never transfer observed
                # chances or overwrite an individual source from a newer build.
                if mid in (249, 2981, 3052):
                    claimed = {i for boss in w["bosses"] for i, chance in boss["loot"]
                               if not boss.get("shared") or chance}
                    resolved = set()
                    for boss in w["bosses"]:
                        for iid in RAID_DROPS.get(boss.get("enc"), ()):
                            if iid in claimed or iid not in self.items:
                                continue
                            boss["loot"].append((iid, 0))
                            boss.pop("in_shared", None)
                            claimed.add(iid)
                            resolved.add(iid)
                        boss["loot"] = self.loot_order(boss["loot"])
                    for boss in w["bosses"]:
                        if boss.get("shared"):
                            boss["loot"] = [(i, c) for i, c in boss["loot"] if i not in resolved]
                    w["bosses"] = [b for b in w["bosses"] if not b.get("shared") or b["loot"]]
                # Repeated player reports, separate from EG Link's denominators.
                # Never turn the shared corpus and its Everloot subset into two votes.
                if mid in (43, 209):
                    have = {i for boss in w["bosses"] for i, _ in boss["loot"]}
                    for boss in w["bosses"]:
                        for npc in boss["npcs"]:
                            for iid in OBSERVED_RECIPES.get(npc, ()):
                                if iid not in have and self.keep_item(iid, 0, mid=mid, listed=True):
                                    boss["loot"] = self.loot_order(boss["loot"] + [(iid, 0)])
                                    boss.pop("in_shared", None)
                                    have.add(iid)
                self.instances.append(w)
        for mid, al in sorted(self.al_by_map.items()):
            for x in [x for a in al for x in a["bosses"] if id(x) not in self.al_used]:
                self.note("AtlasLoot's %s (%d, %d items): none of our bosses, rares or trash" % (x["name"], mid, len(x["items"])))
        self.pool_recipes()
        self.instances.sort(key=lambda w: (w["raid"] and not w["dungeon"], w["min"], w["max"], w["name"]))
        world = {"map": 0, "name": "World Bosses", "gfa": [], "dungeon": False, "raid": True, "min": 60, "max": 60,
                 "sizes": {40}, "boss_npcs": set(), "floors": [], "world": True, "bosses": []}
        for name in WORLD_BOSSES:
            b = self.make_boss(None, name, 0)
            b["wing"] = world
            world["bosses"].append(b)
            world["boss_npcs"].update(b["npcs"])
        # (none of them in the game yet: no one has seen them drop anything, AllTheThings has them
        # commented out)
        if any(b["loot"] for b in world["bosses"]):
            self.instances.append(world)
        else:
            self.note("world bosses: no loot known for any, left out")

    def boss_points(self, mid, b):
        """where players fought a boss in that instance (world yards): where its fights began, where it
        stood when pulled; else where its creatures were seen or died"""
        pts = [(x, y) for m, x, y in b["pos"] if m == mid and x is not None]
        if not pts:
            for npc in b["npcs"]:
                pts += [(x, y) for x, y in self.inst_pos.get((npc, mid), []) if x is not None]
        return pts

    def place_boss(self, mid, b, fl, pl, others=()):
        """A boss OpenMap's data has no place of ours for: where players fought it (EG Link's combat
        logs), on the floor whose picture those points fall in. A point two floors' pictures cover,
        one over the other, says nothing by itself; it goes on the floor of a boss placed within
        NEAR_BOSS yards of it (others: the instance's bosses), fought in the same room."""
        # Classic overrides in own_maps.json: EG Link pulls (Valthalak, Jarien)
        # and spirit sightings (Maraudos 12242, Veng 12243), Knot's spawn in
        # ClassicDB (429, 581.082, 523.293), and the summon rooms of Voone,
        # Ras Frostwhisper and Immol'thar for Grayhoof, Kormok and Hel'nurath.
        hand = self.own_maps["places"].get(str(mid), {}).get(b["name"])
        if hand:
            look = pl[b["name"]][3] if b["name"] in pl else None
            pl[b["name"]] = (hand[0], hand[1], hand[2], look, "tools/own_maps.json")
            return
        if b["name"] in pl:
            return
        pts = self.boss_points(mid, b)
        on = collections.defaultdict(list)
        several = []
        for x, y in pts:
            hits = {}
            for i, f in enumerate(fl, 1):
                for frame in [] if f.get("openmap") else self.frames.get((mid, f["tiles"][0]), []):
                    p = on_frame(frame, x, y)
                    if p:
                        hits[i] = p
                # (a map a player drew: the points on it that are known in the world too)
                if f.get("openmap") and (mid, i) in self.drawn:
                    p = self.drawn[(mid, i)](x, y)
                    if 0 < p[0] < 1 and 0 < p[1] < 1:
                        hits[i] = p
            if len(hits) == 1:
                (i, p), = hits.items()
                on[i].append(p)
            elif hits:
                several.append(hits)
        # (one the pictures tell apart: only that floor has a room there)
        known = self.own_maps["floors"].get(str(mid), {}).get(b["name"])
        if known and any(known in h for h in several):
            on[known] += [h[known] for h in several if known in h]
        if not on and several:
            mx, my = median(x for x, _ in pts), median(y for _, y in pts)
            near = []
            for o in others:
                op = pl.get(o["name"])
                ow = self.boss_points(mid, o) if o is not b and op else None
                if ow:
                    d = math.hypot(median(x for x, _ in ow) - mx, median(y for _, y in ow) - my)
                    near.append((d, op[0], o["name"]))
            if near:
                d, floor, by = min(near)
                # (and only a floor those points can be on)
                if d <= NEAR_BOSS and any(floor in h for h in several):
                    on[floor] = [h[floor] for h in several if floor in h]
                    self.note("%s (%d): on floor %d, %.0f yards from %s" % (b["name"], mid, floor, d, by))
        if not on:
            return
        floor = max(sorted(on), key=lambda i: len(on[i]))
        ps = on[floor]
        x, y = median(p[0] for p in ps), median(p[1] for p in ps)
        # (a boss that walks about, or is fought on more than one floor, has no one place: left off)
        spread = median(math.hypot(p[0] - x, p[1] - y) for p in ps)
        if len(ps) * 3 < 2 * sum(len(v) for v in on.values()) or spread > 0.05:
            self.note("no place for %s (%d): fought on %d floors, %.3f apart" % (b["name"], mid, len(on), spread))
            return
        pl[b["name"]] = (floor, round(x, 4), round(y, 4), None, "EG Link")

    def place_own(self, mid, b):
        """The boss on the addon's own map of its dungeon (tools/own_maps.json: the part of the world its
        picture shows): the middle of where players fought it, or the place set by hand there."""
        own = self.own_maps["own"].get(str(mid))
        hand = own and own.get("bosses", {}).get(b["name"])
        if hand:
            i, e, s = hand
            w0, n0, e0, s0 = own["floors"][i - 1]["rect"]
            self.own_places[mid][b["name"]] = (i, round((e - w0) / (e0 - w0), 4), round((s - n0) / (s0 - n0), 4))
            return
        pts = self.boss_points(mid, b) if own and not b.get("trash") and not b.get("shared") else []
        if not pts:
            return
        e, s = -median(y for _, y in pts), -median(x for x, _ in pts)
        for i, floor in enumerate(own["floors"], 1):
            w0, n0, e0, s0 = floor["rect"]
            if w0 < e < e0 and n0 < s < s0:
                self.own_places[mid][b["name"]] = (i, round((e - w0) / (e0 - w0), 4), round((s - n0) / (s0 - n0), 4))
                return

    def make_boss(self, enc, name, mid, creatures=()):
        npcs, objs = set(creatures), set()
        e = self.eg_enc.get(enc)
        if e:
            npcs.update(e["bosses"])
        for n in ENCOUNTER_CREATURES.get(name, [name]):
            ids = self.npc_by_name.get(n.lower(), [])
            # (of several creatures of that name, the classic game's, those players saw drop something)
            old = [i for i in ids if i < 200000]
            with_loot = [i for i in (old or ids) if i in self.eg_npc or i in self.qt.npc]
            npcs.update(with_loot or (old or ids)[:3])
        for o in ENCOUNTER_OBJECTS.get(name, []):
            objs.update(self.obj_by_name.get(o.lower(), []))
        chests = RAID_CHESTS.get(enc, [])
        objs.update(chests)
        # AllTheThings' boss: its creatures where the game's data names none (a hotfixed encounter). Its
        # e() is the encounter's ID in WoW Forever's own instances (listed under the game's map) but the
        # encounter journal's in the classic ones (Lord Pythas' 476 is Malor's encounter): the same boss by
        # its ID only there or for a hotfixed encounter, else by one of the same creatures or its name.
        att = self.att_enc.get(enc) if enc else None
        if att and not (att["root"] == mid or enc in self.hot_enc_ids or set(att["npcs"]) & npcs
                        or norm(att["name"] or "") == norm(name)):
            att = None
        groups = {id(self.att_group[n]): self.att_group[n] for n in npcs if n in self.att_group}
        items = None    # (an encounter's creatures' loot: those of them that are this boss's)
        if att is None and len(npcs) > 1 and len(groups) == 1:
            att = next(iter(groups.values()))
            items = list(dict.fromkeys(i for k in att["kids"] if set(k["npcs"]) & npcs for i in k["items"]))
        att = att or next((self.att_npc[n] for n in sorted(npcs) if n in self.att_npc), None)
        # (no creature known for it, none in the game caches players shared: AllTheThings' boss of the same
        # name, where it has only one)
        if att is None and not npcs and len(self.att_name.get(norm(name), ())) == 1:
            att = self.att_name[norm(name)][0]
        if att and not npcs:
            npcs.update(att["npcs"])
        # (what the encounter's other corpses drop: theirs, not this boss's)
        apart = set()
        for n in OWN_CORPSES.get(name, []):
            for i in self.npc_by_name.get(n.lower(), []):
                apart.update((self.eg_npc.get(i) or {"items": {}})["items"])
                apart.update(self.att_npc[i]["items"] if i in self.att_npc else ())
        loot, seen, why = self.boss_loot(sorted(npcs), sorted(objs), [enc] if enc else [], mid, apart)
        if not npcs:
            self.note("no creature for encounter %s %s (%d)" % (enc, name, mid))
        pos = list(e["pos"]) if e else []
        b = {"enc": enc, "name": name, "npcs": sorted(npcs), "objects": sorted(objs), "loot": loot, "seen": seen,
             "pos": pos, "why": why, "listed": set()}
        if att:
            att["map"], att["boss"] = mid, b
        # (AllTheThings' list of its loot, and what it says several bosses drop, those of them or any of its
        # instance's: the items no one has seen drop from it yet, their chances not known)
        own = (att["items"] if items is None else items) if att else []
        own = own + [i for o in chests for i in (self.att_chests.get(o) or {"items": []})["items"] if i not in own]
        common = [i for f, i, cr in self.att_common
                  if (set(cr) & npcs if cr else bool(att and att["top"] and att["file"] == f))]
        listed = [i for i in dict.fromkeys(own + common) if self.keep_item(i, 0, 0, mid, listed=True)]
        if listed:
            have = dict(loot)
            b["loot"] = self.loot_order(loot + [(i, 0) for i in listed if i not in have])
            b["listed"] = set(listed)
            self.note("loot from AllTheThings: %s (%d), %d of its %d items (%d of several bosses'), %d seen dropping" % (
                name, mid, len(listed), len(own), len(common), len(have)))
        return b

    def loot_order(self, loot):
        """[(item, chance)] in the order boss_loot gives: the best quality first, recipes last, the likelier
        first"""
        return sorted(loot, key=lambda t: (-(self.items[t[0]]["q"] if self.items[t[0]]["q"] is not None else 2),
                                           self.items[t[0]]["cls"] in (12, 13), -abs(t[1]), t[0]))

    def atlasloot_maps(self, maps, wings_of):
        """AtlasLoot's instances on the maps of ours (al_by_map): by the map's ID where AtlasLoot gives it,
        else by name (a wing's, the map's, ATLASLOOT_NAMES); on a map AtlasLoot has a WoW Forever entry
        for (a new instance, a reworked one: its Onyxia), only that one"""
        self.al_by_map = collections.defaultdict(list)
        self.al_used = set()
        self.al_placed = {}
        self.al_unknown = collections.defaultdict(list)
        if not self.al.instances:
            return
        by_name = {}
        for mid, wings in wings_of.items():
            by_name[compact(maps[mid]["MapName_lang"])] = mid
            for w in wings:
                by_name[compact(w["name"])] = mid
        for a in self.al.instances:
            name = ATLASLOOT_NAMES.get(compact(a["name"]), compact(a["name"]))
            mid = a["instance"] if a["instance"] in wings_of else by_name.get(name) or by_name.get(compact(a["key"]))
            if mid is None:
                if not (a["instance"] in CLOSED_MAPS or a["instance"] in maps and a["instance"] not in wings_of):
                    self.note("AtlasLoot's %s: no instance of ours" % a["name"])
                continue
            a["map"] = mid
            self.al_by_map[mid].append(a)
        for mid, al in self.al_by_map.items():
            if any(a["forever"] for a in al):
                self.al_by_map[mid] = [a for a in al if a["forever"]]

    def atlasloot_bosses(self, mid, bosses):
        """AtlasLoot's list for each boss on the instance's map onto ours: the items no one has seen drop
        from it yet, chances not known. Its boss is ours by a creature, else by name, else by the items
        both lists have (AtlasLoot names some of WoW Forever's own bosses otherwise: Magmatus is
        Infurnus); those it has that none of ours is wait for the rares (rares_and_trash). It only fills
        gaps: an item our sources put on another boss stays there, and a list it gives no boss for
        ("UNCONFIRMED WICH BOSS DROPS THIS") waits for the shared loot (atlasloot_unknown)."""
        mine = [b for b in bosses if not b.get("chest")]
        placed = self.al_placed[mid] = collections.defaultdict(set)
        for b in bosses:
            for i, _ in b["loot"]:
                placed[i].add(id(b))
        for al, a in [(al, x) for al in self.al_by_map.get(mid, ()) for x in al["bosses"] if not x["trash"]]:
            if re.search(r"\b(unconfirmed|unknown)\b", a["name"], re.I):
                self.al_used.add(id(a))
                self.al_unknown[mid].append((al, a))
                continue
            b = next((b for b in mine if set(a["npcs"]) & set(b["npcs"])), None) \
                or next((b for b in mine if compact(a["name"]) in
                         {compact(n) for n in [b["name"]] + ENCOUNTER_CREATURES.get(b["name"], [])}), None)
            if b is None:
                both = [(len(set(a["items"]) & {i for i, _ in b["loot"]}), b) for b in mine]
                best = max(both, key=lambda t: t[0], default=(0, None))
                if best[0] >= 2 or (best[0] == 1 and len(a["items"]) <= 3):
                    b = best[1]
            if b is None:
                continue
            self.al_used.add(id(a))
            self.atlasloot_onto(b, a["items"], mid, "boss %s" % a["name"])

    def atlasloot_onto(self, b, items, mid, what):
        """AtlasLoot's items onto boss (or rare) b, those its loot lacks and no other boss of ours has,
        chances not known"""
        placed = self.al_placed.get(mid, {})
        listed = [i for i in items if not placed.get(i, set()) - {id(b)} and self.keep_item(i, 0, 0, mid, listed=True)]
        have = {i for i, _ in b["loot"]}
        new = [i for i in listed if i not in have]
        b["listed"] = set(b.get("listed", ())) | set(listed)
        if new:
            b["loot"] = self.loot_order(b["loot"] + [(i, 0) for i in new])
            self.note("loot from AtlasLoot: %s (%d), %d items (%s)" % (b["name"], mid, len(new), what))

    def atlasloot_unknown(self, mid, wings, entries):
        """The items of AtlasLoot's lists it gives no boss for ("UNCONFIRMED WICH BOSS DROPS THIS") that
        none of the instance's entries (bosses, rares, trash, shared loot) has: into the shared loot of
        the wing (the only one, else the one named as AtlasLoot's instance is), chances not known. Returns
        the shared entries it made."""
        out = []
        have = {i for b in entries for i, _ in b["loot"]}
        for al, a in self.al_unknown.get(mid, ()):
            w = wings[0] if len(wings) == 1 else \
                next((w for w in wings if compact(w["name"]) in (compact(al["name"]), compact(al["key"]))), None)
            if w is None:
                self.note("AtlasLoot's %s (%d, %d items): no boss named, no wing, left out" % (a["name"], mid, len(a["items"])))
                continue
            items = list(dict.fromkeys(a["items"]))
            new = [i for i in items if i not in have and self.keep_item(i, 0, 0, mid, listed=True)]
            if not new:
                continue
            shared = next((b for b in entries + out if b.get("shared") and b["wing"] is w), None)
            if shared is None:
                shared = {"name": "Shared", "shared": True, "npcs": [], "objects": [], "loot": [], "seen": 0,
                          "wing": w, "pos": []}
                out.append(shared)
            shared["loot"] = sorted(shared["loot"] + [(i, 0) for i in new],
                                    key=lambda t: (-(self.items[t[0]]["q"] or 2), -abs(t[1]), t[0]))
            have.update(new)
            self.note("loot from AtlasLoot: %s's shared loot (%d), %d items (%s; %d of its items ours has on a boss)"
                      % (w["name"], mid, len(new), a["name"], len([i for i in items if i in have and i not in new])))
        return out

    def atlasloot_trash(self, mid, w, wings):
        """the items AtlasLoot lists for the trash of wing w (its entry of the same name, else the map's
        only one; on a map of several wings, an entry none of them is named for: each wing's) that our
        list lacks and none of our bosses has, world drops left out (many creatures elsewhere drop them:
        no one dungeon's)"""
        al = self.al_by_map.get(mid, [])
        placed = self.al_placed.get(mid, {})
        if len(wings) > 1:
            named = [a for a in al if any(compact(a["name"]) == compact(x["name"]) or compact(a["key"]) == compact(x["name"])
                                          for x in wings)]
            al = [a for a in named if compact(a["name"]) == compact(w["name"]) or compact(a["key"]) == compact(w["name"])] \
                or [a for a in al if a not in named]
        out = []
        for a in al:
            for t in a["bosses"]:
                if t["trash"]:
                    self.al_used.add(id(t))
                    out += [i for i in t["items"] if i not in out and not placed.get(i) and self.keep_item(i, 0, 0, mid)]
        return out

    def att_extra(self, mid, bosses):
        """A raid the game's data knows only partly (encounters the server adds by hotfix, those the
        client has seen): the bosses AllTheThings lists in it that none of ours is, each after the one
        before it in AllTheThings' list. An entry whose creatures all are one encounter's is a part of that
        fight, not one more boss (it lists some encounters creature by creature, Torment of the Sayaad's
        Ravus and Darlissa, and make_boss takes only the first): its items go to the encounter."""
        out = list(bosses)
        for file in sorted({a["file"] for a in self.att_bosses if a.get("map") == mid}):
            prev = None
            for a in [x for x in self.att_bosses if x["file"] == file and x["top"]]:
                if a.get("map") == mid:
                    prev = a["boss"]
                    continue
                if a.get("map") is not None or not a["items"]:
                    continue
                fights = [b for b in bosses if b["enc"] and a["npcs"] and set(a["npcs"]) <= set(b["npcs"])]
                if len(fights) == 1:
                    self.att_part(fights[0], a, mid)
                    prev = fights[0]
                    continue
                if not a["name"]:
                    continue
                b = self.make_boss(None, a["name"], mid, a["npcs"])
                out.insert(out.index(prev) + 1 if prev in out else 0, b)
                prev = b
                self.note("boss from AllTheThings: %s (%d)" % (a["name"], mid))
        return out

    def att_part(self, b, a, mid):
        """AllTheThings' entry a, some of the creatures of encounter b, onto b: the items b's loot lacks,
        chances not known"""
        a["map"], a["boss"] = mid, b
        listed = [i for i in a["items"] if self.keep_item(i, 0, 0, mid, listed=True)]
        have = {i for i, _ in b["loot"]}
        new = [i for i in listed if i not in have]
        b["listed"] = b["listed"] | set(listed)
        b["loot"] = self.loot_order(b["loot"] + [(i, 0) for i in new])
        self.note("loot from AllTheThings: %s (%d), %d more of its %d items (its part %s)" % (
            b["name"], mid, len(new), len(a["items"]), a["name"] or a["npcs"]))

    def trash_off_bosses(self, mid, bosses, boss_npcs):
        """An item two or more of the instance's other creatures drop off its bosses (the trash's list
        has it), unless it's a boss's own: AllTheThings lists it for the boss, or players saw it drop from
        the boss often."""
        trash = self.map_creatures.get(mid, set()) - boss_npcs
        dropped = collections.Counter()
        for npc in trash:
            for i in (self.eg_npc.get(npc) or {"items": {}})["items"]:
                dropped[i] += 1
        for b in bosses:
            why = b.get("why", {})
            keep = []
            for i, c in b["loot"]:
                if dropped[i] >= 2 and why.get(i, 0) < TRASH_KEEP_DROPS and i not in b.get("listed", ()) \
                        and self.items[i]["cls"] not in (12, 13) and not self.items[i]["startQuest"]:
                    continue
                keep.append((i, c))
            b["loot"] = keep

    def pool_recipes(self):
        """Recipes that only bosses drop, two or more (WoW Forever's own: each dungeon's bosses share a set
        of them), off the bosses into the loot the wing's bosses share, rather than on the one boss players
        happened to see each drop from"""
        bosses = [(w, b) for w in self.instances for b in w["bosses"]
                  if not (b.get("trash") or b.get("shared") or b.get("rare"))]
        all_boss_npcs = {n for _, b in bosses for n in b["npcs"]}
        on = collections.defaultdict(int)
        for _, b in bosses:
            for i, _ in b["loot"]:
                on[i] += 1
        pool = {i for i, n in on.items()
                if n >= 2 and self.items[i]["cls"] == 9
                and self.droppers.get(i) and self.droppers[i] <= all_boss_npcs}
        if not pool:
            return
        for w in self.instances:
            best = {}
            for b in w["bosses"]:
                if b.get("trash") or b.get("shared") or b.get("rare"):
                    continue
                for i, c in b["loot"]:
                    if i in pool and abs(c) >= abs(best.get(i, 0)):
                        best[i] = c
                b["loot"] = [(i, c) for i, c in b["loot"] if i not in pool]
            if not best:
                continue
            shared = next((b for b in w["bosses"] if b.get("shared")), None)
            if shared is None:
                shared = {"name": "Shared", "shared": True, "npcs": [], "objects": [], "loot": [], "seen": 0,
                          "wing": w, "pos": [], "look": None}
                w["bosses"].append(shared)
            have = dict(shared["loot"])
            for i, c in best.items():
                if abs(c) >= abs(have.get(i, 0)):
                    have[i] = c
            shared["loot"] = sorted(have.items(), key=lambda t: (-(self.items[t[0]]["q"] or 2), -abs(t[1]), t[0]))
        self.note("WoW Forever's recipes the bosses share: %d, into the instances' shared loot" % len(pool))

    def make_chest(self, name, objects, mid):
        """a chest listed as a boss (CHESTS): its objects by name, their loot (and what AllTheThings lists in
        them, chances not known)"""
        objs = set()
        for o in objects:
            objs.update(self.obj_by_name.get(o.lower(), []))
            # (AllTheThings' chest of that name, "Gordok Tribute Chest" for "Gordok Tribute")
            objs.update(x for x, c in self.att_chests.items() if norm(c["name"] or "").startswith(norm(o)))
        loot, seen, why = self.boss_loot([], sorted(objs), [], mid)
        have = dict(loot)
        listed = [i for o in sorted(objs) for i in (self.att_chests.get(o) or {"items": []})["items"]
                  if self.keep_item(i, 0, 0, mid, listed=True)]
        loot = self.loot_order(loot + [(i, 0) for i in dict.fromkeys(listed) if i not in have])
        if not loot:
            self.note("no loot for the chest %s (%d)" % (name, mid))
        return {"enc": None, "name": name, "chest": True, "npcs": [], "objects": sorted(objs), "loot": loot,
                "seen": seen, "pos": [], "why": why}

    def traced_trash(self, mid, not_trash):
        """The items the instance's trash (its creatures but not_trash: the bosses and rares) dropped, by
        Questie's traces: they have no chances for a trash list, but they make a boss's or a rare's item
        common"""
        out = set()
        for npc in self.map_creatures.get(mid, set()) - not_trash:
            out |= self.qt.npc.get(npc, set())
        return out

    def shared_loot(self, bosses, wings, trash, rares=(), traced=frozenset()):
        """An instance's common loot: an item two or more of a wing's bosses drop (The Shaper's Terrace's
        rare beasts share one set), or its bosses (or rares) and its trash, or a boss and a rare, and one
        most of the instance's bosses drop, in any wing (Dire Maul's books). Taken off each of them (the
        trash and the rares too), listed once per wing with the best chance any of them has; a boss or
        rare left with none of its own is marked (in_shared).
        A chest after a boss keeps its own list. An item only one boss drops that is its own (AllTheThings
        lists it, or its encounter's loot rolls had it) stays on it and goes off the trash: the creature
        that dropped it there is a part of the encounter the data doesn't name (Deathless Marrow, Arcanic
        Enigma). traced: WoW Forever's own items the instance's trash dropped by Questie's traces (no
        chances for the trash's list, but common loot all the same)."""
        with_loot = [b for b in bosses if b["loot"] and not b.get("chest")]
        count = collections.Counter(i for b in with_loot for i, _ in b["loot"])
        everywhere = {i for i, n in count.items() if n >= 4}
        out = []
        for w in wings:
            on_bosses = [b for b in with_loot if b["wing"] is w]
            on_trash = [t for t in trash if t["wing"] is w and t["loot"]]
            on_rares = [r for r in rares if r["wing"] is w and r["loot"]]
            entries = on_bosses + on_rares + on_trash
            boss_items = {i for b in on_bosses for i, _ in b["loot"]}
            rare_items = {i for r in on_rares for i, _ in r["loot"]}
            trash_items = {i for t in on_trash for i, _ in t["loot"]} | ((boss_items | rare_items) & set(traced))
            once = collections.Counter(i for b in on_bosses for i, _ in b["loot"])
            own = {}
            for b in on_bosses:
                rolled = {i for _, items in (self.eg_rolls.get(b.get("enc")) or {}).values() for i in items}
                for i, _ in b["loot"]:
                    if once[i] == 1 and i in trash_items and (i in b.get("listed", ()) or i in rolled):
                        own[i] = b
            for i, b in sorted(own.items()):
                self.note("the trash drops %s's own %d (%s): a part of the encounter?" % (b["name"], i, w["name"]))
            for t in on_trash:
                t["loot"] = [(i, c) for i, c in t["loot"] if i not in own]
            shared = (((boss_items | rare_items) & trash_items) - set(own)) | (boss_items & everywhere) \
                | {i for i, n in once.items() if n >= 2} | (boss_items & rare_items)
            best = {}
            for b in entries:
                for i, c in b["loot"]:
                    if i in shared and abs(c) >= abs(best.get(i, 0)):
                        best[i] = c
                had = bool(b["loot"])
                b["loot"] = [(i, c) for i, c in b["loot"] if i not in shared]
                if had and not b["loot"] and not b.get("trash"):
                    b["in_shared"] = True
            if best:
                loot = sorted(best.items(), key=lambda t: (-(self.items[t[0]]["q"] or 2), -abs(t[1]), t[0]))
                out.append({"name": "Shared", "shared": True, "npcs": [], "objects": [], "loot": loot, "seen": 0, "wing": w, "pos": []})
        return out

    @staticmethod
    def known_wing(name, wings):
        """the wing WING_OF says a boss or rare is fought in, None where it says nothing"""
        return next((w for w in wings if norm(w["name"]) == norm(WING_OF.get(name, ""))), None)

    def rares_and_trash(self, mid, boss_npcs, bosses, wings):
        """the rare creatures fought inside, and the trash's own drops (only dropped in here)"""
        inside = self.inst_creatures.get(mid, set())
        out = []

        def where(npc):
            return [(x, y) for x, y in self.inst_pos.get((npc, mid), []) if x is not None]

        def nearest_wing(pts):
            if len(wings) == 1:
                return wings[0]
            if not pts:
                return None
            cx = sum(p[0] for p in pts) / len(pts)
            cy = sum(p[1] for p in pts) / len(pts)
            best, dist = None, None
            for b in bosses:
                for m, x, y in b["pos"]:
                    if m == mid and x is not None:
                        d = math.hypot(x - cx, y - cy)
                        if dist is None or d < dist:
                            best, dist = b["wing"], d
            return best

        for npc in sorted(inside - boss_npcs):
            w = nearest_wing(where(npc))
            if w is not None:
                self.npc_wing.setdefault(npc, w)

        # the creatures AtlasLoot lists loot for that none of our bosses is (its creature, else the one
        # fought inside of its name): a rare, else a named one (Gyth, the Stratholme Courier), each its
        # own entry; one no one has seen fought here yet, by AtlasLoot's word only (unseen)
        al_of = {id(x): a for a in self.al_by_map.get(mid, ()) for x in a["bosses"] if not x["trash"]}
        al_for, named, unseen = {}, set(), []
        for x in [x for a in self.al_by_map.get(mid, ()) for x in a["bosses"]
                  if not x["trash"] and id(x) not in self.al_used]:
            npcs = [n for n in x["npcs"] or [n for n in inside if compact((self.npcs.get(n) or {}).get("name") or "")
                                             == compact(x["name"])] if n not in boss_npcs]
            if len(npcs) != 1 or npcs[0] in al_for:
                continue
            npc = npcs[0]
            al_for[npc] = x
            if npc in inside:
                if (self.npcs.get(npc) or {}).get("rank") not in (2, 4):
                    named.add(npc)
            elif npc in self.npcs:
                unseen.append(npc)
        for npc in sorted(inside - boss_npcs):
            n = self.npcs.get(npc)
            if n and (n.get("rank") in (2, 4) or npc in named):
                loot, seen, _ = self.boss_loot([npc], [], [], mid)
                # (and what AllTheThings lists for it, chances not known)
                a = self.att_npc.get(npc)
                if a:
                    have = dict(loot)
                    loot = self.loot_order(loot + [(i, 0) for i in a["items"]
                                                   if i not in have and self.keep_item(i, 0, 0, mid, listed=True)])
                rare = {"name": n["name"], "npcs": [npc], "objects": [], "loot": loot, "seen": seen,
                        "rare": True, "pos": []}
                if npc in named:
                    rare["named"] = True
                # (and what AtlasLoot lists for it)
                for x in [x for al in self.al_by_map.get(mid, ()) for x in al["bosses"]
                          if not x["trash"] and id(x) not in self.al_used and (npc in x["npcs"] or al_for.get(npc) is x)]:
                    self.al_used.add(id(x))
                    self.atlasloot_onto(rare, x["items"], mid, "rare %s" % x["name"])
                w = self.known_wing(n["name"], wings) or nearest_wing(where(npc))
                if rare["loot"] and w is not None:
                    rare["wing"] = w
                    out.append(rare)
        for npc in unseen:
            x, n = al_for[npc], self.npcs[npc]
            a = al_of[id(x)]
            w = wings[0] if len(wings) == 1 else \
                next((w for w in wings if compact(w["name"]) in (compact(a["name"]), compact(a["key"]))), None)
            if w is None:
                continue
            att = self.att_npc.get(npc)
            loot = [(i, 0) for i in (att["items"] if att else []) if self.keep_item(i, 0, 0, mid, listed=True)]
            rare = {"name": n["name"], "npcs": [npc], "objects": [], "loot": self.loot_order(loot), "seen": 0,
                    "rare": True, "pos": [], "wing": w}
            if n.get("rank") not in (2, 4):
                rare["named"] = True
            self.al_used.add(id(x))
            self.atlasloot_onto(rare, x["items"], mid, "unseen %s" % x["name"])
            if rare["loot"]:
                out.append(rare)
        # trash: items only creatures inside drop
        outside = collections.defaultdict(set)
        for npc, acc in self.eg_npc.items():
            if npc not in inside:
                for i in acc["items"]:
                    outside[i].add(npc)
        per_wing = collections.defaultdict(lambda: collections.defaultdict(lambda: [0, 0]))
        for npc in sorted(inside - boss_npcs):
            n = self.npcs.get(npc) or {}
            if n.get("rank") in (2, 4) or npc in named:
                continue
            acc = self.eg_npc.get(npc)
            if not acc or not acc["windows"]:
                continue
            w = nearest_wing(where(npc))
            if w is None:
                continue
            for i, d in acc["items"].items():
                it = self.items.get(i)
                if not it or i in outside or i in self.world_items or len(self.droppers.get(i, ())) > 40:
                    continue
                if it["q"] is not None and it["q"] < 2 and it["cls"] != 9:
                    continue
                if it["cls"] == 12:
                    continue   # (quest items: the quests show them)
                t = per_wing[id(w)][i]
                t[0] += d
                t[1] += acc["windows"]
        for w in wings:
            items = per_wing.get(id(w), {})
            loot = [(i, round(min(100.0, 100.0 * d / win), 2)) for i, (d, win) in items.items()]
            loot.sort(key=lambda t: (-(self.items[t[0]]["q"] or 2), -t[1], t[0]))
            loot = loot[:60]
            # (and what AtlasLoot lists for it, chances not known)
            listed = [i for i in self.atlasloot_trash(mid, w, wings) if i not in dict(loot)]
            if listed:
                self.note("trash loot from AtlasLoot: %s (%d), %d items" % (w["name"], mid, len(listed)))
                loot += self.loot_order([(i, 0) for i in listed])
            if not loot:
                continue
            out.append({"name": "Trash", "trash": True, "npcs": [], "objects": [], "loot": loot, "seen": 0, "wing": w, "pos": []})
        return out

    # ------------------------------------------------------------------ quests
    def read_quests(self):
        """The quests WoW Forever has, from the server's quest records players' clients got (EG Link:
        title, levels, kind, objectives, rewards, who players saw offer and take each) and AllTheThings'
        database (who gives each and where, the quests before it, its side and classes; its rewards
        where EG Link has no record): q, q_start, q_end, q_obj, q_pre, q_rew"""
        # the server's records (EG Link), newest build's last
        self.egq = {}
        for data in self.eg.load("quests.enUS"):
            for qid, r in data.get("quests", {}).items():
                self.egq[int(qid)] = r
        maps = self.wago.by_id("Map")
        closed = {ATT.words(maps[m]["MapName_lang"]) for m in CLOSED_MAPS if m in maps}
        self.att_q = self.att.quests(skip=closed)
        # who players saw offer and take each quest: creatures, objects; and the quests offered or ended
        # inside an instance (hidden: the instance, not who)
        offers, takes = collections.defaultdict(list), collections.defaultdict(list)
        self.hidden = collections.defaultdict(set)
        for data in self.eg.load("npcs"):
            for kind, key in (("npc", "npcs"), ("object", "objects")):
                for oid, r in sorted(data.get(key, {}).items(), key=lambda t: int(t[0])):
                    for table, qs in ((offers, r.get("offers")), (takes, r.get("takes"))):
                        for qid in qs or {}:
                            if (kind, int(oid)) not in table[int(qid)]:
                                table[int(qid)].append((kind, int(oid)))
            for qid, h in data.get("hidden", {}).items():
                for kind in ("offers", "takes"):
                    for m in (h.get(kind) or {}):
                        self.hidden[int(m)].add(int(qid))
        # (and those Chain Reaction's players saw, after EG Link's: who else offers and takes a quest)
        cr_offers, cr_takes = collections.defaultdict(list), collections.defaultdict(list)
        got = collections.Counter()
        for data in self.cr.load("npcs"):
            for kind, key in (("npc", "npcs"), ("object", "objects")):
                for oid, r in sorted(((o, r) for o, r in (data.get(key) or {}).items()
                                      if str(o).isdigit() and isinstance(r, dict)), key=lambda t: int(t[0])):
                    got["read"] += 1
                    for table, mine, qs in ((cr_offers, offers, r.get("offers")), (cr_takes, takes, r.get("takes"))):
                        for qid in qs or {}:
                            if str(qid).isdigit() and (kind, int(oid)) not in mine.get(int(qid), ()) \
                                    and (kind, int(oid)) not in table[int(qid)]:
                                table[int(qid)].append((kind, int(oid)))
            for qid, h in (data.get("hidden") or {}).items():
                for kind in ("offers", "takes"):
                    for m in (h.get(kind) or {}):
                        if str(m).isdigit() and str(qid).isdigit() and int(qid) not in self.hidden.get(int(m), ()):
                            self.hidden[int(m)].add(int(qid))
                            got["hidden"] += 1
        eg_offers, eg_takes = offers, takes
        offers = collections.defaultdict(list, {q: list(v) for q, v in eg_offers.items()})
        takes = collections.defaultdict(list, {q: list(v) for q, v in eg_takes.items()})
        for table, cr in ((offers, cr_offers), (takes, cr_takes)):
            for qid, who in cr.items():
                table[qid] += who
        self.q = {}
        self.q_start = collections.defaultdict(list)
        self.q_end = collections.defaultdict(list)
        self.q_obj = collections.defaultdict(list)
        self.q_pre = collections.defaultdict(list)
        self.q_rew = collections.defaultdict(list)
        self.giver_at = {}      # ("npc", creature) -> (uiMap, x, y): where AllTheThings says it gives a quest
        told = self.text_enders(offers, takes)
        self.q_told = set()     # (the quests whose taker is only who their text names)
        starter_items = collections.defaultdict(list)
        for iid in sorted(self.items):
            if self.items[iid]["startQuest"]:
                starter_items[self.items[iid]["startQuest"]].append(iid)
        # (a quest is the game's when players saw someone offer or take it, or AllTheThings lists it: the
        # server answers for the ones it has but doesn't give, such as those of the raids WoW Forever
        # hasn't opened (Zul'Gurub's Paragons of Power) and those it replaced (dungeon set 2's), which
        # AllTheThings leaves out)
        seen = set(offers) | set(takes) | {q for qs in self.hidden.values() for q in qs}
        unseen = 0
        for qid in sorted(set(self.egq) | set(self.att_q)):
            e, a = self.egq.get(qid) or {}, self.att_q.get(qid) or {}
            title = e.get("title") or a.get("name")
            if not title:
                continue
            if qid not in self.att_q and qid not in seen:
                unseen += 1
                continue
            self.q[qid] = {"id": qid, "title": title, "level": e.get("level") or 0,
                           "min_level": e.get("minLevel") or a.get("lvl") or 0,
                           "side": a.get("side") or race_side(e.get("raceMask")), "classes": a.get("classes") or 0,
                           "type": e.get("questInfoId"), "zone_area": e.get("zoneAreaId"),
                           "repeatable": bool(a.get("repeatable") or (e.get("flags") or 0) & QUEST_REPEATS)}
            # (who players saw offer it, who AllTheThings says gives it; else an object it says provides it;
            # the items that start it (ItemSparse). Not the server's startItemId: the item the quest gives
            # when it's taken)
            # (and after them those only Chain Reaction's players saw)
            starts = list(eg_offers.get(qid, []))
            starts += [("npc", g) for g in a.get("givers", []) if ("npc", g) not in starts]
            if not starts:
                starts += [("object", i) for k, i in a.get("starts", []) if k == "o"]
            new = [s for s in cr_offers.get(qid, []) if s not in starts]
            got["givers"] += bool(new)
            got["first giver"] += bool(new and not starts)
            starts += new
            starts += [("item", i) for i in starter_items.get(qid, []) if ("item", i) not in starts]
            self.q_start[qid] = starts
            self.q_end[qid] = list(takes.get(qid, []))
            got["takers"] += bool(cr_takes.get(qid))
            got["first taker"] += bool(cr_takes.get(qid) and not eg_takes.get(qid))
            if not self.q_end[qid] and qid in told:
                self.q_end[qid] = [("npc", told[qid])]
                self.q_told.add(qid)
            for o in e.get("objectives") or []:
                kind = EG_OBJECTIVES.get(o.get("type"))
                if kind and o.get("objectId"):
                    self.q_obj[qid].append({"kind": kind, "target": o["objectId"], "count": o.get("amount") or 1})
            if not self.q_obj.get(qid):
                for k, i in a.get("objectives", []):
                    if k in ("i", "o"):
                        self.q_obj[qid].append({"kind": "item" if k == "i" else "object", "target": i, "count": 1})
            if e:
                rw = e.get("rewards") or {}
                self.q_rew[qid] = [{"kind": "item", "id": x["itemId"]} for x in rw.get("items") or [] if x.get("itemId")] + \
                    [{"kind": "choice", "id": x["itemId"]} for x in rw.get("choices") or [] if x.get("itemId")]
            elif a.get("rewards"):
                # (AllTheThings doesn't tell the rewards from the ones to choose from: several are a choice)
                kind = "choice" if len(a["rewards"]) > 1 else "item"
                self.q_rew[qid] = [{"kind": kind, "id": i} for i in a["rewards"]]
            if a.get("coord") and len(a.get("givers", [])) == 1:
                self.giver_at.setdefault(("npc", a["givers"][0]), a["coord"])
        # a quest AllTheThings gives no side: that of the creatures players saw give it, when they're all of
        # one side (a quest an object or an item starts is anyone's); one it gives no classes: the class its
        # rewards are for, when every one of them is that one class's (Blizzard's items)
        sides = self.caches.sides()
        guessed = collections.Counter()
        for qid, q in self.q.items():
            if not q["side"] and self.q_start.get(qid):
                ss = {sides.get(n, 0) if k == "npc" else 0 for k, n in self.q_start[qid]}
                if len(ss) == 1 and 0 not in ss:
                    q["side"] = ss.pop()
                    guessed["side"] += 1
            if not q["classes"] and self.q_rew.get(qid):
                cs = {(self.items[r["id"]]["classes"] if r["id"] in self.items else -1) for r in self.q_rew[qid]}
                c = cs.pop() if len(cs) == 1 else -1
                if c > 0 and c & ALL_CLASSES == c and bin(c).count("1") == 1:
                    q["classes"] = c
                    guessed["classes"] += 1
        self.note("quests' sides from their givers' %d, classes from their rewards' %d" % (guessed["side"], guessed["classes"]))
        # the quests before each: AllTheThings' (one that's a breadcrumb only leads to it); where it lists
        # none, those whose record names this one as the next (one of them, when several do)
        after = collections.defaultdict(list)
        for qid, e in self.egq.items():
            if e.get("nextQuestId") in self.q and qid in self.q and qid != e["nextQuestId"]:
                after[e["nextQuestId"]].append(qid)
        for qid in self.q:
            a = self.att_q.get(qid) or {}
            pres = [x for x in a.get("pre", []) if x in self.q and x != qid]
            if pres:
                for x in pres:
                    self.q_pre[qid].append({"pre": x, "mode": "any" if a.get("any") or self.alternatives(pres) else "all",
                                            "breadcrumb": bool((self.att_q.get(x) or {}).get("breadcrumb"))})
            else:
                for x in sorted(after.get(qid, [])):
                    self.q_pre[qid].append({"pre": x, "mode": "any" if len(after[qid]) > 1 else "all",
                                            "breadcrumb": bool((self.att_q.get(x) or {}).get("breadcrumb"))})
        self.ui_maps = set(self.wago.by_id("UiMap"))
        self.places = self.caches.places()
        self.att_at = self.att.places()
        if got["read"]:
            self.note("Chain Reaction's npcs: %d read; more givers for %d quests (%d had none), more takers for %d (%d "
                      "had none), %d quests offered or taken inside instances; sides for %d creatures, places for %d "
                      "creatures and objects EG Link has none of" % (
                          got["read"], got["givers"], got["first giver"], got["takers"], got["first taker"],
                          got["hidden"], self.caches.cr_sides, self.caches.cr_placed))
        self.note("quests: %d (EG Link's records %d, AllTheThings' %d; %d no one gave or AllTheThings lists left "
                  "out); offered by someone known %d, turned in %d (players saw it %d)" % (
                      len(self.q), len(self.egq), len(self.att_q), unseen, sum(1 for q in self.q if self.q_start.get(q)),
                      sum(1 for q in self.q if self.q_end.get(q)), sum(1 for q in self.q if takes.get(q))))

    def alternatives(self, qids):
        """whether no one could do them all, so only one of them is needed: several quests of one title (a
        side's or a class's copies), or each pair of them for other sides or other classes"""
        if len(qids) < 2:
            return False
        qs = [self.q[x] for x in qids]
        if len({q["title"] for q in qs}) == 1:
            return True
        return all((a["side"] and b["side"] and a["side"] != b["side"])
                   or (a["classes"] and b["classes"] and not a["classes"] & b["classes"])
                   for n, a in enumerate(qs) for b in qs[n + 1:])

    # (the words before a name the objectives send the player to: "Return to", "Speak with")
    TOLD = re.compile(r"(?:\bto|\bwith|\bfor|\bsee|\bfind|\bvisit)\s+(?:the\s+)?$", re.I)

    def text_enders(self, offers, takes):
        """quest -> creature: who the quest's objectives (the server's text, EG Link) send the player to
        ("Return to Marshal Dughan", "Speak with Denalan"): the last full name after "to", "with", "for",
        "see", "find" or "visit" of someone who gives or takes quests (EG Link, AllTheThings), not one
        that's someone's ("Abercrombie's Letter"); none where several such people have the name. Checked
        against the quests players saw turned in: 99% of them right."""
        givers = {n for ids in list(offers.values()) + list(takes.values()) for k, n in ids if k == "npc"}
        givers |= {n for a in self.att_q.values() for n in a["givers"]}
        takers = {n for ids in takes.values() for k, n in ids if k == "npc"}
        names = collections.defaultdict(set)
        for n, r in self.npcs.items():
            if n in givers and len(r.get("name") or "") > 3:
                names[r["name"]].add(n)
        if not names:
            return {}
        rx = re.compile(r"\b(" + "|".join(re.escape(n) for n in sorted(names, key=len, reverse=True)) + r")\b")
        out = {}
        for qid, r in self.egq.items():
            text = r.get("objectivesText") or ""
            told = [m for m in rx.finditer(text) if not text[m.end():].startswith("'")
                    and self.TOLD.search(text[:m.start()])]
            if not told:
                continue
            ids = names[told[-1].group(1)]
            if len(ids) > 1 and len(ids & takers) == 1:
                ids = ids & takers
            if len(ids) == 1:
                out[qid] = next(iter(ids))
        return out

    def read_places(self):
        """where players saw creatures and objects (EG Link) and where AllTheThings puts them, for place(),
        when read_quests hasn't read them (the loot export doesn't read the quests: no quest giver's place)"""
        if not hasattr(self, "places"):
            self.ui_maps = set(self.wago.by_id("UiMap"))
            self.places = self.caches.places()
            self.att_at = self.att.places()
        if not hasattr(self, "giver_at"):
            self.giver_at = {}

    def place(self, kind, oid):
        """(uiMap, x, y) of a creature or object in the open world (map share 0..1): where players saw it
        (EG Link; the map they saw it on most, the middle of those places), else where AllTheThings says it
        gives a quest, or where it puts it (the same way); or None"""
        maps = self.wago.by_id("Map")
        on = collections.defaultdict(list)
        for inst, ui, x, y in self.places.get((kind, oid), []):
            if ui in self.ui_maps and x is not None and y is not None and (maps.get(inst) or {}).get("InstanceType") == "0":
                on[ui].append((x, y))
        if on:
            ui = max(sorted(on), key=lambda u: len(on[u]))
            return (ui, round(median([x for x, _ in on[ui]]), 4), round(median([y for _, y in on[ui]]), 4))
        at = self.giver_at.get((kind, oid))
        if at and at[0] in self.ui_maps:
            return at
        on = collections.defaultdict(list)
        for ui, x, y in self.att_at.get((kind, oid), []):
            if ui in self.ui_maps:
                on[ui].append((x, y))
        if on:
            ui = max(sorted(on), key=lambda u: len(on[u]))
            return (ui, round(median([x for x, _ in on[ui]]), 4), round(median([y for _, y in on[ui]]), 4))
        return None

    def instance_quests(self):
        areas = collections.defaultdict(set)
        for r in self.wago.rows("AreaTable"):
            areas[int(r["ContinentID"])].add(int(r["ID"]))
        # (who drops each item: EG Link's drops, Questie's traces, the creatures AllTheThings says carry a
        # quest's item)
        item_droppers = collections.defaultdict(set)
        for npc, acc in self.eg_npc.items():
            for i in acc["items"]:
                item_droppers[i].add(npc)
        for npc, items in self.qt.npc.items():
            for i in items:
                item_droppers[i].add(npc)
        for a in self.att_q.values():
            for i, crs in a.get("carriers", {}).items():
                item_droppers[i].update(crs)
        # (the quests AllTheThings lists in an instance's file: its quests)
        maps = self.wago.by_id("Map")
        att_file = collections.defaultdict(set)
        for qid, a in self.att_q.items():
            for f in a["files"]:
                if f.startswith("dungeons & raids/"):
                    att_file[re.sub(r"^(\d+ )+", "", ATT.words(f.split("/")[-1][:-4]))].add(qid)
        by_map = collections.defaultdict(list)
        for w in self.instances:
            if not w.get("world"):
                by_map[w["map"]].append(w)
        self.dungeon_quests = set()
        for mid, wings in by_map.items():
            listed = att_file.get(ATT.words(maps[mid]["MapName_lang"]), set()) if mid in maps else set()
            inside = set(self.inst_creatures.get(mid, set())) | wings[0]["boss_npcs"]
            wing_npcs = {id(w): {n for b in w["bosses"] for n in b["npcs"]} for w in wings}
            found = {}
            for qid, q in self.q.items():
                why = None
                eq = self.egq.get(qid) or {}
                if q.get("zone_area") in areas[mid] or eq.get("zoneAreaId") in areas[mid]:
                    why = "area"
                targets = set()
                for o in self.q_obj.get(qid, []):
                    if o["kind"] == "kill" and o.get("target") in inside:
                        targets.add(o["target"])
                    elif o["kind"] == "item" and o.get("target") is not None:
                        d = item_droppers.get(o["target"], set())
                        if d and len(d & inside) * 5 >= len(d) * 4:
                            targets.update(d & inside)
                if targets and (why or q.get("type") in (81, 62) or targets & wings[0]["boss_npcs"]):
                    why = why or "objective"
                if qid in self.hidden.get(mid, ()):
                    why = why or "inside"
                if qid in listed:
                    why = why or "AllTheThings"
                if why:
                    found[qid] = targets
            for w in wings:
                own = wing_npcs[id(w)]
                w["quests"] = sorted(q for q, t in found.items()
                                     if len(wings) == 1 or not t or (t & own)
                                     or not any(t & wing_npcs[id(x)] for x in wings))
                self.dungeon_quests.update(w["quests"])

    def quest_closure(self, roots):
        """the quests to ship: these, every quest before them, and the ones they lead on to"""
        nxt = collections.defaultdict(set)
        for qid, pres in self.q_pre.items():
            for p in pres:
                nxt[p["pre"]].add(qid)
        out = set()
        stack = list(roots)
        while stack:
            qid = stack.pop()
            if qid in out or qid not in self.q:
                continue
            out.add(qid)
            for p in self.q_pre.get(qid, []):
                stack.append(p["pre"])
        # what follows, a few steps
        frontier = set(roots)
        for _ in range(12):
            new = set()
            for qid in frontier:
                for n in nxt.get(qid, ()):
                    if n not in out and n in self.q:
                        new.add(n)
            out |= new
            frontier = new
            if not frontier:
                break
        return out

    def quest_record(self, qid):
        q = self.q[qid]
        eq = self.egq.get(qid) or {}
        starts = []
        for kind, oid in self.q_start.get(qid, []):
            starts.append({"npc": "n", "object": "o", "item": "i"}.get(kind, "n") + str(oid))
        ends = []
        for kind, oid in self.q_end.get(qid, []):
            ends.append({"npc": "n", "object": "o"}.get(kind, "n") + str(oid))
        pre, anyof, lead = [], [], []
        for p in self.q_pre.get(qid, []):
            if p.get("breadcrumb"):
                lead.append(p["pre"])
            elif p["mode"] == "any":
                anyof.append(p["pre"])
            else:
                pre.append(p["pre"])
        if len(anyof) == 1:   # ("one of" a single quest: that quest)
            pre += anyof
            anyof = []
        obj = []
        for o in self.q_obj.get(qid, []):
            t = {"kill": "k", "item": "i", "object": "o", "event": "e", "talk": "t"}.get(o["kind"])
            if t and o.get("target") is not None:
                obj.append(t + str(o["target"]) + ("x" + str(o["count"]) if (o.get("count") or 1) > 1 else ""))
        rew, choice = [], []
        for r in self.q_rew.get(qid, []):
            if r["kind"] == "item" and r["id"] in self.items:
                rew.append(r["id"])
            elif r["kind"] == "choice" and r["id"] in self.items:
                choice.append(r["id"])
        rec = {
            "t": q.get("title") or eq.get("title") or ("#%d" % qid),
            "l": q.get("level") or eq.get("level") or 0,
            "m": q.get("min_level") or eq.get("minLevel") or 0,
        }
        if q.get("side"):
            rec["f"] = q["side"]
        if q.get("classes"):
            rec["c"] = q["classes"]
        if q.get("type") == 81:
            rec["k"] = "d"
        elif q.get("type") == 62:
            rec["k"] = "r"
        elif q.get("type") == 41:
            rec["k"] = "p"
        if q.get("repeatable"):
            rec["rep"] = True
        if starts:
            rec["s"] = starts
        if ends:
            rec["e"] = ends
        if pre:
            rec["p"] = sorted(pre)
        if anyof:
            rec["a"] = sorted(anyof)
        if lead:
            rec["b"] = sorted(lead)
        if obj:
            rec["o"] = obj
        if rew:
            rec["r"] = rew
        if choice:
            rec["ch"] = choice
        return rec

    # ------------------------------------------------------------------ professions
    def era_sparse(self):
        """Classic Era's ItemSparse rows by item, read the first time a recipe item needs one ({} when
        wago.tools can't give it: those recipes then keep what the rest says)"""
        if getattr(self, "_era_sparse", None) is None:
            try:
                self._era_sparse = Wago(self.cache, ERA_BUILD).by_id("ItemSparse")
            except (OSError, ValueError, SystemExit) as e:
                print("warning: Classic Era's ItemSparse: %s" % e, file=sys.stderr)
                self._era_sparse = {}
        return self._era_sparse

    def spell_reagents(self):
        """what each spell asks for, { spell: [item, count, item, count, ...] }: the client build's
        SpellReagents rows, those the server sends by hotfix (tools/hotfixes.json) in place of the
        client's of the same ID. An item with count 0 is one the spell no longer asks for."""
        rows = {int(r["ID"]): [int(r["SpellID"])] + [int(r[f % i]) for i in range(8) for f in ("Reagent_%d", "ReagentCount_%d")]
                for r in self.wago.rows("SpellReagents")}
        # (None: a row the server removed)
        rows.update((int(k), v or [0]) for k, v in self.hot.get("SpellReagents", {}).items())
        out = {}
        for spell, *pairs in rows.values():
            asked = [x for it, n in zip(pairs[::2], pairs[1::2]) if it and n for x in (it, n)]
            if asked:
                out[spell] = asked
        return out

    def read_professions(self):
        skill = self.wago.by_id("SkillLine")
        parent = {i: int(r["ParentSkillLineID"]) or i for i, r in skill.items()}
        abil = self.wago.rows("SkillLineAbility")
        eff = collections.defaultdict(list)
        for r in self.wago.rows("SpellEffect"):
            eff[int(r["SpellID"])].append(r)
        reag = self.spell_reagents()
        # recipe items: the craft an item teaches (this build's recipes name it as their learn
        # trigger's spell; older ones cast a spell whose effect learns it); of several items for one
        # craft, one whose source is known, else the first
        item_effect = self.wago.by_id("ItemEffect")
        spells = collections.defaultdict(list)     # item -> [(trigger, spell)]: 0 used, 1 worn, 2 on a hit
        teaches = collections.defaultdict(set)
        for r in self.wago.rows("ItemXItemEffect"):
            ie = item_effect.get(int(r["ItemEffectID"]))
            if not ie:
                continue
            iid = int(r["ItemID"])
            if ie["TriggerType"] in ("0", "1", "2") and int(ie["SpellID"]):
                spells[iid].append((ie["TriggerType"], int(ie["SpellID"])))
            if (self.items.get(iid) or {}).get("cls") != 9:
                continue
            if ie["TriggerType"] == "6" and int(ie["SpellID"]):
                teaches[int(ie["SpellID"])].add(iid)
            for e in eff.get(int(ie["SpellID"]), []):
                if e["Effect"] == "36" and int(e["EffectTriggerSpell"]):
                    teaches[int(e["EffectTriggerSpell"])].add(iid)
        inside = {i for w in self.lib_records for b in w["bosses"] for i, _ in b["loot"]}
        teaches = {sid: min(items, key=lambda i: (not (self.sources_of(i) or i in inside), i))
                   for sid, items in teaches.items()}
        stats = Stats(self.wago, eff)
        sparse = self.wago.by_id("ItemSparse")
        self.item_sets = set()
        equipped = {int(r["SpellID"]): r for r in self.wago.rows("SpellEquippedItems")}
        trained = {}      # craft -> the skill a trainer asks for it (EG Link: what its trainers' windows said)
        # (and what trainers ask for it, in copper, without a reputation's discount; who teaches it)
        self.trainer_cost, self.trainers_of = {}, collections.defaultdict(set)
        for data in self.eg.load("trainers"):
            for npc, t in data.get("trainers", {}).items():
                for sid, service in t.get("services", {}).items():
                    trained[int(sid)] = max(trained.get(int(sid), 0), int(service.get("skillRank") or 0))
                    costs = [int(c) for c in (service.get("costs") or {}).values() if c]
                    if costs:
                        self.trainer_cost[int(sid)] = max(self.trainer_cost.get(int(sid), 0), max(costs))
                    self.trainers_of[int(sid)].add(int(npc))
        # (Chain Reaction's players' trainers: who else teaches a craft; the skill and the price only of
        # those EG Link saw no trainer of)
        cr_trained, cr_cost = {}, {}
        got = collections.Counter()
        for data in self.cr.load("trainers"):
            for npc, t in (data.get("trainers") or {}).items():
                if not str(npc).isdigit() or not isinstance(t, dict):
                    continue
                got["read"] += 1
                for sid, service in (t.get("services") or {}).items():
                    if not str(sid).isdigit() or not isinstance(service, dict):
                        continue
                    sid = int(sid)
                    cr_trained[sid] = max(cr_trained.get(sid, 0), count(service.get("skillRank")))
                    costs = [c for c in cr_costs(service).values() if c]
                    if costs:
                        cr_cost[sid] = max(cr_cost.get(sid, 0), max(costs))
                    got["teachers"] += int(npc) not in self.trainers_of[sid]
                    self.trainers_of[sid].add(int(npc))
        for sid, k in cr_trained.items():
            got["skills"] += sid not in trained
            trained.setdefault(sid, k)
        for sid, c in cr_cost.items():
            got["prices"] += sid not in self.trainer_cost
            self.trainer_cost.setdefault(sid, c)
        if got["read"]:
            self.note("Chain Reaction's trainers: %d read, %d more teachers of a spell, skills for %d spells and prices "
                      "for %d no trainer EG Link saw teaches" % (got["read"], got["teachers"], got["skills"], got["prices"]))
        # (Chain Reaction's players' profession windows, every build's counts added: the reagents most often
        # seen, how often, by how many players at most; the colours seen at each rank)
        cr_recipes = {}
        for data in self.cr.load("recipes"):
            for sid, r in (data.get("recipes") or {}).items():
                if not str(sid).isdigit() or not isinstance(r, dict):
                    continue
                c = cr_recipes.setdefault(int(sid), {"variants": collections.Counter(), "seen": 0, "sources": 0,
                                                     "difficulty": collections.defaultdict(collections.Counter)})
                variants = r.get("reagentVariants") or {}
                if not variants and isinstance(r.get("reagents"), dict):
                    variants = {",".join("%sx%s" % (i, n) for i, n in sorted(r["reagents"].items(), key=lambda t: int(t[0]))):
                                count(r.get("seen")) or 1}
                for sig, n in variants.items():
                    c["variants"][sig] += count(n)
                c["seen"] += count(r.get("seen"))
                c["sources"] = max(c["sources"], count(r.get("sources")))
                for rank, colours in (r.get("difficulty") or {}).items():
                    for colour, n in (colours or {}).items():
                        c["difficulty"][rank][colour] += count(n)
        cr_used, cr_got, self.cr_lines = set(), collections.Counter(), []
        self.made_count = {}   # craft -> how many items one craft makes, when more than one
        self.profs = []
        self.recipe_items = set()
        self.enchant_gaps = []    # what of the enchantments is no amount, for the report
        for sk in PROFESSIONS:
            rows = []
            seen = set()
            for a in abil:
                line = int(a["SkillLine"])
                if parent.get(line, line) != sk:
                    continue
                sid = int(a["Spell"])
                if sid in seen:
                    continue
                made, enchant = 0, False
                for e in eff.get(sid, []):
                    if e["Effect"] in ("24", "157") and int(e["EffectItemType"]):
                        made = int(e["EffectItemType"])
                        n = int(float(e["EffectBasePointsF"] or 0))
                        if n > 1:
                            self.made_count[sid] = n
                    elif e["Effect"] == "53":
                        enchant = True
                if not made and not enchant:
                    continue
                if made and made not in self.items:
                    continue
                seen.add(sid)
                # (the skill to learn it: this build's abilities mostly say 1, so the recipe item's
                # or its trainer's, the lower; a recipe item this client has no row of, Classic Era's)
                learn = [trained[sid]] if trained.get(sid) else []
                if sid in teaches:
                    row = sparse.get(teaches[sid]) or self.era_sparse().get(teaches[sid])
                    if row:
                        learn.append(int(row["RequiredSkillRank"] or 0))
                k = max([int(a["MinSkillLineRank"]), min(learn)] if learn else [int(a["MinSkillLineRank"])])
                # (nothing says it: no trainer or recipe item known, and not learnt with the profession:
                # the skill it turns yellow at, as Wowhead gives these, rather than the ability's 1)
                if not learn and k <= 1 and a["AcquireMethod"] not in ("1", "2"):
                    k = max(k, int(a["TrivialSkillLineRankLow"] or 0))
                rec = {"s": sid, "k": k}
                if made:
                    rec["i"] = made
                else:
                    rec["e"] = enchant_slot(equipped.get(sid))
                if int(a["TrivialSkillLineRankLow"]):
                    rec["y"] = int(a["TrivialSkillLineRankLow"])
                if int(a["TrivialSkillLineRankHigh"]):
                    rec["g"] = int(a["TrivialSkillLineRankHigh"])
                if sid in teaches:
                    rec["r"] = teaches[sid]
                    self.recipe_items.add(teaches[sid])
                if sid in trained:
                    rec["t"] = True
                elif sid not in teaches and a["AcquireMethod"] in ("1", "2"):
                    rec["a"] = True
                if sid in reag:
                    rec["re"] = reag[sid]
                if sid in cr_recipes:
                    cr_used.add(sid)
                    self.cr_recipe(rec, cr_recipes[sid], a, reag.get(sid), cr_got)
                if made:
                    it, row = self.items[made], sparse.get(made)
                    keys, main = stats.made(row, sorted(spells.get(made, [])), (it["cls"], it["sub"]) == (0, 5))
                    if it["set"]:
                        rec["set"] = it["set"]
                        self.item_sets.add(rec["set"])
                    if row and it["cls"] in (1, 11) and int(row["ContainerSlots"]):
                        rec["sl"] = int(row["ContainerSlots"])
                else:
                    keys = []
                    for e in sorted(eff.get(sid, []), key=lambda x: int(x["EffectIndex"])):
                        if e["Effect"] == "53":
                            keys += stats.enchant(int(e["EffectMiscValue_0"]))
                            if "en" not in rec:
                                self.put_enchant(rec, int(e["EffectMiscValue_0"]), stats, "recipe %d" % sid)
                    keys = Stats.tidy(keys)
                    main = len(keys)
                if keys:
                    rec["st"] = keys
                    if main < len(keys):
                        rec["sm"] = main
                rows.append(rec)
            rows.sort(key=lambda r: (r["k"], r.get("y", 0), r["s"]))
            self.profs.append({"id": sk, "icon": int(skill[sk]["SpellIconFileID"]), "name": skill[sk]["DisplayName_lang"], "recipes": rows})
        if cr_recipes:
            self.note("Chain Reaction's recipes: %d read (%d none of the professions' recipes here); reagents for %d the "
                      "tables have none for (%d more seen too seldom), %d whose reagents differ from the tables' "
                      "(below), %d with a reagent the tables don't know; yellow inferred for %d, grey for %d" % (
                          len(cr_recipes), len(set(cr_recipes) - cr_used), cr_got["reagents"], cr_got["seldom"],
                          cr_got["differ"], cr_got["unknown"], cr_got["y"], cr_got["g"]))
            for line in self.cr_lines:
                self.note("  " + line)
        self.read_enchant_items(spells, eff, equipped, stats)

    @staticmethod
    def reagent_signature(sig):
        """Chain Reaction's reagent signature ("<item>x<count>,...") -> { item: count }, or None"""
        out = {}
        for part in str(sig).split(","):
            m = re.match(r"^\s*(\d+)x(\d+)\s*$", part)
            if not m:
                return None
            out[int(m.group(1))] = out.get(int(m.group(1)), 0) + int(m.group(2))
        return out or None

    def cr_recipe(self, rec, c, ability, mine, got):
        """What Chain Reaction's players' profession windows add to a recipe (rec, read_professions'): its
        reagents where the tables and the hotfixes have none (mine: theirs, [item, count, ...]), once seen
        twice or by two players, and only items the tables know; where they differ from the tables', a line
        in the report. Its yellow and grey where the client's SkillLineAbility row has 0 (colour_ranks)."""
        sigs = sorted(c["variants"].items(), key=lambda t: (-t[1], t[0]))
        got_re = self.reagent_signature(sigs[0][0]) if sigs and sigs[0][1] else None
        if got_re:
            if any(i not in self.items for i in got_re):
                got["unknown"] += 1
            elif not mine:
                if c["seen"] >= 2 or c["sources"] >= 2:
                    rec["re"] = [x for i in sorted(got_re) for x in (i, got_re[i])]
                    got["reagents"] += 1
                else:
                    got["seldom"] += 1
            elif dict(zip(mine[::2], mine[1::2])) != got_re:
                got["differ"] += 1
                self.cr_lines.append("recipe %d %s: reagents %s in the tables, %s in players' windows (seen %d, by %d "
                                     "players)" % (rec["s"], (self.items.get(rec.get("i")) or {}).get("name") or "", mine,
                                                   [x for i in sorted(got_re) for x in (i, got_re[i])], sigs[0][1],
                                                   c["sources"]))
        if not int(ability["TrivialSkillLineRankLow"]) or not int(ability["TrivialSkillLineRankHigh"]):
            y, g = colour_ranks(c["difficulty"])
            if y and not int(ability["TrivialSkillLineRankLow"]) and "y" not in rec:
                rec["y"] = y
                got["y"] += 1
            if g and not int(ability["TrivialSkillLineRankHigh"]) and "g" not in rec:
                rec["g"] = g
                got["g"] += 1

    def put_enchant(self, rec, eid, stats, what):
        """an enchantment's ID (the one item links carry), its SpellItemEnchantment effects and their
        amounts into a record; what of it is no amount goes into the build's report"""
        rec["en"] = eid
        got = stats.amounts(eid)
        if got is None:
            self.enchant_gaps.append("%s: enchantment %d, which the game hasn't" % (what, eid))
            return
        effects, amounts, rest = got
        if effects:
            rec["ef"] = effects
        else:
            rest.append("no effects")
        if amounts:
            rec["am"] = amounts
        if rest:
            self.enchant_gaps.append("%s: enchantment %d %s: %s" % (
                what, eid, self.wago.by_id("SpellItemEnchantment")[eid]["Name_lang"], ", ".join(rest)))

    def read_enchant_items(self, spells, eff, equipped, stats):
        """The items that put an enchantment on when used (their spell's SpellEffect 53): armor kits,
        scopes, shield spikes, weapon chains, arcanums, the Argent Dawn's mantles... Of the many the client
        has, the ones a recipe here makes or something is known to give (a vendor, a quest, a drop): the
        client keeps placeholders and items nobody can get yet (the closed raids' rewards). Not the recipe
        items, whose spell teaches the enchanting recipe."""
        crafted = {r["i"] for p in self.profs for r in p["recipes"] if r.get("i")}
        self.enchant_items = {}
        for iid in sorted(spells):
            it = self.items.get(iid)
            if not it or it["cls"] == 9 or not it["name"]:
                continue
            for trigger, sid in sorted(spells[iid]):
                put = [e for e in sorted(eff.get(sid, []), key=lambda x: int(x["EffectIndex"])) if e["Effect"] == "53"]
                if trigger != "0" or not put:
                    continue
                if iid not in crafted and not self.sources_of(iid):
                    break
                rec = {"sp": sid, "sl": enchant_slots(equipped.get(sid))}
                if it["level"] > 1:
                    rec["lv"] = it["level"]
                self.put_enchant(rec, int(put[0]["EffectMiscValue_0"]), stats, "item %d %s" % (iid, it["name"]))
                self.enchant_items[iid] = rec
                break
        n_rec = sum(1 for p in self.profs for r in p["recipes"] if "en" in r)
        self.note("enchantments: %d recipes, %d items that put one on; parts that are no amount (a proc, a "
                  "spell): %d" % (n_rec, len(self.enchant_items), len(self.enchant_gaps)))
        for line in self.enchant_gaps:
            self.note("  " + line)

    # ------------------------------------------------------------------ vendors
    def read_vendors(self):
        self.vendor_items = collections.defaultdict(dict)    # item -> { npc: { standing: copper } }
        self.vendor_cost = collections.defaultdict(dict)     # item -> { npc: [(currency or item, id, amount)] }
        # (a later build's price at a standing over an earlier one's; an entry that has none at a standing
        # doesn't take away the one an earlier build gave)
        for data in self.eg.load("vendors"):
            for npc, v in data.get("vendors", {}).items():
                npc = int(npc)
                for k, e in v.get("entries", {}).items():
                    iid = e.get("itemId")
                    if not iid:
                        continue
                    self.vendor_items[iid].setdefault(npc, {}).update({int(s): c for s, c in (e.get("costs") or {}).items()})
                    if e.get("costItems"):
                        self.vendor_cost[iid][npc] = [("c" if c.get("currencyId") else "i", c.get("currencyId") or c.get("itemId"), c.get("amount", 1))
                                                      for c in e["costItems"]]
        # (Chain Reaction's players' vendors, only items the tables know: a vendor of an item EG Link didn't
        # see sell it, a price at a standing EG Link has none at, and what an item costs besides money
        # where EG Link saw no vendor ask for anything)
        self.cr_vendors = set()     # (item, npc) only Chain Reaction's players saw
        costed = set(self.vendor_cost)
        cr_cost = collections.defaultdict(dict)
        got = collections.Counter()
        for data in self.cr.load("vendors"):
            for npc, v in (data.get("vendors") or {}).items():
                if not str(npc).isdigit() or not isinstance(v, dict):
                    continue
                npc = int(npc)
                got["read"] += 1
                for k, e in (v.get("entries") or {}).items():
                    iid = e.get("itemId") if isinstance(e, dict) else None
                    if not count(iid) or iid not in self.items:
                        got["unknown"] += bool(iid)
                        continue
                    costs = cr_costs(e)
                    have = self.vendor_items[iid].get(npc)
                    if have is None or (iid, npc) in self.cr_vendors:
                        got["sold"] += have is None
                        self.vendor_items[iid].setdefault(npc, {}).update(costs)
                        self.cr_vendors.add((iid, npc))
                    else:
                        got["prices"] += sum(1 for s in costs if s not in have)
                        for s, c in costs.items():
                            have.setdefault(s, c)
                    parts = []
                    for c in e.get("costItems") or []:
                        cid = c.get("currencyId") or c.get("itemId") if isinstance(c, dict) else None
                        if count(cid) and count(c.get("amount")) and (c.get("currencyId") or cid in self.items):
                            parts.append(("c" if c.get("currencyId") else "i", cid, c["amount"]))
                    if parts and iid not in costed:
                        cr_cost[iid][npc] = parts
        for iid, by in cr_cost.items():
            self.vendor_cost[iid].update(by)
        if got["read"]:
            self.note("Chain Reaction's vendors: %d read; %d items at vendors EG Link didn't see sell them, %d prices at "
                      "standings it has none at, what %d items cost besides money; %d entries of items the tables "
                      "don't know left out" % (got["read"], got["sold"], got["prices"], len(cr_cost), got["unknown"]))
        # (and the vendors AllTheThings lists, their prices not known)
        for iid, recs in self.att_things.items():
            for r in recs:
                if r.get("vendor") and not r.get("given"):
                    self.vendor_items[iid].setdefault(r["vendor"], {})
                    self.cr_vendors.discard((iid, r["vendor"]))

    def vendors_of(self, iid):
        """the vendors of an item, those only Chain Reaction's players saw sell it after the others"""
        return sorted(self.vendor_items.get(iid, {}), key=lambda npc: ((iid, npc) in self.cr_vendors, npc))

    def sources_of(self, iid, limit=3, inside=()):
        """where an item comes from: vendors ("v", npc), quests that reward it ("q", quest), creatures
        and chests that drop it ("d", npc, chance | "o", object, chance; chance in percent of their loot
        windows, 0 not known: fewer than DROPS_SEEN looked at), those with a chance first, the surest of a
        high chance first (sure()), and when more drop it than are listed, ("w", how many in all).
        inside: the instances' bosses that drop it (recipe_bosses), listed too, beyond the limit, each in
        place of its own creatures"""
        if not hasattr(self, "reward_of"):
            self.reward_of = collections.defaultdict(set)
            for qid, rows in self.q_rew.items():
                for r in rows:
                    if r["kind"] in ("item", "choice"):
                        self.reward_of[r["id"]].add(qid)
            # item -> { (kind, creature or object): (drops, loot windows) }: what EG Link's and Chain Reaction's
            # players saw; the creatures and objects Questie's players saw drop it, none counted (0, 0)
            self.dropped_by = collections.defaultdict(dict)
            for kind, eg in (("d", self.eg_npc), ("o", self.eg_obj)):
                for oid, acc in eg.items():
                    if acc["windows"]:
                        for i, d in acc["items"].items():
                            if d > 0:
                                self.dropped_by[i][(kind, oid)] = (min(d, acc["windows"]), acc["windows"])
            for kind, traced in (("d", self.qt.npc), ("o", self.qt.obj)):
                for oid, items in traced.items():
                    for i in items:
                        self.dropped_by[i].setdefault((kind, oid), (0, 0))
        out = []
        for npc in self.vendors_of(iid)[:limit]:
            out.append(["v", npc])
        for qid in sorted(q for q in self.reward_of.get(iid, ()) if q in self.q)[:2]:
            out.append(["q", qid])
        def row(kind, oid, d, n):
            chance = 100.0 * d / n if n >= DROPS_SEEN else 0
            return (chance == 0, -sure(d, n), kind, oid), [kind, oid, round(chance, 2 if chance < 1 else 1) or 0]

        own = {key for b in inside for key in b["keys"]}
        ranked = sorted(row(*key, *seen) for key, seen in self.dropped_by.get(iid, {}).items() if key not in own)
        bosses = [row(*b["key"], b["drops"], b["seen"]) for b in inside]
        out += [r for _, r in sorted(ranked[:limit] + bosses)]
        if len(ranked) > limit:
            out.append(["w", len(ranked) + len(bosses)])
        return out

    def recipe_bosses(self):
        """What the dungeons and raids drop of the recipe items, by LibForeverLoot's records (lib_records):
        item -> the bosses, rares and chests that drop it, [{ key (its row's kind and ID: the creature of its
        name, else its first; a chest's object), keys (all its creatures and objects), name, drops, seen (its
        loot windows; drops the chance's share of them) }], and item -> [[instance, "shared" | "trash"]]:
        the instances whose bosses share it, or whose other creatures drop it. An instance is its map's ID, a
        wing's with its first GroupFinderActivity ID ("429:36")"""
        bosses, common = collections.defaultdict(list), collections.defaultdict(list)
        for w in self.lib_records:
            for b in w["bosses"]:
                keys = [("d", n) for n in b.get("creatures", ())] + [("o", o) for o in b.get("objects", ())]
                for iid, chance in b["loot"]:
                    if b["kind"] in ("shared", "trash"):
                        common[iid].append([self.instance_key(w), b["kind"]])
                    elif keys:
                        named = [k for k in keys if ((self.npcs if k[0] == "d" else self.objects).get(k[1]) or {}).get("name") == b["name"]]
                        seen = b.get("seen") or 0
                        bosses[iid].append({"key": (named or keys)[0], "keys": keys, "name": b["name"],
                                            "drops": chance / 100.0 * seen, "seen": seen, "instance": self.instance_key(w)})
        return bosses, common

    @staticmethod
    def instance_key(w):
        """an instance record's key: its map's ID, with a wing's first GroupFinderActivity ID where it has one"""
        return "%d:%d" % (w["map"], w["lfg"][0]) if w["lfg"] else str(w["map"])

    def drop_item(self, iid):
        """whether LibForeverLoot's drops list an item: any in the game but grey junk and the common goods
        nobody looks for (white gear, food, drink); trade goods, recipes, quest items and keys too"""
        it = self.items.get(iid)
        if it is None:
            return False
        q = it["q"]
        return q != 0 and (q != 1 or it["cls"] in (7, 9, 12, 13) or bool(it["startQuest"]))

    def item_drops(self, skip_npcs=(), skip_objects=(), limit=DROPS_LISTED):
        """item -> [["d", creature, chance] | ["o", object, chance], ...]: the creatures and objects (chests,
        veins, herbs) players saw drop it in WoW Forever (EG Link), those with a chance first, the surest of a
        high chance first (DROPS_LISTED), chance in percent of their loot windows that had it (0: fewer than DROPS_SEEN
        windows, not known yet); the first limit of those with a name, then ["w", how many drop it in all]
        when that is more. Not the creatures and objects in skip (LibForeverLoot's bosses, rares and chests:
        their loot is theirs), not pick pocketing or skinning, not QuestieDB's traces (no chance)."""
        by_item = collections.defaultdict(list)
        for kind, eg, skip, names in (("d", self.eg_npc, set(skip_npcs), self.npcs),
                                      ("o", self.eg_obj, set(skip_objects), self.objects)):
            for oid, acc in eg.items():
                n = acc["windows"]
                if not n or oid in skip:
                    continue
                named = bool((names.get(oid) or {}).get("name"))
                for iid, d in acc["items"].items():
                    if d > 0:
                        d = min(d, n)
                        chance = 100.0 * d / n if n >= DROPS_SEEN else 0
                        by_item[iid].append((sure(d, n), chance, kind, oid, named))
        out = {}
        for iid, rows in by_item.items():
            if not self.drop_item(iid):
                continue
            rows.sort(key=lambda t: (t[1] == 0, -t[0], t[2], t[3]))
            listed = [[kind, oid, round(c, 2 if c < 1 else 1)] for _, c, kind, oid, named in rows if named][:limit]
            if not listed:
                continue
            if len(rows) > len(listed):
                listed.append(["w", len(rows)])
            out[iid] = listed
        return out

    def who(self, kind, ids):
        """{ id: { name, place: [uiMap, x, y] } } of creatures (kind "npc") or objects with a name, place where
        known (place())"""
        table = self.npcs if kind == "npc" else self.objects
        out = {}
        for i in sorted(ids):
            n = table.get(i)
            if not n or not n.get("name"):
                continue
            rec = {"name": n["name"]}
            p = self.place(kind, i)
            if p:
                rec["place"] = list(p)
            out[str(i)] = rec
        return out

    def vendor_price(self, iid):
        """what a vendor asks for an item, in copper (without a reputation's discount), or None"""
        prices = [p for c in self.vendor_items.get(iid, {}).values() for p in c.values()]
        return max(prices) if prices else None

    # ------------------------------------------------------------------ factions, PvP, holidays
    def read_factions(self):
        fac = self.wago.by_id("Faction")
        items = collections.defaultdict(list)
        for iid, it in self.items.items():
            if it["faction"] and it["faction"] in fac and it["q"] is not None and it["q"] >= 1:
                items[it["faction"]].append((STANDING.get(it["rep"], 5), iid))
        self.factions = []
        for fid, lst in items.items():
            f = fac[fid]
            lst.sort(key=lambda t: (t[0], -(self.items[t[1]]["q"] or 0), t[1]))
            # (those only Chain Reaction's players saw sell its rewards after the others)
            vendors, others = set(), set()
            for _, iid in lst:
                vendors.update(self.vendor_items.get(iid, {}).keys())
                others.update(n for n in self.vendor_items.get(iid, {}) if (iid, n) not in self.cr_vendors)
            self.factions.append({"id": fid, "name": f["Name_lang"], "parent": int(f["ParentFactionID"]),
                                  "items": [[s, i] for s, i in lst],
                                  "vendors": sorted(vendors, key=lambda n: (n not in others, n))[:4]})
        self.quartermasters(fac)
        self.factions.sort(key=lambda f: f["name"])

    def quartermasters(self, fac):
        """The battlegrounds' factions: what their quartermasters sell. The client's items don't say
        which faction most of them need a standing with (ItemSparse.MinFactionID 0, MinReputation set):
        the quartermaster's. AllTheThings' battleground files name each side's quartermasters; what
        they sell is what those files list and what EG Link saw them sell."""
        maps = self.wago.by_id("Map")
        sold = collections.defaultdict(set)   # vendor -> what EG Link saw it sell (AllTheThings' lists too)
        for iid, by in self.vendor_items.items():
            for npc in by:
                sold[npc].add(iid)
        att = collections.defaultdict(set)    # (file, vendor) -> what AllTheThings lists it selling
        for iid, recs in self.att_things.items():
            for r in recs:
                if r["vendor"]:
                    att[(r["file"], r["vendor"])].add(iid)
        have = {f["id"]: f for f in self.factions}
        for m, sides in PVP_FACTIONS.items():
            name = maps[m]["MapName_lang"] if m in maps else ""
            file = next((f for f in self.att_vendors if f.startswith("pvp/") and
                         ATT.words(os.path.basename(f)[:-4]) == ATT.words(name)), None)
            for side, fid in enumerate(sides, 1):
                if fid not in fac:
                    continue
                npcs = [npc for npc, s in self.att_vendors.get(file, []) if s == side]
                f = have.get(fid)
                if f is None:
                    f = {"id": fid, "name": fac[fid]["Name_lang"], "parent": int(fac[fid]["ParentFactionID"]),
                         "items": [], "vendors": []}
                listed = {i for _, i in f["items"]}
                for npc in npcs:
                    for iid in sorted(att[(file, npc)] | sold.get(npc, set())):
                        it = self.items.get(iid)
                        if iid in listed or it is None or it["q"] is None or it["q"] < 1 or it["faction"] not in (0, fid):
                            continue
                        listed.add(iid)
                        f["items"].append([STANDING.get(it["rep"], 5) if it["rep"] else NEUTRAL, iid])
                if not f["items"]:
                    continue
                f["items"].sort(key=lambda t: (t[0], -(self.items[t[1]]["q"] or 0), t[1]))
                f["vendors"] = (npcs + [v for v in f["vendors"] if v not in npcs])[:4]
                if fid not in have:
                    have[fid] = f
                    self.factions.append(f)
                    self.note("battleground faction from its quartermasters: %s (%d items)" % (f["name"], len(f["items"])))

    def read_pvp(self):
        ranks = collections.defaultdict(list)
        for iid, it in self.items.items():
            if it["pvp"] and it["q"] is not None and it["q"] >= 2:
                ranks[it["pvp"]].append(iid)
        for r in ranks.values():
            r.sort(key=lambda i: (self.items[i]["inv"], i))
        self.pvp_ranks = {k: v for k, v in sorted(ranks.items())}
        # what honor buys: what EG Link saw vendors sell for it, and AllTheThings' Premier PvP gear (its
        # honor where it gives one; the side it's for, its marks of honor)
        honor = {}
        for iid, by in self.vendor_cost.items():
            # (the vendor that asks least for it)
            for npc, costs in sorted(by.items(), key=lambda t: (dict(((k, c), a) for k, c, a in t[1]).get(("c", HONOR), 0), t[0])):
                cost = dict(((k, c), a) for k, c, a in costs)
                if ("c", HONOR) in cost and iid in self.items and iid not in honor:
                    mark = next(((c, a) for (k, c), a in cost.items() if k == "i"), (0, 0))
                    honor[iid] = {"honor": cost[("c", HONOR)], "npc": npc, "side": 0, "mark": mark}
        for iid, recs in sorted(self.att_things.items()):
            for r in recs:
                if r["file"] != "pvp/premier gear.lua" or iid not in self.items or r.get("given"):
                    continue
                cost = dict(((k, c), a) for k, c, a in r.get("cost", []))
                row = honor.setdefault(iid, {"honor": 0, "npc": 0, "side": 0, "mark": (0, 0)})
                row["honor"] = row["honor"] or cost.get(("c", HONOR), 0)
                row["side"] = row["side"] or r["side"] or 0
                if not row["mark"][0]:
                    row["mark"] = next(((c, a) for (k, c), a in cost.items() if k == "i"), (0, 0))
        self.read_pvp_sides(honor)
        for iid, r in honor.items():
            r["side"] = r["side"] or self.pvp_side.get(iid, 0)
        # (row: item, honor (0: not known), vendor (0: not known), side (0 both, 1 Alliance, 2 Horde),
        # and the marks of honor it costs too)
        self.honor = []
        for iid, r in sorted(honor.items(), key=lambda t: (t[1]["side"], t[1]["honor"] or 10 ** 6, self.items[t[0]]["inv"], t[0])):
            row = [iid, r["honor"], r["npc"], r["side"]]
            if r["mark"][0]:
                row += list(r["mark"])
            self.honor.append(row)
        bgs = collections.OrderedDict()
        for r in self.wago.rows("GroupFinderActivity"):
            if int(r["GroupFinderCategoryID"]) == 118:
                m = int(r["MapID"])
                b = bgs.setdefault(m, {"map": m, "name": r["FullName_lang"], "min": 99, "max": 0, "size": int(r["MaxPlayers"]), "gfa": int(r["ID"])})
                b["min"] = min(b["min"], int(r["MinLevel"]))
                b["max"] = max(b["max"], int(r["MaxLevelSuggestion"]))
        have = {f["id"] for f in self.factions}
        for m, sides in PVP_FACTIONS.items():
            if m in bgs and any(fid in have for fid in sides):
                bgs[m]["factions"] = [fid for fid in sides if fid in have]
        self.bgs = list(bgs.values())

    def read_pvp_sides(self, honor):
        """What PvP gives (the ranks' rewards, what honor buys, the battlegrounds' factions' rewards) and the
        side each is for: self.pvp_items = { item: { "rank": the game's rank, "honor", "factions": the
        battlegrounds' factions whose quartermasters sell it, the Alliance's first } } and
        self.pvp_side = { item: 1 Alliance | 2 Horde } (not there: both sides', or not known). The client's
        tables give these items no side, so it comes, the first that says, from: the battlegrounds'
        factions that sell it (both sides' quartermasters: both sides'); AllTheThings (the Premier PvP
        gear's side); the sides of the vendors players saw sell it, when they all agree (a vendor friendly
        to both: both sides'); the rank title or the side its English name has (Knight-Captain's,
        Legionnaire's, of the Horde)."""
        items = collections.defaultdict(dict)
        for rank, ids in self.pvp_ranks.items():
            for iid in ids:
                items[iid]["rank"] = rank
        for iid, r in honor.items():
            items[iid]["honor"] = r["honor"]
        faction_side = {}
        for sides in PVP_FACTIONS.values():
            for side, fid in enumerate(sides, 1):
                faction_side[fid] = side
        for f in self.factions:
            if f["id"] in faction_side:
                for _, iid in f["items"]:
                    items[iid].setdefault("factions", []).append(f["id"])
        npc_side = self.caches.sides()
        self.pvp_items, self.pvp_side = dict(items), {}
        got, clash = collections.Counter(), []
        for iid, rec in sorted(items.items()):
            name = (self.items.get(iid) or {}).get("name") or ""
            said = []    # (where from, side: 0 both)
            if rec.get("factions"):
                rec["factions"].sort(key=lambda fid: faction_side[fid])
                fs = {faction_side[fid] for fid in rec["factions"]}
                said.append(("faction", fs.pop() if len(fs) == 1 else 0))
            att = {r["side"] for r in self.att_things.get(iid, []) if r.get("side")}
            if len(att) == 1:
                said.append(("AllTheThings", att.pop()))
            vend = {npc_side[n] for n in self.vendor_items.get(iid, {}) if n in npc_side}
            if vend:
                said.append(("vendors", vend.pop() if len(vend) == 1 else 0))
            titles = {PVP_TITLE_SIDE[a or b] for a, b in PVP_TITLE_RE.findall(name)}
            if name in PVP_NAMES:
                titles = {PVP_NAMES[name]}
            if len(titles) == 1:
                said.append(("name", titles.pop()))
            if not said:
                got["not known"] += 1
                continue
            where, side = said[0]
            got[where] += 1
            if side:
                self.pvp_side[iid] = side
            # (a later source that says another side: looked at in the report)
            for w, s in said[1:]:
                if s and side and s != side:
                    clash.append("%s (%d): %s %s, %s %s" % (name, iid, where, PVP_SIDE_WORDS[side], w, PVP_SIDE_WORDS[s]))
        self.note("PvP items' sides: %d Alliance, %d Horde, %d both or not known (%s)" % (
            sum(1 for s in self.pvp_side.values() if s == 1), sum(1 for s in self.pvp_side.values() if s == 2),
            len(items) - len(self.pvp_side), ", ".join("%s %d" % kv for kv in sorted(got.items()))))
        for line in clash[:20]:
            self.note("  PvP item side: " + line)
        if len(clash) > 20:
            self.note("  and %d more PvP items whose sources say other sides" % (len(clash) - 20))

    def read_events(self):
        names = self.wago.by_id("HolidayNames")
        hol = self.wago.rows("Holidays")
        events = collections.OrderedDict()
        for r in hol:
            nid = int(r["HolidayNameID"])
            if nid and nid in names and not names[nid]["Name_lang"].startswith("Call to Arms"):
                e = events.setdefault(nid, {"id": nid, "name": names[nid]["Name_lang"], "holidays": [], "quests": set(), "items": set()})
                e["holidays"].append(int(r["ID"]))
        holiday_of = {}
        for e in events.values():
            for h in e["holidays"]:
                holiday_of[h] = e["id"]
        quests = collections.defaultdict(set)
        for qid, r in self.egq.items():
            cat = r.get("categoryId")
            if cat in SORT_HOLIDAY:
                quests[SORT_HOLIDAY[cat]].add(qid)
            elif cat == 22:
                text = " ".join(str(r.get(k) or "") for k in ("title", "objectivesText", "description")).lower()
                for nid, pat in SEASONAL_WORDS:
                    if re.search(pat, text):
                        quests[nid].add(qid)
                        break
                else:
                    self.note("seasonal quest without a holiday: %d %s" % (qid, r.get("title")))
        for nid, qs in quests.items():
            if nid in events:
                events[nid]["quests"] |= {q for q in qs if q in self.q}
        for iid, it in self.items.items():
            if it["holiday"] in holiday_of and it["q"] is not None and it["q"] >= 1:
                events[holiday_of[it["holiday"]]]["items"].add(iid)
        tickets = [iid for iid, by in self.vendor_cost.items()
                   if any(k == "c" and c == DARKMOON_TICKET for costs in by.values() for k, c, _ in costs)]
        if 1 in events:
            events[1]["items"] |= set(tickets)
        for e in events.values():
            for qid in e["quests"]:
                for r in self.q_rew.get(qid, []):
                    if r["kind"] in ("item", "choice") and r["id"] in self.items and (self.items[r["id"]]["q"] or 0) >= 2:
                        e["items"].add(r["id"])
        # (the items that start its quests, and those they're made of: AllTheThings' cost for them. The
        # Darkmoon decks and their cards, which drop all over the world and nowhere in particular; each
        # deck with its cards and what its quest gives for it, the Darkmoon Card trinket, in decks)
        starters = collections.defaultdict(list)
        for iid, it in self.items.items():
            if it["startQuest"]:
                starters[it["startQuest"]].append(iid)

        def kept(i):
            return i in self.items and (self.items[i]["q"] or 0) >= 2
        for e in events.values():
            e["decks"] = []
            for qid in sorted(e["quests"]):
                for s in sorted(starters.get(qid, [])):
                    parts = [c for w in self.att_things.get(s, []) for k, c, _ in w.get("cost") or [] if k == "i"]
                    e["items"] |= {i for i in [s] + parts if kept(i)}
                    cards = sorted({i for i in parts if kept(i)})
                    if kept(s) and cards:
                        rewards = sorted({r["id"] for r in self.q_rew.get(qid, [])
                                          if r["kind"] in ("item", "choice") and kept(r["id"])})
                        e["decks"].append({"item": s, "cards": cards, "rewards": rewards})
            e["decks"].sort(key=lambda d: (self.items[d["item"]]["name"] or "", d["item"]))
            if e["decks"]:
                self.note("%s: %d decks (%s)" % (e["name"], len(e["decks"]), ", ".join(
                    "%s: %d cards, for %s" % (self.items[d["item"]]["name"], len(d["cards"]),
                                              "/".join(self.items[r]["name"] or str(r) for r in d["rewards"]))
                    for d in e["decks"])))
        self.events =[e for e in events.values() if e["quests"] or e["items"]]
        self.event_quests = set()
        for e in self.events:
            self.event_quests |= e["quests"]

    # ------------------------------------------------------------------ item sets
    def read_att_things(self):
        """AllTheThings' items with where they are (sources.ATT.things), the raids WoW Forever hasn't
        opened left out"""
        maps = self.wago.by_id("Map")
        closed = {ATT.words(maps[m]["MapName_lang"]) for m in CLOSED_MAPS if m in maps}
        self.att_things, self.att_vendors = self.att.things(skip=closed)

    def closed_source(self, src):
        """a source only the raids WoW Forever hasn't opened have: a quest given there, a creature or
        an object found nowhere else"""
        if not hasattr(self, "area_map"):
            self.area_map = {i: int(r["ContinentID"]) for i, r in self.wago.by_id("AreaTable").items()}
        kind = src[0]
        if kind == "q":
            return self.area_map.get((self.q.get(src[1]) or {}).get("zone_area")) in CLOSED_MAPS
        if kind in ("d", "o"):
            pts = self.places.get(("npc" if kind == "d" else "object", src[1]))
            return bool(pts) and all(p[0] in CLOSED_MAPS for p in pts)
        return False

    def read_sets(self):
        """The item sets WoW Forever has: those a piece of which comes from somewhere the data knows
        (a boss, a recipe, a faction, a PvP rank, honor, a holiday; a quest, a vendor, a creature or a
        chest), with the classes each is for, its pieces and its bonuses (ItemSetSpell). A piece the
        window can't tell the source of from the other lists gets its own (set_src)."""
        sets = self.wago.by_id("ItemSet")
        bonuses = collections.defaultdict(list)
        for r in self.wago.rows("ItemSetSpell"):
            bonuses[int(r["ItemSetID"])].append((int(r["Threshold"]), int(r["SpellID"])))
        boss, crafted, pvp, other = collections.defaultdict(list), set(), set(), set()
        for w in self.instances:
            for b in w["bosses"]:
                for i, _ in b["loot"]:
                    boss[i].append(w)
        for p in self.profs:
            crafted.update(r["i"] for r in p["recipes"] if r.get("i"))
        bg = {fid for sides in PVP_FACTIONS.values() for fid in sides}
        for f in self.factions:
            (pvp if f["id"] in bg else other).update(i for _, i in f["items"])
        for v in self.pvp_ranks.values():
            pvp.update(v)
        pvp.update(r[0] for r in self.honor)
        for e in self.events:
            other.update(e["items"])
        known = set(boss) | crafted | pvp | other
        att_classes = collections.defaultdict(int)
        sides = collections.defaultdict(set)   # (the side a piece is for: honor's vendors, AllTheThings)
        for iid, recs in self.att_things.items():
            for r in recs:
                att_classes[iid] |= r["classes"]
                if r.get("side"):
                    sides[iid].add(r["side"])
        for r in self.honor:
            if r[3]:
                sides[r[0]].add(r[3])

        def own_sources(iid):
            out = [s for s in self.sources_of(iid) if not self.closed_source(s)]
            have = {tuple(s[:2]) for s in out}
            for r in self.att_things.get(iid, []):
                if r.get("given"):
                    continue
                for qid in r["quests"]:
                    if ("q", qid) not in have and qid in self.q and not self.closed_source(("q", qid)):
                        have.add(("q", qid))
                        out.insert(sum(1 for s in out if s[0] in ("v", "q")), ["q", qid])
                if r["vendor"] and ("v", r["vendor"]) not in have:
                    have.add(("v", r["vendor"]))
                    out.insert(sum(1 for s in out if s[0] == "v"), ["v", r["vendor"]])
            return out

        def class_mask(iid):
            c = self.items[iid]["classes"]
            c = 0 if c <= 0 or (c & ALL_CLASSES) == ALL_CLASSES else c & ALL_CLASSES
            return c or (att_classes.get(iid, 0) & ALL_CLASSES)

        # (a set's pieces: those its row lists, and the items whose own row names it: the spec variants
        # of the Dungeon Set 2 pieces, which come by hotfix; a head first, then the slots downwards)
        named = collections.defaultdict(list)
        for iid, it in self.items.items():
            if it["set"]:
                named[it["set"]].append(iid)
        order = {inv: n for n, inv in enumerate((1, 3, 16, 5, 20, 4, 19, 9, 10, 6, 7, 8, 2, 11, 12, 13, 21, 22, 17, 14, 23, 15, 25, 26, 28))}
        self.sets, self.set_src = [], {}
        for sid, s in sorted(sets.items()):
            pieces = [int(s["ItemID_%d" % k]) for k in range(17) if int(s["ItemID_%d" % k] or 0)]
            pieces = [i for i in dict.fromkeys(pieces + sorted(named.get(sid, []))) if i in self.items]
            pieces.sort(key=lambda i: order.get(self.items[i]["inv"], 99))
            if not pieces:
                continue
            src = {i: own_sources(i) for i in pieces if i not in known}
            src = {i: v for i, v in src.items() if v}
            if not any(i in known or i in src for i in pieces):
                continue
            # (the classes: what its pieces are for, the ones all agree on; none for a set anyone wears)
            masks = [m for m in (class_mask(i) for i in pieces) if m]
            classes = 0
            for m in masks:
                classes = m if not classes else (classes & m or classes | m)
            # (its kind: a profession makes it, PvP gives it, bosses or creatures drop it, else other)
            if any(i in crafted for i in pieces):
                kind = "c"
            elif any(i in pvp for i in pieces):
                kind = "p"
            elif any(i in boss or any(x[0] in ("d", "o", "w") for x in src.get(i, [])) for i in pieces):
                kind = "d"
            else:
                kind = "o"
            levels = [self.items[i]["level"] for i in pieces if self.items[i]["level"] > 1] \
                or [w["max"] or 0 for i in pieces for w in boss.get(i, [])] \
                or [self.q[x[1]].get("min_level") or self.q[x[1]].get("level") or 0
                    for i in pieces for x in src.get(i, []) if x[0] == "q" and x[1] in self.q] or [0]
            ilvls = [self.items[i]["ilvl"] for i in pieces if self.items[i]["ilvl"]] or [0]
            # (its side: the one its pieces are for, where they all agree; 0 both)
            side = set().union(*(sides.get(i, set()) for i in pieces))
            rec = {"id": sid, "name": s["Name_lang"], "classes": classes, "kind": kind,
                   "level": max(levels), "ilvl": max(ilvls), "items": pieces,
                   "bonus": [x for t in sorted(bonuses.get(sid, [])) for x in t]}
            if len(side) == 1:
                rec["side"] = side.pop()
            self.sets.append(rec)
            self.set_src.update(src)
        self.sets.sort(key=lambda x: (x["level"], x["ilvl"], x["id"]))
        self.item_sets |= {x["id"] for x in self.sets}
        n_class = sum(1 for x in self.sets if x["classes"])
        self.note("item sets: %d (%d for classes), of the client's %d" % (len(self.sets), n_class, len(sets)))

    # ------------------------------------------------------------------ writing
    def write(self):
        npcs_used, objs_used = set(), set()

        # Instances.lua: what the addon shows besides LibForeverLoot's records (tools/instances.py)
        for w in self.instances:
            for b in w["bosses"]:
                npcs_used.update(b["npcs"][:8])
        full = self.loot_records()
        try:
            extra = instances.extras(full, self.lib_records)
        except ValueError as e:
            raise SystemExit("Instances.lua: %s; tools/instances.py's extras can't say that" % e)
        quality = {i: it.get("q") for i, it in self.items.items()}
        merged = {instances.instance_key(w): w for w in instances.merge(self.lib_records, extra, quality)}
        reordered = []
        for w in full:
            m = merged[instances.instance_key(w)]
            mine = [(instances.record_key(b), sorted(map(tuple, b["loot"])), bool(b.get("in_shared")), b.get("portrait"))
                    for b in w["bosses"]]
            made = [(instances.record_key(b), sorted(map(tuple, b["loot"])), bool(b.get("in_shared")), b.get("portrait"))
                    for b in m["bosses"]]
            if mine != made:
                raise SystemExit("Instances.lua: the library's %s with the extras isn't this build's (tools/instances.py)"
                                 % w["name"])
            if [b["loot"] for b in w["bosses"]] != [b["loot"] for b in m["bosses"]]:
                reordered.append(w["name"])
        if reordered:
            self.note("Instances.lua: loot not in the data's order once merged (the same items and chances): %s"
                      % ", ".join(reordered))
        lines = ["ns.InstanceExtras = {"]
        n_extra = n_inst = 0
        for w, rec in zip(self.instances, full):
            k = instances.instance_key(rec)
            x = dict(extra.get(k) or {})
            if w.get("floors"):
                x["floors"] = w["floors"]
            if w.get("quests"):
                x["quests"] = w["quests"]
            if not x:
                continue
            lines.append("\t[%s] = { -- %s" % (luaout.string(k), w["name"]))
            for f in ("floors", "quests", "shared", "loot", "drop", "look"):
                if x.get(f):
                    lines.append("\t\t%s = %s," % (f, luaout.value(x[f])))
            lines.append("\t},")
            n_inst += 1
            n_extra += sum(len(v) for v in (x.get("loot") or {}).values()) // 2 + len(x.get("shared") or []) // 2
        lines.append("}")
        self.note("Instances.lua: %d loot entries over LibForeverLoot's, %d instances" % (n_extra, n_inst))
        luaout.write(os.path.join(DATA, "Instances.lua"), [
            "What dLootTable shows of the dungeons and raids besides LibForeverLoot's records (Instances.lua merges",
            "them; tools/instances.py describes each field): the floors of their maps (Maps.lua) and their quests",
            "(Quests.lua), and the loot QuestieDB's traces add (the library is built without them): the items its",
            "players saw drop, the dungeons' shared recipe sets they make, and the portraits NeedRoll's map pins",
            "give. By instance, map .. \":\" .. its first GroupFinderActivity ID (0 for none):",
            "  { floors, quests, shared = { item, chance, ... }: shown once, in the shared loot, and taken off its",
            "    other records, loot = { [record] = { item, chance, ... } }: drops besides the library's,",
            "    drop = { [record] = { item, ... } }: the library's items not shown, look = { [record] = portrait } }",
            "  record: its encounter ID, else \"n\" .. its creature, \"o\" .. its object, \"shared\" or \"trash\".",
            "  chance in percent: > 0 as players saw it drop in WoW Forever (EG Link), 0 not known.",
            GENERATED], lines)

        # (where the recipe items come from: the quests that reward them are shipped too)
        recipe_src = {}
        for iid in sorted(self.recipe_items):
            s = self.sources_of(iid)
            if s:
                recipe_src[iid] = s
                for x in s:
                    if x[0] in ("v", "d"):
                        npcs_used.add(x[1])
                    elif x[0] == "o":
                        objs_used.add(x[1])
        recipe_quests = {x[1] for s in recipe_src.values() for x in s if x[0] == "q"}
        # (and where the set pieces the other lists don't hold come from)
        for s in self.set_src.values():
            for x in s:
                if x[0] in ("v", "d"):
                    npcs_used.add(x[1])
                elif x[0] == "o":
                    objs_used.add(x[1])
        set_quests = {x[1] for s in self.set_src.values() for x in s if x[0] == "q"}

        # Quests.lua
        roots = set(self.dungeon_quests) | set(self.event_quests) | recipe_quests | set_quests
        ship = self.quest_closure(roots)
        qrows = {}
        for qid in sorted(ship):
            rec = self.quest_record(qid)
            qrows[qid] = rec
            for s in rec.get("s", []) + rec.get("e", []):
                if s[0] == "n":
                    npcs_used.add(int(s[1:]))
                elif s[0] == "o":
                    objs_used.add(int(s[1:]))
            for o in rec.get("o", []):
                m = re.match(r"([kiote])(\d+)", o)
                if m and m.group(1) == "k":
                    npcs_used.add(int(m.group(2)))
                elif m and m.group(1) == "o":
                    objs_used.add(int(m.group(2)))
        luaout.write(os.path.join(DATA, "Quests.lua"), [
            "Quests: the dungeons', the holidays', every quest before them and the ones they lead to.",
            "  [quest] = { t = English title, l = level, m = level to take it, f = side (1 Alliance, 2 Horde),",
            "    c = classes (mask), k = kind (d dungeon, r raid, p PvP), rep = repeatable,",
            "    s = starts at, e = ends at (n<creature>, o<object>, i<item>), p = quests needed first (all),",
            "    a = one of these first, b = lead-ins (optional), o = objectives (k<creature>, i<item>,",
            "    o<object>, e event, t talk; x<count>), r = rewards, ch = rewards to choose from }",
            "From the server's quest records as players' clients got them and who players saw offer and take",
            "  them (EG Link, CC BY 4.0), and AllTheThings' quests (MIT): who gives them, the quests before them,",
            "  their side and classes. Where no one was seen taking one, e is who its objectives' text sends the",
            "  player to (\"Return to Marshal Dughan\").",
            GENERATED], luaout.records("ns.Quests", qrows))

        # Professions.lua: the recipes come from LibForeverProfessions (Professions.lua, at the addon's root,
        # reads it), which this build makes too (--export-professions); here only what the library leaves
        # out: the drops QuestieDB's traces alone know, and the crafted sets' names
        extra = {}
        for iid, s in recipe_src.items():
            # (and how many drop it in all, those traces' creatures counted)
            seen = {"d": self.eg_npc, "o": self.eg_obj}
            rows = [x for x in s if x[0] == "w" or x[0] in seen and iid not in (seen[x[0]].get(x[1]) or {"items": {}})["items"]]
            if rows:
                extra[iid] = rows
        lines = luaout.records("ns.RecipeSourcesExtra", extra)
        lines.append("")
        set_names = self.wago.by_id("ItemSet")
        lines += luaout.records("ns.ItemSets", {i: set_names[i]["Name_lang"] for i in sorted(self.item_sets) if i in set_names})
        luaout.write(os.path.join(DATA, "Professions.lua"), [
            "What dLootTable adds to LibForeverProfessions' recipes (github.com/Danpiel/LibForeverProfessions, which this",
            "  build makes too: Professions.lua at the addon's root turns it into ns.Professions, ns.RecipeSources and",
            "  ns.VendorPrices):",
            "RecipeSourcesExtra[recipe item] = { { \"d\", creature, 0 } | { \"o\", object, 0 } | { \"w\", count } }: the",
            "  creatures and objects only QuestieDB's traces saw drop it (no licence: the facts only, credited; the",
            "  library leaves them out), and how many drop it in all with them, when more than listed",
            "ItemSets[set] = its name in English (ItemSet; Data/Names has the other languages')",
            GENERATED], lines)

        # (no Factions.lua: the factions, their rewards and quartermasters come from LibForeverFactions,
        # which --export-factions makes; the addon's Factions.lua reads it. Their items are still in
        # Items.lua, and the battlegrounds' factions in PvP.lua.)

        # PvP.lua
        lines = ["ns.PvP = {", "\tranks = {"]
        for rank, items in self.pvp_ranks.items():
            lines.append("\t\t[%d] = %s," % (rank, luaout.value(items)))
        lines.append("\t},")
        lines.append("\thonor = {")
        for row in self.honor:
            if row[2]:
                npcs_used.add(row[2])
            lines.append("\t\t%s," % luaout.value(row))
        lines.append("\t},")
        lines.append("\tbattlegrounds = {")
        for b in self.bgs:
            lines.append("\t\t%s," % luaout.value(b))
        lines.append("\t},")
        lines.append("}")
        luaout.write(os.path.join(DATA, "PvP.lua"), [
            "PvP: rank rewards (ItemSparse.RequiredPVPRank: the game's rank, 5 the first), what honor buys",
            "  ({ item, honor (0: not known), vendor (0: not known), side (0 both, 1 Alliance, 2 Horde),",
            "  the mark of honor it costs too, how many }: EG Link's vendors, AllTheThings' Premier PvP gear)",
            "  and the battlegrounds with their factions (LibForeverFactions', which Factions.lua reads).",
            GENERATED], lines)

        # Events.lua
        lines = ["ns.Events = {"]
        for e in self.events:
            items = sorted(e["items"], key=lambda i: (-(self.items[i]["q"] or 0), i))
            rec = {"id": e["id"], "name": e["name"], "quests": sorted(e["quests"]), "items": items}
            if e["decks"]:
                rec["decks"] = e["decks"]
            lines.append("\t" + luaout.value(rec) + ",")
        lines.append("}")
        luaout.write(os.path.join(DATA, "Events.lua"), [
            "Holidays (HolidayNames): their quests (QuestSort, and the words of the seasonal ones) and items",
            "  (ItemSparse.RequiredHoliday, the quests' rewards, what Darkmoon tickets buy, the items that start",
            "  its quests and what they're made of: the Darkmoon decks and their cards). decks = { { item = the",
            "  item that starts a quest, cards = { the items it's made of }, rewards = { what the quest gives } } }.",
            GENERATED], lines)

        # Sets.lua
        lines = ["ns.Sets = {"]
        for x in self.sets:
            rec = {k: x[k] for k in ("id", "name", "classes", "kind", "level", "items", "bonus", "side") if k in x}
            lines.append("\t" + luaout.value(rec) + ",")
        lines.append("}")
        lines.append("")
        lines += luaout.records("ns.SetSources", {i: self.set_src[i] for i in sorted(self.set_src)})
        luaout.write(os.path.join(DATA, "Sets.lua"), [
            "Item sets (ItemSet) WoW Forever has: those a piece of which comes from somewhere the data knows.",
            "  { id = ItemSet ID, name = English name (Data/Names has the other languages'), classes = the class",
            "    bits it's for (as ItemClasses; 0: anyone's), kind = what gives it (c a profession, p PvP, d bosses",
            "    or creatures, o other), level = the level its pieces need (or its dungeons'), items = its pieces,",
            "    bonus = { pieces worn, the spell it gives, ... } (ItemSetSpell), side = 1 the Alliance's, 2 the",
            "    Horde's (honor's vendors, AllTheThings) }, by level and item level. Its pieces: its row's, and the",
            "    items whose own row names it (the spec variants of the dungeon set 2 pieces, by hotfix), by slot.",
            "  The classes: the pieces' (ItemSparse.AllowableClass), else the class AllTheThings files them under.",
            "SetSources[piece] = where a piece no other list holds comes from, as RecipeSources (Professions.lua):",
            "  vendors, the quests that reward it (EG Link's quest records, AllTheThings), what drops it;",
            "  none in the raids WoW Forever hasn't opened.",
            GENERATED], lines)

        # Items.lua: quality and English name of every item listed
        listed = set()
        for w in self.instances:
            for b in w["bosses"]:
                listed.update(i for i, _ in b["loot"])
        for p in self.profs:
            for r in p["recipes"]:
                listed.update(x for x in (r.get("i"), r.get("r")) if x)
                listed.update(r.get("re", [])[::2])
        for f in self.factions:
            listed.update(i for _, i in f["items"])
        for items in self.pvp_ranks.values():
            listed.update(items)
        listed.update(r[0] for r in self.honor)
        listed.update(r[4] for r in self.honor if len(r) > 4)
        for e in self.events:
            listed.update(e["items"])
        for x in self.sets:
            listed.update(x["items"])
        for rec in qrows.values():
            listed.update(rec.get("r", []))
            listed.update(rec.get("ch", []))
        qual = {i: self.items[i]["q"] for i in sorted(listed) if i in self.items and self.items[i]["q"] is not None}
        names = {i: self.items[i]["name"] for i in sorted(listed) if i in self.items and self.items[i]["name"]}
        levels = {i: self.items[i]["level"] for i in sorted(listed) if i in self.items and self.items[i]["level"] > 1}
        # (the bits of the nine classes WoW Forever has: 1 Warrior .. 1024 Druid, not 32, the Death
        # Knight's; a mask with all of them, or none, is no restriction)
        every = ALL_CLASSES
        classes = {}
        for i in sorted(listed):
            mask = self.items[i]["classes"] if i in self.items else -1
            if mask > 0 and (mask & every) not in (0, every):
                classes[i] = mask & every

        def numbers(name, values):
            out = [name + " = {"]
            row = []
            for i in sorted(values):
                row.append("[%d]=%d" % (i, values[i]))
                if len(row) == 12:
                    out.append("\t" + ", ".join(row) + ",")
                    row = []
            if row:
                out.append("\t" + ", ".join(row) + ",")
            out.append("}")
            out.append("")
            return out
        lines = numbers("ns.ItemQuality", qual) + numbers("ns.ItemLevel", levels) + numbers("ns.ItemClasses", classes)
        lines += luaout.records("ns.ItemNames", names)
        luaout.write(os.path.join(DATA, "Items.lua"), [
            "Every listed item's quality (ItemSparse), for its colour and the filters before the game has it;",
            "the level it needs (ItemLevel, when above 1) and the classes it's for (ItemClasses, the game's",
            "class bits: 1 Warrior, 2 Paladin, 4 Hunter, 8 Rogue, 16 Priest, 64 Shaman, 128 Mage, 256 Warlock,",
            "1024 Druid; only the items for some of them), for the windows' grouping; and its English name",
            "(for search while the game hasn't sent the item yet).",
            GENERATED], lines)

        # NPCs.lua
        rows = {}
        for npc in sorted(npcs_used):
            n = self.npcs.get(npc)
            if not n or not n.get("name"):
                continue
            p = self.place("npc", npc)
            rows[npc] = [n["name"]] + (list(p) if p else [])
        orows = {}
        for o in sorted(objs_used):
            n = self.objects.get(o)
            if not n or not n.get("name"):
                continue
            p = self.place("object", o)
            orows[o] = [n["name"]] + (list(p) if p else [])
        luaout.write(os.path.join(DATA, "NPCs.lua"), [
            "Creatures and objects the other tables name: { English name, uiMap, x, y } (x, y 0..1 on that map;",
            "  no place: inside an instance, or not known). The names as players' game caches had them, the places",
            "  where players saw them (EG Link, CC BY 4.0), else where AllTheThings puts them (MIT).",
            GENERATED], luaout.records("ns.NPCs", rows) + [""] + luaout.records("ns.Objects", orows))

        # Maps.lua: the dungeons' map tiles and boss places (OpenMap's, from Blizzard's tables)
        if self.om:
            floors = self.om.dungeon_maps()
            places = self.boss_places
            used = sorted({w["map"] for w in self.instances if w["map"] in floors})
            lines = ["ns.DungeonMaps = {"]
            art = os.path.join(os.path.dirname(DATA), "Media", "Maps")
            for m in used:
                lines.append("\t[%d] = {" % m)
                for i, f in enumerate(floors[m], 1):
                    rec = {"tiles": f["tiles"]}
                    # (its picture in the addon's folder, tools/build_maps.py)
                    if not f.get("openmap") and os.path.exists(os.path.join(art, "%d_%d.blp" % (m, i))):
                        rec["art"] = "%d_%d" % (m, i)
                    if f["name"]:
                        rec["name"] = f["name"]
                    if f.get("openmap"):
                        rec["openmap"] = True
                        if f.get("credit"):
                            rec["credit"] = f["credit"]
                    lines.append("\t\t" + luaout.value(rec) + ",")
                lines.append("\t},")
            lines.append("}")
            lines.append("")
            lines.append("ns.BossPlaces = {")
            for m in used:
                pl = {b: [f, x, y] + ([look] if look else []) for b, (f, x, y, look, src) in places.get(m, {}).items()
                      if f <= len(floors[m])}
                if pl:
                    lines.append("\t[%d] = %s," % (m, luaout.value(pl)))
            lines.append("}")
            lines.append("")
            lines.append("ns.OwnMaps = {")
            for m, own in sorted(self.own_maps["own"].items(), key=lambda t: int(t[0])):
                recs = [dict({"art": "own_%s_%d" % (m, i)}, **{k: v for k, v in
                             (("name", f.get("name")), ("area", f.get("area")), ("sketch", f["kind"] == "sketch" or None)) if v})
                        for i, f in enumerate(own["floors"], 1) if os.path.exists(os.path.join(art, "own_%s_%d.blp" % (m, i)))]
                if recs:
                    lines.append("\t[%s] = %s," % (m, luaout.value(recs)))
            lines.append("}")
            lines.append("")
            lines.append("ns.OwnPlaces = {")
            for m, pl in sorted(self.own_places.items()):
                lines.append("\t[%d] = %s," % (m, luaout.value({b: list(p) for b, p in sorted(pl.items())})))
            lines.append("}")
            luaout.write(os.path.join(DATA, "Maps.lua"), [
                "Dungeon maps: Blizzard's map of each floor, 4 x 3 tiles of 256 (file IDs, row-major; the picture",
                "  1002 x 668 of its 1024 x 768; art: the same picture in Media/Maps, drawn instead, as WoW Forever's",
                "  client draws the tiles green), and where bosses are on them: { floor, x, y[, look] } (0..1; look:",
                "  the boss's CreatureDisplayInfo ID, for its portrait). WoW Forever's own dungeons, which the game",
                "  has no map of: the maps OpenMap ships (openmap: tiles are its textures' paths, there only when",
                "  it's installed; credit: who drew it), drawn by players or built from the minimap's pictures.",
                "From OpenMap's data (MIT, github.com/openmap-world/openmap), which reads them from the game's",
                "  tables and files, with the places it took from NeedRoll's map pins (all rights reserved: the",
                "  facts only, credited in NOTICE.md; --no-needroll leaves them out). A boss OpenMap has no place for:",
                "  where players fought it (EG Link's combat logs, CC BY 4.0), on the floor's picture as MoP",
                "  Classic's map tables frame it (WoW Forever's have the pictures but not their frames), or on the",
                "  drawn map by points known on both (tools/own_maps.json).",
                "OwnMaps, OwnPlaces: the addon's own maps of WoW Forever's own dungeons (tools/build_own_maps.py), for",
                "  one no other map is there for (OpenMap not installed, or it has none): built from the game's",
                "  minimap, or a sketch of where players fought (EG Link), and where the bosses are on them.",
                GENERATED], lines)

        self.write_locales()

    def write_locales(self):
        enc_ids = {b["enc"] for w in self.instances for b in w["bosses"] if b.get("enc")}
        gfa_ids = {g for w in self.instances for g in w["gfa"]} | {b["gfa"] for b in self.bgs}
        hol_ids = {e["id"] for e in self.events}
        sk_ids = {p["id"] for p in self.profs}
        # (no factions: LibForeverFactions has their names)
        tables = [  # key, table, name column, the IDs wanted
            ("boss", "DungeonEncounter", "Name_lang", enc_ids),
            ("inst", "GroupFinderActivity", "FullName_lang", gfa_ids),
            ("event", "HolidayNames", "Name_lang", hol_ids),
            ("skill", "SkillLine", "DisplayName_lang", sk_ids),
            ("set", "ItemSet", "Name_lang", self.item_sets),
        ]
        english = {key: {int(r["ID"]): r[col] for r in self.wago.rows(t)} for key, t, col, _ in tables}
        # (a hotfixed boss's name as the data has it: English, or the hotfix's own language)
        english["boss"].update({b["enc"]: b["name"] for w in self.instances for b in w["bosses"] if b.get("enc")})
        for loc in LOCALES:
            lines = ["if GetLocale() ~= %s then return end" % luaout.string(loc), "", "ns.Names = {"]
            for key, t, col, want in tables:
                out = {}
                for r in (self.encounter_rows(loc) if t == "DungeonEncounter" else self.wago.rows(t, loc)):
                    i = int(r["ID"])
                    if i in want and r[col] and r[col] != english[key].get(i):
                        out[i] = r[col]
                lines.append("\t%s = {" % key)
                for i in sorted(out):
                    lines.append("\t\t[%d] = %s," % (i, luaout.string(out[i])))
                lines.append("\t},")
            lines.append("}")
            luaout.write(os.path.join(DATA, "Names", loc + ".lua"), [
                "The game's own names in %s: bosses (DungeonEncounter), dungeons (GroupFinderActivity)," % loc,
                "holidays (HolidayNames), professions (SkillLine) and item sets (ItemSet); only those that differ",
                "from English.",
                GENERATED], lines)

    def loot_records(self, names=False):
        """The dungeons, raids and their bosses as LibForeverLoot's records (export()'s instances), with
        their names in the other languages where names is true"""
        if names:
            boss_names = {loc: {int(r["ID"]): r["Name_lang"] for r in self.encounter_rows(loc)} for loc in LOCALES}
            lfg_names = {loc: {int(r["ID"]): r["FullName_lang"] for r in self.wago.rows("GroupFinderActivity", loc)}
                         for loc in LOCALES}
            map_names = {loc: {int(r["ID"]): r["MapName_lang"] for r in self.wago.rows("Map", loc)}
                         for loc in LOCALES}

        def named(english, table, key):
            out = {}
            for loc in LOCALES:
                n = table[loc].get(key)
                if n and n != english:
                    out[loc] = n
            return out

        out = []
        for w in self.instances:
            kind = "world" if w.get("world") else "raid" if w["raid"] and not w["dungeon"] else "dungeon"
            rec = {"map": w["map"], "name": w["name"], "lfg": w["gfa"], "kind": kind, "min": w["min"],
                   "max": w["max"], "sizes": sorted(w["sizes"]), "bosses": []}
            if names and w["gfa"]:
                rec["names"] = named(w["name"], lfg_names, w["gfa"][0])
            elif names and not w.get("world"):
                rec["names"] = named(w["name"], map_names, w["map"])
            for b in w["bosses"]:
                bk = "trash" if b.get("trash") else "shared" if b.get("shared") else "chest" if b.get("chest") \
                    else "rare" if b.get("rare") and not b.get("named") else "boss"
                br = {"kind": bk, "name": b["name"], "loot": [[i, c] for i, c in b["loot"]]}
                if b.get("enc"):
                    br["encounter"] = b["enc"]
                    if names:
                        br["names"] = named(None if b.get("lang") else b["name"], boss_names, b["enc"])
                if b.get("lang"):
                    br["lang"] = b["lang"]
                for k, v in (("creatures", b["npcs"]), ("objects", b.get("objects")), ("portrait", b.get("look")),
                             ("seen", b.get("seen")), ("in_shared", b.get("in_shared"))):
                    if v:
                        br[k] = v
                rec["bosses"].append(br)
            out.append(rec)
        return out

    def export(self, path):
        """The dungeons, raids and their bosses' loot as JSON (LibForeverLoot's tools/make_data.py reads it):
        { build, emulators (false: no classic tables went in), instances: [ { map, name (English), names
        ({ language: name } where it differs), lfg (GroupFinderActivity IDs), kind ("dungeon", "raid",
        "world"), min, max (levels), sizes, bosses: [ { kind ("boss", "rare", "chest", "shared",
        "trash"), name, names, lang (the language of name where it isn't English), encounter, creatures,
        objects, portrait (CreatureDisplayInfo ID), seen (loot windows looked at), in_shared, loot:
        [[item, chance]] } ] } ], drops: { item: [["d", creature, chance] | ["o", object, chance], ...,
        ["w", how many drop it in all]] } (where else it drops: item_drops, without the bosses' creatures and
        chests' objects above), creatures, objects: { id: { name, place ([uiMap, x, y] out in the open world),
        map, lfg (the instance map, and its wing's first GroupFinderActivity ID, of one fought only inside) } },
        pvp: { item: { side (1 Alliance, 2 Horde; none: both sides', or not known), rank (the PvP rank it
        needs, 1 Private or Scout .. 14 Grand Marshal or High Warlord), honor (what it costs), factions (the
        battlegrounds' factions whose quartermasters sell it, the Alliance's first) } } (what PvP gives:
        read_pvp_sides),
        items: { item: { name (English), quality } } }, chance in percent: > 0 as players saw it drop in WoW
        Forever (EG Link), 0 not known"""
        out = self.loot_records(names=True)
        items = {}

        def item(i):
            it = self.items.get(i) or {}
            items[str(i)] = {"name": it.get("name"), "quality": it.get("q")}

        for w in out:
            for b in w["bosses"]:
                for i, _ in b["loot"]:
                    item(i)
        bosses = [b for w in out for b in w["bosses"] if b["kind"] in ("boss", "rare", "chest")]
        drops = self.item_drops({n for b in bosses for n in b.get("creatures", ())},
                                {o for b in bosses for o in b.get("objects", ())})
        npcs, objs = set(), set()
        for i, rows in drops.items():
            item(i)
            for row in rows:
                if row[0] == "d":
                    npcs.add(row[1])
                elif row[0] == "o":
                    objs.add(row[1])
        creatures = self.who("npc", npcs)
        for k, rec in creatures.items():
            w = self.npc_wing.get(int(k))
            if w is not None and int(k) not in self.open_world:
                rec["map"] = w["map"]
                if w["gfa"]:
                    rec["lfg"] = w["gfa"][0]
        pvp = {}
        for i, rec in sorted(self.pvp_items.items()):
            row = {"side": self.pvp_side.get(i), "rank": rec["rank"] - 4 if rec.get("rank") else None,
                   "honor": rec.get("honor") or None, "factions": rec.get("factions")}
            pvp[str(i)] = {k: v for k, v in row.items() if v}
            item(i)
        data = {"build": self.build, "emulators": False, "instances": out, "items": items, "pvp": pvp,
                "drops": {str(i): rows for i, rows in sorted(drops.items())},
                "creatures": creatures, "objects": self.who("object", objs)}
        if any(c < 0 for w in out for b in w["bosses"] for _, c in b["loot"]):
            raise SystemExit("export: a negative chance (a classic table's) went in")
        with open(path, "w", encoding="utf-8", newline="\n") as f:
            json.dump(data, f, ensure_ascii=False, indent=1, sort_keys=True)
            f.write("\n")
        n_boss = sum(1 for w in out for b in w["bosses"] if b["kind"] in ("boss", "rare", "chest"))
        n_loot = sum(len(b["loot"]) for w in out for b in w["bosses"])
        print("exported %d instances, %d bosses, %d loot rows, drops of %d items from %d creatures and %d objects, "
              "%d PvP items to %s" % (len(out), n_boss, n_loot, len(drops), len(creatures), len(data["objects"]),
                                      len(pvp), path))

    def export_professions(self, path):
        """The professions and their recipes as JSON (LibForeverProfessions' tools/make_data.py reads it):
        { build, emulators (false), questie (whether QuestieDB's traces went in: false for the library),
        professions: [ { id (SkillLine), name (English), names ({ language: name } where it differs), icon,
        trainers (creatures that teach its crafts), recipes: [ { spell, name, names, skill (to learn it),
        yellow, grey (the skill at which it turns yellow, grey), item (made; none: an enchantment), made (how
        many one craft makes, when more than one), slot (where an enchantment goes, as INVTYPE_*),
        recipe_item (the item that teaches it), trainer (a trainer teaches it: its price in copper, 0 not
        seen), auto (learnt with the skill), reagents ([[item, count]]), stats, stats_main (what it raises,
        as Professions.lua's st, sm), set (ItemSet), bag_slots, enchant (an enchantment's
        SpellItemEnchantment ID, as item links carry it), effects ([[kind, arg, points]], that row's), amounts
        ({ key: amount }: what it gives, Stats.amounts) } ] } ], recipe_items: { item: [[kind, id, chance]]
        (as RecipeSources, the instances' bosses, rares and chests among the drops), recipe_instances: { item:
        [[instance, "shared" (its bosses share it) | "trash" (its other creatures drop it)]] }, instances: {
        instance: { map, lfg, name, names } } (those recipe_instances and npcs name), enchant_items: { item: { spell (its use spell), enchant, slots ([INVTYPE_*]),
        level (to use it), effects, amounts } } (the items that put an enchantment on: read_enchant_items),
        vendor_prices: { reagent: copper }, npcs, objects: { id: { name, place: [uiMap, x, y] (out in the
        open world), instance (its key, of one found only inside) } }, quests:
        { id: { title, level, side, giver } }, items: { id: { name, quality } }, sets: { id: name } }"""
        skill_names = {loc: {i: r["DisplayName_lang"] for i, r in self.wago.by_id("SkillLine", loc).items()} for loc in LOCALES}
        spell_en = {i: r["Name_lang"] for i, r in self.wago.by_id("SpellName").items()}
        spell_names = {loc: {i: r["Name_lang"] for i, r in self.wago.by_id("SpellName", loc).items()} for loc in LOCALES}

        def names(english, table, key):
            return {loc: table[loc][key] for loc in LOCALES if table[loc].get(key) and table[loc][key] != english}

        npcs, objs, quests, items, sets, reagents = set(), set(), set(), set(), set(), set()
        recipe_items, recipe_instances, profs = {}, {}, []
        bosses, common = self.recipe_bosses()
        boss_names, inside = {}, {}      # (kind, ID) -> its boss's name, the instance it's in
        for p in self.profs:
            trainers, recs = set(), []
            for r in p["recipes"]:
                sid = r["s"]
                rec = {"spell": sid, "name": spell_en.get(sid) or "#%d" % sid, "skill": r["k"]}
                rec["names"] = names(rec["name"], spell_names, sid)
                for k, out in (("y", "yellow"), ("g", "grey"), ("i", "item"), ("e", "slot"), ("r", "recipe_item"),
                               ("a", "auto"), ("st", "stats"), ("sm", "stats_main"), ("set", "set"), ("sl", "bag_slots"),
                               ("en", "enchant"), ("ef", "effects"), ("am", "amounts")):
                    if r.get(k) is not None:
                        rec[out] = r[k]
                if sid in self.made_count:
                    rec["made"] = self.made_count[sid]
                if r.get("t"):
                    rec["trainer"] = self.trainer_cost.get(sid, 0)
                    trainers |= self.trainers_of.get(sid, set())
                if r.get("re"):
                    rec["reagents"] = [[r["re"][i], r["re"][i + 1]] for i in range(0, len(r["re"]), 2)]
                    items.update(r["re"][::2])
                    reagents.update(r["re"][::2])
                if r.get("i"):
                    items.add(r["i"])
                if r.get("set"):
                    sets.add(r["set"])
                if r.get("r"):
                    items.add(r["r"])
                    src = self.sources_of(r["r"], inside=bosses.get(r["r"], ()))
                    if src:
                        recipe_items[r["r"]] = src
                    for b in bosses.get(r["r"], ()):
                        boss_names[b["key"]], inside[b["key"]] = b["name"], b["instance"]
                    if common.get(r["r"]):
                        recipe_instances[r["r"]] = common[r["r"]]
                recs.append(rec)
            trainers = sorted(t for t in trainers if (self.npcs.get(t) or {}).get("name"))
            npcs.update(trainers)
            profs.append({"id": p["id"], "name": p["name"], "names": names(p["name"], skill_names, p["id"]),
                          "icon": p["icon"], "trainers": trainers, "recipes": recs})
        enchant_items = {}
        for iid, e in sorted(self.enchant_items.items()):
            rec = {"spell": e["sp"], "enchant": e["en"]}
            for k, out in (("sl", "slots"), ("lv", "level"), ("ef", "effects"), ("am", "amounts")):
                if e.get(k):
                    rec[out] = e[k]
            enchant_items[str(iid)] = rec
            items.add(iid)
        for src in recipe_items.values():
            for s in src:
                if s[0] in ("v", "d"):
                    npcs.add(s[1])
                elif s[0] == "o":
                    objs.add(s[1])
                elif s[0] == "q":
                    quests.add(s[1])
        out_quests = {}
        for qid in sorted(quests):
            if qid not in self.q:
                continue
            q = self.quest_record(qid)
            rec = {"title": q["t"], "level": q["l"]}
            if q.get("f"):
                rec["side"] = q["f"]
            giver = next((s for s in q.get("s", []) if s[0] in "no"), None)
            if giver:
                rec["giver"] = giver
                (npcs if giver[0] == "n" else objs).add(int(giver[1:]))
            out_quests[str(qid)] = rec

        # (the creatures and chests, a boss by its own name where no player's game cache has it; the instance
        # of one fought only inside)
        who = {}
        for field, kind, ids in (("npcs", "d", npcs), ("objects", "o", objs)):
            who[field] = self.who("npc" if kind == "d" else "object", ids)
            for i in sorted(ids):
                if (kind, i) in boss_names:
                    who[field].setdefault(str(i), {"name": boss_names[kind, i]})
                rec = who[field].get(str(i))
                if not rec or rec.get("place"):
                    continue
                w = self.npc_wing.get(i) if kind == "d" and i not in self.open_world else None
                key = inside.get((kind, i)) or w and self.instance_key({"map": w["map"], "lfg": w["gfa"]})
                if key:
                    rec["instance"] = key
        instances = {}
        used = {k for rows in recipe_instances.values() for k, _ in rows} \
            | {r["instance"] for t in who.values() for r in t.values() if "instance" in r}
        for w in self.lib_builder.loot_records(names=True):
            key = self.instance_key(w)
            if key in used:
                instances[key] = {"map": w["map"], "name": w["name"], "names": w.get("names", {})}
                if w["lfg"]:
                    instances[key]["lfg"] = w["lfg"][0]
        for r in who["npcs"].values():
            if r.get("instance") not in instances:
                r.pop("instance", None)

        set_names = self.wago.by_id("ItemSet")
        data = {
            "build": self.build, "emulators": False, "questie": self.questie, "professions": profs,
            "recipe_items": {str(i): s for i, s in sorted(recipe_items.items())},
            "recipe_instances": {str(i): s for i, s in sorted(recipe_instances.items())}, "instances": instances,
            "enchant_items": enchant_items,
            "vendor_prices": {str(i): c for i, c in ((i, self.vendor_price(i)) for i in sorted(reagents)) if c},
            "npcs": who["npcs"], "objects": who["objects"], "quests": out_quests,
            "items": {str(i): {"name": (self.items.get(i) or {}).get("name"), "quality": (self.items.get(i) or {}).get("q")}
                      for i in sorted(items)},
            "sets": {str(i): set_names[i]["Name_lang"] for i in sorted(sets) if i in set_names},
        }
        with open(path, "w", encoding="utf-8", newline="\n") as f:
            json.dump(data, f, ensure_ascii=False, indent=1, sort_keys=True)
            f.write("\n")
        n_rec = sum(len(p["recipes"]) for p in profs)
        print("exported %d professions, %d recipes, %d recipe items with a source (%d of them the instances') to %s" % (
            len(profs), n_rec, len(recipe_items.keys() | recipe_instances.keys()),
            len((bosses.keys() | common.keys()) & (recipe_items.keys() | recipe_instances.keys())), path))

    def export_factions(self, path):
        """The factions as JSON (LibForeverFactions' tools/make_data.py reads it): { build, emulators
        (false), standings ({ standing (1 Hated .. 8 Exalted): the reputation it starts at }), factions: [ {
        id, name (English), names ({ language: name } where it differs), description, descriptions
        (likewise), parent (its group's faction), header (the group of others), side (1 Alliance, 2 Horde:
        only that side's races can earn it), starts: [ { races (ChrRaces), classes (ChrClasses; none: every
        class), base (the reputation a character starts with), flags (Faction.ReputationFlags: 2 at war, 4
        hidden, 8 hidden by force, 16 peace forced) } ] (the first one that fits a character is its),
        rewards ([[standing, item]]: what a standing (4 Neutral .. 8 Exalted) lets one buy or get),
        vendors (who sells them) } ], quests: { id: { title, level, min_level, side, classes (bits),
        repeatable, giver ("n<creature>", "o<object>"), reputation: [[faction, amount]] (what turning it in
        gives: the quest's tier in the client's QuestFactionReward, or its own amount), caps: [[faction,
        standing]] (past that standing it gives that faction none: AllTheThings' maxReputation) } }, npcs,
        objects: { id: { name, place: [uiMap, x, y] } }, items: { id: { name, quality } }, prices: { item:
        copper } (what vendors ask for a reward, without a reputation's discount) }"""
        fac = self.wago.by_id("Faction")
        fac_loc = {loc: self.wago.by_id("Faction", loc) for loc in LOCALES}
        races = self.wago.by_id("ChrRaces")
        tiers = {int(r["ID"]): [int(r["Difficulty_%d" % i]) for i in range(10)] for r in self.wago.rows("QuestFactionReward")}
        bit = {r: int(races[r]["PlayableRaceBit"]) for r in FOREVER_RACES}
        side_of = {r: 2 if races[r]["Alliance"] == "1" else 1 for r in FOREVER_RACES}

        def starts_of(f):
            """Faction's four (race mask, class mask, base, flags) rows, for WoW Forever's races and
            classes: a race mask 0 with a class mask is every race; a class mask 0, every class"""
            out = []
            for i in range(4):
                lo = int(f["ReputationRaceMasks%d_0" % i]) & 0xFFFFFFFF
                hi = int(f["ReputationRaceMasks%d_1" % i]) & 0xFFFFFFFF
                cmask = int(f["ReputationClassMask_%d" % i])
                if not lo and not hi and not cmask:
                    continue
                mask = hi << 32 | lo
                rs = [r for r in FOREVER_RACES if not mask or mask >> bit[r] & 1]
                cs = [c for c in FOREVER_CLASSES if not cmask or cmask >> (c - 1) & 1]
                if not rs or not cs:
                    continue
                e = {"races": rs, "base": int(f["ReputationBase_%d" % i]), "flags": int(f["ReputationFlags_%d" % i])}
                if len(cs) < len(FOREVER_CLASSES):
                    e["classes"] = cs
                out.append(e)
            return out

        def side(starts):
            """1 or 2 when only that side's races can earn it (the others start Hated and at war), else 0"""
            can = set()
            for r in FOREVER_RACES:
                for c in FOREVER_CLASSES:
                    e = next((e for e in starts if r in e["races"] and c in e.get("classes", FOREVER_CLASSES)), None)
                    if e is None or not (e["base"] <= STANDING_FLOOR[1] and e["flags"] & REP_AT_WAR):
                        can.add(side_of[r])
            return can.pop() if len(can) == 1 else 0

        rewards = {f["id"]: f for f in self.factions}
        keep = {}
        for fid, f in sorted(fac.items()):
            if int(f["ReputationIndex"]) < 0 or int(f["Flags"]) & FACTION_TRACK or f["Name_lang"].startswith("DNT"):
                continue
            starts = starts_of(f)
            # (a profession's specialization, Armorsmithing or Dragonscale Leatherworking, and Battleground
            # Neutral: hidden from every character, never past Friendly)
            if not starts or (all(e["flags"] & REP_HIDDEN for e in starts) and int(f["ReputationMax_0"]) <= 3000
                              and fid not in rewards):
                continue
            keep[fid] = starts
        def word(name):
            return re.sub(r"[^a-z0-9]", "", name.lower())

        def att_faction(tok):
            """AllTheThings' faction (FACTION_GNOMEREGAN, FACTION_FOREVER_KIRIN_TOR, or a number) -> ID"""
            if isinstance(tok, int):
                return tok if tok in keep else None
            w = word(re.sub(r"^FACTION_(FOREVER_)?", "", str(tok)))
            if w in by_word:
                return by_word[w]
            hits = [i for n, i in by_word.items() if n.startswith(w)]
            return hits[0] if len(hits) == 1 else None

        # the quests: what each gives, the quest's tier (QuestFactionReward 1, 2 for the negative ones) or
        # its own amount (stored times 100)
        rep_of, unknown = {}, collections.Counter()
        for qid in sorted(self.q):
            rep = []
            for x in ((self.egq.get(qid) or {}).get("rewards") or {}).get("reputation") or []:
                fid, tier = x.get("factionId"), x.get("tier") or 0
                if fid not in keep:
                    continue
                if x.get("override"):
                    amount = x["override"] / 100.0
                    amount = int(amount) if amount == int(amount) else round(amount, 2)
                elif tier:
                    row = tiers[1 if tier > 0 else 2]
                    amount = row[abs(tier)] if abs(tier) < len(row) else 0
                else:
                    amount = 0
                if amount and fid not in [f for f, _ in rep]:
                    rep.append([fid, amount])
            if rep:
                rep_of[qid] = rep
        # (only the factions a quest gives reputation with or whose standings reward something, and their
        # groups: the client still has Season of Discovery's Emerald Wardens and classic's unused ones,
        # Caer Darrow, Moro'gai, Shatterspear Trolls)
        used = {f for rep in rep_of.values() for f, _ in rep} | {i for i, f in rewards.items() if f["items"]}
        groups = {int(fac[i]["ParentFactionID"]) for i in used} & set(keep)
        idle = sorted(fac[i]["Name_lang"] for i in keep if i not in used and i not in groups)
        if idle:
            self.note("factions no quest gives reputation with and no standing rewards, left out: %s" % ", ".join(idle))
        keep = {i: s for i, s in keep.items() if i in used or i in groups}
        for fid in keep:
            par = int(fac[fid]["ParentFactionID"])
            if par and par not in keep:
                self.note("faction %s's group %d isn't one of the factions" % (fac[fid]["Name_lang"], par))
        by_word = {word(fac[i]["Name_lang"]): i for i in keep}
        quests, npcs, objs = {}, set(), set()
        for qid, rep in sorted(rep_of.items()):
            q = self.quest_record(qid)
            rec = {"title": q["t"], "level": q["l"], "reputation": rep}
            for k, out in (("m", "min_level"), ("f", "side"), ("c", "classes"), ("rep", "repeatable")):
                if q.get(k):
                    rec[out] = q[k]
            giver = next((s for s in q.get("s", []) if s[0] in "no"), None)
            if giver:
                rec["giver"] = giver
                (npcs if giver[0] == "n" else objs).add(int(giver[1:]))
            cap = (self.att_q.get(qid) or {}).get("max_rep")
            if cap:
                fid = att_faction(cap[0])
                st = cap[1] if isinstance(cap[1], int) else STANDING_NAMES.get(str(cap[1]))
                if fid and st in STANDING_FLOOR:
                    rec["caps"] = [[fid, st]]
                else:
                    unknown[str(cap)] += 1
            quests[str(qid)] = rec
        if unknown:
            self.note("AllTheThings' maxReputation not understood: %s" % ", ".join(sorted(unknown)))

        children = {int(fac[i]["ParentFactionID"]) for i in keep}
        out, items = [], set()
        for fid in sorted(keep, key=lambda i: fac[i]["Name_lang"].strip()):
            f = fac[fid]
            rec = {"id": fid, "name": f["Name_lang"].strip()}
            rec["names"] = {loc: n for loc in LOCALES for n in [(fac_loc[loc].get(fid) or {}).get("Name_lang", "").strip()]
                            if n and n != rec["name"]}
            desc = f["Description_lang"].strip()
            if desc:
                rec["description"] = desc
                rec["descriptions"] = {loc: d for loc in LOCALES
                                       for d in [(fac_loc[loc].get(fid) or {}).get("Description_lang", "").strip()]
                                       if d and d != desc}
            if int(f["ParentFactionID"]):
                rec["parent"] = int(f["ParentFactionID"])
            if fid in children:
                rec["header"] = True
            if side(keep[fid]):
                rec["side"] = side(keep[fid])
            rec["starts"] = keep[fid]
            if fid in rewards and rewards[fid]["items"]:
                rec["rewards"] = [list(x) for x in rewards[fid]["items"]]
                items.update(i for _, i in rewards[fid]["items"])
                if rewards[fid]["vendors"]:
                    rec["vendors"] = rewards[fid]["vendors"]
                    npcs.update(rewards[fid]["vendors"])
            out.append(rec)

        def who(table, kind, ids):
            res = {}
            for i in sorted(ids):
                n = table.get(i)
                if not n or not n.get("name"):
                    continue
                rec = {"name": n["name"]}
                p = self.place(kind, i)
                if p:
                    rec["place"] = list(p)
                res[str(i)] = rec
            return res

        # (what players got for the quests they turned in, set against what the quests say; and the
        # standings' ranges players' games gave)
        seen = same = 0
        for data in self.eg.load("turn_ins"):
            for qid, obs in data.get("quests", {}).items():
                want = dict(map(tuple, rep_of.get(int(qid), [])))
                for o in obs:
                    for r in o.get("rep") or []:
                        if r.get("factionId") in want and r.get("change") is not None:
                            seen += 1
                            same += r["change"] == want[r["factionId"]]
        if seen:
            self.note("quests' reputation: %d of %d turn-ins players made paid what the quest says" % (same, seen))
        # (Chain Reaction's players' too, told apart; what they saw is only checked against the quests, it
        # changes none: a turn-in's reputation holds the character's racial and talent bonuses)
        seen = same = read = 0
        for data in self.cr.load("turn_ins"):
            for qid, obs in (data.get("quests") or {}).items():
                read += 1
                want = dict(map(tuple, rep_of.get(int(qid), []))) if str(qid).isdigit() else {}
                for o in obs if isinstance(obs, list) else []:
                    for r in (o.get("rep") if isinstance(o, dict) else None) or []:
                        if isinstance(r, dict) and r.get("factionId") in want and isinstance(r.get("change"), (int, float)):
                            seen += 1
                            same += r["change"] == want[r["factionId"]]
        if read:
            self.note("Chain Reaction's turn-ins: %d quests read; %d of %d turn-ins paid what the quest says" % (read, same, seen))
        for data in self.eg.load("game_rules"):
            for st, ranges in (data.get("standings") or {}).items():
                for rg in ranges:
                    lo = int(rg.split("..")[0])
                    if STANDING_FLOOR.get(int(st)) != lo:
                        self.note("standing %s starts at %d in players' games, not %s" % (st, lo, STANDING_FLOOR.get(int(st))))

        data = {
            "build": self.build, "emulators": False, "standings": {str(k): v for k, v in STANDING_FLOOR.items()},
            "factions": out, "quests": quests,
            "npcs": who(self.npcs, "npc", npcs), "objects": who(self.objects, "object", objs),
            "items": {str(i): {"name": (self.items.get(i) or {}).get("name"), "quality": (self.items.get(i) or {}).get("q")}
                      for i in sorted(items)},
            "prices": {str(i): c for i, c in ((i, self.vendor_price(i)) for i in sorted(items)) if c},
        }
        with open(path, "w", encoding="utf-8", newline="\n") as f:
            json.dump(data, f, ensure_ascii=False, indent=1, sort_keys=True)
            f.write("\n")
        print("exported %d factions, %d with rewards, %d quests that give reputation to %s" % (
            len(out), sum(1 for f in out if f.get("rewards")), len(quests), path))

    def export_quests(self, path):
        """The quests as JSON (LibForeverQuests' tools/make_data.py reads it): { build, emulators (false),
        quests: { id: { title (English), level (0: the quest scales, or isn't known), min_level, side (1
        Alliance, 2 Horde), races (ChrRaces; only when not every race of its side, or of both, can take it),
        classes (bits), kind ("group", "dungeon", "raid", "pvp"), repeatable, reset ("daily", "weekly"), zone
        (AreaTable) or category (QuestSort: a class, a profession, a holiday), instances ([map]: the dungeons
        and raids it's for), starts, ends (["n<creature>" | "o<object>" | "i<item>"]: who gives it and takes it;
        ends_told: no one saw who takes it, it's who its text sends the player to), requires ([quest]: all of
        them first), requires_any ([quest]: one of them first), leads_in ([quest]: they only lead to it),
        objectives ([["npc" | "item" | "object" | "talk", id, count]]; what the game counts some other way, a
        place to reach say, isn't listed), rewards, choices ([[item, count]]: given, and one of them to choose),
        spells (what it teaches or casts on the player), money, xp (copper and experience, at its own level),
        cost (copper turning it in takes) } },
        zones: { AreaTable: { name, names, parent (the zone a part of one is in) } }, categories: { QuestSort: {
        name, names } }, npcs, objects: { id: { name, place: [uiMap, x, y] (out in the open world), instance
        (the map of one found only inside) } }, items: { id: { name, quality } } }. What reputation a quest gives
        is LibForeverFactions'."""
        races = self.wago.by_id("ChrRaces")
        bit = {r: int(races[r]["PlayableRaceBit"]) for r in FOREVER_RACES}
        side_of = {r: 2 if races[r]["Alliance"] == "1" else 1 for r in FOREVER_RACES}
        xp = {int(r["ID"]): [int(r["Difficulty_%d" % i]) for i in range(10)] for r in self.wago.rows("QuestXP")}
        areas, sorts = self.wago.by_id("AreaTable"), self.wago.by_id("QuestSort")
        area_loc = {loc: self.wago.by_id("AreaTable", loc) for loc in LOCALES}
        sort_loc = {loc: self.wago.by_id("QuestSort", loc) for loc in LOCALES}
        inside = collections.defaultdict(set)
        for w in self.instances:
            if not w.get("world"):
                for qid in w.get("quests", []):
                    inside[qid].add(w["map"])
        quests, got = {}, collections.Counter()
        npcs, objs, items, zones, categories = set(), set(), set(), set(), set()
        for qid in sorted(self.q):
            q, e, r = self.q[qid], self.egq.get(qid) or {}, self.quest_record(qid)
            if QUEST_PLACEHOLDER.search(r["t"]):
                got["placeholders"] += 1
                continue
            if not e and QUEST_GONE.search(r["t"]):
                got["gone from the game, as AllTheThings says"] += 1
                continue
            title = r["t"].strip() if e else QUEST_ASIDE.sub("", r["t"]).strip()
            rec = {"title": title, "level": max(r["l"], 0)}
            for k, out in (("m", "min_level"), ("c", "classes"), ("s", "starts"), ("e", "ends"), ("p", "requires"),
                           ("a", "requires_any"), ("b", "leads_in"), ("rep", "repeatable")):
                if r.get(k):
                    rec[out] = r[k]
            if qid in self.q_told:
                rec["ends_told"] = True
            side = r.get("f")
            try:
                mask = int(e.get("raceMask") or "0", 16)
            except ValueError:
                mask = 0
            rs = [x for x in FOREVER_RACES if mask >> bit[x] & 1]
            if rs and len(rs) < len(FOREVER_RACES):
                ss = {side_of[x] for x in rs}
                if len(ss) == 1 and side not in ss:
                    got["sides corrected by the races"] += bool(side)
                    side = next(iter(ss))
                rs = [x for x in rs if side_of[x] == side] or rs
                if rs != [x for x in FOREVER_RACES if side_of[x] == side]:
                    rec["races"] = rs
            if side:
                rec["side"] = side
            if QUEST_KINDS.get(q.get("type")):
                rec["kind"] = QUEST_KINDS[q["type"]]
            if (e.get("flags") or 0) & QUEST_REPEATS:
                rec["reset"] = "weekly" if e["flags"] & QUEST_WEEKLY else "daily"
            if e.get("zoneAreaId") in areas:
                rec["zone"] = e["zoneAreaId"]
                zones.add(rec["zone"])
            elif e.get("categoryId") in sorts:
                rec["category"] = e["categoryId"]
                categories.add(rec["category"])
            if inside.get(qid):
                rec["instances"] = sorted(inside[qid])
            kinds = {"kill": "npc", "item": "item", "object": "object", "talk": "talk"}
            goals = [[kinds[o["kind"]], o["target"], o.get("count") or 1] for o in self.q_obj.get(qid, []) if o["kind"] in kinds]
            if goals:
                rec["objectives"] = goals
            # (the server's record has how many of each; AllTheThings' items come one each)
            rw = e.get("rewards") or {}
            for k, out, table in (("item", "rewards", rw.get("items")), ("choice", "choices", rw.get("choices"))):
                n = {x["itemId"]: x.get("count") or 1 for x in table or [] if x.get("itemId")}
                rows = [[i, n.get(i, 1)] for i in dict.fromkeys(x["id"] for x in self.q_rew.get(qid, []) if x["kind"] == k)
                        if i in self.items]
                if rows:
                    rec[out] = rows
                    items.update(i for i, _ in rows)
            spells = list(dict.fromkeys(x["spellId"] for x in rw.get("displaySpells") or [] if x.get("spellId")))
            if spells:
                rec["spells"] = spells
            # (below 0: what turning it in costs)
            if rw.get("money"):
                rec["money" if rw["money"] > 0 else "cost"] = abs(rw["money"])
            tier = rw.get("xpDifficulty") or 0
            row = xp.get(rec["level"])
            if row and 0 < tier < len(row):
                n = quest_xp(row[tier] * (1.0 if rw.get("xpMultiplier") is None else rw["xpMultiplier"]))
                if n:
                    rec["xp"] = n
            for s in rec.get("starts", []) + rec.get("ends", []):
                {"n": npcs, "o": objs, "i": items}[s[0]].add(int(s[1:]))
            for kind, i, _ in goals:
                {"npc": npcs, "talk": npcs, "object": objs, "item": items}[kind].add(i)
            quests[str(qid)] = rec
        # (the quests left out are no one's step either)
        for rec in quests.values():
            for k in ("requires", "requires_any", "leads_in"):
                if k in rec:
                    rec[k] = [x for x in rec[k] if str(x) in quests]
                    if not rec[k]:
                        del rec[k]
        # (a zone's zone: Northshire Valley is in Elwynn Forest)
        for a in list(zones):
            seen = {a}
            while int(areas[a]["ParentAreaID"]) in areas and int(areas[a]["ParentAreaID"]) not in seen:
                a = int(areas[a]["ParentAreaID"])
                seen.add(a)
            zones |= seen

        def named(table, loc, field, i):
            name = table[i][field].strip()
            out = {"name": name}
            other = {l: n for l in LOCALES for n in [(loc[l].get(i) or {}).get(field, "").strip()] if n and n != name}
            if other:
                out["names"] = other
            return out

        zone_recs = {}
        for a in sorted(zones):
            zone_recs[str(a)] = named(areas, area_loc, "AreaName_lang", a)
            if int(areas[a]["ParentAreaID"]) in zones:
                zone_recs[str(a)]["parent"] = int(areas[a]["ParentAreaID"])
        who = {"npcs": self.who("npc", npcs), "objects": self.who("object", objs)}
        for k, rec in who["npcs"].items():
            w = self.npc_wing.get(int(k))
            if w is not None and not rec.get("place") and int(k) not in self.open_world:
                rec["instance"] = w["map"]
        data = {
            "build": self.build, "emulators": False, "quests": quests, "zones": zone_recs,
            "categories": {str(i): named(sorts, sort_loc, "SortName_lang", i) for i in sorted(categories)},
            "npcs": who["npcs"], "objects": who["objects"],
            "items": {str(i): {"name": self.items[i].get("name"), "quality": self.items[i].get("q")}
                      for i in sorted(items) if i in self.items},
        }
        self.check_quest_pay(quests)
        if got:
            self.note("quests: " + ", ".join("%s %d" % t for t in sorted(got.items())))
        with open(path, "w", encoding="utf-8", newline="\n") as f:
            json.dump(data, f, ensure_ascii=False, indent=1, sort_keys=True)
            f.write("\n")
        print("exported %d quests (given by someone known %d, taken %d, with a quest before them %d) to %s" % (
            len(quests), sum(1 for q in quests.values() if q.get("starts")), sum(1 for q in quests.values() if q.get("ends")),
            sum(1 for q in quests.values() if q.get("requires") or q.get("requires_any")), path))

    def check_quest_pay(self, quests):
        """notes how the quests' money and experience compare with what players got for them (EG Link's
        turn-ins; the experience of those who weren't past the quest's level by more than 5, nor at 60; 3% or
        5% more is a buff's)"""
        money, xp = collections.Counter(), collections.Counter()
        for data in self.eg.load("turn_ins"):
            for qid, obs in data.get("quests", {}).items():
                q = quests.get(qid)
                for o in obs if q else []:
                    if o.get("level", 60) < 60:
                        money[o.get("money") == q.get("money", 0) - q.get("cost", 0)] += 1
                    if q["level"] and o.get("xp") and o.get("level", 60) <= min(q["level"] + 5, 59):
                        xp[any(abs(o["xp"] - q.get("xp", 0) * m) <= 1 for m in (1, 1.03, 1.05))] += 1
        self.note("quests' money: %d of %d turn-ins players made paid what the quest says; experience: %d of %d" % (
            money[True], sum(money.values()), xp[True], sum(xp.values())))

    def run(self, export=None, export_professions=None, export_factions=None, export_quests=None):
        self.read_items()
        self.read_loot()
        self.read_instances()
        if export:
            self.read_places()
            # (what PvP gives and the side each item is for: the vendors', AllTheThings' and the
            # battlegrounds' factions' word on it)
            self.read_att_things()
            self.read_vendors()
            self.read_factions()
            self.read_pvp()
            self.export(export)
            for line in self.report:
                print("  " + line)
            return
        if export_quests:
            self.read_quests()
            self.instance_quests()
            self.export_quests(export_quests)
            for line in self.report:
                print("  " + line)
            return
        # (the same build as LibForeverLoot's, without QuestieDB's traces and NeedRoll's places: the
        # addon's Data/Instances.lua is what its own build adds to that)
        lib = Builder(argparse.Namespace(**dict(vars(self.args), no_questie=True, no_needroll=True)))
        lib.read_items()
        lib.read_loot()
        lib.read_instances()
        self.lib_builder, self.lib_records = lib, lib.loot_records()
        self.read_quests()
        self.instance_quests()
        self.read_att_things()
        self.read_vendors()
        if export_factions:
            self.read_factions()
            self.export_factions(export_factions)
            for line in self.report:
                print("  " + line)
            return
        self.read_professions()
        if export_professions:
            self.export_professions(export_professions)
            for line in self.report:
                print("  " + line)
            return
        self.read_factions()
        self.read_pvp()
        self.read_events()
        self.read_sets()
        self.write()
        n_boss = sum(1 for w in self.instances for b in w["bosses"] if not b.get("trash"))
        n_loot = sum(1 for w in self.instances for b in w["bosses"] if b["loot"] and not b.get("trash"))
        print("instances %d, bosses %d (with loot %d), dungeon quests %d, professions %d, factions %d, events %d, sets %d"
              % (len(self.instances), n_boss, n_loot, len(self.dungeon_quests), len(self.profs), len(self.factions),
                 len(self.events), len(self.sets)))
        for line in self.report:
            print("  " + line)


def main():
    ap = argparse.ArgumentParser(description="Build dLootTable's Data/*.lua")
    ap.add_argument("--cache", required=True, help="the sources' folder (tools/fetch_sources.sh)")
    ap.add_argument("--eg", help="EG Link output's checkout (default: <cache>/eg-link)")
    ap.add_argument("--att", help="AllTheThings' checkout (default: <cache>/att)")
    ap.add_argument("--openmap", help="OpenMap's OpenMap/Data/Forever folder (default: <cache>/openmap/OpenMap/Data/Forever)")
    ap.add_argument("--questie", help="the folder with QuestieDB's foreverItemTraces.lua (default: <cache>/questie)")
    ap.add_argument("--no-questie", action="store_true", help="build without QuestieDB's traces")
    ap.add_argument("--no-needroll", action="store_true", help="build without the boss places OpenMap took from NeedRoll")
    ap.add_argument("--atlasloot", help="AtlasLoot Forever's facts (default: tools/atlasloot.json, tools/read_atlasloot.py; "
                    "the exports leave them out unless this names the file)")
    ap.add_argument("--no-atlasloot", action="store_true", help="build without AtlasLoot Forever's loot lists")
    ap.add_argument("--crdata", help="Chain Reaction's game data, cr.danpiel.net's export (default: <cache>/crdata, "
                                     "when tools/fetch_sources.sh fetched it)")
    ap.add_argument("--no-crdata", action="store_true", help="build without Chain Reaction's game data")
    ap.add_argument("--no-emulators", action="store_true",
                    help="(no effect: the build never reads the private-server emulators' data now; kept for "
                         "LibForeverLoot's workflow)")
    ap.add_argument("--export", metavar="FILE",
                    help="write the dungeons, raids and their loot as JSON (LibForeverLoot's data), not Data/*.lua")
    ap.add_argument("--export-professions", metavar="FILE",
                    help="write the professions and their recipes as JSON (LibForeverProfessions' data), not Data/*.lua")
    ap.add_argument("--export-factions", metavar="FILE",
                    help="write the factions, their rewards and the quests that give reputation as JSON "
                         "(LibForeverFactions' data), not Data/*.lua")
    ap.add_argument("--export-quests", metavar="FILE",
                    help="write every quest, who gives and takes it, the quests before it, its objectives and "
                         "rewards as JSON (LibForeverQuests' data), not Data/*.lua")
    ap.add_argument("--build", help="the WoW Forever client build whose tables to read (default: the newest "
                                    "wago.tools has, as tools/sources.py newest-build says)")
    args = ap.parse_args()
    if not args.openmap:
        args.openmap = os.path.join(args.cache, "openmap", "OpenMap", "Data", "Forever")
    if args.no_crdata:
        args.crdata = None
    elif not args.crdata and os.path.isdir(os.path.join(args.cache, "crdata")):
        args.crdata = os.path.join(args.cache, "crdata")
    if not args.build:
        args.build = newest_build(args.cache)
    global GENERATED
    GENERATED = GENERATED % args.build
    print("client build %s" % args.build)
    Builder(args).run(args.export, args.export_professions, args.export_factions, args.export_quests)


if __name__ == "__main__":
    main()
