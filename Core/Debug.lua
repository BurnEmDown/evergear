-- Debug mode: tooling for keeping EverGear's item database honest, from inside the game.
--
-- With debug mode on (/eg debug), hovering any equippable item compares what the game's
-- tooltip says against what EverGear's database has for it. If the item is missing from
-- the database, or its stats / slot / type / level disagree with the game, a small window
-- appears listing what's wrong, with a "Capture" button that records the item exactly as
-- the game shows it, in the same JSON shape as evergear-backend's manual/<slug>.json, so
-- it can be handed straight over to be added to the DB.
--
-- Addons can't write files, so there are two ways to get a capture out:
--   * "Export JSON" opens a box with the JSON already selected -- Ctrl+C, paste anywhere.
--   * Every capture is also kept in EverGearDB.debugCaptures, which the game writes to
--     WTF\Account\<account>\SavedVariables\EverGear.lua on /reload or logout.
--
-- Quest rewards are captured on their own (hovering one in the quest log counts too): opening a quest's reward window (QuestRewards.lua)
-- captures every reward item the addon doesn't have or has wrong, with the quest it came from.
--
-- Commands: /eg debug [on|off]   toggle debug mode
--           /eg debug export     open the JSON box with everything captured
--           /eg debug clear      forget all captures
--           /eg debug api        which quest-related game calls this client has
--           /eg debug scanlog    capture the rewards of every quest in the quest log
--           /eg debug quests     open the JSON box with every quest turn-in recorded
--
-- Items with a random suffix ("of the Monkey", ...) are skipped: their tooltip stats
-- belong to that one roll, not to the base item the database describes. They're spotted
-- by the link's suffixId, by Data\RandomSuffixItems.lua, or by the link's name being the
-- base item's name plus " of ..." (see BuildLiveItemRecord).

EverGear = EverGear or {}

local GOLD = { 1, 0.82, 0 }
local RED = { 1, 0.35, 0.35 }
local ORANGE = { 1, 0.65, 0.2 }
local GREEN = { 0.4, 1, 0.4 }
local PARCHMENT = { 0.9, 0.86, 0.75 }

-- ===== Item identification: slot / type from the client's own item data =====

-- equipLoc -> (data slot, true if two-hand)
local SLOT_FOR_EQUIP_LOC = {
    INVTYPE_HEAD = "HeadSlot", INVTYPE_NECK = "NeckSlot", INVTYPE_SHOULDER = "ShoulderSlot",
    INVTYPE_CLOAK = "BackSlot", INVTYPE_CHEST = "ChestSlot", INVTYPE_ROBE = "ChestSlot",
    INVTYPE_WRIST = "WristSlot", INVTYPE_HAND = "HandsSlot", INVTYPE_WAIST = "WaistSlot",
    INVTYPE_LEGS = "LegsSlot", INVTYPE_FEET = "FeetSlot", INVTYPE_FINGER = "FingerSlot",
    INVTYPE_TRINKET = "TrinketSlot",
    INVTYPE_WEAPON = "MainHandSlot", INVTYPE_WEAPONMAINHAND = "MainHandSlot",
    INVTYPE_2HWEAPON = "MainHandSlot",
    INVTYPE_WEAPONOFFHAND = "SecondaryHandSlot", INVTYPE_SHIELD = "SecondaryHandSlot",
    INVTYPE_HOLDABLE = "SecondaryHandSlot",
    INVTYPE_RANGED = "RangedSlot", INVTYPE_RANGEDRIGHT = "RangedSlot",
    INVTYPE_THROWN = "RangedSlot",
    -- Librams, idols and totems go in the ranged ("Relic") slot; see RELIC_SUBCLASS.
    INVTYPE_RELIC = "RangedSlot",
}

-- Weapon subclassID (classID 2) -> (weaponType, melee). 2H-ness comes from equipLoc.
local WEAPON_SUBCLASS = {
    [0] = "axe", [1] = "axe", [2] = "bow", [3] = "gun", [4] = "mace", [5] = "mace",
    [6] = "polearm", [7] = "sword", [8] = "sword", [10] = "staff", [13] = "fist weapon",
    [14] = "tool", [15] = "dagger", [16] = "thrown", [18] = "crossbow", [19] = "wand", [20] = "fishing pole",
}
local RANGED_WEAPON_TYPES = { bow = true, gun = true, crossbow = true, thrown = true, wand = true }
local ARMOR_SUBCLASS = { [1] = "Cloth", [2] = "Leather", [3] = "Mail", [4] = "Plate" }
-- Armor subclasses; 9 (Totems) and 11 (Relic) are both the Shaman's "relic" type.
local RELIC_SUBCLASS = { [7] = "libram", [8] = "idol", [9] = "relic", [11] = "relic" }

local function GetInstant(link)
    local fn = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    if not fn then return nil end
    return fn(link)
end

local function GetFullInfo(link)
    local fn = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    return fn(link)
end

-- ===== Tooltip parsing =====

local scanTooltip = CreateFrame("GameTooltip", "EverGear_DebugScanTooltip", nil, "GameTooltipTemplate")
scanTooltip:SetOwner(UIParent, "ANCHOR_NONE")

local PRIMARY_STATS = {
    Agility = "AGILITY", Strength = "STRENGTH", Stamina = "STAMINA",
    Intellect = "INTELLECT", Spirit = "SPIRIT",
}
local SCHOOLS = { "Fire", "Frost", "Shadow", "Holy", "Arcane", "Nature" }
local SCHOOL_UPPER = {}
for _, s in ipairs(SCHOOLS) do SCHOOL_UPPER[s] = s:upper() end

-- Every stat key the tooltip parser can produce. The comparison only judges keys in this
-- set -- a database stat the parser has no way to read (Herbalism, Mining...) is left
-- alone rather than reported as a false mismatch.
local PARSEABLE = {
    AGILITY = true, STRENGTH = true, STAMINA = true, INTELLECT = true, SPIRIT = true,
    ARMOR = true, BLOCK_VALUE = true,
    ATTACK_POWER = true, RANGED_ATTACK_POWER = true,
    ATTACK_POWER_VS_BEASTS = true, ATTACK_POWER_VS_UNDEAD = true,
    ATTACK_POWER_VS_HUMANOIDS = true, ATTACK_POWER_VS_ELEMENTALS = true, ATTACK_POWER_VS_GIANTS = true, ATTACK_POWER_VS_DEMONS = true, ATTACK_POWER_VS_DRAGONKIN = true,
    SPELL_DAMAGE_VS_DEMONS = true, SPELL_DAMAGE_VS_ELEMENTALS = true, SPELL_DAMAGE_VS_UNDEAD = true,
    SPELL_DAMAGE = true, SPELL_HEALING = true, MP5 = true, HP5 = true, DEFENSE = true,
    HIT_CHANCE = true, CRIT_CHANCE = true, DODGE_CHANCE = true, PARRY_CHANCE = true,
    BLOCK_CHANCE = true, SPELL_HIT_CHANCE = true, SPELL_CRIT_CHANCE = true, DODGE_PARRY_REDUCTION = true,
    RANGED_HIT_CHANCE = true, WEAPON_DAMAGE_BONUS = true,
    WEAPON_SPEED = true, WEAPON_DPS = true,
}
for _, s in ipairs(SCHOOLS) do
    PARSEABLE[SCHOOL_UPPER[s] .. "_RESISTANCE"] = true
    PARSEABLE[SCHOOL_UPPER[s] .. "_DAMAGE"] = true
end
-- "Increases damage done by Nature spells" etc. share names with the school list above;
-- NATURE_DAMAGE is intentionally included.

-- Parsing "Equip:" text into stats lives in Core/SetBonuses.lua (set bonuses use it too).
local ParseEquipText = EverGear.ParseEquipText

local function StripColor(text)
    return (text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

-- Reads the item-set block out of the tooltip lines, when the item has one:
--   Krol'dok Battlegear (0/5)
--     Krol'dok Warplate Helmet          (the pieces, indented)
--     ...
--   (2) Set: +100 Armor.               (the bonuses, by number of pieces worn)
-- Returns { name, size, pieces = { names }, bonuses = { { pieces, text }, ... } } (plus
-- completeBonuses = { text, ... } when the set was complete and the counts are hidden), or
-- nil for an item without a set. The pieces are listed by name only, not by id.
local function ParseSet(lines)
    local set
    for i, line in ipairs(lines) do
        if not set then
            local name, size = line:match("^(.+) %(%d+/(%d+)%)$")
            if name and lines[i + 1] and lines[i + 1]:match("^%s%s+%S") then
                set = { name = name, size = tonumber(size), pieces = {}, bonuses = {} }
                local j = i + 1
                while lines[j] and lines[j]:match("^%s%s+%S") do
                    set.pieces[#set.pieces + 1] = lines[j]:match("^%s*(.-)%s*$")
                    j = j + 1
                end
            end
        else
            local count, text = line:match("^%((%d+)%) Set: (.+)$")
            if count then
                set.bonuses[#set.bonuses + 1] = { pieces = tonumber(count), text = text }
            else
                -- With every piece worn (5/5) the game drops the "(n)" counts, so the number
                -- of pieces each bonus needs isn't known: keep the texts apart in the order the
                -- game lists them, instead of leaving the set looking like it has no bonuses.
                local active = line:match("^Set: (.+)$")
                if active then
                    set.completeBonuses = set.completeBonuses or {}
                    set.completeBonuses[#set.completeBonuses + 1] = active
                end
            end
        end
    end
    return set
end

-- Reads one item link's tooltip into canonical-shaped stats. Returns stats, notes where
-- notes lists lines worth a human look (school-damage wands and the like), the classes
-- line, and every "Requires ..." line other than the level (reputation standing, PvP
-- rank, profession skill) as the tooltip shows it, minus the "Requires ", and the
-- tooltip lines plus the item's set (ParseSet) when it has one.
local function ReadTooltipStats(link)
    scanTooltip:ClearLines()
    scanTooltip:SetOwner(UIParent, "ANCHOR_NONE")
    scanTooltip:SetHyperlink(link)

    local stats, notes = {}, {}
    local equipN, onhitN, useN = 0, 0, 0
    local classes
    local requires, seenRequires = {}, {}
    local lines = {}  -- every tooltip line as shown, kept in captures that differ

    local function Fragment(text)
        if not text or text == "" then return end
        text = StripColor(text)
        -- A line can end in a line break ("...Titan-forged enemy.\r\n" on Fist of Stone),
        -- which would end up inside the stat text and break the generated data file.
        text = text:gsub("^%s+", ""):gsub("%s+$", "")
        if text == "" then return end
        -- Large numbers carry a thousands separator ("1,380 Armor" on a shield);
        -- drop it so the number patterns below match. Lines with a colon
        -- (Equip:, Use:, Classes: ...) are kept as the tooltip shows them.
        if not text:find(":") then text = text:gsub("(%d),(%d%d%d)", "%1%2") end

        local sign, n, statName = text:match("^([%+%-])(%d+) (%a+)$")
        if sign and PRIMARY_STATS[statName] then
            stats[PRIMARY_STATS[statName]] = tonumber(n) * (sign == "-" and -1 or 1)
            return
        end
        local resN, resName = text:match("^%+(%d+) (%a+) Resistance$")
        if resN and SCHOOL_UPPER[resName] then
            stats[SCHOOL_UPPER[resName] .. "_RESISTANCE"] = tonumber(resN)
            return
        end
        local allRes = text:match("^%+(%d+) All Resistances$")
        if allRes then
            for _, school in ipairs({ "Fire", "Frost", "Nature", "Shadow", "Arcane" }) do
                stats[SCHOOL_UPPER[school] .. "_RESISTANCE"] = tonumber(allRes)
            end
            return
        end
        -- Green "+N Armor" (or a negative "-N Armor" penalty) adjusts the base armor line.
        local armorSign, bonusArmor = text:match("^([%+%-])(%d+) Armor$")
        if bonusArmor then
            stats.BONUS_ARMOR = (stats.BONUS_ARMOR or 0) + tonumber(bonusArmor) * (armorSign == "-" and -1 or 1)
            return
        end
        local armor = text:match("^(%d+) Armor$")
        if armor then stats.ARMOR = tonumber(armor) return end
        local block = text:match("^(%d+) Block$")
        if block then stats.BLOCK_VALUE = tonumber(block) return end

        local lo, hi = text:match("^(%d+) %- (%d+) Damage$")
        if lo then stats.WEAPON_DAMAGE = lo .. " - " .. hi .. " Damage" return end
        local lo2, hi2, school = text:match("^(%d+) %- (%d+) (%a+) Damage$")
        if lo2 then
            -- The database keeps the school ("30 - 57 Shadow Damage") for wands/scepters.
            stats.WEAPON_DAMAGE = lo2 .. " - " .. hi2 .. " " .. school .. " Damage"
            return
        end
        local single = text:match("^(%d+) Damage$")
        if single then stats.WEAPON_DAMAGE = single .. " Damage" return end
        local speed = text:match("^Speed ([%d%.]+)$")
        if speed then stats.WEAPON_SPEED = tonumber(speed) return end
        local dps = text:match("^%(([%d%.]+) damage per second%)$")
        if dps then stats.WEAPON_DPS = tonumber(dps) return end

        local equip = text:match("^Equip: (.+)$")
        if equip then
            local parsed = ParseEquipText(equip)
            if parsed then
                for _, kv in ipairs(parsed) do stats[kv[1]] = kv[2] end
            else
                equipN = equipN + 1
                stats["EQUIP_" .. equipN] = equip
            end
            return
        end
        local onhit = text:match("^Chance on hit: (.+)$")
        if onhit then
            onhitN = onhitN + 1
            stats["ONHIT_" .. onhitN] = onhit
            return
        end
        local use = text:match("^Use: (.+)$")
        if use then
            useN = useN + 1
            stats["USE_" .. useN] = use
            return
        end
        local required = text:match("^Requires (.+)$")
        if required and not required:match("^Level %d+$") then
            if not seenRequires[required] then
                seenRequires[required] = true
                requires[#requires + 1] = required
            end
            return
        end
        local classList = text:match("^Classes: (.+)$")
        if classList then
            classes = {}
            for c in classList:gmatch("[^,]+") do
                -- The database (and IsClassAllowed) use upper-case class tokens, e.g. "ROGUE".
                classes[#classes + 1] = (c:gsub("^%s+", ""):gsub("%s+$", "")):upper()
            end
        end
    end

    for i = 2, scanTooltip:NumLines() do
        local left = _G["EverGear_DebugScanTooltipTextLeft" .. i]
        local right = _G["EverGear_DebugScanTooltipTextRight" .. i]
        local leftText, rightText = left and left:GetText(), right and right:GetText()
        if leftText and leftText ~= "" then lines[#lines + 1] = StripColor(leftText) end
        if rightText and rightText ~= "" then lines[#lines + 1] = StripColor(rightText) end
        Fragment(leftText)
        Fragment(rightText)
    end

    -- Green "+N Armor" is part of the item's armor; the database stores the total.
    if stats.BONUS_ARMOR then
        stats.ARMOR = (stats.ARMOR or 0) + stats.BONUS_ARMOR
        notes[#notes + 1] = "armor total includes " .. stats.BONUS_ARMOR .. " bonus armor"
        stats.BONUS_ARMOR = nil
    end

    return stats, notes, classes, requires, lines, ParseSet(lines)
end

local STANDINGS = { Neutral = true, Friendly = true, Honored = true, Revered = true, Exalted = true }

-- Reads the reputation and PvP rank an item needs out of its "Requires ..." lines:
-- "The Defilers - Honored" and "Sergeant (Rank 3)" (wowhead's shape; a bare
-- rank name without the number isn't told apart from anything else, so it only
-- shows in _requires).
local function ParseRequirements(requires)
    local reputation, pvpRank
    for _, line in ipairs(requires or {}) do
        local faction, standing = line:match("^(.+) %- (%a+)$")
        if faction and STANDINGS[standing] then
            reputation = { faction = faction, standing = standing }
        end
        local rankName, rank = line:match("^(.+) %(Rank (%d+)%)$")
        if rankName then
            pvpRank = { name = rankName, rank = tonumber(rank) }
        end
    end
    return reputation, pvpRank
end

-- Builds the canonical record for a link, as the game shows it. Returns nil for anything
-- that isn't a trackable piece of equipment, or whose data isn't cached yet.
function EverGear:BuildLiveItemRecord(link, includeWhite)
    if not link then return nil end
    local itemId, _, _, equipLoc, _, classID, subClassID = GetInstant(link)
    local slot = equipLoc and SLOT_FOR_EQUIP_LOC[equipLoc]
    if not itemId or not slot then return nil end

    -- Random-suffix items carry per-roll stats; skip (suffixId is field 7 of the item string).
    local itemString = link:match("item:([%-%d:]*)")
    if itemString then
        local fields = {}
        for field in (itemString .. ":"):gmatch("([^:]*):") do fields[#fields + 1] = field end
        local suffix = tonumber(fields[7] or "0") or 0
        if suffix ~= 0 then return nil, "suffix" end
    end
    -- WoW Forever's links don't always carry that suffixId, so also skip the random-suffix
    -- items the database deliberately leaves out (Data\RandomSuffixItems.lua)...
    if EverGear.RandomSuffixItems and EverGear.RandomSuffixItems[itemId] then return nil, "suffix" end

    local name, _, quality, ilvl, minLevel = GetFullInfo(link)
    if not name then return nil, "uncached" end  -- the next hover will have it
    -- ...and any other one: asked by id alone, the game names the base item ("Brute Sword"),
    -- while the link names the roll ("Brute Sword of the Eagle"). A quest item whose own
    -- name has an "of ..." in it ("... of Ganm") is named the same both ways, so it stays.
    local baseName = GetFullInfo(itemId)
    if not baseName then return nil, "uncached" end
    if name ~= baseName and name:sub(1, #baseName + 4) == baseName .. " of " then return nil, "suffix" end
    -- Gray (0) and white (1) items rarely matter for upgrades, so hovering only flags green
    -- and better. The item browser's Check all also checks white items (includeWhite).
    if quality and quality < (includeWhite and 1 or 2) then return nil, "lowQuality" end

    -- Quest rewards report a required level of 0 (sometimes 1): the item itself has no
    -- minimum, the quest does. The database prefers the quest's level, which the tooltip
    -- can't tell us -- so leave it empty here, never report it as a mismatch, and flag it
    -- in the capture so the quest level gets filled in.
    local itemMinLevel = (minLevel and minLevel > 1) and minLevel or nil
    local record = { id = itemId, name = name, slot = slot, ilvl = ilvl, minLevel = itemMinLevel, quality = quality, confirmed = true }
    local notes = {}
    if not itemMinLevel then
        notes[#notes + 1] = "game minimum level is " .. tostring(minLevel) .. " (likely a quest reward) - minLevel left empty; needs the quest's level"
    end

    if classID == 4 then
        if equipLoc == "INVTYPE_SHIELD" then
            record.weaponType = "shield"
        elseif equipLoc == "INVTYPE_HOLDABLE" then
            record.weaponType = "offhand"
        elseif equipLoc == "INVTYPE_RELIC" then
            record.weaponType = RELIC_SUBCLASS[subClassID]
        else
            record.armorType = ARMOR_SUBCLASS[subClassID]
        end
    elseif classID == 2 then
        local weaponType = WEAPON_SUBCLASS[subClassID]
        record.weaponType = weaponType
        if weaponType and not RANGED_WEAPON_TYPES[weaponType] then
            record.isTwoHand = (equipLoc == "INVTYPE_2HWEAPON")
        end
    end

    local stats, tooltipNotes, classes, requires, lines, set = ReadTooltipStats(link)
    for _, n in ipairs(tooltipNotes) do notes[#notes + 1] = n end
    record.stats = stats
    record.classes = classes
    -- The tooltip as read, so a capture that differs shows what the game gave (keys
    -- starting with "_" aren't part of the schema).
    record._tooltipLines = lines
    -- The item's set, as the tooltip lists it (name, size, piece names, bonuses by piece
    -- count); not part of the item schema yet.
    record._set = set
    -- What else the item needs, for whoever adds the capture (keys starting with "_"
    -- aren't part of the schema): the raw lines, plus the reputation / PvP rank read
    -- from them, which the comparison below checks against the item's source.
    if #requires > 0 then
        record._requires = requires
        record._reputation, record._pvpRank = ParseRequirements(requires)
    end
    return record, nil, notes
end

-- ===== Comparison against the database =====

-- Expands raw EQUIP_n text into numeric stats (same parser as the tooltip side) and
-- collapses SPELL_POWER into the damage+healing pair, so "+8 spell power" in the database
-- and "+8 spell damage / +8 healing" read identically.
local function NormalizeForCompare(stats)
    local out = {}
    for key, value in pairs(stats or {}) do
        if type(value) == "number" then
            out[key] = value
        elseif type(value) == "string" and key:match("^EQUIP_%d+$") then
            for _, kv in ipairs(ParseEquipText(value) or {}) do
                if out[kv[1]] == nil then out[kv[1]] = kv[2] end
            end
        end
    end
    -- A database entry that kept bonus armor separate counts toward the same total.
    if out.BONUS_ARMOR then
        out.ARMOR = (out.ARMOR or 0) + out.BONUS_ARMOR
        out.BONUS_ARMOR = nil
    end
    -- Spell power stacks with any separate spell damage / healing on the item
    -- (Earthen Silk Slippers: +18 spell power and +6 spell damage = 24 damage).
    if out.SPELL_POWER then
        out.SPELL_DAMAGE = (out.SPELL_DAMAGE or 0) + out.SPELL_POWER
        out.SPELL_HEALING = (out.SPELL_HEALING or 0) + out.SPELL_POWER
        out.SPELL_POWER = nil
    end
    return out
end

local function Same(a, b, key)
    if key == "WEAPON_DPS" then return math.abs(a - b) <= 0.15 end
    if key == "WEAPON_SPEED" then return math.abs(a - b) <= 0.01 end
    return a == b
end

-- Returns a list of human-readable difference strings (empty = matches).
function EverGear:CompareLiveToDatabase(live, db)
    local diffs = {}
    for _, field in ipairs({ "slot", "armorType", "weaponType", "isTwoHand", "minLevel" }) do
        local skip = (field == "minLevel" and live.minLevel == nil)  -- see BuildLiveItemRecord
        if not skip and live[field] ~= db[field] and not (live[field] == nil and db[field] == nil) then
            diffs[#diffs + 1] = string.format("%s: addon %s, game %s", field, tostring(db[field]), tostring(live[field]))
        end
    end

    -- The quality (0 Poor .. 5 Legendary): the data's against the game's. An item the data
    -- has no quality for is flagged too, so the capture carries the game's value
    -- (overrides/quality.json in the backend).
    if live.quality ~= nil and live.quality ~= db.quality then
        diffs[#diffs + 1] = string.format("quality: addon %s, game %s", tostring(db.quality), tostring(live.quality))
    end

    -- The reputation or PvP rank the game says it needs, against a reputation / PvP
    -- vendor source. (Other sources aren't checked: a vendor item can need a
    -- reputation too, and the raw lines are in the capture either way.)
    local source = db.source or {}
    local rep = live._reputation
    -- The game's item tooltip often leaves the reputation requirement out (it is shown in
    -- the vendor's window instead), so a read with no reputation line says nothing about
    -- the data and isn't a difference; only a requirement the game does show is compared.
    if source.type == "reputation" and rep then
        local repFaction = self:GetRepRequirement(source, UnitFactionGroup and UnitFactionGroup("player"))
        if repFaction ~= rep.faction or source.standing ~= rep.standing then
            diffs[#diffs + 1] = string.format("reputation: addon %s - %s, game %s",
                tostring(repFaction), tostring(source.standing), rep.faction .. " - " .. rep.standing)
        end
    end
    local rank = live._pvpRank
    if source.type == "pvp" and rank and source.rank ~= rank.rank then
        diffs[#diffs + 1] = string.format("PvP rank: addon %s, game %s (rank %d)",
            tostring(source.rank), rank.name, rank.rank)
    end

    -- A set item whose set the data doesn't have yet is flagged, so hovering the pieces
    -- captures the set (_set in the capture). Stops once EverGear.ItemSets has the set.
    local set = live._set
    if set and not (EverGear.ItemSets and EverGear.ItemSets[set.name]) then
        diffs[#diffs + 1] = string.format("set: %s (%d pieces) is not in the data", set.name, set.size or 0)
    end

    -- An unconfirmed item the game answered for scores with the game's stats
    -- (LiveItems.lua); compare against what the data has (dataStats).
    local g, d = NormalizeForCompare(live.stats), NormalizeForCompare(db.dataStats or db.stats)
    local keys = {}
    for k in pairs(g) do keys[k] = true end
    for k in pairs(d) do keys[k] = true end
    local sorted = {}
    for k in pairs(keys) do
        if PARSEABLE[k] or g[k] ~= nil then sorted[#sorted + 1] = k end
    end
    table.sort(sorted)
    for _, k in ipairs(sorted) do
        local gv, dv = g[k], d[k]
        if gv == nil then
            diffs[#diffs + 1] = string.format("%s: addon %s, game has none", k, tostring(dv))
        elseif dv == nil then
            diffs[#diffs + 1] = string.format("%s: missing in addon, game %s", k, tostring(gv))
        elseif not Same(gv, dv, k) then
            diffs[#diffs + 1] = string.format("%s: addon %s, game %s", k, tostring(dv), tostring(gv))
        end
    end
    return diffs
end

-- An item's effect lines ("Equip: Restores 5 mana per 5 sec ...") are filled in by the
-- game a moment after the tooltip is first asked for, so a read made right away can lack
-- them: the capture then claims the game has no such stat (the Theramore and Darkspear
-- seals, Nov 2026). So a check whose only differences are stats the data has and the
-- read lacks is repeated a few times before it's believed; a difference that is the same
-- every time is real.
local EFFECT_RETRIES = 3
local effectTries = {}

local function OnlyMissingInGame(diffs)
    if #diffs == 0 then return false end
    for _, diff in ipairs(diffs) do
        if not diff:find(", game has none$") then return false end
    end
    return true
end

-- True when this read should be repeated later (counts the attempt).
local function ShouldRereadForEffects(itemId, diffs)
    if not OnlyMissingInGame(diffs) then
        effectTries[itemId] = nil
        return false
    end
    local tries = effectTries[itemId] or 0
    if tries >= EFFECT_RETRIES then return false end
    effectTries[itemId] = tries + 1
    return true
end

-- ===== Capture storage =====

local function Captures()
    EverGearDB.debugCaptures = EverGearDB.debugCaptures or {}
    return EverGearDB.debugCaptures
end

local function StoreCapture(record, status, diffs, notes, addonStats, sourceNote)
    Captures()[record.id] = {
        record = record,
        status = status,
        diffs = diffs,
        notes = notes,
        addonStats = addonStats,
        sourceNote = sourceNote,
        level = UnitLevel("player"),
    }
end

-- Enchants (item browser's Enhancements section) whose numbers differ from
-- the game's own description of the spell, keyed by spell id.
local function EnchantCaptures()
    EverGearDB.debugEnchantCaptures = EverGearDB.debugEnchantCaptures or {}
    return EverGearDB.debugEnchantCaptures
end

local function CaptureCount()
    local n = 0
    for _ in pairs(Captures()) do n = n + 1 end
    for _ in pairs(EnchantCaptures()) do n = n + 1 end
    return n
end

-- JSON object keyed by item id, same shape as evergear-backend/manual/<slug>.json. Keys
-- starting with "_" are context for whoever ingests it, not part of the schema.
function EverGear:BuildCaptureJSON()
    local out = {}
    for id, entry in pairs(Captures()) do
        local record = {}
        for k, v in pairs(entry.record) do record[k] = v end
        record._status = entry.status
        record._sourceNote = (entry.sourceNote and entry.sourceNote ~= "") and entry.sourceNote or nil
        record._diffs = (entry.diffs and #entry.diffs > 0) and entry.diffs or nil
        record._notes = (entry.notes and #entry.notes > 0) and entry.notes or nil
        record._addonStats = entry.addonStats
        record._capturedAtLevel = entry.level
        record._quest = entry.quest
        out[tostring(id)] = record
    end
    -- Enchants that differ: what EverGear has next to the game's own text.
    if next(EnchantCaptures()) then
        local enchants = {}
        for spellId, entry in pairs(EnchantCaptures()) do enchants[tostring(spellId)] = entry end
        out._enchants = enchants
    end
    return EverGear.JSON.encode(out)
end

-- ===== The window =====

local debugPendingCheck
local debugFrame, nameText, statusText, diffText, sourceBox, captureButton, countText
local exportPopup, exportEditBox
local current  -- { record, status, diffs, notes, addonStats }
local currentExportText = ""

local function OpaqueBackground(frame)
    local bg = frame:CreateTexture(nil, "BACKGROUND", nil, -8)
    bg:SetPoint("TOPLEFT", 4, -4)
    bg:SetPoint("BOTTOMRIGHT", -4, 4)
    bg:SetColorTexture(0.04, 0.04, 0.05, 1)
end

local function RefreshCaptureUI()
    if not debugFrame then return end
    local already = current and Captures()[current.record.id]
    captureButton:SetText(already and "Update capture" or "Capture")
    countText:SetText(CaptureCount() .. " captured")
end

local function ShowExport()
    if CaptureCount() == 0 then
        print("|cff33ff99EverGear|r debug: nothing captured yet.")
        return
    end
    currentExportText = EverGear:BuildCaptureJSON()
    exportEditBox:SetText(currentExportText)
    exportPopup:Show()
    exportEditBox:SetFocus()
    exportEditBox:HighlightText()
end

local function BuildWindow()
    debugFrame = CreateFrame("Frame", "EverGearDebugFrame", UIParent, "BackdropTemplate")
    debugFrame:SetSize(360, 250)
    debugFrame:SetFrameStrata("DIALOG")
    debugFrame:SetMovable(true)
    debugFrame:EnableMouse(true)
    debugFrame:RegisterForDrag("LeftButton")
    debugFrame:SetClampedToScreen(true)
    debugFrame:SetBackdrop({
        bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
        edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
        tile = true, tileSize = 32, edgeSize = 32,
        insets = { left = 11, right = 12, top = 12, bottom = 11 },
    })
    OpaqueBackground(debugFrame)
    local pos = EverGearDB.debugPos
    if pos then
        debugFrame:SetPoint(pos.point, UIParent, pos.relPoint, pos.x, pos.y)
    else
        debugFrame:SetPoint("RIGHT", UIParent, "RIGHT", -40, 0)
    end
    debugFrame:SetScript("OnDragStart", debugFrame.StartMoving)
    debugFrame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, relPoint, x, y = self:GetPoint()
        EverGearDB.debugPos = { point = point, relPoint = relPoint, x = x, y = y }
    end)
    debugFrame:Hide()

    local title = debugFrame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", 18, -16)
    title:SetText("EverGear Debug")
    title:SetTextColor(unpack(GOLD))

    local close = CreateFrame("Button", nil, debugFrame, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -2, -2)

    nameText = debugFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    nameText:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -8)
    nameText:SetWidth(324)
    nameText:SetJustifyH("LEFT")

    statusText = debugFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    statusText:SetPoint("TOPLEFT", nameText, "BOTTOMLEFT", 0, -4)

    diffText = debugFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    diffText:SetPoint("TOPLEFT", statusText, "BOTTOMLEFT", 0, -6)
    diffText:SetWidth(324)
    diffText:SetHeight(80)
    diffText:SetJustifyH("LEFT")
    diffText:SetJustifyV("TOP")
    diffText:SetTextColor(unpack(PARCHMENT))

    local sourceLabel = debugFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    sourceLabel:SetPoint("BOTTOMLEFT", 18, 62)
    sourceLabel:SetText("Where it dropped / notes (optional):")
    sourceLabel:SetTextColor(unpack(PARCHMENT))

    sourceBox = CreateFrame("EditBox", nil, debugFrame, "InputBoxTemplate")
    sourceBox:SetSize(316, 20)
    sourceBox:SetPoint("BOTTOMLEFT", 22, 40)
    sourceBox:SetAutoFocus(false)
    sourceBox:SetMaxLetters(200)
    sourceBox:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    sourceBox:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)

    captureButton = CreateFrame("Button", nil, debugFrame, "UIPanelButtonTemplate")
    captureButton:SetSize(100, 22)
    captureButton:SetPoint("BOTTOMLEFT", 18, 14)
    captureButton:SetText("Capture")
    captureButton:SetScript("OnClick", function()
        if not current then return end
        StoreCapture(current.record, current.status, current.diffs, current.notes, current.addonStats, sourceBox:GetText())
        print("|cff33ff99EverGear|r debug: captured " .. current.record.name .. " (" .. CaptureCount() .. " total).")
        RefreshCaptureUI()
    end)

    local exportButton = CreateFrame("Button", nil, debugFrame, "UIPanelButtonTemplate")
    exportButton:SetSize(100, 22)
    exportButton:SetPoint("LEFT", captureButton, "RIGHT", 6, 0)
    exportButton:SetText("Export JSON")
    exportButton:SetScript("OnClick", ShowExport)

    local clearButton = CreateFrame("Button", nil, debugFrame, "UIPanelButtonTemplate")
    clearButton:SetSize(100, 22)
    clearButton:SetPoint("LEFT", exportButton, "RIGHT", 6, 0)
    clearButton:SetText("Clear captured")
    clearButton:SetScript("OnClick", function()
        EverGearDB.debugCaptures = {}
        EverGearDB.debugEnchantCaptures = {}
        print("|cff33ff99EverGear|r debug: captures cleared.")
        RefreshCaptureUI()
    end)

    -- Items that are in the backend DB but held back from the addon (no source yet).
    local pendingCheck = CreateFrame("CheckButton", nil, debugFrame, "UICheckButtonTemplate")
    pendingCheck:SetSize(22, 22)
    pendingCheck:SetPoint("TOPLEFT", 112, -12)
    pendingCheck:SetChecked(EverGearDB.debugShowPending ~= false)
    pendingCheck:SetScript("OnClick", function(self)
        EverGearDB.debugShowPending = self:GetChecked() and true or false
    end)
    pendingCheck.text = pendingCheck:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    pendingCheck.text:SetPoint("LEFT", pendingCheck, "RIGHT", 0, 1)
    pendingCheck.text:SetText("Show pending")
    pendingCheck.text:SetTextColor(unpack(PARCHMENT))
    pendingCheck:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Show items that are in the database but not shipped in the addon yet (no known source)", 1, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    pendingCheck:SetScript("OnLeave", function() GameTooltip:Hide() end)
    debugPendingCheck = pendingCheck

    countText = debugFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    countText:SetPoint("TOPRIGHT", close, "TOPLEFT", -4, -8)
    countText:SetTextColor(unpack(GOLD))

    -- Export popup
    exportPopup = CreateFrame("Frame", "EverGearDebugExportPopup", UIParent, "BackdropTemplate")
    exportPopup:SetSize(460, 340)
    exportPopup:SetPoint("CENTER")
    exportPopup:SetFrameStrata("FULLSCREEN_DIALOG")
    exportPopup:EnableMouse(true)
    exportPopup:SetBackdrop({
        bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
        edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
        tile = true, tileSize = 32, edgeSize = 32,
        insets = { left = 11, right = 12, top = 12, bottom = 11 },
    })
    OpaqueBackground(exportPopup)
    exportPopup:Hide()

    local exportTitle = exportPopup:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    exportTitle:SetPoint("TOP", 0, -14)
    exportTitle:SetText("Captured items (JSON)")
    exportTitle:SetTextColor(unpack(GOLD))

    local exportClose = CreateFrame("Button", nil, exportPopup, "UIPanelCloseButton")
    exportClose:SetPoint("TOPRIGHT", -2, -2)

    local hint = exportPopup:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    hint:SetPoint("TOP", exportTitle, "BOTTOM", 0, -6)
    hint:SetWidth(420)
    hint:SetText("Already selected -- press Ctrl+C, then paste it into a file or into chat. "
        .. "Captures are also saved in EverGear.lua under SavedVariables after /reload.")
    hint:SetTextColor(unpack(PARCHMENT))

    local panel = CreateFrame("Frame", nil, exportPopup, "BackdropTemplate")
    panel:SetSize(420, 220)
    panel:SetPoint("TOP", hint, "BOTTOM", 0, -10)
    panel:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
    panel:SetBackdropColor(0.02, 0.02, 0.03, 1)
    panel:SetBackdropBorderColor(0.4, 0.37, 0.28, 1)

    local scroll = CreateFrame("ScrollFrame", nil, panel, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 6, -6)
    scroll:SetPoint("BOTTOMRIGHT", -26, 6)
    exportEditBox = CreateFrame("EditBox", nil, scroll)
    exportEditBox:SetMultiLine(true)
    exportEditBox:SetFontObject(ChatFontNormal)
    exportEditBox:SetWidth(384)
    exportEditBox:SetAutoFocus(false)
    exportEditBox:EnableMouse(true)
    exportEditBox:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    exportEditBox:SetScript("OnTextChanged", function(self, userInput)
        if userInput and self:GetText() ~= currentExportText then
            self:SetText(currentExportText)
            self:HighlightText()
        end
    end)
    scroll:SetScrollChild(exportEditBox)

    local done = CreateFrame("Button", nil, exportPopup, "UIPanelButtonTemplate")
    done:SetSize(100, 22)
    done:SetPoint("BOTTOM", 0, 14)
    done:SetText("Done")
    done:SetScript("OnClick", function() exportPopup:Hide() end)
end

local function ShowFlaggedItem(record, status, diffs, notes, addonStats)
    if not debugFrame then BuildWindow() end
    current = { record = record, status = status, diffs = diffs, notes = notes, addonStats = addonStats }

    local _, _, quality = GetFullInfo(record.id)
    local r, g, b = 1, 1, 1
    if quality and GetItemQualityColor then r, g, b = GetItemQualityColor(quality) end
    nameText:SetText(record.name .. "  |cff888888(id " .. record.id .. ")|r")
    nameText:SetTextColor(r, g, b)

    if status == "missing" or status == "pending" then
        if status == "pending" then
            statusText:SetText("IN DB, MISSING SOME STATS (no source yet - not in addon)")
            statusText:SetTextColor(unpack(ORANGE))
        else
            statusText:SetText("NOT IN ADDON")
            statusText:SetTextColor(unpack(RED))
        end
        local keys = {}
        for k, v in pairs(record.stats) do
            keys[#keys + 1] = k .. " = " .. tostring(v)
        end
        table.sort(keys)
        local requires = record._requires and ("\nRequires: " .. table.concat(record._requires, "; ")) or ""
        diffText:SetText(string.format("%s %s, level %s%s\n%s",
            record.slot, record.armorType or record.weaponType or "", tostring(record.minLevel),
            requires, table.concat(keys, "\n")))
    else
        statusText:SetText("STATS DIFFER FROM GAME")
        statusText:SetTextColor(unpack(ORANGE))
        diffText:SetText(table.concat(diffs, "\n"))
    end

    local existing = Captures()[record.id]
    sourceBox:SetText(existing and existing.sourceNote or "")
    RefreshCaptureUI()
    debugFrame:Show()
end

-- ===== Hover handling =====

local lastLink
-- Short, because the popup waits for it; and only one re-read when hovering (the
-- item browser's "Check all" keeps its longer retry passes).
local HOVER_REREAD_DELAY = 0.3
local HOVER_MAX_REREADS = 1

-- Reads the hovered link and flags it. attempt is set on the delayed re-reads (see
-- ShouldRereadForEffects): an item the data doesn't have is also read once more
-- before it's shown, because its capture would otherwise keep a half-loaded tooltip.
local function CheckHoveredLink(link, tooltip, attempt)
    local record, skipReason, notes = EverGear:BuildLiveItemRecord(link)
    if not record then
        if skipReason == "uncached" then lastLink = nil end  -- look again on the next hover
        return
    end

    local function Later()
        if (attempt or 0) >= HOVER_MAX_REREADS then return false end
        if not (C_Timer and C_Timer.After) then return false end
        C_Timer.After(HOVER_REREAD_DELAY, function()
            -- Only while the same item is still being shown.
            local _, shown = tooltip:GetItem()
            if shown ~= link then return end
            CheckHoveredLink(link, tooltip, (attempt or 0) + 1)
        end)
        return true
    end

    local dbItem = EverGear:GetItem(record.id)
    local pending = not dbItem and EverGear.PendingItems and EverGear.PendingItems[record.id]
    if not dbItem then
        if not attempt and Later() then return end
        if pending then
            -- In the backend DB, deliberately not shipped yet. Popup is optional.
            if EverGearDB.debugShowPending ~= false then
                ShowFlaggedItem(record, "pending", nil, notes, nil)
            end
        else
            ShowFlaggedItem(record, "missing", nil, notes, nil)
        end
        return
    end
    local diffs = EverGear:CompareLiveToDatabase(record, dbItem)
    if ShouldRereadForEffects(record.id, diffs) and Later() then return end
    -- Remembered so the item browser (ItemBrowser.lua) can show what's been checked.
    EverGearDB.debugChecked = EverGearDB.debugChecked or {}
    EverGearDB.debugChecked[record.id] = #diffs > 0 and "differs" or "ok"
    if #diffs > 0 then
        ShowFlaggedItem(record, "differs", diffs, notes, dbItem.dataStats or dbItem.stats)
    end
    if EverGear.OnItemBrowserCheck then EverGear:OnItemBrowserCheck() end
end

local function OnItemTooltip(tooltip)
    if not (EverGearDB and EverGearDB.debugMode) then return end
    if not tooltip or not tooltip.GetItem or tooltip == scanTooltip then return end
    local _, link = tooltip:GetItem()
    if not link or link == lastLink then return end
    lastLink = link
    -- A quest reward on a quest's own reward button is captured with its quest as the source
    -- (QuestRewards.lua) and needs no popup. Any other item takes the normal path below.
    if EverGear.CaptureHoveredQuestReward and EverGear:CaptureHoveredQuestReward(tooltip, link) then return end
    CheckHoveredLink(link, tooltip)
end

local function HookTooltips()
    for _, tip in ipairs({ GameTooltip, ItemRefTooltip }) do
        if tip and tip.HookScript then
            tip:HookScript("OnTooltipSetItem", OnItemTooltip)
            -- Re-evaluate on the next hover of the same item.
            tip:HookScript("OnTooltipCleared", function() lastLink = nil end)
        end
    end
end
-- pcall: if this client has dropped OnTooltipSetItem for TooltipDataProcessor, fall back
-- to that rather than breaking the addon's load.
if not pcall(HookTooltips) and TooltipDataProcessor and Enum and Enum.TooltipDataType then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip)
        OnItemTooltip(tooltip)
    end)
end

-- ===== Checking without hovering =====
-- Used by the item browser's "Check all" (ItemBrowser.lua).

-- Checks one database item against the game through the hidden scan tooltip.
-- Returns "ok" or "differs"; a difference (or an item not in the addon yet) is captured right away (keeping any
-- note already typed for it). Returns nil plus the reason when it can't be
-- checked: "uncached" (ask the server, try again later), "suffix",
-- "lowQuality" (gray) or "notEquippable". Unlike hovering, white items are checked too.
function EverGear:CheckItemAgainstGame(itemId)
    local dbItem = self:GetItem(itemId)
    local pending = not dbItem and self.PendingItems and self.PendingItems[itemId]
    if not dbItem and not pending then return nil, "unknown" end
    local _, link = GetFullInfo(itemId)
    local record, reason, notes = self:BuildLiveItemRecord(link or ("item:" .. itemId), true)
    if not record then return nil, reason or "notEquippable" end

    if not dbItem then
        -- Not shipped (no source yet): nothing to compare with, so the game's
        -- own data is captured as it is, the same as hovering would show it
        -- (the source still has to be added by hand). Counts as "differs".
        local existing = Captures()[itemId]
        StoreCapture(record, "pending", nil, notes, nil, existing and existing.sourceNote)
        EverGearDB.debugChecked = EverGearDB.debugChecked or {}
        EverGearDB.debugChecked[itemId] = "differs"
        return "differs"
    end

    local diffs = self:CompareLiveToDatabase(record, dbItem)
    -- Possibly an effect line that hadn't loaded: the scan comes back to it later.
    if ShouldRereadForEffects(itemId, diffs) then return nil, "uncached" end
    local status = #diffs > 0 and "differs" or "ok"
    EverGearDB.debugChecked = EverGearDB.debugChecked or {}
    EverGearDB.debugChecked[itemId] = status
    if status == "differs" then
        local existing = Captures()[itemId]
        StoreCapture(record, status, diffs, notes, dbItem.dataStats or dbItem.stats, existing and existing.sourceNote)
    end
    return status
end

-- ===== Quest rewards =====
-- Used by QuestRewards.lua, which reads a quest's reward window when it's turned in.
-- Like CheckItemAgainstGame, but also takes an item EverGear has never heard of (that
-- is the point: a reward Forever added to a quest). quest = { title, id, level,
-- playerLevel, zone, subzone, npc, faction }, saved with the capture as "_quest" so
-- the backend knows which quest to file the item under.
-- Returns "missing" / "pending" / "differs" when something was captured, "ok" when the
-- addon already has the item exactly as the game shows it (plus the quest the addon
-- files it under), or nil plus a reason: "uncached" (try again later), "suffix",
-- "lowQuality" or "notEquippable" (not gear EverGear tracks).
function EverGear:CaptureQuestRewardItem(itemId, link, quest)
    local dbItem = self:GetItem(itemId)
    local pending = not dbItem and self.PendingItems and self.PendingItems[itemId]
    local record, reason, notes = self:BuildLiveItemRecord(link or ("item:" .. itemId), true)
    if not record then return nil, reason or "notEquippable" end

    local existing = Captures()[itemId]
    local sourceNote = existing and existing.sourceNote
    if not sourceNote or sourceNote == "" then
        sourceNote = string.format('quest "%s" in %s', quest.title or "?", quest.zone or "?")
    end

    local status, diffs, addonStats
    if not dbItem then
        status = pending and "pending" or "missing"
    else
        diffs = self:CompareLiveToDatabase(record, dbItem)
        if ShouldRereadForEffects(itemId, diffs) then return nil, "uncached" end
        status = #diffs > 0 and "differs" or "ok"
        addonStats = dbItem.dataStats or dbItem.stats
    end

    if status == "ok" then
        EverGearDB.debugChecked = EverGearDB.debugChecked or {}
        EverGearDB.debugChecked[itemId] = "ok"
        -- An earlier capture of this item stays as it is, but learns the quest.
        if existing and not existing.quest then existing.quest = quest end
        return "ok"
    end
    StoreCapture(record, status, diffs, notes, addonStats, sourceNote)
    Captures()[itemId].quest = quest
    EverGearDB.debugChecked = EverGearDB.debugChecked or {}
    EverGearDB.debugChecked[itemId] = "differs"
    RefreshCaptureUI()
    return status
end

-- ===== Enchant checks =====
-- For the item browser's Enhancements section: compares an enchant's numbers
-- in EverGear's data (stats, armor, weapon damage, health / mana) with the
-- game's own description of the spell that applies it (the formula, or the
-- item's Use spell). Every number EverGear has must appear in the game's
-- text; anything missing means the data is off (e.g. a value Forever
-- changed). Enchants with no numbers (procs, utility) count as matching once
-- the game has a description for them.

local function SpellDescription(spellId)
    local get = (C_Spell and C_Spell.GetSpellDescription) or GetSpellDescription
    local text = get and get(spellId)
    if type(text) == "string" and text ~= "" then return text end
    local request = C_Spell and C_Spell.RequestLoadSpellData
    if request then request(spellId) end
    return nil
end

local function ExpectedNumbers(enchant)
    local list, seen = {}, {}
    local function add(value)
        if type(value) == "number" and value > 0 and not seen[value] then
            seen[value] = true
            list[#list + 1] = value
        end
    end
    for _, value in pairs(enchant.stats or {}) do add(value) end
    add(enchant.armor)
    add(enchant.weaponDamage)
    table.sort(list)
    return list
end

-- Returns "ok" or "differs", or nil, "uncached" when the game hasn't loaded
-- the spell yet (it's asked for; try again later), or nil, "unknown".
function EverGear:CheckEnchantAgainstGame(spellId)
    local enchant = self.GetEnchant and self:GetEnchant(spellId)
    if not enchant then return nil, "unknown" end
    local text = SpellDescription(spellId)
    if not text then return nil, "uncached" end
    local found = {}
    for number in text:gmatch("%d+") do found[tonumber(number)] = true end
    local missing = {}
    for _, value in ipairs(ExpectedNumbers(enchant)) do
        if not found[value] then missing[#missing + 1] = value end
    end
    local status = #missing > 0 and "differs" or "ok"
    EverGearDB.debugCheckedEnchants = EverGearDB.debugCheckedEnchants or {}
    EverGearDB.debugCheckedEnchants[spellId] = status
    if status == "differs" then
        EnchantCaptures()[spellId] = {
            name = enchant.name, spellId = spellId, enchantId = enchant.enchantId,
            itemId = enchant.itemId, effect = enchant.effect, stats = enchant.stats,
            armor = enchant.armor, weaponDamage = enchant.weaponDamage,
            gameText = text, missing = missing,
        }
    else
        EnchantCaptures()[spellId] = nil
    end
    RefreshCaptureUI()
    return status
end

-- Opens the debug window on an item that's already captured.
function EverGear:ShowDebugCapture(itemId)
    local entry = Captures()[itemId]
    if not entry then return end
    ShowFlaggedItem(entry.record, entry.status, entry.diffs, entry.notes, entry.addonStats)
end

-- ===== Slash commands =====

function EverGear:HandleDebugCommand(arg)
    EverGearDB = EverGearDB or {}
    arg = (arg or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
    if arg == "export" then
        if not debugFrame then BuildWindow() end
        ShowExport()
        return
    elseif arg == "pending" then
        EverGearDB.debugShowPending = (EverGearDB.debugShowPending == false)
        if debugPendingCheck then debugPendingCheck:SetChecked(EverGearDB.debugShowPending) end
        print("|cff33ff99EverGear|r debug: pending-source items popups " .. (EverGearDB.debugShowPending and "|cff00ff00ON|r" or "|cffff4040OFF|r"))
        return
    elseif arg == "items" then
        EverGear:ToggleItemBrowser()
        return
    elseif arg == "unconfirmed" then
        if not debugFrame then BuildWindow() end
        local text, counts = EverGear:BuildUnconfirmedReportJSON()
        print(string.format("|cff33ff99EverGear|r debug: unconfirmed items -- %d in the game and match, %d in the "
            .. "game but differ, %d not in the game, %d not answered yet.", counts.ok, counts.differs,
            counts.missing, counts.pending))
        currentExportText = text
        exportEditBox:SetText(text)
        exportPopup:Show()
        exportEditBox:SetFocus()
        exportEditBox:HighlightText()
        return
    elseif arg == "api" then
        EverGear:PrintQuestApi()
        return
    elseif arg == "scanlog" then
        EverGear:ScanQuestLog()
        return
    elseif arg == "quests" then
        if not debugFrame then BuildWindow() end
        local text, count = EverGear:BuildQuestRewardsJSON()
        if count == 0 then
            print("|cff33ff99EverGear|r debug: no quest turn-ins recorded yet.")
            return
        end
        print("|cff33ff99EverGear|r debug: " .. count .. " quest turn-ins recorded (/eg debug quests clear to forget them).")
        currentExportText = text
        exportEditBox:SetText(text)
        exportPopup:Show()
        exportEditBox:SetFocus()
        exportEditBox:HighlightText()
        return
    elseif arg == "quests clear" then
        EverGearDB.questRewards = {}
        print("|cff33ff99EverGear|r debug: recorded quest turn-ins cleared.")
        return
    elseif arg == "clear" then
        EverGearDB.debugCaptures = {}
        EverGearDB.debugEnchantCaptures = {}
        RefreshCaptureUI()
        print("|cff33ff99EverGear|r debug: captures cleared.")
        return
    end

    if arg == "on" then
        EverGearDB.debugMode = true
    elseif arg == "off" then
        EverGearDB.debugMode = false
    else
        EverGearDB.debugMode = not EverGearDB.debugMode
    end
    lastLink = nil
    if EverGearDB.debugMode then
        print("|cff33ff99EverGear|r debug mode |cff00ff00ON|r -- hover an item that's missing or wrong in the addon to flag it.")
        print("  /eg debug export  -- show captured items as JSON     /eg debug clear  -- forget captures")
        print("  /eg debug items  -- browse every item in EverGear's data")
        print("  /eg debug scanlog  -- capture the rewards of every quest in your quest log")
        print("  Turning in a quest captures its reward items automatically.  /eg debug quests  -- every turn-in recorded, as JSON")
        print("  /eg debug unconfirmed  -- what the game says about EverGear's unconfirmed items, as JSON")
    else
        print("|cff33ff99EverGear|r debug mode |cffff4040OFF|r.")
        if debugFrame then debugFrame:Hide() end
    end
    if EverGear.OnItemBrowserCheck then EverGear:OnItemBrowserCheck() end
end
