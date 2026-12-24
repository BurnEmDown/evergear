EverGear = EverGear or {}
EverGear.ADDON_NAME = "EverGear"

-- Versioning policy (started 2026-09-29, shown bottom-left of the main
-- window by UI.lua): bump the PATCH digit (third number) on every shipped
-- change, no matter how small -- 0.0.1 -> 0.0.2 -> 0.0.3, etc. Moving to
-- 0.1.0 or 1.0.0 is the user's call alone; Claude may suggest it's time,
-- but must never bump a minor/major version on its own initiative.
EverGear.VERSION = "0.8.3"

-- Populated later from Data\*.lua files. Each entry keyed by numeric item id.
-- Canonical item shape (mirrors evergear-backend/schema.md):
-- {
--   id = 1234,
--   name = "Item Name",
--   slot = "HeadSlot",              -- real inventory slot token for most gear (see
--                                    -- EQUIP_SLOTS below), OR one of the two GENERIC
--                                    -- slot tokens "FingerSlot"/"TrinketSlot" for rings
--                                    -- and trinkets, since those don't have a single
--                                    -- real slot -- see GENERIC_SLOT_FOR_REAL_SLOT.
--   armorType = "Cloth",        -- Cloth / Leather / Mail / Plate / nil for non-armor
--   ilvl = 5,
--   minLevel = 3,
--   confirmed = true,           -- verified in-game or listed by a tracker site (wowtbc.gg, wowhead...)
--   unverified = true,          -- optional: not seen in WoW Forever yet (above the beta's level
--                                -- cap; Classic source, and for Classic dungeon loot that isn't
--                                -- in the Forever game data, Classic stats). Shown with an orange
--                                -- "Unconfirmed" tag, unless the player turns off "Show
--                                -- unconfirmed items" in the Filters window.
--   bindType = "BoE",           -- "BoE" / "BoP" / "BoU" / nil (unconfirmed -- treated as NOT
--                                -- BoE by the "BoE only" profession filter in UI.lua, never
--                                -- assumed). Currently only populated for crafted items:
--                                -- foreverdb.net doesn't expose bind type in static HTML for
--                                -- ANY item (confirmed absent, not just for new items), so real
--                                -- item ids (< 100000) are seeded "BoE" on the well-established
--                                -- Classic/TBC-era rule that ordinary trainer-taught leveling
--                                -- profession gear is virtually always Bind on Equip -- WoW
--                                -- Forever's own custom items (id >= 200000) are NOT assumed
--                                -- and stay nil until verified in-game.
--   source = {
--     type = "dungeonDrop",     -- worldDrop | dungeonDrop | raidDrop | quest | vendor | currencyVendor | craft | special
--     zone = "The Stockade",
--     boss = "Hamhock",         -- present for dungeonDrop/raidDrop
--     quest = "Quest Title",    -- present for quest
--     minLevel = 20,            -- optional, quest: the level the quest can be picked up at
--     npc = "Mother Fang",      -- optional, worldDrop: the one mob (often a rare) it drops from
--     name = "Kat Sampson",     -- vendor: who sells it
--                               -- currencyVendor: one NPC selling gear for a special currency;
--                               -- also location = "Booty Bay" (display only, NOT a zone, so the
--                               -- Zones filter never hides it) and currency = "Tarnished Undermine Real"
--     note = "Blade of Silverlaine + Scroll of the Saber", -- special: how to get it
--     chance = 0.18,            -- optional, 0-1
--   },
--   stats = {
--     STAMINA = 4,
--     STRENGTH = 2,
--     -- etc, keys match the GetItemStats() API naming used in Equipment.lua.
--     -- A few keys (WEAPON_DAMAGE in particular) hold a display string rather
--     -- than a number -- anything reading this table for arithmetic must skip
--     -- non-numeric values.
--   },
-- }
EverGear.Items = EverGear.Items or {}

-- Real WoW inventory slot tokens, in the order Equipment.lua iterates them.
EverGear.EQUIP_SLOTS = {
    "HeadSlot", "NeckSlot", "ShoulderSlot", "BackSlot", "ChestSlot",
    "WristSlot", "HandsSlot", "WaistSlot", "LegsSlot", "FeetSlot",
    "Finger0Slot", "Finger1Slot", "Trinket0Slot", "Trinket1Slot",
    "MainHandSlot", "SecondaryHandSlot", "RangedSlot",
}

-- Rings and trinkets each have two real slots, but item data only ever tags an
-- item generically as "goes in a finger slot" / "goes in a trinket slot" -- so
-- when looking up candidates FOR a specific real slot, check this map first and
-- fall back to the real slot token itself if it's not a ring/trinket slot.
EverGear.GENERIC_SLOT_FOR_REAL_SLOT = {
    Finger0Slot = "FingerSlot",
    Finger1Slot = "FingerSlot",
    Trinket0Slot = "TrinketSlot",
    Trinket1Slot = "TrinketSlot",
}

-- Friendly display names for the UI (tooltips, detail panel headers).
EverGear.FRIENDLY_SLOT_NAMES = {
    HeadSlot = "Head", NeckSlot = "Neck", ShoulderSlot = "Shoulder",
    BackSlot = "Back", ChestSlot = "Chest", WristSlot = "Wrist",
    HandsSlot = "Hands", WaistSlot = "Waist", LegsSlot = "Legs", FeetSlot = "Feet",
    Finger0Slot = "Ring 1", Finger1Slot = "Ring 2",
    Trinket0Slot = "Trinket 1", Trinket1Slot = "Trinket 2",
    MainHandSlot = "Main Hand", SecondaryHandSlot = "Off Hand", RangedSlot = "Ranged",
    ShirtSlot = "Shirt", TabardSlot = "Tabard",
}

-- Slots that only change the character's look (no stats): never scored or
-- suggested, but shown in the windows and usable in gear sets. Every shirt and
-- tabard in the game is listed in EverGear.Cosmetics (Data/Cosmetics.lua).
EverGear.COSMETIC_SLOTS = { ShirtSlot = true, TabardSlot = true }

-- Blizzard's built-in "empty slot" placeholder icons, same set Leveling Gear
-- Advisor uses. BackSlot's path is a best-effort guess (reuses the Chest
-- texture) -- flag it if it renders wrong/blank in-game.
EverGear.EMPTY_SLOT_TEXTURES = {
    HeadSlot     = "Interface\\PaperDollInfoFrame\\UI-PaperDoll-Slot-Head",
    NeckSlot     = "Interface\\PaperDollInfoFrame\\UI-PaperDoll-Slot-Neck",
    ShoulderSlot = "Interface\\PaperDollInfoFrame\\UI-PaperDoll-Slot-Shoulder",
    BackSlot     = "Interface\\PaperDollInfoFrame\\UI-PaperDoll-Slot-Chest",
    ChestSlot    = "Interface\\PaperDollInfoFrame\\UI-PaperDoll-Slot-Chest",
    WristSlot    = "Interface\\PaperDollInfoFrame\\UI-PaperDoll-Slot-Wrist",
    HandsSlot    = "Interface\\PaperDollInfoFrame\\UI-PaperDoll-Slot-Hands",
    WaistSlot    = "Interface\\PaperDollInfoFrame\\UI-PaperDoll-Slot-Waist",
    LegsSlot     = "Interface\\PaperDollInfoFrame\\UI-PaperDoll-Slot-Legs",
    FeetSlot     = "Interface\\PaperDollInfoFrame\\UI-PaperDoll-Slot-Feet",
    Finger0Slot  = "Interface\\PaperDollInfoFrame\\UI-PaperDoll-Slot-Finger",
    Finger1Slot  = "Interface\\PaperDollInfoFrame\\UI-PaperDoll-Slot-Finger",
    Trinket0Slot = "Interface\\PaperDollInfoFrame\\UI-PaperDoll-Slot-Trinket",
    Trinket1Slot = "Interface\\PaperDollInfoFrame\\UI-PaperDoll-Slot-Trinket",
    MainHandSlot      = "Interface\\PaperDollInfoFrame\\UI-PaperDoll-Slot-MainHand",
    SecondaryHandSlot = "Interface\\PaperDollInfoFrame\\UI-PaperDoll-Slot-SecondaryHand",
    RangedSlot        = "Interface\\PaperDollInfoFrame\\UI-PaperDoll-Slot-Ranged",
    ShirtSlot         = "Interface\\PaperDollInfoFrame\\UI-PaperDoll-Slot-Shirt",
    TabardSlot        = "Interface\\PaperDollInfoFrame\\UI-PaperDoll-Slot-Tabard",
}

-- Which known source.type values currently exist and how to label them in the
-- filter row. Order here is display order. New types (raidDrop, vendor, etc.)
-- just need a row added here -- everything else reads this list generically.
-- Raid Drop deliberately omitted for now (not relevant until the addon has
-- raid data) -- add it back here when that data exists.
-- Level range of each zone and dungeon items come from, for the zone filter's
-- "Current Level" button (UI.lua). From wowhead.com/forever's zone list,
-- except where noted. Dun Morogh, Duskwood and Thousand Needles are listed
-- there as 1-56, 10-30 and 6-35, which don't match where their quests are,
-- so they use the Classic ranges. Wowhead has no range for WoW Forever's own
-- dungeons, or for each Scarlet Monastery wing: those come from the levels
-- of their items (and the Classic wing ranges). The dungeons (Hall of Thanes
-- through Razorfen Downs) and Westfall, Loch Modan, The Barrens and Darkshore
-- were then corrected by hand to the levels players actually do them at --
-- wowhead's ranges started too high, so "Current Level" hid places (and
-- their gear) the character was already doing. A place missing from here is
-- left shown by the button.
EverGear.ZONE_LEVEL_RANGES = {
    -- Zones
    ["Dun Morogh"] = { 1, 10 },            -- wowhead: 1-56
    ["Elwynn Forest"] = { 1, 10 },
    ["Durotar"] = { 1, 10 },
    ["Mulgore"] = { 1, 10 },
    ["Teldrassil"] = { 1, 11 },
    ["Tirisfal Glades"] = { 1, 12 },
    ["Zephras Isle"] = { 1, 12 },
    ["Westfall"] = { 11, 20 },
    ["Loch Modan"] = { 11, 20 },
    ["Silverpine Forest"] = { 10, 20 },
    ["The Barrens"] = { 10, 29 },
    ["Darkshore"] = { 11, 20 },
    ["Redridge Mountains"] = { 15, 25 },
    ["Stonetalon Mountains"] = { 15, 25 },
    ["Duskwood"] = { 18, 30 },             -- wowhead: 10-30
    ["Ashenvale"] = { 19, 30 },
    ["Hillsbrad Foothills"] = { 20, 31 },
    ["Wetlands"] = { 20, 30 },
    ["Thousand Needles"] = { 25, 35 },     -- wowhead: 6-35
    ["Alterac Mountains"] = { 27, 39 },
    ["Alterac Valley"] = { 51, 60 },
    ["Shend'ralas"] = { 35, 45 },
    ["Arathi Highlands"] = { 30, 40 },
    ["Desolace"] = { 30, 39 },
    ["Stranglethorn Vale"] = { 30, 50 },
    ["Badlands"] = { 36, 45 },
    ["Swamp of Sorrows"] = { 36, 43 },
    ["Dustwallow Marsh"] = { 36, 61 },
    ["Feralas"] = { 43, 50 },              -- foreverdb.net's map list
    ["Tanaris"] = { 44, 50 },              -- foreverdb.net
    ["The Hinterlands"] = { 43, 50 },      -- foreverdb.net
    ["Searing Gorge"] = { 47, 50 },        -- foreverdb.net
    ["Blasted Lands"] = { 47, 59 },        -- foreverdb.net
    ["Azshara"] = { 50, 57 },              -- foreverdb.net
    ["Moonglade"] = { 51, 60 },            -- foreverdb.net
    ["Un'Goro Crater"] = { 51, 55 },       -- foreverdb.net
    ["Felwood"] = { 52, 55 },              -- foreverdb.net
    ["Burning Steppes"] = { 52, 59 },      -- foreverdb.net
    ["Western Plaguelands"] = { 53, 59 },  -- foreverdb.net
    ["Winterspring"] = { 53, 60 },         -- foreverdb.net
    ["Eastern Plaguelands"] = { 55, 60 },  -- foreverdb.net
    ["Deadwind Pass"] = { 56, 60 },        -- foreverdb.net
    ["Silithus"] = { 57, 60 },             -- foreverdb.net
    ["Mount Hyjal"] = { 56, 60 },          -- new in Forever, no published range: an estimate
                                           -- from the captured quest levels (56-58)
    ["Riverglades"] = { 35, 45 },          -- new in Forever, no published range: an
                                           -- estimate from its Powderfuse vendor's level 40 gear
    ["Stormwind City"] = { 1, 60 },
    ["Ironforge"] = { 1, 60 },
    ["Orgrimmar"] = { 1, 60 },
    ["Thunder Bluff"] = { 1, 60 },
    ["Undercity"] = { 1, 60 },
    ["Darnassus"] = { 1, 60 },
    -- Dungeons
    ["Hall of Thanes"] = { 12, 16 },
    ["Ragefire Chasm"] = { 13, 17 },
    ["The Deadmines"] = { 17, 21 },
    ["Ruins of Lordaeron"] = { 15, 22 },           -- from its items
    ["Wailing Caverns"] = { 17, 22 },
    ["Blackfathom Deeps"] = { 19, 27 },
    ["Shadowfang Keep"] = { 18, 24 },
    ["The Stockade"] = { 22, 28 },
    ["Excavation Site: Wetlands"] = { 22, 28 },    -- from its items
    ["City of Dalaran"] = { 24, 30 },              -- from its items
    ["Gnomeregan"] = { 26, 32 },
    ["Scarlet Monastery: Graveyard"] = { 26, 31 },
    ["Scarlet Monastery: Library"] = { 29, 33 },
    ["Scarlet Monastery: Armory"] = { 33, 38 },
    ["Scarlet Monastery: Cathedral"] = { 36, 42 },
    ["Razorfen Kraul"] = { 25, 30 },
    ["Razorfen Downs"] = { 36, 42 },
    -- Dungeons from here on: wowtbc.gg's WoW Forever dungeon list
    ["Uldaman"] = { 42, 52 },
    ["Zul'Farrak"] = { 44, 54 },
    ["Maraudon"] = { 46, 55 },
    ["The Temple of Atal'Hakkar"] = { 50, 60 },
    ["Blackrock Depths"] = { 52, 60 },
    ["Blackrock Spire: Lower"] = { 55, 60 },
    ["Blackrock Spire: Upper"] = { 58, 60 },
    ["Dire Maul: East"] = { 58, 60 },
    ["Dire Maul: West"] = { 58, 60 },
    ["Dire Maul: North"] = { 58, 60 },
    ["Stratholme"] = { 58, 60 },
    ["Scholomance"] = { 58, 60 },
    -- New in Forever (wowtbc.gg's list; no items in EverGear yet)
    ["The Drowned City"] = { 35, 40 },
    ["Krol'dok Stronghold"] = { 40, 45 },
    ["Alcaz Prison"] = { 48, 53 },
    ["Blackmaw Hold"] = { 55, 60 },
    ["Shaper's Terrace"] = { 58, 60 },
    -- Raids are for level 60
    ["Hyjal Summit"] = { 60, 60 },
    ["Barrow Deeps"] = { 60, 60 },
    ["Onyxia's Lair"] = { 60, 60 },
}

-- Every dungeon in WoW Forever (wowtbc.gg's dungeon list). The Dungeons list
-- shows all of them, even ones EverGear has no items from yet, and a place
-- named here counts as a dungeon whatever its items' sources are.
EverGear.DUNGEONS = {
    "Hall of Thanes", "Ragefire Chasm", "Ruins of Lordaeron", "Wailing Caverns", "The Deadmines",
    "Shadowfang Keep", "The Stockade", "Excavation Site: Wetlands", "Blackfathom Deeps", "City of Dalaran",
    "Scarlet Monastery: Graveyard", "Gnomeregan", "Scarlet Monastery: Library", "Razorfen Kraul",
    "Scarlet Monastery: Armory", "The Drowned City", "Scarlet Monastery: Cathedral", "Krol'dok Stronghold",
    "Razorfen Downs", "Uldaman", "Zul'Farrak", "Maraudon", "Alcaz Prison", "The Temple of Atal'Hakkar",
    "Blackrock Depths", "Blackmaw Hold", "Blackrock Spire: Lower", "Shaper's Terrace", "Dire Maul: East",
    "Dire Maul: West", "Dire Maul: North", "Stratholme", "Blackrock Spire: Upper", "Scholomance",
}

-- Which continent each place is on, for the Zones tab's two columns:
-- Kalimdor on the left, the Eastern Kingdoms on the right. A place in neither
-- (Zephras Isle) or not listed here is shown under "Elsewhere". The raids keep
-- a column of their own, so they are not listed.
EverGear.ZONE_CONTINENTS = {}
for _, zone in ipairs({
    -- Zones
    "Ashenvale", "Azshara", "Darkshore", "Darnassus", "Desolace", "Durotar", "Dustwallow Marsh", "Felwood",
    "Feralas", "Moonglade", "Mount Hyjal", "Mulgore", "Orgrimmar", "Shend'ralas", "Silithus", "Stonetalon Mountains",
    "Tanaris", "Teldrassil", "The Barrens", "Thousand Needles", "Thunder Bluff", "Un'Goro Crater", "Winterspring",
    -- Dungeons
    "Ragefire Chasm", "Wailing Caverns", "Blackfathom Deeps", "Razorfen Kraul", "Razorfen Downs", "Zul'Farrak",
    "Maraudon", "Dire Maul: East", "Dire Maul: West", "Dire Maul: North", "Alcaz Prison", "Blackmaw Hold",
    "Shaper's Terrace",
}) do EverGear.ZONE_CONTINENTS[zone] = "kalimdor" end
for _, zone in ipairs({
    -- Zones
    "Alterac Mountains", "Alterac Valley", "Arathi Highlands", "Badlands", "Blasted Lands", "Burning Steppes",
    "Deadwind Pass", "Dun Morogh", "Duskwood", "Eastern Plaguelands", "Elwynn Forest", "Hillsbrad Foothills",
    "Ironforge", "Loch Modan", "Redridge Mountains", "Riverglades", "Searing Gorge", "Silverpine Forest",
    "Stormwind City", "Stranglethorn Vale", "Swamp of Sorrows", "The Hinterlands", "Tirisfal Glades", "Undercity",
    "Western Plaguelands", "Westfall", "Wetlands",
    -- Dungeons
    "Hall of Thanes", "Ruins of Lordaeron", "The Deadmines", "Shadowfang Keep", "The Stockade",
    "Excavation Site: Wetlands", "Gnomeregan", "Scarlet Monastery: Graveyard", "Scarlet Monastery: Library",
    "Scarlet Monastery: Armory", "Scarlet Monastery: Cathedral", "Uldaman", "The Temple of Atal'Hakkar",
    "Blackrock Depths", "Blackrock Spire: Lower", "Blackrock Spire: Upper", "Stratholme", "Scholomance",
    "Krol'dok Stronghold", "The Drowned City", "City of Dalaran",
}) do EverGear.ZONE_CONTINENTS[zone] = "eastern" end

-- The other faction's starting zones, capitals and faction-specific
-- dungeons, which the zone filter's "Current Level" button always unticks.
EverGear.OTHER_FACTION_ZONES = {
    Alliance = { "Mulgore", "Durotar", "Tirisfal Glades", "The Barrens", "Silverpine Forest",
                 "Ragefire Chasm", "Orgrimmar", "Thunder Bluff", "Undercity" },
    Horde = { "Elwynn Forest", "Dun Morogh", "Westfall", "Loch Modan", "Teldrassil", "Darkshore",
              "The Stockade", "Hall of Thanes", "Stormwind City", "Ironforge", "Darnassus" },
}

EverGear.SOURCE_TYPE_FILTERS = {
    { key = "quest",       label = "Quest" },
    { key = "vendor",      label = "Vendor" },
    { key = "currencyVendor", label = "Currency Vendor" },
    { key = "craft",       label = "Craft" },
    { key = "worldDrop",   label = "World Drop" },
    { key = "dungeonDrop", label = "Dungeon Drop" },
    { key = "special",     label = "Special" },
}

-- Every weapon/shield subtype the backend's converter can tag an item with
-- (see evergear-backend's KNOWN_WEAPON_TYPES), in display order. Drives the
-- single weapon-type filter checklist in UI.lua -- Upgrades.lua's
-- CLASS_USABLE_WEAPON_TYPES narrows this down to only the types a given
-- class/spec can actually equip, so e.g. a Mage never sees an "Axe"
-- checkbox it has no use for either way.
EverGear.WEAPON_TYPE_FILTER_LIST = {
    { key = "axe",          label = "Axe" },
    { key = "mace",         label = "Mace" },
    { key = "sword",        label = "Sword" },
    { key = "dagger",       label = "Dagger" },
    { key = "fist weapon",  label = "Fist Weapon" },
    { key = "polearm",      label = "Polearm" },
    { key = "staff",        label = "Staff" },
    { key = "wand",         label = "Wand" },
    { key = "bow",          label = "Bow" },
    { key = "gun",          label = "Gun" },
    { key = "crossbow",     label = "Crossbow" },
    { key = "thrown",       label = "Thrown" },
    { key = "shield",       label = "Shield" },
    -- Synthetic type (see evergear-backend's convert_to_canonical.py) for
    -- Orb/tome-style held-in-off-hand items that aren't a real weapon or
    -- shield -- occupies the same slot as Shield, so it needs its own row
    -- rather than being lumped in with (or invisible to) that filter.
    { key = "offhand",      label = "Off Hand" },
    -- Librams (Paladin), idols (Druid) and relics (Shaman -- the game's type
    -- name, though most are called "Totem of ..."): they go in the ranged
    -- slot but aren't ranged weapons, and each is usable by one class only.
    { key = "libram",       label = "Libram" },
    { key = "idol",         label = "Idol" },
    { key = "relic",        label = "Relic" },
}

-- The most profession skill anyone can have, or nil for no limit. It was 225
-- during the WoW Forever beta, when anything that needed more (a crafted item's
-- recipe, an enchant) stayed in the data but wasn't shown. The beta is over, so
-- nothing is hidden for needing too much skill; set a number here to bring
-- the limit back.
EverGear.PROFESSION_SKILL_CAP = nil

-- Professions that actually produce equippable gear -- gathering professions
-- (Herbalism, Mining, Skinning) and consumable-only ones (Alchemy, Cooking,
-- First Aid, Fishing) are left out since they never show up as an item
-- source here either way. Jewelcrafting is left out too -- it doesn't exist
-- as a profession in WoW Forever at all. Drives the profession filter
-- checklist in UI.lua, same button+panel pattern as the weapon-type filter.
-- Every profession shown by default; unchecking one hides crafted items
-- tagged with it (see source.profession in evergear-backend/schema.md) --
-- e.g. checking only Blacksmithing hides Leatherworking/Tailoring/etc
-- crafted suggestions.
EverGear.PROFESSION_FILTER_LIST = {
    "Blacksmithing", "Leatherworking", "Tailoring",
    "Engineering", "Enchanting",
}

-- Weapon types where the addon's data actually distinguishes one-handed from
-- two-handed (via item.isTwoHand -- see evergear-backend/schema.md), the same
-- way real WoW item subclass IDs split "Axe" into two separate subclasses.
-- For these, the filter checklist below shows two rows ("Axe (1H)" / "Axe
-- (2H)") instead of one, so e.g. a Protection Warrior can uncheck just
-- "Mace (2H)" and keep 1H maces + shields showing. Every other type here is
-- inherently only ever one length (Dagger, Staff, Bow, ...), so it gets a
-- single row.
EverGear.SPLIT_WEAPON_TYPES = { axe = true, mace = true, sword = true }
