-- Scoring/comparison logic. A hand-tuned per-role heuristic (primary stat
-- weighted highest, stamina next, secondary stats weighted per role) rather
-- than a full stat-weight simulation -- ported from Leveling Gear Advisor's
-- v1 heuristic (its ROLE_PROFILES/ScoreItem, before real per-class-spec EP
-- data existed for TBC). EverGear can grow into a real EP system the same
-- way once enough WoW Forever class data exists to build one.

EverGear = EverGear or {}

-- ===== Role / primary stat =====

-- A player-chosen spec (see UI.lua's dropdown), and the role it maps to for
-- scoring purposes. Roles, not exact specs, drive ScoreItem below -- e.g.
-- "Arms" and "Fury" both just mean "Physical DPS" here. Druid's Feral tree is
-- split into two selectable entries since it can be built as either a tank or
-- a physical DPS spec despite being one talent tree in-game.
EverGear.CLASS_SPECS = {
    WARRIOR = {
        { name = "Arms", role = "Physical DPS" },
        { name = "Fury", role = "Physical DPS" },
        { name = "Protection", role = "Tank" },
    },
    PALADIN = {
        { name = "Holy", role = "Healer" },
        { name = "Protection", role = "Tank" },
        { name = "Retribution", role = "Physical DPS" },
    },
    HUNTER = {
        { name = "Beast Mastery", role = "Physical DPS" },
        { name = "Marksmanship", role = "Physical DPS" },
        { name = "Survival", role = "Physical DPS" },
    },
    ROGUE = {
        { name = "Assassination", role = "Physical DPS" },
        { name = "Combat", role = "Physical DPS" },
        { name = "Subtlety", role = "Physical DPS" },
    },
    PRIEST = {
        { name = "Discipline", role = "Healer" },
        { name = "Holy", role = "Healer" },
        { name = "Shadow", role = "Caster DPS" },
    },
    SHAMAN = {
        { name = "Elemental", role = "Caster DPS" },
        { name = "Enhancement", role = "Physical DPS" },
        { name = "Restoration", role = "Healer" },
    },
    MAGE = {
        { name = "Arcane", role = "Caster DPS" },
        { name = "Fire", role = "Caster DPS" },
        { name = "Frost", role = "Caster DPS" },
    },
    WARLOCK = {
        { name = "Affliction", role = "Caster DPS" },
        { name = "Demonology", role = "Caster DPS" },
        { name = "Destruction", role = "Caster DPS" },
    },
    DRUID = {
        { name = "Balance", role = "Caster DPS" },
        { name = "Feral (DPS)", role = "Physical DPS" },
        { name = "Feral (Tank)", role = "Tank" },
        { name = "Restoration", role = "Healer" },
    },
}

function EverGear:GetDefaultSpec(classToken)
    local specs = self.CLASS_SPECS[classToken]
    return specs and specs[1] and specs[1].name or nil
end

function EverGear:GetRoleForSpec(classToken, specName)
    local specs = self.CLASS_SPECS[classToken]
    if not specs then return "Physical DPS" end
    for _, spec in ipairs(specs) do
        if spec.name == specName then return spec.role end
    end
    return specs[1].role
end

-- There used to be a CLASS_ROLE_PRIMARY_STAT table + GetPrimaryStat(classToken,
-- role) here, used by ScoreItem to decide which one stat got a profile's
-- generic `primaryStatWeight`. Removed per user feedback -- it made a
-- profile's grid show an opaque "Primary Stat" row with no indication of
-- which actual stat it affected. Every spec below now just names its own
-- stats directly in its `stats` table (e.g. a Warrior's is
-- `{ STRENGTH = 3.0, ... }`), so there's no separate "which stat is
-- primary" lookup left to do -- see SPEC_PROFILES and ScoreItem below.

-- Per-class-spec scoring profile: which secondary stats matter, plus how
-- much Stamina/armor/weapon-DPS/off-stats (STR/AGI/INT/SPI when not the
-- primary stat) matter, for EVERY class+spec individually (EverGear.
-- SPEC_PROFILES below) -- not shared by role. This used to be one table
-- per role (Physical DPS/Caster DPS/Healer/Tank) that every class+spec
-- mapped to that role shared -- e.g. tuning Warrior would have also
-- silently changed Rogue/Hunter/Paladin/Shaman/Druid, since they all map
-- to "Physical DPS" too. Keeping every class+spec's numbers independent
-- means editing one can never leak into another, at the cost of some
-- duplication between specs that happen to want the same numbers (most of
-- them, until tuned otherwise) -- an intentional trade favoring safety over
-- DRY-ness here, since these values get hand-tuned piecemeal over time.
--
-- Within each spec's `secondary` table: caster-exclusive stats (spell
-- power/healing, mana regen, spell hit/crit/haste, spell penetration, the
-- damage-school-specific SPELL_DAMAGE/FIRE_DAMAGE/etc variants) are listed
-- at exactly 0 for every melee/physical spec, and melee-exclusive stats
-- (attack power, physical hit/crit/haste, expertise, armor penetration,
-- the tank-defense cluster) are listed at exactly 0 for every caster/
-- healer spec -- explicitly, rather than simply omitted. The generic
-- "unmapped stat" fallback further down is 0 (any stat no profile lists an
-- opinion on scores as flatly irrelevant, never a default positive), so an
-- explicit 0 here is no longer load-bearing the way it used to be -- but it
-- stays, since it documents the intent and survives if the fallback is ever
-- changed again. This used to be a real bug: the fallback was once 0.3/
-- point, and a Warrior once saw a weak spell-power mace outscore a much
-- better weapon because SPELL_POWER/SPELL_DAMAGE fell through to that
-- default instead of being recognized as caster-only -- see git history on
-- this file if the details matter.
--
-- Hit/Crit/Haste/Dodge/Parry/Block (and the spell equivalents) are named
-- HIT_CHANCE/CRIT_CHANCE/HASTE/DODGE_CHANCE/PARRY_CHANCE/BLOCK_CHANCE/
-- SPELL_HIT_CHANCE/SPELL_CRIT_CHANCE/SPELL_HASTE, not "...RATING" --
-- confirmed with the player that WoW Forever has no TBC-style scaling
-- "rating" stat at all: an item just grants the flat percentage directly
-- (e.g. "Equip: Increases your chance to hit by 0.3%" is stored/scored as
-- HIT_CHANCE = 0.3, not run through a rating-to-percent conversion). Every
-- weight below for these keys is therefore priced per PERCENTAGE POINT, a
-- much bigger number than the old (wrong) per-rating-point guess -- e.g.
-- Warrior's CRIT_CHANCE = 13.2 here used to be CRIT_RATING = 0.6, rescaled
-- by the old guessed rating-per-% conversion (*22) to preserve this spec's
-- existing relative emphasis on the stat now that the unit itself changed,
-- not because any of these per-class numbers are independently verified --
-- same hand-tuned/piecemeal caveat as the rest of this table applies to the
-- rescaled numbers too. Expertise and Resilience are confirmed to not exist
-- as mechanics in this game at all (removed outright, not just zeroed), and
-- Armor Penetration is confirmed to be a flat armor-reduction value (not a
-- percentage), so ARMOR_PENETRATION kept its old per-point weight unchanged
-- -- only its name lost the misleading "_RATING" suffix.
--
-- DODGE_PARRY_REDUCTION is the one Expertise-like stat the game does have: "Reduces chance
-- to be Dodged or Parried by X%" (items, and a few set bonuses) lowers the target's dodge
-- and parry chances against the wearer's melee attacks by X percentage points each. It
-- is a flat percentage like HIT_CHANCE and is weighted per percentage point. Melee specs
-- (and a tank's threat profile) weight it at 1.5x their HIT_CHANCE weight: it cuts both
-- avoidance rolls where a hit only fixes one (parry only counts from the front, so not
-- 2x). That ratio is an estimate, not derived from data -- tune freely. Hunters (ranged)
-- and casters/healers list it at 0, like every other melee-only stat.
--
-- dpsWeight is the MELEE weapon DPS weight (main/off hand); rangedDpsWeight is the
-- ranged-slot one (bow/gun/crossbow/thrown/wand). Hunters weight ranged far above
-- melee; melee classes ignore ranged (0); wand users (Mage/Warlock/Priest) value
-- their wand while leveling -- 2.0 per wand DPS for the damage specs (roughly 2 spell
-- damage per DPS point on their scale), 1.0 for Priest Disc/Holy, whose scale is
-- much larger. All hand-picked, not derived -- tune freely.
EverGear.SPEC_PROFILES = {
    WARRIOR = {
        ["Arms"] = {  -- role: Physical DPS
            -- sixtyupgrades default weights, in sixtyupgrades' own scale (not rescaled).
            -- A stat the source JSON omits is an explicit 0.
            stats = { STRENGTH = 2.2, AGILITY = 1.91, STAMINA = 0, INTELLECT = 0, SPIRIT = 0 }, armorWeight = 0, dpsWeight = 16.65, rangedDpsWeight = 0, avgDamageWeight = 0, slowWeaponWeight = 50, rangedSpeedWeight = 0,
            secondary = {
                SPELL_HEALING = 0, SPELL_HIT_CHANCE = 0, SPELL_CRIT_CHANCE = 0, RANGED_HIT_CHANCE = 0, WEAPON_DAMAGE_BONUS = 0, SPELL_HASTE = 0, MANA_REGEN = 0,
                SPELL_PENETRATION = 0, SPELL_DAMAGE = 0, FIRE_DAMAGE = 0, SHADOW_DAMAGE = 0, ARCANE_DAMAGE = 0,
                FROST_DAMAGE = 0, NATURE_DAMAGE = 0, ARCANE_RESISTANCE = 0, FIRE_RESISTANCE = 0,
                FROST_RESISTANCE = 0, NATURE_RESISTANCE = 0, SHADOW_RESISTANCE = 0, HOLY_RESISTANCE = 0, MOVEMENT_IMPAIRING_REDUCTION = 0,
                SPELL_DAMAGE_REDUCTION = 0, ATTACK_POWER = 1, HIT_CHANCE = 51.6, DODGE_PARRY_REDUCTION = 15.88,
                CRIT_CHANCE = 34.81, HASTE = 10.24, ARMOR_PENETRATION = 0, DODGE_CHANCE = 0, PARRY_CHANCE = 0,
                BLOCK_CHANCE = 0, BLOCK_VALUE = 0, PHYSICAL_DAMAGE = 0, ATTACK_POWER_VS_BEASTS = 0,
                ATTACK_POWER_VS_HUMANOIDS = 0, ATTACK_POWER_VS_UNDEAD = 0, RANGED_ATTACK_POWER = 0, DEFENSE = 0,
                THREAT_REDUCTION = 0, HP5 = 0, MP5 = 0, HEALTH = 0, HOLY_DAMAGE = 0,
            },
        },
        ["Fury"] = {  -- role: Physical DPS
            -- sixtyupgrades default weights, in sixtyupgrades' own scale (not rescaled).
            -- A stat the source JSON omits is an explicit 0.
            stats = { STRENGTH = 2.2, AGILITY = 1.98, STAMINA = 0, INTELLECT = 0, SPIRIT = 0 }, armorWeight = 0, dpsWeight = 10.5, rangedDpsWeight = 0, avgDamageWeight = 0, slowWeaponWeight = 50, rangedSpeedWeight = 0,
            secondary = {
                SPELL_HEALING = 0, SPELL_HIT_CHANCE = 0, SPELL_CRIT_CHANCE = 0, RANGED_HIT_CHANCE = 0, WEAPON_DAMAGE_BONUS = 0, SPELL_HASTE = 0, MANA_REGEN = 0,
                SPELL_PENETRATION = 0, SPELL_DAMAGE = 0, FIRE_DAMAGE = 0, SHADOW_DAMAGE = 0, ARCANE_DAMAGE = 0,
                FROST_DAMAGE = 0, NATURE_DAMAGE = 0, ARCANE_RESISTANCE = 0, FIRE_RESISTANCE = 0,
                FROST_RESISTANCE = 0, NATURE_RESISTANCE = 0, SHADOW_RESISTANCE = 0, HOLY_RESISTANCE = 0, MOVEMENT_IMPAIRING_REDUCTION = 0,
                SPELL_DAMAGE_REDUCTION = 0, ATTACK_POWER = 1, HIT_CHANCE = 17.64, DODGE_PARRY_REDUCTION = 24.22,
                CRIT_CHANCE = 35.24, HASTE = 18.75, ARMOR_PENETRATION = 0, DODGE_CHANCE = 0, PARRY_CHANCE = 0,
                BLOCK_CHANCE = 0, BLOCK_VALUE = 0, PHYSICAL_DAMAGE = 0, ATTACK_POWER_VS_BEASTS = 0,
                ATTACK_POWER_VS_HUMANOIDS = 0, ATTACK_POWER_VS_UNDEAD = 0, RANGED_ATTACK_POWER = 0, DEFENSE = 0,
                THREAT_REDUCTION = 0, HP5 = 0, MP5 = 0, HEALTH = 0, HOLY_DAMAGE = 0,
            },
        },
        ["Protection"] = {  -- role: Tank
            -- sixtyupgrades default weights, in sixtyupgrades' own scale (not rescaled).
            -- A stat the source JSON omits is an explicit 0.
            variants = {
                {
                    id = "mitigation",
                    name = "Mitigation",
                    profile = {
                        stats = { STRENGTH = 0.02, AGILITY = 0.91, STAMINA = 1, INTELLECT = 0, SPIRIT = 0 }, armorWeight = 0.05, dpsWeight = 0, rangedDpsWeight = 0, avgDamageWeight = 0, slowWeaponWeight = 0, rangedSpeedWeight = 0,
                        secondary = {
                            SPELL_HEALING = 0, SPELL_HIT_CHANCE = 0, SPELL_CRIT_CHANCE = 0, RANGED_HIT_CHANCE = 0, WEAPON_DAMAGE_BONUS = 0, SPELL_HASTE = 0, MANA_REGEN = 0,
                            SPELL_PENETRATION = 0, SPELL_DAMAGE = 0, FIRE_DAMAGE = 0, SHADOW_DAMAGE = 0, ARCANE_DAMAGE = 0,
                            FROST_DAMAGE = 0, NATURE_DAMAGE = 0, ARCANE_RESISTANCE = 0, FIRE_RESISTANCE = 0,
                            FROST_RESISTANCE = 0, NATURE_RESISTANCE = 0, SHADOW_RESISTANCE = 0, HOLY_RESISTANCE = 0, MOVEMENT_IMPAIRING_REDUCTION = 0,
                            SPELL_DAMAGE_REDUCTION = 0, ATTACK_POWER = 0, HIT_CHANCE = 0, DODGE_PARRY_REDUCTION = 0,
                            CRIT_CHANCE = 0, HASTE = 0, ARMOR_PENETRATION = 0, DODGE_CHANCE = 16.29, PARRY_CHANCE = 16.29,
                            BLOCK_CHANCE = 0, BLOCK_VALUE = 0.43, PHYSICAL_DAMAGE = 0, ATTACK_POWER_VS_BEASTS = 0,
                            ATTACK_POWER_VS_HUMANOIDS = 0, ATTACK_POWER_VS_UNDEAD = 0, RANGED_ATTACK_POWER = 0, DEFENSE = 2.61,
                            THREAT_REDUCTION = 0, HP5 = 0, MP5 = 0, HEALTH = 0.1, HOLY_DAMAGE = 0,
                        },
                    },
                },
                {
                    id = "threat",
                    name = "Threat",
                    profile = {
                        stats = { STRENGTH = 2, AGILITY = 1.05, STAMINA = 0, INTELLECT = 0, SPIRIT = 0 }, armorWeight = 0, dpsWeight = 7.5, rangedDpsWeight = 0, avgDamageWeight = 0, slowWeaponWeight = 0, rangedSpeedWeight = 0,
                        secondary = {
                            SPELL_HEALING = 0, SPELL_HIT_CHANCE = 0, SPELL_CRIT_CHANCE = 0, RANGED_HIT_CHANCE = 0, WEAPON_DAMAGE_BONUS = 0, SPELL_HASTE = 0, MANA_REGEN = 0,
                            SPELL_PENETRATION = 0, SPELL_DAMAGE = 0, FIRE_DAMAGE = 0, SHADOW_DAMAGE = 0, ARCANE_DAMAGE = 0,
                            FROST_DAMAGE = 0, NATURE_DAMAGE = 0, ARCANE_RESISTANCE = 0, FIRE_RESISTANCE = 0,
                            FROST_RESISTANCE = 0, NATURE_RESISTANCE = 0, SHADOW_RESISTANCE = 0, HOLY_RESISTANCE = 0, MOVEMENT_IMPAIRING_REDUCTION = 0,
                            SPELL_DAMAGE_REDUCTION = 0, ATTACK_POWER = 1, HIT_CHANCE = 27, DODGE_PARRY_REDUCTION = 0,
                            CRIT_CHANCE = 22, HASTE = 0, ARMOR_PENETRATION = 0, DODGE_CHANCE = 0, PARRY_CHANCE = 7.47,
                            BLOCK_CHANCE = 0, BLOCK_VALUE = 0.9, PHYSICAL_DAMAGE = 0, ATTACK_POWER_VS_BEASTS = 0,
                            ATTACK_POWER_VS_HUMANOIDS = 0, ATTACK_POWER_VS_UNDEAD = 0, RANGED_ATTACK_POWER = 0, DEFENSE = 0.22,
                            THREAT_REDUCTION = 0, HP5 = 0, MP5 = 0, HEALTH = 0, HOLY_DAMAGE = 0,
                        },
                    },
                },
            },
        },
    },
    PALADIN = {
        ["Holy"] = {  -- role: Healer
            -- sixtyupgrades default weights, in sixtyupgrades' own scale (not rescaled).
            -- A stat the source JSON omits is an explicit 0.
            stats = { STRENGTH = 0, AGILITY = 0, STAMINA = 0, INTELLECT = 1, SPIRIT = 0.5 }, armorWeight = 0, dpsWeight = 0, rangedDpsWeight = 0, avgDamageWeight = 0, slowWeaponWeight = 0, rangedSpeedWeight = 0,
            secondary = {
                SPELL_HEALING = 1, SPELL_HIT_CHANCE = 0, SPELL_CRIT_CHANCE = 20, SPELL_HASTE = 0, MANA_REGEN = 0.06,
                SPELL_PENETRATION = 0, SPELL_DAMAGE = 1, FIRE_DAMAGE = 0, SHADOW_DAMAGE = 0, ARCANE_DAMAGE = 0,
                FROST_DAMAGE = 0, NATURE_DAMAGE = 0, ARCANE_RESISTANCE = 0, FIRE_RESISTANCE = 0,
                FROST_RESISTANCE = 0, NATURE_RESISTANCE = 0, SHADOW_RESISTANCE = 0, HOLY_RESISTANCE = 0, MOVEMENT_IMPAIRING_REDUCTION = 0,
                SPELL_DAMAGE_REDUCTION = 0, ATTACK_POWER = 0, HIT_CHANCE = 0, DODGE_PARRY_REDUCTION = 0,
                CRIT_CHANCE = 20, HASTE = 0, ARMOR_PENETRATION = 0, DODGE_CHANCE = 0, PARRY_CHANCE = 0,
                BLOCK_CHANCE = 0, BLOCK_VALUE = 0, PHYSICAL_DAMAGE = 0, ATTACK_POWER_VS_BEASTS = 0,
                ATTACK_POWER_VS_HUMANOIDS = 0, ATTACK_POWER_VS_UNDEAD = 0, RANGED_ATTACK_POWER = 0, DEFENSE = 0,
                THREAT_REDUCTION = 0, HP5 = 0, MP5 = 3, HEALTH = 0, HOLY_DAMAGE = 0,
            },
        },
        ["Protection"] = {  -- role: Tank
            stats = { STRENGTH = 3.0, AGILITY = 0.5, STAMINA = 2.5, INTELLECT = 0.25, SPIRIT = 0.05 }, armorWeight = 0.3, dpsWeight = 1.0, rangedDpsWeight = 0,
            secondary = {
                -- Caster-exclusive stats -- 0 for this melee/physical role, except
                -- spell damage (Holy Shield, Consecration and Seal threat)
                SPELL_HEALING = 0, SPELL_HIT_CHANCE = 0, SPELL_CRIT_CHANCE = 0, RANGED_HIT_CHANCE = 0, WEAPON_DAMAGE_BONUS = 0,
                SPELL_HASTE = 0, MANA_REGEN = 0, SPELL_PENETRATION = 0, SPELL_DAMAGE = 1.2,
                FIRE_DAMAGE = 0, SHADOW_DAMAGE = 0, ARCANE_DAMAGE = 0, FROST_DAMAGE = 0,
                NATURE_DAMAGE = 0,
                -- Universal utility stats
                ARCANE_RESISTANCE = 0.1, FIRE_RESISTANCE = 0.1, FROST_RESISTANCE = 0.1, NATURE_RESISTANCE = 0.1,
                SHADOW_RESISTANCE = 0.1, MOVEMENT_IMPAIRING_REDUCTION = 0.2, SPELL_DAMAGE_REDUCTION = 0.3,
                -- Tank-specific stats
                DODGE_CHANCE = 15.84, PARRY_CHANCE = 13.86, BLOCK_CHANCE = 11.88,
                BLOCK_VALUE = 0.5, ATTACK_POWER = 0.2, HIT_CHANCE = 4.74, DODGE_PARRY_REDUCTION = 7.11,
                CRIT_CHANCE = 4.4, HASTE = 1.58, ARMOR_PENETRATION = 0.05,
                DEFENSE = 1.0, PHYSICAL_DAMAGE = 0.1, ATTACK_POWER_VS_BEASTS = 0.05, ATTACK_POWER_VS_HUMANOIDS = 0.05,
                ATTACK_POWER_VS_UNDEAD = 0.05, RANGED_ATTACK_POWER = 0, THREAT_REDUCTION = 0,
                HP5 = 0.4, MP5 = 0,
            },
        },
        ["Retribution"] = {  -- role: Physical DPS
            -- sixtyupgrades default weights, in sixtyupgrades' own scale (not rescaled).
            -- A stat the source JSON omits is an explicit 0.
            stats = { STRENGTH = 2.4, AGILITY = 1.91, STAMINA = 0, INTELLECT = 1.48, SPIRIT = 0 }, armorWeight = 0, dpsWeight = 14.14, rangedDpsWeight = 0, avgDamageWeight = 0, slowWeaponWeight = 50, rangedSpeedWeight = 0,
            secondary = {
                SPELL_HEALING = 0, SPELL_HIT_CHANCE = 0, SPELL_CRIT_CHANCE = 0, RANGED_HIT_CHANCE = 0, WEAPON_DAMAGE_BONUS = 0, SPELL_HASTE = 0, MANA_REGEN = 0,
                SPELL_PENETRATION = 0, SPELL_DAMAGE = 1.95, FIRE_DAMAGE = 0, SHADOW_DAMAGE = 0, ARCANE_DAMAGE = 0,
                FROST_DAMAGE = 0, NATURE_DAMAGE = 0, ARCANE_RESISTANCE = 0, FIRE_RESISTANCE = 0,
                FROST_RESISTANCE = 0, NATURE_RESISTANCE = 0, SHADOW_RESISTANCE = 0, HOLY_RESISTANCE = 0, MOVEMENT_IMPAIRING_REDUCTION = 0,
                SPELL_DAMAGE_REDUCTION = 0, ATTACK_POWER = 1, HIT_CHANCE = 8.9, DODGE_PARRY_REDUCTION = 54.42,
                CRIT_CHANCE = 38.07, HASTE = 36.14, ARMOR_PENETRATION = 0, DODGE_CHANCE = 0, PARRY_CHANCE = 0,
                BLOCK_CHANCE = 0, BLOCK_VALUE = 0, PHYSICAL_DAMAGE = 0, ATTACK_POWER_VS_BEASTS = 0,
                ATTACK_POWER_VS_HUMANOIDS = 0, ATTACK_POWER_VS_UNDEAD = 0, RANGED_ATTACK_POWER = 0, DEFENSE = 0,
                THREAT_REDUCTION = 0, HP5 = 0, MP5 = 0, HEALTH = 0, HOLY_DAMAGE = 1.59,
            },
        },
    },
    HUNTER = {
        ["Beast Mastery"] = {  -- role: Physical DPS
            -- sixtyupgrades default weights, in sixtyupgrades' own scale (not rescaled).
            -- A stat the source JSON omits is an explicit 0.
            stats = { STRENGTH = 0, AGILITY = 2.94, STAMINA = 0, INTELLECT = 1.88, SPIRIT = 0 }, armorWeight = 0, dpsWeight = 0, rangedDpsWeight = 9.68, avgDamageWeight = 0, slowWeaponWeight = 0, rangedSpeedWeight = 100,
            secondary = {
                SPELL_HEALING = 0, SPELL_HIT_CHANCE = 0, SPELL_CRIT_CHANCE = 0, RANGED_HIT_CHANCE = 0, WEAPON_DAMAGE_BONUS = 0, SPELL_HASTE = 0, MANA_REGEN = 0,
                SPELL_PENETRATION = 0, SPELL_DAMAGE = 0, FIRE_DAMAGE = 0, SHADOW_DAMAGE = 0, ARCANE_DAMAGE = 0,
                FROST_DAMAGE = 0, NATURE_DAMAGE = 0, ARCANE_RESISTANCE = 0, FIRE_RESISTANCE = 0,
                FROST_RESISTANCE = 0, NATURE_RESISTANCE = 0, SHADOW_RESISTANCE = 0, HOLY_RESISTANCE = 0, MOVEMENT_IMPAIRING_REDUCTION = 0,
                SPELL_DAMAGE_REDUCTION = 0, ATTACK_POWER = 1, HIT_CHANCE = 37.06, DODGE_PARRY_REDUCTION = 0,
                CRIT_CHANCE = 35.82, HASTE = 22.06, ARMOR_PENETRATION = 0, DODGE_CHANCE = 0, PARRY_CHANCE = 0,
                BLOCK_CHANCE = 0, BLOCK_VALUE = 0, PHYSICAL_DAMAGE = 0, ATTACK_POWER_VS_BEASTS = 0,
                ATTACK_POWER_VS_HUMANOIDS = 0, ATTACK_POWER_VS_UNDEAD = 0, RANGED_ATTACK_POWER = 1, DEFENSE = 0,
                THREAT_REDUCTION = 0, HP5 = 0, MP5 = 1.2, HEALTH = 0, HOLY_DAMAGE = 0,
            },
        },
        ["Marksmanship"] = {  -- role: Physical DPS
            -- sixtyupgrades default weights, in sixtyupgrades' own scale (not rescaled).
            -- A stat the source JSON omits is an explicit 0.
            stats = { STRENGTH = 0, AGILITY = 2.94, STAMINA = 0, INTELLECT = 1.88, SPIRIT = 0 }, armorWeight = 0, dpsWeight = 0, rangedDpsWeight = 9.68, avgDamageWeight = 0, slowWeaponWeight = 0, rangedSpeedWeight = 100,
            secondary = {
                SPELL_HEALING = 0, SPELL_HIT_CHANCE = 0, SPELL_CRIT_CHANCE = 0, RANGED_HIT_CHANCE = 0, WEAPON_DAMAGE_BONUS = 0, SPELL_HASTE = 0, MANA_REGEN = 0,
                SPELL_PENETRATION = 0, SPELL_DAMAGE = 0, FIRE_DAMAGE = 0, SHADOW_DAMAGE = 0, ARCANE_DAMAGE = 0,
                FROST_DAMAGE = 0, NATURE_DAMAGE = 0, ARCANE_RESISTANCE = 0, FIRE_RESISTANCE = 0,
                FROST_RESISTANCE = 0, NATURE_RESISTANCE = 0, SHADOW_RESISTANCE = 0, HOLY_RESISTANCE = 0, MOVEMENT_IMPAIRING_REDUCTION = 0,
                SPELL_DAMAGE_REDUCTION = 0, ATTACK_POWER = 1, HIT_CHANCE = 37.06, DODGE_PARRY_REDUCTION = 0,
                CRIT_CHANCE = 35.82, HASTE = 22.06, ARMOR_PENETRATION = 0, DODGE_CHANCE = 0, PARRY_CHANCE = 0,
                BLOCK_CHANCE = 0, BLOCK_VALUE = 0, PHYSICAL_DAMAGE = 0, ATTACK_POWER_VS_BEASTS = 0,
                ATTACK_POWER_VS_HUMANOIDS = 0, ATTACK_POWER_VS_UNDEAD = 0, RANGED_ATTACK_POWER = 1, DEFENSE = 0,
                THREAT_REDUCTION = 0, HP5 = 0, MP5 = 1.2, HEALTH = 0, HOLY_DAMAGE = 0,
            },
        },
        ["Survival"] = {  -- role: Physical DPS
            stats = { STRENGTH = 0, AGILITY = 2.79, STAMINA = 0, INTELLECT = 0, SPIRIT = 0 }, armorWeight = 0, dpsWeight = 3.5, rangedDpsWeight = 14,
            secondary = {
                -- sixtyupgrades-derived weights: every key the source JSON
                -- omitted is an explicit 0 here (confirmed convention), not a
                -- mechanically-rescaled placeholder -- this is a pure-DPS EP
                -- metric, not a survivability-aware one.
                SPELL_HEALING = 0, SPELL_HIT_CHANCE = 0, SPELL_CRIT_CHANCE = 0, RANGED_HIT_CHANCE = 0, WEAPON_DAMAGE_BONUS = 0,
                SPELL_HASTE = 0, MANA_REGEN = 0, SPELL_PENETRATION = 0, SPELL_DAMAGE = 0,
                FIRE_DAMAGE = 0, SHADOW_DAMAGE = 0, ARCANE_DAMAGE = 0, FROST_DAMAGE = 0,
                NATURE_DAMAGE = 0,
                ARCANE_RESISTANCE = 0, FIRE_RESISTANCE = 0, FROST_RESISTANCE = 0, NATURE_RESISTANCE = 0,
                SHADOW_RESISTANCE = 0, HOLY_RESISTANCE = 0, MOVEMENT_IMPAIRING_REDUCTION = 0, SPELL_DAMAGE_REDUCTION = 0,
                -- HASTE here stands in for sixtyupgrades' "rangedSpeed" --
                -- confirmed to mean the Haste stat, not the weapon's own
                -- base speed (already fully captured by dpsWeight/WEAPON_DPS).
                ATTACK_POWER = 1, HIT_CHANCE = 21.98, DODGE_PARRY_REDUCTION = 0, CRIT_CHANCE = 28.57, HASTE = 100,
                ARMOR_PENETRATION = 0, DODGE_CHANCE = 0,
                PARRY_CHANCE = 0, BLOCK_CHANCE = 0, BLOCK_VALUE = 0,
                PHYSICAL_DAMAGE = 0, ATTACK_POWER_VS_BEASTS = 0, ATTACK_POWER_VS_HUMANOIDS = 0, ATTACK_POWER_VS_UNDEAD = 0,
                RANGED_ATTACK_POWER = 1, DEFENSE = 0, THREAT_REDUCTION = 0,
                HP5 = 0, MP5 = 0,
            },
        },
    },
    ROGUE = {
        ["Assassination"] = {  -- role: Physical DPS
            -- sixtyupgrades default weights, in sixtyupgrades' own scale (not rescaled).
            -- A stat the source JSON omits is an explicit 0.
            stats = { STRENGTH = 1.1, AGILITY = 1.96, STAMINA = 0, INTELLECT = 0, SPIRIT = 0 }, armorWeight = 0, dpsWeight = 7.34, rangedDpsWeight = 0, avgDamageWeight = 9.61, slowWeaponWeight = 50, rangedSpeedWeight = 0,
            secondary = {
                SPELL_HEALING = 0, SPELL_HIT_CHANCE = 0, SPELL_CRIT_CHANCE = 0, RANGED_HIT_CHANCE = 0, WEAPON_DAMAGE_BONUS = 0, SPELL_HASTE = 0, MANA_REGEN = 0,
                SPELL_PENETRATION = 0, SPELL_DAMAGE = 0, FIRE_DAMAGE = 0, SHADOW_DAMAGE = 0, ARCANE_DAMAGE = 0,
                FROST_DAMAGE = 0, NATURE_DAMAGE = 0, ARCANE_RESISTANCE = 0, FIRE_RESISTANCE = 0,
                FROST_RESISTANCE = 0, NATURE_RESISTANCE = 0, SHADOW_RESISTANCE = 0, HOLY_RESISTANCE = 0, MOVEMENT_IMPAIRING_REDUCTION = 0,
                SPELL_DAMAGE_REDUCTION = 0, ATTACK_POWER = 1, HIT_CHANCE = 20.25, DODGE_PARRY_REDUCTION = 25.62,
                CRIT_CHANCE = 26.53, HASTE = 14.78, ARMOR_PENETRATION = 0, DODGE_CHANCE = 0, PARRY_CHANCE = 0,
                BLOCK_CHANCE = 0, BLOCK_VALUE = 0, PHYSICAL_DAMAGE = 0, ATTACK_POWER_VS_BEASTS = 0,
                ATTACK_POWER_VS_HUMANOIDS = 0, ATTACK_POWER_VS_UNDEAD = 0, RANGED_ATTACK_POWER = 0, DEFENSE = 0,
                THREAT_REDUCTION = 0, HP5 = 0, MP5 = 0, HEALTH = 0, HOLY_DAMAGE = 0,
            },
        },
        ["Combat"] = {  -- role: Physical DPS
            -- sixtyupgrades default weights, in sixtyupgrades' own scale (not rescaled).
            -- A stat the source JSON omits is an explicit 0.
            stats = { STRENGTH = 1.1, AGILITY = 1.89, STAMINA = 0, INTELLECT = 0, SPIRIT = 0 }, armorWeight = 0, dpsWeight = 10.1, rangedDpsWeight = 0, avgDamageWeight = 7.71, slowWeaponWeight = 50, rangedSpeedWeight = 0,
            secondary = {
                SPELL_HEALING = 0, SPELL_HIT_CHANCE = 0, SPELL_CRIT_CHANCE = 0, RANGED_HIT_CHANCE = 0, WEAPON_DAMAGE_BONUS = 0, SPELL_HASTE = 0, MANA_REGEN = 0,
                SPELL_PENETRATION = 0, SPELL_DAMAGE = 0, FIRE_DAMAGE = 0, SHADOW_DAMAGE = 0, ARCANE_DAMAGE = 0,
                FROST_DAMAGE = 0, NATURE_DAMAGE = 0, ARCANE_RESISTANCE = 0, FIRE_RESISTANCE = 0,
                FROST_RESISTANCE = 0, NATURE_RESISTANCE = 0, SHADOW_RESISTANCE = 0, HOLY_RESISTANCE = 0, MOVEMENT_IMPAIRING_REDUCTION = 0,
                SPELL_DAMAGE_REDUCTION = 0, ATTACK_POWER = 1, HIT_CHANCE = 18.86, DODGE_PARRY_REDUCTION = 22.3,
                CRIT_CHANCE = 21.96, HASTE = 12.38, ARMOR_PENETRATION = 0, DODGE_CHANCE = 0, PARRY_CHANCE = 0,
                BLOCK_CHANCE = 0, BLOCK_VALUE = 0, PHYSICAL_DAMAGE = 0, ATTACK_POWER_VS_BEASTS = 0,
                ATTACK_POWER_VS_HUMANOIDS = 0, ATTACK_POWER_VS_UNDEAD = 0, RANGED_ATTACK_POWER = 0, DEFENSE = 0,
                THREAT_REDUCTION = 0, HP5 = 0, MP5 = 0, HEALTH = 0, HOLY_DAMAGE = 0,
            },
        },
        ["Subtlety"] = {  -- role: Physical DPS
            -- sixtyupgrades default weights, in sixtyupgrades' own scale (not rescaled).
            -- A stat the source JSON omits is an explicit 0.
            stats = { STRENGTH = 1.1, AGILITY = 1.87, STAMINA = 0, INTELLECT = 0, SPIRIT = 0 }, armorWeight = 0, dpsWeight = 8.19, rangedDpsWeight = 0, avgDamageWeight = 8.07, slowWeaponWeight = 50, rangedSpeedWeight = 0,
            secondary = {
                SPELL_HEALING = 0, SPELL_HIT_CHANCE = 0, SPELL_CRIT_CHANCE = 0, RANGED_HIT_CHANCE = 0, WEAPON_DAMAGE_BONUS = 0, SPELL_HASTE = 0, MANA_REGEN = 0,
                SPELL_PENETRATION = 0, SPELL_DAMAGE = 0, FIRE_DAMAGE = 0, SHADOW_DAMAGE = 0, ARCANE_DAMAGE = 0,
                FROST_DAMAGE = 0, NATURE_DAMAGE = 0, ARCANE_RESISTANCE = 0, FIRE_RESISTANCE = 0,
                FROST_RESISTANCE = 0, NATURE_RESISTANCE = 0, SHADOW_RESISTANCE = 0, HOLY_RESISTANCE = 0, MOVEMENT_IMPAIRING_REDUCTION = 0,
                SPELL_DAMAGE_REDUCTION = 0, ATTACK_POWER = 1, HIT_CHANCE = 16.11, DODGE_PARRY_REDUCTION = 23.05,
                CRIT_CHANCE = 21.82, HASTE = 13.58, ARMOR_PENETRATION = 0, DODGE_CHANCE = 0, PARRY_CHANCE = 0,
                BLOCK_CHANCE = 0, BLOCK_VALUE = 0, PHYSICAL_DAMAGE = 0, ATTACK_POWER_VS_BEASTS = 0,
                ATTACK_POWER_VS_HUMANOIDS = 0, ATTACK_POWER_VS_UNDEAD = 0, RANGED_ATTACK_POWER = 0, DEFENSE = 0,
                THREAT_REDUCTION = 0, HP5 = 0, MP5 = 0, HEALTH = 0, HOLY_DAMAGE = 0,
            },
        },
    },
    PRIEST = {
        ["Discipline"] = {  -- role: Healer
            -- sixtyupgrades default weights, in sixtyupgrades' own scale (not rescaled).
            -- A stat the source JSON omits is an explicit 0.
            stats = { STRENGTH = 0, AGILITY = 0, STAMINA = 0, INTELLECT = 0.83, SPIRIT = 1.39 }, armorWeight = 0, dpsWeight = 0, rangedDpsWeight = 0, avgDamageWeight = 0, slowWeaponWeight = 0, rangedSpeedWeight = 0,
            secondary = {
                SPELL_HEALING = 1, SPELL_HIT_CHANCE = 0, SPELL_CRIT_CHANCE = 9.94, SPELL_HASTE = 1.38,
                MANA_REGEN = 0, SPELL_PENETRATION = 0, SPELL_DAMAGE = 1, FIRE_DAMAGE = 0, SHADOW_DAMAGE = 0,
                ARCANE_DAMAGE = 0, FROST_DAMAGE = 0, NATURE_DAMAGE = 0, ARCANE_RESISTANCE = 0, FIRE_RESISTANCE = 0,
                FROST_RESISTANCE = 0, NATURE_RESISTANCE = 0, SHADOW_RESISTANCE = 0, HOLY_RESISTANCE = 0, MOVEMENT_IMPAIRING_REDUCTION = 0,
                SPELL_DAMAGE_REDUCTION = 0, ATTACK_POWER = 0, HIT_CHANCE = 0, DODGE_PARRY_REDUCTION = 0,
                CRIT_CHANCE = 9.94, HASTE = 1.38, ARMOR_PENETRATION = 0, DODGE_CHANCE = 0, PARRY_CHANCE = 0,
                BLOCK_CHANCE = 0, BLOCK_VALUE = 0, PHYSICAL_DAMAGE = 0, ATTACK_POWER_VS_BEASTS = 0,
                ATTACK_POWER_VS_HUMANOIDS = 0, ATTACK_POWER_VS_UNDEAD = 0, RANGED_ATTACK_POWER = 0, DEFENSE = 0,
                THREAT_REDUCTION = 0, HP5 = 0, MP5 = 2.09, HEALTH = 0, HOLY_DAMAGE = 0,
            },
        },
        ["Holy"] = {  -- role: Healer
            -- sixtyupgrades default weights, in sixtyupgrades' own scale (not rescaled).
            -- A stat the source JSON omits is an explicit 0.
            stats = { STRENGTH = 0, AGILITY = 0, STAMINA = 0, INTELLECT = 0.83, SPIRIT = 1.39 }, armorWeight = 0, dpsWeight = 0, rangedDpsWeight = 0, avgDamageWeight = 0, slowWeaponWeight = 0, rangedSpeedWeight = 0,
            secondary = {
                SPELL_HEALING = 1, SPELL_HIT_CHANCE = 0, SPELL_CRIT_CHANCE = 9.94, SPELL_HASTE = 1.38,
                MANA_REGEN = 0, SPELL_PENETRATION = 0, SPELL_DAMAGE = 1, FIRE_DAMAGE = 0, SHADOW_DAMAGE = 0,
                ARCANE_DAMAGE = 0, FROST_DAMAGE = 0, NATURE_DAMAGE = 0, ARCANE_RESISTANCE = 0, FIRE_RESISTANCE = 0,
                FROST_RESISTANCE = 0, NATURE_RESISTANCE = 0, SHADOW_RESISTANCE = 0, HOLY_RESISTANCE = 0, MOVEMENT_IMPAIRING_REDUCTION = 0,
                SPELL_DAMAGE_REDUCTION = 0, ATTACK_POWER = 0, HIT_CHANCE = 0, DODGE_PARRY_REDUCTION = 0,
                CRIT_CHANCE = 9.94, HASTE = 1.38, ARMOR_PENETRATION = 0, DODGE_CHANCE = 0, PARRY_CHANCE = 0,
                BLOCK_CHANCE = 0, BLOCK_VALUE = 0, PHYSICAL_DAMAGE = 0, ATTACK_POWER_VS_BEASTS = 0,
                ATTACK_POWER_VS_HUMANOIDS = 0, ATTACK_POWER_VS_UNDEAD = 0, RANGED_ATTACK_POWER = 0, DEFENSE = 0,
                THREAT_REDUCTION = 0, HP5 = 0, MP5 = 2.09, HEALTH = 0, HOLY_DAMAGE = 0,
            },
        },
        ["Shadow"] = {  -- role: Caster DPS
            -- sixtyupgrades default weights, in sixtyupgrades' own scale (not rescaled).
            -- A stat the source JSON omits is an explicit 0.
            stats = { STRENGTH = 0, AGILITY = 0, STAMINA = 0, INTELLECT = 0.27, SPIRIT = 0 }, armorWeight = 0, dpsWeight = 0, rangedDpsWeight = 0, avgDamageWeight = 0, slowWeaponWeight = 0, rangedSpeedWeight = 0,
            secondary = {
                SPELL_HEALING = 0, SPELL_HIT_CHANCE = 12.28, SPELL_CRIT_CHANCE = 13.91, SPELL_HASTE = 0.94,
                MANA_REGEN = 0, SPELL_PENETRATION = 2.5, SPELL_DAMAGE = 1, FIRE_DAMAGE = 0, SHADOW_DAMAGE = 1,
                ARCANE_DAMAGE = 0, FROST_DAMAGE = 0, NATURE_DAMAGE = 0, ARCANE_RESISTANCE = 0, FIRE_RESISTANCE = 0,
                FROST_RESISTANCE = 0, NATURE_RESISTANCE = 0, SHADOW_RESISTANCE = 0, HOLY_RESISTANCE = 0, MOVEMENT_IMPAIRING_REDUCTION = 0,
                SPELL_DAMAGE_REDUCTION = 0, ATTACK_POWER = 0, HIT_CHANCE = 12.28, DODGE_PARRY_REDUCTION = 0,
                CRIT_CHANCE = 13.91, HASTE = 0.94, ARMOR_PENETRATION = 0, DODGE_CHANCE = 0, PARRY_CHANCE = 0,
                BLOCK_CHANCE = 0, BLOCK_VALUE = 0, PHYSICAL_DAMAGE = 0, ATTACK_POWER_VS_BEASTS = 0,
                ATTACK_POWER_VS_HUMANOIDS = 0, ATTACK_POWER_VS_UNDEAD = 0, RANGED_ATTACK_POWER = 0, DEFENSE = 0,
                THREAT_REDUCTION = 0, HP5 = 0, MP5 = 0.02, HEALTH = 0, HOLY_DAMAGE = 0,
            },
        },
    },
    SHAMAN = {
        ["Elemental"] = {  -- role: Caster DPS
            -- sixtyupgrades default weights, in sixtyupgrades' own scale (not rescaled).
            -- A stat the source JSON omits is an explicit 0.
            stats = { STRENGTH = 0, AGILITY = 0, STAMINA = 0, INTELLECT = 0.29, SPIRIT = 0.05 }, armorWeight = 0, dpsWeight = 0, rangedDpsWeight = 0, avgDamageWeight = 0, slowWeaponWeight = 0, rangedSpeedWeight = 0,
            secondary = {
                SPELL_HEALING = 0, SPELL_HIT_CHANCE = 14.99, SPELL_CRIT_CHANCE = 10.72, SPELL_HASTE = 10.65,
                MANA_REGEN = 0, SPELL_PENETRATION = 2.28, SPELL_DAMAGE = 1, FIRE_DAMAGE = 0.12, SHADOW_DAMAGE = 0,
                ARCANE_DAMAGE = 0, FROST_DAMAGE = 0, NATURE_DAMAGE = 0.88, ARCANE_RESISTANCE = 0,
                FIRE_RESISTANCE = 0, FROST_RESISTANCE = 0, NATURE_RESISTANCE = 0, SHADOW_RESISTANCE = 0, HOLY_RESISTANCE = 0,
                MOVEMENT_IMPAIRING_REDUCTION = 0, SPELL_DAMAGE_REDUCTION = 0, ATTACK_POWER = 0, HIT_CHANCE = 14.99,
                DODGE_PARRY_REDUCTION = 0, CRIT_CHANCE = 10.72, HASTE = 10.65, ARMOR_PENETRATION = 0,
                DODGE_CHANCE = 0, PARRY_CHANCE = 0, BLOCK_CHANCE = 0, BLOCK_VALUE = 0, PHYSICAL_DAMAGE = 0,
                ATTACK_POWER_VS_BEASTS = 0, ATTACK_POWER_VS_HUMANOIDS = 0, ATTACK_POWER_VS_UNDEAD = 0,
                RANGED_ATTACK_POWER = 0, DEFENSE = 0, THREAT_REDUCTION = 0, HP5 = 0, MP5 = 0.14, HEALTH = 0,
                HOLY_DAMAGE = 0,
            },
        },
        ["Enhancement"] = {  -- role: Physical DPS
            -- sixtyupgrades default weights, in sixtyupgrades' own scale (not rescaled).
            -- A stat the source JSON omits is an explicit 0.
            stats = { STRENGTH = 2.2, AGILITY = 1.66, STAMINA = 0, INTELLECT = 2.24, SPIRIT = 0 }, armorWeight = 0, dpsWeight = 14.42, rangedDpsWeight = 0, avgDamageWeight = 0, slowWeaponWeight = 50, rangedSpeedWeight = 0,
            secondary = {
                SPELL_HEALING = 0, SPELL_HIT_CHANCE = 0, SPELL_CRIT_CHANCE = 0, RANGED_HIT_CHANCE = 0, WEAPON_DAMAGE_BONUS = 0, SPELL_HASTE = 0, MANA_REGEN = 0,
                SPELL_PENETRATION = 0, SPELL_DAMAGE = 0, FIRE_DAMAGE = 0, SHADOW_DAMAGE = 0, ARCANE_DAMAGE = 0,
                FROST_DAMAGE = 0, NATURE_DAMAGE = 0, ARCANE_RESISTANCE = 0, FIRE_RESISTANCE = 0,
                FROST_RESISTANCE = 0, NATURE_RESISTANCE = 0, SHADOW_RESISTANCE = 0, HOLY_RESISTANCE = 0, MOVEMENT_IMPAIRING_REDUCTION = 0,
                SPELL_DAMAGE_REDUCTION = 0, ATTACK_POWER = 1, HIT_CHANCE = 23.82, DODGE_PARRY_REDUCTION = 51.28,
                CRIT_CHANCE = 40.25, HASTE = 24.58, ARMOR_PENETRATION = 0, DODGE_CHANCE = 0, PARRY_CHANCE = 0,
                BLOCK_CHANCE = 0, BLOCK_VALUE = 0, PHYSICAL_DAMAGE = 0, ATTACK_POWER_VS_BEASTS = 0,
                ATTACK_POWER_VS_HUMANOIDS = 0, ATTACK_POWER_VS_UNDEAD = 0, RANGED_ATTACK_POWER = 0, DEFENSE = 0,
                THREAT_REDUCTION = 0, HP5 = 0, MP5 = 0, HEALTH = 0, HOLY_DAMAGE = 0,
            },
        },
        ["Restoration"] = {  -- role: Healer
            -- sixtyupgrades default weights, in sixtyupgrades' own scale (not rescaled).
            -- A stat the source JSON omits is an explicit 0.
            stats = { STRENGTH = 0, AGILITY = 0, STAMINA = 0, INTELLECT = 0.5, SPIRIT = 0.5 }, armorWeight = 0, dpsWeight = 0, rangedDpsWeight = 0, avgDamageWeight = 0, slowWeaponWeight = 0, rangedSpeedWeight = 0,
            secondary = {
                SPELL_HEALING = 1, SPELL_HIT_CHANCE = 0, SPELL_CRIT_CHANCE = 10, SPELL_HASTE = 12, MANA_REGEN = 0.07,
                SPELL_PENETRATION = 0, SPELL_DAMAGE = 1, FIRE_DAMAGE = 0, SHADOW_DAMAGE = 0, ARCANE_DAMAGE = 0,
                FROST_DAMAGE = 0, NATURE_DAMAGE = 0, ARCANE_RESISTANCE = 0, FIRE_RESISTANCE = 0,
                FROST_RESISTANCE = 0, NATURE_RESISTANCE = 0, SHADOW_RESISTANCE = 0, HOLY_RESISTANCE = 0, MOVEMENT_IMPAIRING_REDUCTION = 0,
                SPELL_DAMAGE_REDUCTION = 0, ATTACK_POWER = 0, HIT_CHANCE = 0, DODGE_PARRY_REDUCTION = 0,
                CRIT_CHANCE = 10, HASTE = 12, ARMOR_PENETRATION = 0, DODGE_CHANCE = 0, PARRY_CHANCE = 0,
                BLOCK_CHANCE = 0, BLOCK_VALUE = 0, PHYSICAL_DAMAGE = 0, ATTACK_POWER_VS_BEASTS = 0,
                ATTACK_POWER_VS_HUMANOIDS = 0, ATTACK_POWER_VS_UNDEAD = 0, RANGED_ATTACK_POWER = 0, DEFENSE = 0,
                THREAT_REDUCTION = 0, HP5 = 0, MP5 = 2, HEALTH = 0, HOLY_DAMAGE = 0,
            },
        },
    },
    MAGE = {
        ["Arcane"] = {  -- role: Caster DPS
            -- sixtyupgrades default weights, in sixtyupgrades' own scale (not rescaled).
            -- A stat the source JSON omits is an explicit 0.
            stats = { STRENGTH = 0, AGILITY = 0, STAMINA = 0, INTELLECT = 0.86, SPIRIT = 0.15 }, armorWeight = 0, dpsWeight = 0, rangedDpsWeight = 0, avgDamageWeight = 0, slowWeaponWeight = 0, rangedSpeedWeight = 0,
            secondary = {
                SPELL_HEALING = 0, SPELL_HIT_CHANCE = 14.21, SPELL_CRIT_CHANCE = 9, SPELL_HASTE = 22.6,
                MANA_REGEN = 0.02, SPELL_PENETRATION = 2.58, SPELL_DAMAGE = 1, FIRE_DAMAGE = 0.11, SHADOW_DAMAGE = 0,
                ARCANE_DAMAGE = 0.89, FROST_DAMAGE = 0, NATURE_DAMAGE = 0, ARCANE_RESISTANCE = 0,
                FIRE_RESISTANCE = 0, FROST_RESISTANCE = 0, NATURE_RESISTANCE = 0, SHADOW_RESISTANCE = 0, HOLY_RESISTANCE = 0,
                MOVEMENT_IMPAIRING_REDUCTION = 0, SPELL_DAMAGE_REDUCTION = 0, ATTACK_POWER = 0, HIT_CHANCE = 14.21,
                DODGE_PARRY_REDUCTION = 0, CRIT_CHANCE = 9, HASTE = 22.6, ARMOR_PENETRATION = 0, DODGE_CHANCE = 0,
                PARRY_CHANCE = 0, BLOCK_CHANCE = 0, BLOCK_VALUE = 0, PHYSICAL_DAMAGE = 0, ATTACK_POWER_VS_BEASTS = 0,
                ATTACK_POWER_VS_HUMANOIDS = 0, ATTACK_POWER_VS_UNDEAD = 0, RANGED_ATTACK_POWER = 0, DEFENSE = 0,
                THREAT_REDUCTION = 0, HP5 = 0, MP5 = 0.17, HEALTH = 0, HOLY_DAMAGE = 0,
            },
        },
        ["Fire"] = {  -- role: Caster DPS
            -- sixtyupgrades default weights, in sixtyupgrades' own scale (not rescaled).
            -- A stat the source JSON omits is an explicit 0.
            stats = { STRENGTH = 0, AGILITY = 0, STAMINA = 0, INTELLECT = 0.35, SPIRIT = 0.07 }, armorWeight = 0, dpsWeight = 0, rangedDpsWeight = 0, avgDamageWeight = 0, slowWeaponWeight = 0, rangedSpeedWeight = 0,
            secondary = {
                SPELL_HEALING = 0, SPELL_HIT_CHANCE = 15.1, SPELL_CRIT_CHANCE = 12.06, SPELL_HASTE = 10.14,
                MANA_REGEN = 0.01, SPELL_PENETRATION = 2.23, SPELL_DAMAGE = 1, FIRE_DAMAGE = 0.88, SHADOW_DAMAGE = 0,
                ARCANE_DAMAGE = 0.12, FROST_DAMAGE = 0, NATURE_DAMAGE = 0, ARCANE_RESISTANCE = 0,
                FIRE_RESISTANCE = 0, FROST_RESISTANCE = 0, NATURE_RESISTANCE = 0, SHADOW_RESISTANCE = 0, HOLY_RESISTANCE = 0,
                MOVEMENT_IMPAIRING_REDUCTION = 0, SPELL_DAMAGE_REDUCTION = 0, ATTACK_POWER = 0, HIT_CHANCE = 15.1,
                DODGE_PARRY_REDUCTION = 0, CRIT_CHANCE = 12.06, HASTE = 10.14, ARMOR_PENETRATION = 0,
                DODGE_CHANCE = 0, PARRY_CHANCE = 0, BLOCK_CHANCE = 0, BLOCK_VALUE = 0, PHYSICAL_DAMAGE = 0,
                ATTACK_POWER_VS_BEASTS = 0, ATTACK_POWER_VS_HUMANOIDS = 0, ATTACK_POWER_VS_UNDEAD = 0,
                RANGED_ATTACK_POWER = 0, DEFENSE = 0, THREAT_REDUCTION = 0, HP5 = 0, MP5 = 0.1, HEALTH = 0,
                HOLY_DAMAGE = 0,
            },
        },
        ["Frost"] = {  -- role: Caster DPS
            -- sixtyupgrades default weights, in sixtyupgrades' own scale (not rescaled).
            -- A stat the source JSON omits is an explicit 0.
            stats = { STRENGTH = 0, AGILITY = 0, STAMINA = 0, INTELLECT = 0.26, SPIRIT = 0.07 }, armorWeight = 0, dpsWeight = 0, rangedDpsWeight = 0, avgDamageWeight = 0, slowWeaponWeight = 0, rangedSpeedWeight = 0,
            secondary = {
                SPELL_HEALING = 0, SPELL_HIT_CHANCE = 14.93, SPELL_CRIT_CHANCE = 9.62, SPELL_HASTE = 10.74,
                MANA_REGEN = 0.01, SPELL_PENETRATION = 2.18, SPELL_DAMAGE = 1, FIRE_DAMAGE = 0, SHADOW_DAMAGE = 0,
                ARCANE_DAMAGE = 0, FROST_DAMAGE = 1, NATURE_DAMAGE = 0, ARCANE_RESISTANCE = 0, FIRE_RESISTANCE = 0,
                FROST_RESISTANCE = 0, NATURE_RESISTANCE = 0, SHADOW_RESISTANCE = 0, HOLY_RESISTANCE = 0, MOVEMENT_IMPAIRING_REDUCTION = 0,
                SPELL_DAMAGE_REDUCTION = 0, ATTACK_POWER = 0, HIT_CHANCE = 14.93, DODGE_PARRY_REDUCTION = 0,
                CRIT_CHANCE = 9.62, HASTE = 10.74, ARMOR_PENETRATION = 0, DODGE_CHANCE = 0, PARRY_CHANCE = 0,
                BLOCK_CHANCE = 0, BLOCK_VALUE = 0, PHYSICAL_DAMAGE = 0, ATTACK_POWER_VS_BEASTS = 0,
                ATTACK_POWER_VS_HUMANOIDS = 0, ATTACK_POWER_VS_UNDEAD = 0, RANGED_ATTACK_POWER = 0, DEFENSE = 0,
                THREAT_REDUCTION = 0, HP5 = 0, MP5 = 0.12, HEALTH = 0, HOLY_DAMAGE = 0,
            },
        },
    },
    WARLOCK = {
        ["Affliction"] = {  -- role: Caster DPS
            -- sixtyupgrades default weights, in sixtyupgrades' own scale (not rescaled).
            -- A stat the source JSON omits is an explicit 0.
            stats = { STRENGTH = 0, AGILITY = 0, STAMINA = 0, INTELLECT = 0.33, SPIRIT = 0.05 }, armorWeight = 0, dpsWeight = 0, rangedDpsWeight = 0, avgDamageWeight = 0, slowWeaponWeight = 0, rangedSpeedWeight = 0,
            secondary = {
                SPELL_HEALING = 0, SPELL_HIT_CHANCE = 6.4, SPELL_CRIT_CHANCE = 9.79, SPELL_HASTE = 3.66,
                MANA_REGEN = 0, SPELL_PENETRATION = 0.19, SPELL_DAMAGE = 1, FIRE_DAMAGE = 0, SHADOW_DAMAGE = 1,
                ARCANE_DAMAGE = 0, FROST_DAMAGE = 0, NATURE_DAMAGE = 0, ARCANE_RESISTANCE = 0, FIRE_RESISTANCE = 0,
                FROST_RESISTANCE = 0, NATURE_RESISTANCE = 0, SHADOW_RESISTANCE = 0, HOLY_RESISTANCE = 0, MOVEMENT_IMPAIRING_REDUCTION = 0,
                SPELL_DAMAGE_REDUCTION = 0, ATTACK_POWER = 0, HIT_CHANCE = 6.4, DODGE_PARRY_REDUCTION = 0,
                CRIT_CHANCE = 9.79, HASTE = 3.66, ARMOR_PENETRATION = 0, DODGE_CHANCE = 0, PARRY_CHANCE = 0,
                BLOCK_CHANCE = 0, BLOCK_VALUE = 0, PHYSICAL_DAMAGE = 0, ATTACK_POWER_VS_BEASTS = 0,
                ATTACK_POWER_VS_HUMANOIDS = 0, ATTACK_POWER_VS_UNDEAD = 0, RANGED_ATTACK_POWER = 0, DEFENSE = 0,
                THREAT_REDUCTION = 0, HP5 = 0, MP5 = 0.24, HEALTH = 0, HOLY_DAMAGE = 0,
            },
        },
        ["Demonology"] = {  -- role: Caster DPS
            -- sixtyupgrades default weights, in sixtyupgrades' own scale (not rescaled).
            -- A stat the source JSON omits is an explicit 0.
            stats = { STRENGTH = 0, AGILITY = 0, STAMINA = 0, INTELLECT = 0.4, SPIRIT = 0.17 }, armorWeight = 0, dpsWeight = 0, rangedDpsWeight = 0, avgDamageWeight = 0, slowWeaponWeight = 0, rangedSpeedWeight = 0,
            secondary = {
                SPELL_HEALING = 0, SPELL_HIT_CHANCE = 11.86, SPELL_CRIT_CHANCE = 9.76, SPELL_HASTE = 8.18,
                MANA_REGEN = 0, SPELL_PENETRATION = 1.2, SPELL_DAMAGE = 1, FIRE_DAMAGE = 0.17, SHADOW_DAMAGE = 0.81,
                ARCANE_DAMAGE = 0, FROST_DAMAGE = 0, NATURE_DAMAGE = 0, ARCANE_RESISTANCE = 0, FIRE_RESISTANCE = 0,
                FROST_RESISTANCE = 0, NATURE_RESISTANCE = 0, SHADOW_RESISTANCE = 0, HOLY_RESISTANCE = 0, MOVEMENT_IMPAIRING_REDUCTION = 0,
                SPELL_DAMAGE_REDUCTION = 0, ATTACK_POWER = 0, HIT_CHANCE = 11.86, DODGE_PARRY_REDUCTION = 0,
                CRIT_CHANCE = 9.76, HASTE = 8.18, ARMOR_PENETRATION = 0, DODGE_CHANCE = 0, PARRY_CHANCE = 0,
                BLOCK_CHANCE = 0, BLOCK_VALUE = 0, PHYSICAL_DAMAGE = 0, ATTACK_POWER_VS_BEASTS = 0,
                ATTACK_POWER_VS_HUMANOIDS = 0, ATTACK_POWER_VS_UNDEAD = 0, RANGED_ATTACK_POWER = 0, DEFENSE = 0,
                THREAT_REDUCTION = 0, HP5 = 0, MP5 = 0.37, HEALTH = 0, HOLY_DAMAGE = 0,
            },
        },
        ["Destruction"] = {  -- role: Caster DPS
            -- sixtyupgrades default weights, in sixtyupgrades' own scale (not rescaled).
            -- A stat the source JSON omits is an explicit 0.
            stats = { STRENGTH = 0, AGILITY = 0, STAMINA = 0, INTELLECT = 0.33, SPIRIT = 0.14 }, armorWeight = 0, dpsWeight = 0, rangedDpsWeight = 0, avgDamageWeight = 0, slowWeaponWeight = 0, rangedSpeedWeight = 0,
            secondary = {
                SPELL_HEALING = 0, SPELL_HIT_CHANCE = 10.68, SPELL_CRIT_CHANCE = 9.66, SPELL_HASTE = 7.24,
                MANA_REGEN = 0, SPELL_PENETRATION = 1.37, SPELL_DAMAGE = 1, FIRE_DAMAGE = 0.64, SHADOW_DAMAGE = 0.34,
                ARCANE_DAMAGE = 0, FROST_DAMAGE = 0, NATURE_DAMAGE = 0, ARCANE_RESISTANCE = 0, FIRE_RESISTANCE = 0,
                FROST_RESISTANCE = 0, NATURE_RESISTANCE = 0, SHADOW_RESISTANCE = 0, HOLY_RESISTANCE = 0, MOVEMENT_IMPAIRING_REDUCTION = 0,
                SPELL_DAMAGE_REDUCTION = 0, ATTACK_POWER = 0, HIT_CHANCE = 10.68, DODGE_PARRY_REDUCTION = 0,
                CRIT_CHANCE = 9.66, HASTE = 7.24, ARMOR_PENETRATION = 0, DODGE_CHANCE = 0, PARRY_CHANCE = 0,
                BLOCK_CHANCE = 0, BLOCK_VALUE = 0, PHYSICAL_DAMAGE = 0, ATTACK_POWER_VS_BEASTS = 0,
                ATTACK_POWER_VS_HUMANOIDS = 0, ATTACK_POWER_VS_UNDEAD = 0, RANGED_ATTACK_POWER = 0, DEFENSE = 0,
                THREAT_REDUCTION = 0, HP5 = 0, MP5 = 0.28, HEALTH = 0, HOLY_DAMAGE = 0,
            },
        },
    },
    DRUID = {
        ["Balance"] = {  -- role: Caster DPS
            -- sixtyupgrades default weights, in sixtyupgrades' own scale (not rescaled).
            -- A stat the source JSON omits is an explicit 0.
            stats = { STRENGTH = 0, AGILITY = 0, STAMINA = 0, INTELLECT = 0.23, SPIRIT = 0.03 }, armorWeight = 0, dpsWeight = 0, rangedDpsWeight = 0, avgDamageWeight = 0, slowWeaponWeight = 0, rangedSpeedWeight = 0,
            secondary = {
                SPELL_HEALING = 0, SPELL_HIT_CHANCE = 11.5, SPELL_CRIT_CHANCE = 10.08, SPELL_HASTE = 10,
                MANA_REGEN = 0, SPELL_PENETRATION = 1.92, SPELL_DAMAGE = 1, FIRE_DAMAGE = 0, SHADOW_DAMAGE = 0,
                ARCANE_DAMAGE = 0.62, FROST_DAMAGE = 0, NATURE_DAMAGE = 0.38, ARCANE_RESISTANCE = 0,
                FIRE_RESISTANCE = 0, FROST_RESISTANCE = 0, NATURE_RESISTANCE = 0, SHADOW_RESISTANCE = 0, HOLY_RESISTANCE = 0,
                MOVEMENT_IMPAIRING_REDUCTION = 0, SPELL_DAMAGE_REDUCTION = 0, ATTACK_POWER = 0, HIT_CHANCE = 11.5,
                DODGE_PARRY_REDUCTION = 0, CRIT_CHANCE = 10.08, HASTE = 10, ARMOR_PENETRATION = 0, DODGE_CHANCE = 0,
                PARRY_CHANCE = 0, BLOCK_CHANCE = 0, BLOCK_VALUE = 0, PHYSICAL_DAMAGE = 0, ATTACK_POWER_VS_BEASTS = 0,
                ATTACK_POWER_VS_HUMANOIDS = 0, ATTACK_POWER_VS_UNDEAD = 0, RANGED_ATTACK_POWER = 0, DEFENSE = 0,
                THREAT_REDUCTION = 0, HP5 = 0, MP5 = 0.08, HEALTH = 0, HOLY_DAMAGE = 0,
            },
        },
        ["Feral (DPS)"] = {  -- role: Physical DPS
            -- sixtyupgrades default weights, in sixtyupgrades' own scale (not rescaled).
            -- A stat the source JSON omits is an explicit 0.
            stats = { STRENGTH = 2.434, AGILITY = 2.684, STAMINA = 0, INTELLECT = 0, SPIRIT = 0 }, armorWeight = 0, dpsWeight = 8.779, rangedDpsWeight = 0, avgDamageWeight = 7.635, slowWeaponWeight = 0, rangedSpeedWeight = 0,
            secondary = {
                SPELL_HEALING = 0, SPELL_HIT_CHANCE = 0, SPELL_CRIT_CHANCE = 0, RANGED_HIT_CHANCE = 0, WEAPON_DAMAGE_BONUS = 0, SPELL_HASTE = 0, MANA_REGEN = 0,
                SPELL_PENETRATION = 0, SPELL_DAMAGE = 0, FIRE_DAMAGE = 0, SHADOW_DAMAGE = 0, ARCANE_DAMAGE = 0,
                FROST_DAMAGE = 0, NATURE_DAMAGE = 0, ARCANE_RESISTANCE = 0, FIRE_RESISTANCE = 0,
                FROST_RESISTANCE = 0, NATURE_RESISTANCE = 0, SHADOW_RESISTANCE = 0, HOLY_RESISTANCE = 0, MOVEMENT_IMPAIRING_REDUCTION = 0,
                SPELL_DAMAGE_REDUCTION = 0, ATTACK_POWER = 1, HIT_CHANCE = 21.361, DODGE_PARRY_REDUCTION = 20.098,
                CRIT_CHANCE = 29.016, HASTE = 16.111, ARMOR_PENETRATION = 0, DODGE_CHANCE = 0, PARRY_CHANCE = 0,
                BLOCK_CHANCE = 0, BLOCK_VALUE = 0, PHYSICAL_DAMAGE = 0, ATTACK_POWER_VS_BEASTS = 0,
                ATTACK_POWER_VS_HUMANOIDS = 0, ATTACK_POWER_VS_UNDEAD = 0, RANGED_ATTACK_POWER = 0, DEFENSE = 0,
                THREAT_REDUCTION = 0, HP5 = 0, MP5 = 0, HEALTH = 0, HOLY_DAMAGE = 0,
            },
        },
        ["Feral (Tank)"] = {  -- role: Tank
            -- sixtyupgrades default weights, in sixtyupgrades' own scale (not rescaled).
            -- A stat the source JSON omits is an explicit 0.
            stats = { STRENGTH = 0.485, AGILITY = 0.432, STAMINA = 1, INTELLECT = 0, SPIRIT = 0 }, armorWeight = 0.173, dpsWeight = 3.084, rangedDpsWeight = 0, avgDamageWeight = 1.363, slowWeaponWeight = 0, rangedSpeedWeight = 0,
            secondary = {
                SPELL_HEALING = 0, SPELL_HIT_CHANCE = 0, SPELL_CRIT_CHANCE = 0, RANGED_HIT_CHANCE = 0, WEAPON_DAMAGE_BONUS = 0, SPELL_HASTE = 0, MANA_REGEN = 0,
                SPELL_PENETRATION = 0, SPELL_DAMAGE = 0, FIRE_DAMAGE = 0, SHADOW_DAMAGE = 0, ARCANE_DAMAGE = 0,
                FROST_DAMAGE = 0, NATURE_DAMAGE = 0, ARCANE_RESISTANCE = 0, FIRE_RESISTANCE = 0,
                FROST_RESISTANCE = 0, NATURE_RESISTANCE = 0, SHADOW_RESISTANCE = 0, HOLY_RESISTANCE = 0, MOVEMENT_IMPAIRING_REDUCTION = 0,
                SPELL_DAMAGE_REDUCTION = 0, ATTACK_POWER = 0.22, HIT_CHANCE = 6.858, DODGE_PARRY_REDUCTION = 17.707,
                CRIT_CHANCE = 5.071, HASTE = 3.57, ARMOR_PENETRATION = 0, DODGE_CHANCE = 1.285, PARRY_CHANCE = 0,
                BLOCK_CHANCE = 0, BLOCK_VALUE = 0, PHYSICAL_DAMAGE = 0, ATTACK_POWER_VS_BEASTS = 0,
                ATTACK_POWER_VS_HUMANOIDS = 0, ATTACK_POWER_VS_UNDEAD = 0, RANGED_ATTACK_POWER = 0, DEFENSE = 0.873,
                THREAT_REDUCTION = 0, HP5 = 0, MP5 = 0, HEALTH = 0.077, HOLY_DAMAGE = 0,
            },
        },
        ["Restoration"] = {  -- role: Healer
            -- sixtyupgrades default weights, in sixtyupgrades' own scale (not rescaled).
            -- A stat the source JSON omits is an explicit 0.
            stats = { STRENGTH = 0, AGILITY = 0, STAMINA = 0, INTELLECT = 1, SPIRIT = 2 }, armorWeight = 0, dpsWeight = 0, rangedDpsWeight = 0, avgDamageWeight = 0, slowWeaponWeight = 0, rangedSpeedWeight = 0,
            secondary = {
                SPELL_HEALING = 1, SPELL_HIT_CHANCE = 0, SPELL_CRIT_CHANCE = 10, SPELL_HASTE = 0, MANA_REGEN = 0.02,
                SPELL_PENETRATION = 0, SPELL_DAMAGE = 1, FIRE_DAMAGE = 0, SHADOW_DAMAGE = 0, ARCANE_DAMAGE = 0,
                FROST_DAMAGE = 0, NATURE_DAMAGE = 0, ARCANE_RESISTANCE = 0, FIRE_RESISTANCE = 0,
                FROST_RESISTANCE = 0, NATURE_RESISTANCE = 0, SHADOW_RESISTANCE = 0, HOLY_RESISTANCE = 0, MOVEMENT_IMPAIRING_REDUCTION = 0,
                SPELL_DAMAGE_REDUCTION = 0, ATTACK_POWER = 0, HIT_CHANCE = 0, DODGE_PARRY_REDUCTION = 0,
                CRIT_CHANCE = 10, HASTE = 0, ARMOR_PENETRATION = 0, DODGE_CHANCE = 0, PARRY_CHANCE = 0,
                BLOCK_CHANCE = 0, BLOCK_VALUE = 0, PHYSICAL_DAMAGE = 0, ATTACK_POWER_VS_BEASTS = 0,
                ATTACK_POWER_VS_HUMANOIDS = 0, ATTACK_POWER_VS_UNDEAD = 0, RANGED_ATTACK_POWER = 0, DEFENSE = 0,
                THREAT_REDUCTION = 0, HP5 = 0, MP5 = 3, HEALTH = 0, HOLY_DAMAGE = 0,
            },
        },
    },
}

-- Stat keys that are handled separately (armor/dps/weapon speed) or aren't
-- numeric (weapon damage range) -- never fed into the generic per-stat loop.
-- HERBALISM/LOCKPICKING are profession-skill bonuses (gathering/utility, not
-- combat) -- never worth anything to any of the 4 combat role profiles, so
-- excluded outright rather than left in the generic per-stat loop at all
-- (harmless either way now that the unmapped-stat fallback below is 0, but
-- kept explicit since these were never meant to be scored by ScoreItem).
local EXCLUDED_STAT_KEYS = {
    ARMOR = true, WEAPON_DPS = true, WEAPON_SPEED = true, WEAPON_DAMAGE = true,
    HERBALISM = true, LOCKPICKING = true,
}

-- Looks up the final scoring profile for a specific class+spec's ACTIVE
-- profile (EverGear:GetActiveProfile, Core/EPProfiles.lua) -- either the
-- read-only builtin from EverGear.SPEC_PROFILES, or the player's own custom
-- profile if they've selected one for this character. No role-level merging
-- happens here, so editing one class+spec's entry/profile can never affect
-- another's.
local function GetScoringProfile(classToken, specName)
    return EverGear:GetActiveProfile(classToken, specName)
end

-- "39 - 60 Damage" -> 39, 60. Also handles the single-value form some ranged/
-- thrown weapons use ("18 Damage", no dash). Returns nil, nil if `text` isn't
-- a weapon damage string at all (non-weapon items, or a live-read item whose
-- tooltip scan below found nothing).
local function ParseWeaponDamageRange(text)
    if type(text) ~= "string" then return nil, nil end
    local lo, hi = text:match("(%d+)%s*%-%s*(%d+)")
    if lo and hi then return tonumber(lo), tonumber(hi) end
    local single = text:match("^(%d+)%s*Damage$")
    if single then return tonumber(single), tonumber(single) end
    return nil, nil
end

-- Computes a single comparable score from a stats table (our own item.stats
-- shape, or the live-read equivalent from NormalizeLiveStats below), plus
-- armor value and weapon DPS (0 for non-weapon/non-armor items). `profile`
-- comes from GetScoringProfile (class+spec-aware) -- this function itself
-- doesn't know or care whether it came from a builtin or a custom profile.
--
-- Weapon scoring beyond raw DPS: a weapon's speed and its damage range carry
-- real, independent information DPS alone collapses away, so a profile can
-- weight them on top of (not instead of) dpsWeight --
--   avgDamageWeight: per point of average per-hit damage (dps * speed) --
--     what "weapon damage" special abilities (Heroic Strike, Mortal Strike,
--     Execute, etc.) actually roll against each swing, confirmed random
--     between the weapon's low and high end rather than weighted toward the
--     top. Two weapons
--     with the same average score identically here even if their min/max
--     spread differs, which is mechanically correct for expected damage.
--   maxDamageWeight: per point of the weapon's highest possible roll --
--     doesn't affect expected DPS, but is the right number for someone
--     explicitly optimizing burst/crit-ceiling rather than average output.
--     Zero by default on every builtin profile; it's here for a player who
--     wants to tune for it deliberately, not a standard scoring factor.
--   fastWeaponWeight / slowWeaponWeight: per point of attacks-per-second
--     (1/speed) or of speed itself -- two one-directional fields rather than
--     one signed "speed preference" field, so they clamp/clone/import the
--     same way every other weight here does. A spec that wants fast weapons
--     (poison/proc uptime) sets fastWeaponWeight; one that wants slow
--     weapons (Windfury, big-hit-based abilities) sets slowWeaponWeight --
--     ordinarily only one of the two is ever nonzero for a given profile.
-- All four read with an `or 0` fallback so a profile created before these
-- fields existed (every builtin profile as of this writing) scores them as
-- flatly irrelevant rather than erroring on a missing key.
--
-- Every main stat (STRENGTH/AGILITY/STAMINA/INTELLECT/SPIRIT) is weighted
-- straight out of profile.stats -- there's no more separate "primary stat"
-- concept here; each spec's profile just names its own stats explicitly
-- (see SPEC_PROFILES above), so a Warrior's grid says "Strength", not
-- "Primary Stat".
-- A stat's weight in the profile. The unmapped fallback is 0 -- see the comment
-- above ScoreItem: a stat no profile has an opinion on (including a stray
-- data-quality fabrication) should never contribute value by default.
-- Previously 0.3/point, which is exactly how a fabricated SPELL_DAMAGE/
-- SPELL_HEALING on Crested Scepter (Blackfathom Deeps, since corrected)
-- skewed its score under every melee/tank profile that hadn't explicitly
-- zeroed those keys.
local function StatWeight(profile, statName)
    -- Ranged-only hit counts like plain Hit for any spec that values ranged weapons
    -- (hunters); everyone else leaves it at 0. An estimate, not from data -- tune freely.
    -- "+N Weapon Damage" adds N to every swing. Attack Power adds AP/14 DPS, i.e. AP/14 x
    -- speed per swing, so one point equals 14/speed AP. Priced as that many AP points at an
    -- assumed typical weapon speed of 2.6 (the real speed depends on the weapon worn) --
    -- an estimate; only for specs that value melee weapon DPS.
    if statName == "WEAPON_DAMAGE_BONUS" then
        if (profile.dpsWeight or 0) > 0 and profile.secondary then
            return (profile.secondary.ATTACK_POWER or 0) * 14 / 2.6
        end
        return 0
    end
    if statName == "RANGED_HIT_CHANCE" then
        if (profile.rangedDpsWeight or 0) > 0 and profile.secondary then
            return profile.secondary.HIT_CHANCE or 0
        end
        return 0
    end
    if profile.stats[statName] then
        return profile.stats[statName]
    elseif profile.secondary[statName] then
        return profile.secondary[statName]
    end
    return 0
end

-- "Reduces chance to be Dodged or Parried by 1.0%." is kept in the data as raw "Equip:" text
-- (EQUIP_1, EQUIP_2...), so it is read through the shared text parser (SetBonuses.lua) here.
-- Only this stat is taken from raw text: a couple of other raw lines also parse, and scoring
-- them would change existing items' scores. Parsed once per distinct text.
local equipTextCache = {}
local function ParsedEquipText(text)
    local parsed = equipTextCache[text]
    if parsed == nil then
        parsed = (EverGear.ParseEquipText and EverGear.ParseEquipText(text)) or false
        equipTextCache[text] = parsed
    end
    return parsed
end

-- Parsed "Equip:" text keys that count towards the score. Only these: other raw lines also
-- parse, and scoring them would change existing items' scores.
local SCORED_EQUIP_KEYS = {
    DODGE_PARRY_REDUCTION = true, SPELL_CRIT_CHANCE = true,
    RANGED_HIT_CHANCE = true, WEAPON_DAMAGE_BONUS = true,
}

-- Relics (totems, librams, idols) have only text effects ("Increases the duration of your Flame
-- Shock ability by 3 sec"), which the stat scoring cannot weigh: they all scored 0 and none was
-- ever suggested. They are scored per spec instead, from a best-in-slot ordering: { item id,
-- score } entries, best first. Equal scores are ties; a score of 1 or more still beats having no
-- relic at all. A relic not listed for the spec scores 0 and is not suggested for it.
local RELIC_RANKING = {
    SHAMAN = {
        Enhancement = {
            { 272432, 14 } --[[Totem of the Maelstrom]], { 22395, 10 } --[[Totem of Rage]],
            { 278440, 6 } --[[Totem of The Undergrove]], { 278963, 6 } --[[Totem of Elders]],
            { 263412, 4 } --[[Totem of Charged Flames]], { 249443, 2 } --[[Totem of Ancestral Protection]],
        },
        Elemental = {
            { 23199, 16 } --[[Totem of the Storm]], { 228176, 14 } --[[Totem of Thunder]],
            { 272433, 12 } --[[Burning Totem]], { 249398, 10 } --[[Polished Driftwood Icon]],
            { 278440, 6 } --[[Totem of The Undergrove]], { 278963, 6 } --[[Totem of Elders]],
            { 263412, 4 } --[[Totem of Charged Flames]], { 249443, 2 } --[[Totem of Ancestral Protection]],
        },
        Restoration = {
            { 249398, 10 } --[[Polished Driftwood Icon]], { 23200, 8 } --[[Totem of Sustaining]],
            { 272431, 6 } --[[Tidal Totem]], { 279249, 4 } --[[Totem of Urgency]],
            { 249443, 2 } --[[Totem of Ancestral Protection]],
        },
    },
    PALADIN = {
        -- Sentinel's Libram, Libram of the Wild Sky and Libram of Hope share the lowest score.
        Protection = {
            { 23203, 10 } --[[Libram of Fervor]], { 272435, 8 } --[[Libram of Law]],
            { 279247, 6 } --[[Steadfast Libram]], { 249397, 4 } --[[Tenets of the Silver Hand (best against undead)]],
            { 249442, 3 } --[[Libram of Invocation]],
            { 272434, 2 } --[[Sentinel's Libram]], { 278278, 2 } --[[Libram of the Wild Sky]],
            { 22401, 2 } --[[Libram of Hope]],
        },
        Retribution = {
            { 23203, 10 } --[[Libram of Fervor]], { 272435, 8 } --[[Libram of Law]],
            { 279248, 6 } --[[Libram of Infusion]], { 249442, 3 } --[[Libram of Invocation]],
            { 272434, 2 } --[[Sentinel's Libram]], { 278278, 2 } --[[Libram of the Wild Sky]],
            { 22401, 2 } --[[Libram of Hope]],
        },
        Holy = {
            { 272436, 10 } --[[Libram of Economy]], { 279248, 8 } --[[Libram of Infusion]],
            { 228175, 6 } --[[Libram of Holy Alacrity]], { 23201, 4 } --[[Libram of Divinity]],
            { 22400, 2 } --[[Libram of Truth]],
        },
    },
    DRUID = {
        -- The Idol of the Wild Court is "not far behind" the Swarming Idol.
        Balance = {
            { 272430, 14 } --[[Swarming Idol]], { 278460, 12 } --[[Idol of the Wild Court]],
            { 23197, 8 } --[[Idol of the Moon]], { 249441, 4 } --[[Talons of Wrath]],
        },
        Restoration = {
            { 279250, 20 } --[[Idol of Swiftness]], { 272429, 16 } --[[Idol of Synthesis]],
            { 249396, 12 } --[[Mystic Mushroom]], { 22398, 8 } --[[Idol of Rejuvenation]],
            { 249441, 4 } --[[Talons of Wrath]],
        },
        ["Feral (DPS)"] = {
            { 220606, 10 } --[[Idol of the Dream]], { 22397, 8 } --[[Idol of Ferocity]],
            { 278969, 6 } --[[Idol of Primal Attraction]], { 272427, 4 } --[[Howling Idol]],
            { 263411, 2 } --[[Idol of Shifting Tides]],
        },
        ["Feral (Tank)"] = {
            { 23198, 8 } --[[Idol of Brutality]], { 272428, 6 } --[[Enraged Idol]],
            { 279251, 4 } --[[Idol of the Ursine Twins]], { 263411, 2 } --[[Idol of Shifting Tides]],
        },
    },
}
local relicScores = {}  -- class -> spec -> itemId -> score, built on first use

local function RelicScore(classToken, specName, itemId)
    if not (itemId and classToken) then return 0 end
    local byClass = relicScores[classToken]
    if not byClass then
        byClass = {}
        for spec, list in pairs(RELIC_RANKING[classToken] or {}) do
            local scores = {}
            for _, entry in ipairs(list) do scores[entry[1]] = entry[2] end
            byClass[spec] = scores
        end
        relicScores[classToken] = byClass
    end
    local scores = byClass[specName]
    return scores and scores[itemId] or 0
end

local function ScoreItem(stats, profile, armorValue, dps, isRanged)
    local score = 0

    for statName, value in pairs(stats or {}) do
        if type(value) == "string" and statName:find("^EQUIP_") then
            local parsed = ParsedEquipText(value)
            if parsed then
                for _, kv in ipairs(parsed) do
                    if SCORED_EQUIP_KEYS[kv[1]] then
                        score = score + kv[2] * StatWeight(profile, kv[1])
                    end
                end
            end
        end
    end

    for statName, value in pairs(stats or {}) do
        if type(value) == "number" and not EXCLUDED_STAT_KEYS[statName] then
            local weight
            if statName == "SPELL_POWER" then
                -- "Increases damage and healing done by magical spells and
                -- effects by up to X" is X spell damage plus X healing (the
                -- game itself reports it that way), so it has no weight of
                -- its own that could disagree with those two.
                weight = StatWeight(profile, "SPELL_DAMAGE") + StatWeight(profile, "SPELL_HEALING")
            else
                weight = StatWeight(profile, statName)
            end
            score = score + (value * weight)
        end
    end

    score = score + ((armorValue or 0) * profile.armorWeight)
    -- Ranged-slot weapons (bow/gun/crossbow/thrown/wand) use their own DPS weight so
    -- a Hunter can value its ranged weapon far above its melee one while a melee
    -- class can ignore ranged DPS entirely. A profile with no rangedDpsWeight (older
    -- saved/imported data) falls back to dpsWeight, i.e. the previous behavior.
    local dpsWeight = profile.dpsWeight
    if isRanged and profile.rangedDpsWeight ~= nil then
        dpsWeight = profile.rangedDpsWeight
    end
    score = score + ((dps or 0) * dpsWeight)

    local weaponSpeed = stats and stats.WEAPON_SPEED
    if weaponSpeed and weaponSpeed > 0 then
        local avgDamage = (dps or 0) * weaponSpeed
        score = score + (avgDamage * (profile.avgDamageWeight or 0))
        score = score + ((1 / weaponSpeed) * (profile.fastWeaponWeight or 0))
        score = score + (weaponSpeed * (profile.slowWeaponWeight or 0))
        -- Speed of a ranged-slot weapon only (sixtyupgrades' "rangedSpeed"):
        -- per point of speed, so a higher weight prefers a slower bow/gun.
        if isRanged then
            score = score + (weaponSpeed * (profile.rangedSpeedWeight or 0))
        end

        local _, maxDamage = ParseWeaponDamageRange(stats.WEAPON_DAMAGE)
        if maxDamage then
            score = score + (maxDamage * (profile.maxDamageWeight or 0))
        end
    end

    return score
end


-- ===== Set bonuses =====
-- Names of everything worn, so a set's pieces can be counted.
local function WornItemNames(self)
    local worn = {}
    for _, slotToken in ipairs(self.EQUIP_SLOTS) do
        local link = self:GetEquippedItemLink(slotToken)
        local name = link and link:match("%[(.-)%]")
        if name then worn[name] = true end
    end
    return worn
end

local function CountWornPieces(variant, worn)
    local count = 0
    for _, pieceName in ipairs(variant.pieces) do
        if worn[pieceName] then count = count + 1 end
    end
    return count
end

-- What the set bonuses are worth, in EP, if `candidate` replaces the equipped item:
-- a piece that completes a threshold adds that bonus; taking off a piece of a set
-- loses the bonus it gave. Only bonuses that are plain stats count (see
-- EverGear.ParseBonusText). Returns the EP difference and a short note for the tooltip.
local NO_SET_NOTES = {}  -- shared; the notes are only read

local function SetBonusDelta(self, profile, worn, equippedName, equippedId, candidate)
    -- Most items belong to no set: leave before building anything. This runs for every
    -- candidate item of a slot on every refresh.
    local equippedEntry = equippedName and self:GetItemSet(equippedName, equippedId)
    local candidateEntry = (not worn[candidate.name]) and self:GetItemSet(candidate.name, candidate.id) or nil
    if not equippedEntry and not candidateEntry then return 0, NO_SET_NOTES end

    local changes = {}  -- set name -> { variant, before, after }
    local function Change(entry, step)
        if not entry then return end
        local c = changes[entry.setName]
        if not c then
            local count = CountWornPieces(entry.variant, worn)
            c = { variant = entry.variant, before = count, after = count, setName = entry.setName }
            changes[entry.setName] = c
        end
        c.after = c.after + step
    end
    Change(equippedEntry, -1)
    Change(candidateEntry, 1)

    local delta, notes = 0, {}
    for _, c in pairs(changes) do
        if c.after ~= c.before then
            local function Value(count) return ScoreItem(self:GetSetBonusStats(c.variant, count), profile, 0, 0, false) end
            local d = Value(c.after) - Value(c.before)
            if d ~= 0 then
                delta = delta + d
                notes[#notes + 1] = string.format("%s (%d/%d)", c.setName, c.after, c.variant.size)
            end
        end
    end
    return delta, notes
end

-- ===== Live equipped-item stat reading =====
-- GetItemStats() doesn't reliably expose an item's base Armor value -- the
-- standard workaround is scanning a hidden tooltip's rendered text for the
-- "N Armor" line, since there's no clean API for it.
local scanTooltip = CreateFrame("GameTooltip", "EverGear_ScanTooltip", nil, "GameTooltipTemplate")
scanTooltip:SetOwner(UIParent, "ANCHOR_NONE")

local function ScanArmorFromLink(itemLink)
    if not itemLink then return 0 end
    scanTooltip:ClearLines()
    scanTooltip:SetHyperlink(itemLink)
    for i = 1, scanTooltip:NumLines() do
        local line = _G["EverGear_ScanTooltipTextLeft" .. i]
        local text = line and line:GetText()
        if text then
            -- Large values carry a thousands separator ("1,078 Armor" on a shield).
            local armor = text:gsub("(%d),(%d%d%d)", "%1%2"):match("^(%d+) Armor$")
            if armor then return tonumber(armor) end
        end
    end
    return 0
end

-- GetItemStats() exposes a weapon's DPS (ITEM_MOD_DAMAGE_PER_SECOND_SHORT,
-- see DPS_API_KEY below) but not its speed or its damage range -- same gap as
-- Armor above, same fix: scan the rendered tooltip text. Returns
-- (weaponDamageText, weaponSpeed) -- either or both nil if this isn't a
-- weapon/the lines weren't found. weaponDamageText comes back in the exact
-- "39 - 60 Damage" shape ParseWeaponDamageRange (above) expects, so a
-- live-read item's stats.WEAPON_DAMAGE is interchangeable with a database
-- item's.
local function ScanWeaponRangeFromLink(itemLink)
    if not itemLink then return nil, nil end
    scanTooltip:ClearLines()
    scanTooltip:SetHyperlink(itemLink)
    local damageText, speed
    for i = 1, scanTooltip:NumLines() do
        local line = _G["EverGear_ScanTooltipTextLeft" .. i]
        local text = line and line:GetText()
        if text then
            if not damageText then
                damageText = text:match("^%d+ %- %d+ Damage$") or text:match("^%d+ Damage$")
            end
            if not speed then
                local spd = text:match("^Speed ([%d%.]+)$")
                if spd then speed = tonumber(spd) end
            end
        end
        -- The weapon speed is in the tooltip's right-hand column ("1 - 3 Damage" on the left,
        -- "Speed 1.90" on the right), so reading only the left column never found it.
        if not speed then
            local rightLine = _G["EverGear_ScanTooltipTextRight" .. i]
            local rightText = rightLine and rightLine:GetText()
            local spd = rightText and rightText:match("^Speed ([%d%.]+)$")
            if spd then speed = tonumber(spd) end
        end
    end
    return damageText, speed
end

-- Maps GetItemStats()/C_Item.GetItemStats() key names to our own stat names,
-- so a live-read equipped item scores on the same scale as a candidate from
-- our database. Primary stats keep the _SHORT suffix.
--
-- WoW Forever has no combat-rating itemization at all (confirmed by the
-- player) -- Hit/Crit/Haste/Dodge/Parry/Block/etc. are granted as flat
-- percentages (CRIT_CHANCE, HIT_CHANCE, etc. in SPEC_PROFILES above), not as
-- a scaling "rating" stat, and Expertise/Resilience don't exist as mechanics
-- here at all. This table's ITEM_MOD_*_RATING keys are retained below only
-- because they're (still) the Blizzard client API's own enum names for
-- these item-mod slots -- nothing here claims this game actually populates
-- them. In practice a flat-% bonus here (like Precision Bow's "Equip:
-- increases hit chance by 0.3%") is almost certainly granted via an on-equip
-- spell effect's tooltip text, which GetItemStats() can't see at all -- so a
-- LIVE-equipped item not yet in our own database likely can't have its
-- flat-% bonuses read at all through this table; they'd need a tooltip
-- scan (same trick as ScanArmorFromLink/ScanWeaponRangeFromLink above) to
-- ever be picked up live. Not implemented -- flagging the gap rather than
-- guessing at a tooltip pattern with zero real examples to check it against.
local API_KEY_TO_STAT = {
    ITEM_MOD_AGILITY_SHORT = "AGILITY", ITEM_MOD_STRENGTH_SHORT = "STRENGTH",
    ITEM_MOD_INTELLECT_SHORT = "INTELLECT", ITEM_MOD_SPIRIT_SHORT = "SPIRIT",
    ITEM_MOD_STAMINA_SHORT = "STAMINA",
    ITEM_MOD_DEFENSE_SKILL_RATING = "DEFENSE", ITEM_MOD_DODGE_RATING = "DODGE_CHANCE",
    ITEM_MOD_PARRY_RATING = "PARRY_CHANCE", ITEM_MOD_BLOCK_RATING = "BLOCK_CHANCE",
    ITEM_MOD_HIT_RATING = "HIT_CHANCE", ITEM_MOD_CRIT_RATING = "CRIT_CHANCE",
    ITEM_MOD_HASTE_RATING = "HASTE",
    ITEM_MOD_HIT_SPELL_RATING_SHORT = "SPELL_HIT_CHANCE", ITEM_MOD_CRIT_SPELL_RATING_SHORT = "SPELL_CRIT_CHANCE",
    ITEM_MOD_HASTE_SPELL_RATING_SHORT = "SPELL_HASTE",
    ITEM_MOD_ARMOR_PENETRATION_RATING = "ARMOR_PENETRATION",
    ITEM_MOD_ATTACK_POWER_SHORT = "ATTACK_POWER", ITEM_MOD_SPELL_POWER_SHORT = "SPELL_POWER",
    ITEM_MOD_MANA_REGENERATION_SHORT = "MANA_REGEN", ITEM_MOD_SPELL_PENETRATION_SHORT = "SPELL_PENETRATION",
    ITEM_MOD_BLOCK_VALUE_SHORT = "BLOCK_VALUE",
}
local DPS_API_KEY = "ITEM_MOD_DAMAGE_PER_SECOND_SHORT"

local function SafeGetItemStats(itemLink)
    if C_Item and C_Item.GetItemStats then return C_Item.GetItemStats(itemLink) end
    if GetItemStats then return GetItemStats(itemLink) end
    return nil
end

-- Returns (stats, armorValue, dpsValue) for a real item link, read live from
-- the client -- used for whatever's currently equipped when it isn't (yet)
-- in our own database.
local function NormalizeLiveStats(itemLink)
    if not itemLink then return {}, 0, 0 end

    local stats = {}
    local apiStats = SafeGetItemStats(itemLink) or {}
    for apiKey, statName in pairs(API_KEY_TO_STAT) do
        if apiStats[apiKey] then
            stats[statName] = apiStats[apiKey]
        end
    end

    local armorValue = ScanArmorFromLink(itemLink)
    local dpsValue = apiStats[DPS_API_KEY] or 0
    -- Only a weapon has DPS at all -- skip the extra tooltip scan for every
    -- other slot.
    if dpsValue > 0 then
        local damageText, speed = ScanWeaponRangeFromLink(itemLink)
        if damageText then stats.WEAPON_DAMAGE = damageText end
        if speed then stats.WEAPON_SPEED = speed end
    end
    return stats, armorValue, dpsValue
end

-- ===== Class usability (armor type / weapon type / shield) =====

local ARMOR_TYPE_ORDER = { Cloth = 1, Leather = 2, Mail = 3, Plate = 4 }
local CLASS_MAX_ARMOR = {
    WARRIOR = 4, PALADIN = 4, HUNTER = 3, SHAMAN = 3, ROGUE = 2, DRUID = 2,
    PRIEST = 1, MAGE = 1, WARLOCK = 1,
}

-- Classic armor proficiency: Warriors/Paladins don't train Plate, and
-- Hunters/Shamans don't train Mail, until level 40 -- before that they're
-- capped one armor tier below CLASS_MAX_ARMOR's eventual max (Warriors/
-- Paladins wear Mail, Hunters/Shamans wear Leather). Rogues/Druids/casters
-- never gain a higher tier, so they're absent here and unaffected.
local ARMOR_PROFICIENCY_UNLOCK_LEVEL = 40
local CLASS_ARMOR_UNLOCK_LEVEL = {
    WARRIOR = ARMOR_PROFICIENCY_UNLOCK_LEVEL, PALADIN = ARMOR_PROFICIENCY_UNLOCK_LEVEL,
    HUNTER = ARMOR_PROFICIENCY_UNLOCK_LEVEL, SHAMAN = ARMOR_PROFICIENCY_UNLOCK_LEVEL,
}

-- Best-effort per-class weapon-type whitelist (TBC-era classic weapon
-- skills), translated from item subclass IDs to our data's lowercase weapon-
-- type strings. wowtbc.gg's raw item data doesn't distinguish one-hand from
-- two-hand for axes/maces/swords, so both are unioned into one entry here;
-- classes that only use the one-handed version of a type are listed in
-- CLASS_ONE_HAND_ONLY below. Flag any class+weapon combo that looks wrong in
-- practice and we'll correct that specific entry.
local CLASS_USABLE_WEAPON_TYPES = {
    WARRIOR = { axe = true, bow = true, gun = true, mace = true, polearm = true, sword = true, staff = true, ["fist weapon"] = true, dagger = true, thrown = true, crossbow = true },
    PALADIN = { axe = true, mace = true, polearm = true, sword = true, dagger = true },
    HUNTER  = { axe = true, bow = true, gun = true, polearm = true, sword = true, staff = true, ["fist weapon"] = true, dagger = true, thrown = true, crossbow = true },
    ROGUE   = { axe = true, bow = true, gun = true, mace = true, sword = true, ["fist weapon"] = true, dagger = true, thrown = true, crossbow = true },
    PRIEST  = { mace = true, staff = true, dagger = true, wand = true },
    SHAMAN  = { axe = true, mace = true, staff = true, ["fist weapon"] = true, dagger = true },
    MAGE    = { sword = true, staff = true, dagger = true, wand = true },
    WARLOCK = { sword = true, staff = true, dagger = true, wand = true },
    DRUID   = { mace = true, polearm = true, staff = true, ["fist weapon"] = true, dagger = true },
}

local CLASS_CAN_USE_SHIELD = { WARRIOR = true, PALADIN = true, SHAMAN = true }
-- Relics (the ranged-slot items that aren't ranged weapons) and the one
-- class that can use each kind.
local RELIC_CLASS = { libram = "PALADIN", idol = "DRUID", relic = "SHAMAN" }

-- Exposed so UI.lua can build the weapon-type filter checklist from the same
-- per-class whitelist used for usability checks below, rather than keeping a
-- second copy that could drift out of sync.
EverGear.CLASS_USABLE_WEAPON_TYPES = CLASS_USABLE_WEAPON_TYPES

-- The split weapon types (axe, mace, sword) a class can only use ONE-handed,
-- which the whitelist above can't say because it has one entry per type: a
-- Rogue (axes, maces, swords), Mage and Warlock (swords) and Priest (maces)
-- use the 1H versions only. Classes not listed here use
-- both lengths of every split type they have in the whitelist.
local CLASS_ONE_HAND_ONLY = {
    ROGUE   = { axe = true, sword = true, mace = true },
    MAGE    = { sword = true },
    WARLOCK = { sword = true },
    PRIEST  = { mace = true },
}
EverGear.CLASS_CAN_USE_SHIELD = CLASS_CAN_USE_SHIELD

-- Some items are restricted to specific classes regardless of armor/weapon
-- type -- a caster relic like "Orb of Soran'ruk" (Warlock-only) has no armor
-- type and no real weapon type to gate on, so without this it would be
-- suggested to every class. item.classes is nil for anything unrestricted.
local function IsClassAllowed(item, classToken)
    if not item.classes then return true end
    for _, allowedToken in ipairs(item.classes) do
        if allowedToken == classToken then return true end
    end
    return false
end

local function IsArmorTypeAllowed(item, classToken, level)
    if not item.armorType then return true end  -- not armor -- handled elsewhere
    local rank = ARMOR_TYPE_ORDER[item.armorType]
    if not rank then return true end
    local maxRank = CLASS_MAX_ARMOR[classToken] or 4
    -- The class's eventual top tier is locked out below the proficiency
    -- level (see CLASS_ARMOR_UNLOCK_LEVEL) -- checked against `level`, the
    -- caller's effective/look-ahead level, so looking ahead to 40+ correctly
    -- reveals it (including strong sub-40 items in that tier, per design).
    local unlockLevel = CLASS_ARMOR_UNLOCK_LEVEL[classToken]
    if unlockLevel and rank == maxRank and (level or 0) < unlockLevel then
        maxRank = maxRank - 1
    end
    return rank <= maxRank
end

-- One filter map for every weapon-type checkbox, instead of a separate
-- "exclude two-handed" toggle bolted on beside it -- for the handful of types
-- the data can tell 1H/2H apart on (Constants.lua's SPLIT_WEAPON_TYPES), the
-- filter key includes that suffix (e.g. "axe:2h"), matching how real WoW item
-- subclass IDs already split those into distinct subclasses. Every other type
-- (Dagger, Staff, Bow, ...) just uses its bare weaponType as the key. UI.lua
-- builds the checklist using this exact same key scheme so a checkbox and
-- what it filters can never drift apart.
--
-- A split type ALWAYS gets a ":1h"/":2h" suffix, even when item.isTwoHand
-- itself is nil (a handful of hand-entered items are missing this field --
-- see the data fixes alongside this change). Previously, a nil isTwoHand
-- made this fall through to the bare "axe"/"mace"/"sword" key, which UI.lua
-- never creates a checkbox or seeds a filter entry for (only the :1h/:2h
-- rows exist) -- so `weaponTypeFilter[filterKey] ~= false` was always true
-- for that item, regardless of what the player had unchecked, silently
-- bypassing the filter entirely. Treating a nil/unknown isTwoHand as 1H
-- (the more common case) keeps the item inside the filterable set instead.
function EverGear:GetWeaponFilterKey(item)
    if not item.weaponType then return nil end
    if EverGear.SPLIT_WEAPON_TYPES[item.weaponType] then
        return item.weaponType .. (item.isTwoHand and ":2h" or ":1h")
    end
    return item.weaponType
end

-- Whether a weapon-type filter key (the same keys the checklist and
-- GetWeaponFilterKey use, including a ":1h"/":2h" suffix) is actually usable
-- by a given class at all. This does NOT gate what gets suggested by
-- itself -- IsWeaponTypeAllowed below still does that, independently of
-- whatever the player later does with the checkbox -- it's only used to
-- pick each row's initial checked state (unusable = off by default, e.g. a
-- Paladin starts with every ranged weapon type unchecked) and to recompute
-- that same state on demand via the filter panel's "Usable Only" button.
function EverGear:IsWeaponFilterKeyUsable(filterKey, classToken)
    local baseType = filterKey:match("^(.-):[12]h$") or filterKey
    local oneHandOnly = CLASS_ONE_HAND_ONLY[classToken]
    if oneHandOnly and oneHandOnly[baseType] and filterKey:match(":2h$") then return false end
    if baseType == "shield" then
        return CLASS_CAN_USE_SHIELD[classToken] == true
    end
    if baseType == "offhand" then
        return true  -- orb-style items -- see IsWeaponTypeAllowed below
    end
    if RELIC_CLASS[baseType] then
        return RELIC_CLASS[baseType] == classToken
    end
    local whitelist = CLASS_USABLE_WEAPON_TYPES[classToken]
    return whitelist ~= nil and whitelist[baseType] == true
end

-- Tools that go in a weapon slot but have nothing to do with combat (mining pick, skinning
-- knife-style tools, fishing poles...). "tool" is one catch-all type for all of them, and
-- they are never suggested as an upgrade to anyone.
local NON_COMBAT_WEAPON_TYPES = { tool = true, ["fishing pole"] = true }

local function IsWeaponTypeAllowed(item, classToken)
    if not item.weaponType then return true end  -- not a weapon/shield
    if NON_COMBAT_WEAPON_TYPES[item.weaponType] then return false end
    local oneHandOnly = CLASS_ONE_HAND_ONLY[classToken]
    if item.isTwoHand and oneHandOnly and oneHandOnly[item.weaponType] then return false end
    if item.weaponType == "shield" then
        return CLASS_CAN_USE_SHIELD[classToken] == true
    end
    if RELIC_CLASS[item.weaponType] then
        return RELIC_CLASS[item.weaponType] == classToken
    end
    if item.weaponType == "offhand" then
        -- An orb-style held-in-off-hand item (Orb, tome, etc) --
        -- not gated by CLASS_USABLE_WEAPON_TYPES at all, since that table is
        -- only ever populated with real weapon subtypes and has no "offhand"
        -- key for any class -- treating it like the others would hide these
        -- items from EVERY class. The real per-class restriction for these
        -- (a Warlock-only Orb, say) lives in the source data's dropped
        -- other_stats.classes field, which the converter doesn't thread
        -- through yet -- a known gap, not something this filter should mask.
        return true
    end
    local whitelist = CLASS_USABLE_WEAPON_TYPES[classToken]
    if not whitelist then return true end
    return whitelist[item.weaponType] == true
end

-- Client item class/subclass -> this addon's weaponType/armorType, for items
-- the data files don't have (anything Alt-clicked in the game).
local WEAPON_SUBCLASS_TYPES = {
    [0] = "axe", [1] = "axe", [2] = "bow", [3] = "gun", [4] = "mace", [5] = "mace",
    [6] = "polearm", [7] = "sword", [8] = "sword", [10] = "staff", [13] = "fist weapon",
    [14] = "tool", [15] = "dagger", [16] = "thrown", [18] = "crossbow", [19] = "wand", [20] = "fishing pole",
}
local ARMOR_SUBCLASS_TYPES = { [1] = "Cloth", [2] = "Leather", [3] = "Mail", [4] = "Plate" }
-- Armor subclasses: 9 (Totems) and 11 (Relic) are both the Shaman's "Relic" type.
local RELIC_SUBCLASS_TYPES = { [7] = "libram", [8] = "idol", [9] = "relic", [11] = "relic" }

local function ItemFromClientInfo(itemId)
    local getInfo = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    if not getInfo then return nil end
    local _, _, _, _, _, classID, subclassID = getInfo(itemId)
    if classID == 2 then
        return { weaponType = WEAPON_SUBCLASS_TYPES[subclassID] }
    elseif classID == 4 then
        if subclassID == 6 then return { weaponType = "shield" } end
        if RELIC_SUBCLASS_TYPES[subclassID] then
            return { weaponType = RELIC_SUBCLASS_TYPES[subclassID] }
        end
        return { armorType = ARMOR_SUBCLASS_TYPES[subclassID] }
    end
    return nil
end

-- Whether this character's class can use an item at all -- for the wanted
-- list and gear sets. Those are plans, so the level-40 mail/plate unlock
-- isn't held against it. Returns false plus the client's item subtype (e.g.
-- "Wands") for the message, when it's known.
function EverGear:CanPlayerUseItem(itemId)
    -- Shirts and tabards: any class can wear them.
    if self:GetCosmetic(itemId) then return true end
    local getInstant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    local equipLoc = getInstant and select(4, getInstant(itemId))
    if equipLoc == "INVTYPE_BODY" or equipLoc == "INVTYPE_TABARD" then return true end
    local classToken = self:GetPlayerInfo().classToken
    local item = self:GetItem(itemId) or ItemFromClientInfo(itemId)
    if not (item and classToken) then return true end
    if IsClassAllowed(item, classToken) and IsWeaponTypeAllowed(item, classToken)
        and IsArmorTypeAllowed(item, classToken, ARMOR_PROFICIENCY_UNLOCK_LEVEL) then
        return true
    end
    local getInfo = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    local subType = getInfo and select(3, getInfo(itemId))
    return false, subType
end

-- ===== Public interface =====

-- The Filters window's settings (Filters.lua), shared by Suggested Upgrades and the Gear
-- Sets item picker (GetWearableItemsForSlot below) so both hide the same
-- things. The source-type checkboxes (Quest / Vendor / ...) aren't in here:
-- Suggested Upgrades applies those in UI.lua, after this, so a slot whose
-- upgrades are all hidden by them can show "--" instead of "BIS".
--
-- * Rarity (charDB.qualityFilter[quality] == false hides that quality, Filters.lua)
-- * Weapon types (EverGearDB.weaponTypeFilter[key] == false hides that type,
--   UI.lua's weapon-type filter panel): player-chosen opt-outs, e.g. a tank
--   who never wants two-handers suggested even though their class/spec can
--   use them. Off by default; a key missing from the table (never touched,
--   or a type this class/spec hasn't seen before) means "shown".
-- * Professions (professionFilter[profName] == false): hides that
--   profession's crafted items (only source.type == "craft" items that name
--   a profession -- drops, quests and vendor items are never touched).
-- * "BoE only" per profession (professionBoEOnly[profName] == true, same
--   panel): for browsing a profession the player doesn't have, so only pieces
--   they could buy or trade for show. item.bindType == "BoE" is required
--   exactly -- an unconfirmed item (bindType nil, see Constants.lua) is left
--   out rather than assumed BoE.
-- * Zones (zoneFilter[zoneName] == false): hides everything sourced from that
--   zone or dungeon. Items with no source.zone (crafted, world drops from all
--   over) are never hidden by it. ignoreZone skips this one, for the Upgrades
--   by Zone window, where the zone is picked on purpose.
-- * PvP honor gear (source.type == "pvp", the Filters window's PvP source):
--   hidden altogether with PvP unticked (charDB.pvpFilter.hidden), and by
--   default an item needing a higher PvP rank than the character has is
--   hidden too (charDB.pvpFilter.ignoreRank turns that off).
-- * Reputation gear (source.type == "reputation", the Filters window's
--   Reputation source): by default an item needing a higher standing with its faction
--   than the character has is hidden (charDB.reputationFilter.ignoreStanding
--   turns that off), and a faction the player turned off in the list
--   (charDB.reputationFilter.hiddenFactions[repFactionId]) is hidden whatever
--   the standing. Battleground reputation gear (source.battleground) is
--   also hidden with the PvP source unticked; other reputation
--   vendors (Booty Bay, ...) aren't PvP and stay.
-- * The profession skill cap (EverGear.PROFESSION_SKILL_CAP, 225 in the beta, none
--   now): a crafted item whose recipe needs more skill than the cap can't be made
--   by anyone, so it's never shown, whatever the filters say.
-- PvP rank names by faction, indexed by rank number (1-14).
EverGear.PVP_RANK_NAMES = {
    Alliance = { "Private", "Corporal", "Sergeant", "Master Sergeant", "Sergeant Major", "Knight",
        "Knight-Lieutenant", "Knight-Captain", "Knight-Champion", "Lieutenant Commander", "Commander",
        "Marshal", "Field Marshal", "Grand Marshal" },
    Horde = { "Scout", "Grunt", "Sergeant", "Senior Sergeant", "First Sergeant", "Stone Guard",
        "Blood Guard", "Legionnaire", "Centurion", "Champion", "Lieutenant General", "General",
        "Warlord", "High Warlord" },
}

-- The name of a rank number for the player's faction, nil for 0 or an unknown faction.
function EverGear:GetPvPRankName(rank)
    local names = self.PVP_RANK_NAMES[UnitFactionGroup and UnitFactionGroup("player") or ""]
    return names and names[rank] or nil
end

-- The rank set with the Filters window's slider (charDB.pvpFilter.rank), or
-- nil when it follows the game. Set it to nil to go back to the game's rank.
function EverGear:SetChosenPvPRank(rank)
    local db = self:GetCharDB()
    db.pvpFilter = db.pvpFilter or {}
    db.pvpFilter.rank = rank and math.max(0, math.min(14, math.floor(rank))) or nil
end

function EverGear:GetChosenPvPRank()
    local pvpFilter = self:GetCharDB().pvpFilter
    return pvpFilter and tonumber(pvpFilter.rank) or nil
end

-- The character's PvP rank number (0 = none, 1 = Private / Scout ... 14 =
-- Grand Marshal / High Warlord) and its name: the one chosen with the
-- Filters window's slider if there is one, otherwise the game's.
function EverGear:GetPlayerPvPRank()
    local chosen = self:GetChosenPvPRank()
    if chosen then return chosen, self:GetPvPRankName(chosen) end
    local rankId = UnitPVPRank and UnitPVPRank("player")
    -- Retail-style clients number ranks 5-18 and GetPVPRankInfo turns that
    -- into 1-14. Some clients may hand back 1-14 straight away (GetPVPRankInfo
    -- then has nothing for it), so accept that too.
    if rankId and rankId > 0 then
        local name, number
        if GetPVPRankInfo then name, number = GetPVPRankInfo(rankId) end
        number = tonumber(number)
        if number and number > 0 then return number, name end
        if rankId <= 14 then return rankId, self:GetPvPRankName(rankId) end
        if rankId <= 18 then return rankId - 4, self:GetPvPRankName(rankId - 4) end
    end
    -- Last resort: the rank title in front of the player's name ("Scout Bob").
    -- Matched without regard to case; longer titles are tried first so
    -- "Sergeant Major" isn't read as "Sergeant".
    local titled = UnitPVPName and UnitPVPName("player")
    local names = self.PVP_RANK_NAMES[UnitFactionGroup and UnitFactionGroup("player") or ""]
    if titled and names then
        titled = titled:lower()
        local best, bestLength = nil, 0
        for number, rankName in ipairs(names) do
            local prefix = rankName:lower() .. " "
            if titled:sub(1, #prefix) == prefix and #prefix > bestLength then
                best, bestLength = number, #prefix
            end
        end
        if best then return best, names[best] end
    end
    return 0, nil
end

-- Reputation standings, as the game numbers them (GetFactionInfoByID's
-- standingID): 4 = Neutral ... 8 = Exalted.
EverGear.STANDING_IDS = { Neutral = 4, Friendly = 5, Honored = 6, Revered = 7, Exalted = 8 }

-- The character's standing with a faction (standingID, see above), from the
-- game. A faction the character hasn't met yet counts as Neutral.
function EverGear:GetPlayerStanding(factionId)
    if not factionId then return 4 end
    local standingId
    if GetFactionInfoByID then
        standingId = select(3, GetFactionInfoByID(factionId))
    elseif C_Reputation and C_Reputation.GetFactionDataByID then
        local data = C_Reputation.GetFactionDataByID(factionId)
        standingId = data and data.reaction
    end
    return tonumber(standingId) or 4
end

local function PassesFilterPanels(self, item, charDB, ignoreZone, playerInfo)
    -- Unconfirmed items: one the game doesn't have is never suggested; one it
    -- has is a normal item (LiveItems.lua); one it hasn't answered for yet
    -- follows "Show unconfirmed items".
    if item.unverified then
        local state = self.GetUnconfirmedState and self:GetUnconfirmedState(item)
        if state == "missing" then return false end
        if state ~= "live" and (charDB.filters or {}).unconfirmed == false then return false end
    end
    local filterKey = self:GetWeaponFilterKey(item)
    if filterKey and (charDB.weaponTypeFilter or {})[filterKey] == false then return false end
    -- Rarity tab: an unticked quality hides its items. The quality in our data
    -- when it has one; otherwise what the game says (once the client has the
    -- item cached -- the UI refreshes when it arrives). Unknown, or gray, is
    -- never hidden.
    local qualityFilter = charDB.qualityFilter
    if qualityFilter and next(qualityFilter) then
        local quality = item.quality
        if not quality then
            quality = self.GetItemQuality and self.GetItemQuality(item.id)
        end
        if quality and qualityFilter[quality] == false then return false end
    end
    local profession = item.source and item.source.type == "craft" and item.source.profession
    if profession then
        local cap = self.PROFESSION_SKILL_CAP
        if cap and (item.source.skill or 0) > cap then return false end
        if (charDB.professionFilter or {})[profession] == false then return false end
        if (charDB.professionBoEOnly or {})[profession] and item.bindType ~= "BoE" then return false end
    end
    if item.source and item.source.type == "pvp" then
        local pvpFilter = charDB.pvpFilter or {}
        if pvpFilter.hidden then return false end
        if item.source.rank and not pvpFilter.ignoreRank and item.source.rank > self:GetPlayerPvPRank() then
            return false
        end
    end
    if item.source and item.source.type == "reputation" then
        local pvpFilter = charDB.pvpFilter or {}
        if pvpFilter.hidden and item.source.battleground then return false end
        local reputationFilter = charDB.reputationFilter or {}
        local _, repFactionId = self:GetRepRequirement(item.source, (playerInfo or self:GetPlayerInfo()).faction)
        if (reputationFilter.hiddenFactions or {})[repFactionId] then return false end
        local needed = self.STANDING_IDS[item.source.standing]
        local ignoreStanding = reputationFilter.ignoreStanding
        if needed and not ignoreStanding and needed > self:GetPlayerStanding(repFactionId) then
            return false
        end
    end
    -- Hidden only when every place this character could get it from is
    -- unticked (a vendor item can have vendors in several zones).
    if not ignoreZone then
        local zoneFilter = charDB.zoneFilter or {}
        -- The zones an item can come from do not change while playing; they are worked out once
        -- per item (and faction) instead of building new tables on every refresh.
        local faction = (playerInfo or self:GetPlayerInfo()).faction
        local zones = item.zoneCache
        if not zones or item.zoneCacheFaction ~= (faction or false) then
            zones = self:GetSourceZones(item, faction)
            item.zoneCache, item.zoneCacheFaction = zones, faction or false
        end
        if #zones > 0 then
            local anyShown = false
            for _, zone in ipairs(zones) do
                if zoneFilter[zone] ~= false then anyShown = true break end
            end
            if not anyShown then return false end
        end
    end
    return true
end

-- Returns (candidates, currentScore) for a REAL slot token:
--   candidates   = a list of { item = <item>, score = <number> }, best first,
--                  restricted to the player's level, class-usable armor/
--                  weapon types, and only items that beat currentScore.
--   currentScore = the score of whatever is currently equipped in that slot
--                  (0 if the slot is empty).
-- options (optional): { ignoreZoneFilter = true } for the Upgrades by Zone
-- view, where the zone is picked on purpose even if the zone filter hides it.
function EverGear:GetUpgradesForSlot(realSlotToken, equippedItemLink, options)
    local playerInfo = self:GetPlayerInfo()
    local charDB = self:GetCharDB()
    local profile = GetScoringProfile(playerInfo.classToken, charDB.spec)

    -- Look-ahead: show items up to the slider's chosen level (set via UI.lua's
    -- slider, player's current level - 30). EverGearDB.lookaheadLevel is an
    -- ABSOLUTE target level, not a delta -- UI.lua keeps it clamped to at
    -- least the player's current level, but never below it here either in
    -- case that sync hasn't run yet (e.g. right after a level-up). This only
    -- widens the minLevel filter below -- it doesn't change scoring or
    -- class/weapon usability.
    local effectiveLevel = math.max(playerInfo.level, charDB.lookaheadLevel or playerInfo.level)

    local equippedItemId = self:GetItemIDFromLink(equippedItemLink)
    -- Prefer our own extracted data over the live API when we have it for the
    -- equipped item -- GetItemStats() isn't reliable for stats granted via an
    -- on-equip spell aura, which can silently undervalue an equipped item
    -- that uses one. Falls back to a live read for anything not in our (still
    -- very small) database yet, which is the common case for now.
    local equippedStats, equippedArmor, equippedDPS
    local equippedData = equippedItemId and self:GetItem(equippedItemId)
    if equippedData then
        equippedStats, equippedArmor, equippedDPS = equippedData.stats, (equippedData.stats and equippedData.stats.ARMOR) or 0, (equippedData.stats and equippedData.stats.WEAPON_DPS) or 0
    else
        equippedStats, equippedArmor, equippedDPS = NormalizeLiveStats(equippedItemLink)
    end
    local isRangedSlot = (realSlotToken == "RangedSlot")
    local currentScore = ScoreItem(equippedStats, profile, equippedArmor, equippedDPS, isRangedSlot)
    if isRangedSlot then currentScore = currentScore + RelicScore(playerInfo.classToken, charDB.spec, equippedItemId) end
    local worn = WornItemNames(self)
    local equippedName = equippedItemLink and equippedItemLink:match("%[(.-)%]")

    -- A Tank spec whose class can wield a shield (Protection Warrior/Paladin) is
    -- meant to hold a shield in the off-hand. Off-hand-only WEAPONS (e.g. Shoni's
    -- Disarming Tool) share SecondaryHandSlot with shields, and their raw stats can
    -- outscore a shield, so they must never be offered as a "swap" for a shield
    -- there. Orb-style "offhand" items and shields themselves are untouched.
    local tankShieldOnly = false
    if realSlotToken == "SecondaryHandSlot"
        and CLASS_CAN_USE_SHIELD[playerInfo.classToken]
        and self:GetRoleForSpec(playerInfo.classToken, charDB.spec) == "Tank" then
        tankShieldOnly = true
    end

    local candidates = {}
    for _, item in ipairs(self:GetItemsForSlot(realSlotToken)) do
        local itemFaction = item.source and item.source.faction
        -- Faction-locked quest rewards (item.source.faction) are only ever
        -- obtainable by that faction -- skip them for the other one entirely
        -- rather than suggesting an "upgrade" the player can never get. If
        -- the player's own faction can't be read for some reason, don't
        -- filter (better to over-show than silently hide real options).
        -- An item BOTH factions can obtain (just via two differently-named
        -- quests -- source.questByFaction, see GetSourceSummary below) has
        -- no source.faction at all, so it's never caught by this filter in
        -- the first place -- nothing extra to do here for that case.
        local factionAllowed = (not itemFaction) or (not playerInfo.faction) or itemFaction == playerInfo.faction
        -- A vendor item only the other faction's vendors sell is out too.
        factionAllowed = factionAllowed and self:IsSourceAvailableToFaction(item, playerInfo.faction)

        -- A quest reward can't be had before the quest can be picked up, even
        -- when the item itself has no level requirement (most rewards don't):
        -- source.minLevel is the quest's required level.
        local requiredLevel = math.max(item.minLevel or 0, (item.source and item.source.minLevel) or 0)

        if item.id ~= equippedItemId
            and requiredLevel <= effectiveLevel
            and IsArmorTypeAllowed(item, playerInfo.classToken, effectiveLevel)
            and IsWeaponTypeAllowed(item, playerInfo.classToken)
            and IsClassAllowed(item, playerInfo.classToken)
            and factionAllowed
            and PassesFilterPanels(self, item, charDB, options and options.ignoreZoneFilter, playerInfo)
            and not (tankShieldOnly and item.weaponType and item.weaponType ~= "shield" and item.weaponType ~= "offhand")
        then
            local armorValue = (item.stats and item.stats.ARMOR) or 0
            local dpsValue = (item.stats and item.stats.WEAPON_DPS) or 0
            local itemScore = ScoreItem(item.stats, profile, armorValue, dpsValue, isRangedSlot)
            if isRangedSlot then itemScore = itemScore + RelicScore(playerInfo.classToken, charDB.spec, item.id) end
            local setDelta, setNotes = SetBonusDelta(self, profile, worn, equippedName, equippedItemId, item)
            local score = itemScore + setDelta
            if score > currentScore then
                table.insert(candidates, {
                    item = item, score = score, requiredLevel = requiredLevel,
                    itemScore = itemScore, setDelta = setDelta, setNotes = setNotes,
                })
            end
        end
    end

    -- Best score first. The panel shows the gain rounded to a whole number, so
    -- items that show the same gain are ordered by the level they need, highest
    -- first (a higher-level item is the better pick at the same worth), then
    -- by exact score and item id so the order is stable.
    table.sort(candidates, function(a, b)
        local ra = math.floor(a.score - currentScore + 0.5)
        local rb = math.floor(b.score - currentScore + 0.5)
        if ra ~= rb then return ra > rb end
        if a.requiredLevel ~= b.requiredLevel then return a.requiredLevel > b.requiredLevel end
        if a.score ~= b.score then return a.score > b.score end
        return a.item.id < b.item.id
    end)
    return candidates, currentScore
end

-- Every item in the addon's data this character could wear in a REAL slot,
-- scored with the active EP profile, best first: { { item, score,
-- requiredLevel }, ... }. Used by the Gear Sets item picker. It follows the
-- same filters as Suggested Upgrades (class / armor type / weapon type /
-- faction, the source-type checkboxes and the weapon, profession and zone
-- filter panels), but not the look-ahead level or what's equipped, since sets
-- are for planning. maxLevel (optional) leaves out items that need a higher
-- level.
function EverGear:GetWearableItemsForSlot(realSlotToken, maxLevel)
    local playerInfo = self:GetPlayerInfo()
    local charDB = self:GetCharDB()
    local profile = GetScoringProfile(playerInfo.classToken, charDB.spec)
    local sourceFilters = charDB.filters or {}
    local isRangedSlot = (realSlotToken == "RangedSlot")
    local results = {}
    for _, item in ipairs(self:GetItemsForSlot(realSlotToken)) do
        local itemFaction = item.source and item.source.faction
        local requiredLevel = math.max(item.minLevel or 0, (item.source and item.source.minLevel) or 0)
        -- Armor proficiencies (mail/plate) unlock with level, so check them at
        -- the level the item needs, not the character's current one.
        local proficiencyLevel = math.max(requiredLevel, playerInfo.level or 1)
        if (not maxLevel or requiredLevel <= maxLevel)
            and ((not itemFaction) or (not playerInfo.faction) or itemFaction == playerInfo.faction)
            and self:IsSourceAvailableToFaction(item, playerInfo.faction)
            and IsArmorTypeAllowed(item, playerInfo.classToken, proficiencyLevel)
            and IsWeaponTypeAllowed(item, playerInfo.classToken)
            and IsClassAllowed(item, playerInfo.classToken)
            and self:IsSourceTypeEnabled(item, sourceFilters)
            and PassesFilterPanels(self, item, charDB, nil, playerInfo)
        then
            local stats = item.stats
            local score = ScoreItem(stats, profile, (stats and stats.ARMOR) or 0, (stats and stats.WEAPON_DPS) or 0, isRangedSlot)
            if isRangedSlot then score = score + RelicScore(playerInfo.classToken, charDB.spec, item.id) end
            table.insert(results, { item = item, score = score, requiredLevel = requiredLevel })
        end
    end
    table.sort(results, function(a, b)
        if a.score ~= b.score then return a.score > b.score end
        return a.item.id < b.item.id
    end)
    return results
end

-- EP score of one item (id or link) in a REAL slot, with the active profile:
-- the addon's own data when it has the item, the item's live stats
-- otherwise. 0 for no item. Used by the Gear Sets picker for its gain column.
function EverGear:ScoreItemForSlot(itemIdOrLink, realSlotToken)
    if not itemIdOrLink then return 0 end
    local playerInfo = self:GetPlayerInfo()
    local profile = GetScoringProfile(playerInfo.classToken, self:GetCharDB().spec)
    local itemId = type(itemIdOrLink) == "number" and itemIdOrLink or self:GetItemIDFromLink(itemIdOrLink)
    local data = itemId and self:GetItem(itemId)
    local stats, armor, dps
    if data then
        stats = data.stats
        armor, dps = (stats and stats.ARMOR) or 0, (stats and stats.WEAPON_DPS) or 0
    else
        local link = type(itemIdOrLink) == "string" and itemIdOrLink or ("item:" .. itemId)
        stats, armor, dps = NormalizeLiveStats(link)
    end
    local score = ScoreItem(stats, profile, armor or 0, dps or 0, realSlotToken == "RangedSlot")
    if realSlotToken == "RangedSlot" then
        score = score + RelicScore(playerInfo.classToken, self:GetCharDB().spec, itemId)
    end
    return score
end

-- EP score of a bare stat bundle (not an item) with the active profile, plus
-- armor and extra weapon DPS. Used for enchants (Enchants.lua).
function EverGear:ScoreStats(stats, armor, dps, isRanged)
    local playerInfo = self:GetPlayerInfo()
    local profile = GetScoringProfile(playerInfo.classToken, self:GetCharDB().spec)
    return ScoreItem(stats, profile, armor or 0, dps or 0, isRanged)
end

-- (stats, armor, dps) read live from an item link, for items the addon's data
-- doesn't have. Enchants.lua uses it for a weapon's speed.
function EverGear:ReadLiveItemStats(itemLink)
    return NormalizeLiveStats(itemLink)
end

-- Every upgrade from one zone or dungeon, across all slots, best gain first:
-- { { item, slotToken, gain }, ... }. Uses the same rules as the main
-- window's Suggested Upgrades (level / look-ahead, class, faction, source /
-- weapon / profession filters) except the zone filter. An item that fits two
-- slots (rings, trinkets) is listed once, for the slot where it gains most.
function EverGear:GetUpgradesForZone(zoneName)
    local sourceFilters = self:GetCharDB().filters or {}
    local best = {}
    for _, slotToken in ipairs(self.EQUIP_SLOTS) do
        local candidates, currentScore = self:GetUpgradesForSlot(slotToken, self:GetEquippedItemLink(slotToken), { ignoreZoneFilter = true })
        for _, candidate in ipairs(candidates) do
            local item = candidate.item
            if (EverGear.ZoneListHas(self:GetSourceZones(item, self:GetPlayerInfo().faction), zoneName)
                or self:IsSoldByCurrencyVendor(item, zoneName))
                and self:IsSourceTypeEnabled(item, sourceFilters) then
                local gain = candidate.score - (currentScore or 0)
                if not best[item.id] or gain > best[item.id].gain then
                    best[item.id] = { item = item, slotToken = slotToken, gain = gain }
                end
            end
        end
    end
    local list = {}
    for _, entry in pairs(best) do table.insert(list, entry) end
    table.sort(list, function(a, b)
        if a.gain ~= b.gain then return a.gain > b.gain end
        return a.item.id < b.item.id
    end)
    return list
end

-- Human-readable one-liner for where an item comes from, used in the detail
-- panel and in tooltips. Reads item.source (see Constants.lua for the shape).
local function SingleSourceSummary(self, item, source)
    if not source then return "Unknown source" end

    if source.type == "quest" then
        -- Mirrors the dungeonDrop "Zone (Boss)" format below so both source
        -- types read the same way at a glance -- zone first (where to go),
        -- then what to do there.
        local questName = source.quest or "Unknown quest"
        -- Some quests are offered to both factions for the identical reward,
        -- just under two different quest names (e.g. Gnomeregan's "The Grand
        -- Betrayal" for Alliance / "Rig Wars" for Horde) -- see schema.md's
        -- questByFaction. These items are never faction-filtered (no
        -- source.faction), so show whichever name the VIEWER would actually
        -- see in their own quest log, falling back to the generic "quest"
        -- name above if their faction can't be read for some reason.
        if source.questByFaction then
            local playerFaction = self:GetPlayerInfo().faction
            questName = (playerFaction and source.questByFaction[playerFaction]) or questName
        end
        local questZone = self:GetSourceZone(source, self:GetPlayerInfo().faction)
        if questZone then
            return questZone .. " (Quest: " .. questName .. ")"
        end
        return "Quest: " .. questName
    elseif source.type == "dungeonDrop" or source.type == "raidDrop" then
        if source.boss then
            -- source.rare: the boss is a rare spawn, so don't count on it.
            return (source.zone or "Unknown zone") .. " (" .. source.boss .. (source.rare and ", rare spawn" or "") .. ")"
        end
        return source.zone or "Unknown zone"
    elseif source.type == "vendor" then
        -- The most convenient vendor this character can use (see
        -- GetVendorsByPreference), e.g. "Vendor: Nargal Deatheye (The Barrens)
        -- +2 more" when others sell it too; the item's tooltip lists them all.
        if source.vendors then
            local vendors = self:GetVendorsByPreference(item)
            local first = vendors[1]
            if not first then return "Vendor (other faction only)" end
            local text = "Vendor: " .. first.name .. (first.zone and (" (" .. first.zone .. ")") or "")
            if #vendors > 1 then text = text .. " +" .. (#vendors - 1) .. " more" end
            return text
        end
        return "Vendor" .. (source.name and (": " .. source.name) or "")
    elseif source.type == "currencyVendor" then
        -- One NPC selling gear for a special currency, e.g. "Pix Xizzix (Booty Bay) - Tarnished Undermine Real".
        local text = source.name or "Vendor"
        if source.location then text = text .. " (" .. source.location .. ")" end
        if source.currency then text = text .. " - " .. source.currency end
        return text
    elseif source.type == "worldDrop" then
        -- A drop from one named mob (often a rare) names it after the zone:
        -- "World Drop - Teldrassil (Nightscreech)".
        local where = source.zone and (" - " .. source.zone) or ""
        if source.npc then where = where .. " (" .. source.npc .. ")" end
        return "World Drop" .. where
    elseif source.type == "special" then
        -- Not a plain drop/quest/vendor/craft (e.g. made by combining other
        -- items) -- the note says how, in the same "Zone (...)" shape.
        local what = "Special" .. (source.note and (": " .. source.note) or "")
        return source.zone and (source.zone .. " (" .. what .. ")") or what
    elseif source.type == "craft" then
        return "Crafted" .. (source.profession and (" (" .. source.profession .. ")") or "")
    elseif source.type == "pvp" then
        -- e.g. "PvP vendor: Grand Marshal (rank 14)" or "PvP vendor (Honor)".
        if source.rank then
            return "PvP vendor: " .. (source.rankName or "rank") .. " (rank " .. source.rank .. ")"
        end
        return "PvP vendor (Honor)"
    elseif source.type == "reputation" then
        -- e.g. "Arathi Basin: The Defilers - Honored", or for a reputation
        -- vendor "Stranglethorn Vale (Gezzy Gunkgear: Booty Bay - Honored)".
        local repFaction = self:GetRepRequirement(source, self:GetPlayerInfo().faction)
        local what = (repFaction or "Reputation") .. (source.standing and (" - " .. source.standing) or "")
        if source.battleground then return source.battleground .. ": " .. what end
        if source.name then what = source.name .. ": " .. what end
        return source.zone and (source.zone .. " (" .. what .. ")") or what
    end
    return "Unknown source"
end

-- One line for all of an item's sources: the primary, then any altSources
-- (an item that drops from more than one place), separated by " / ".
function EverGear:GetSourceSummary(item)
    local sources = self:GetAllSources(item)
    if #sources == 0 then return "Unknown source" end
    local parts = {}
    for _, source in ipairs(sources) do
        parts[#parts + 1] = SingleSourceSummary(self, item, source)
    end
    return table.concat(parts, " / ")
end

-- Items not seen in WoW Forever yet (item.unverified) get a tag after their
-- source, wherever the source is shown: orange "Unconfirmed" until the game
-- answers, red "Not in WoW Forever" if it doesn't have the item, none once it
-- does (LiveItems.lua).
EverGear.UNCONFIRMED_TAG = "  |cffff9933\194\183 Unconfirmed|r"
EverGear.NOT_IN_GAME_TAG = "  |cffff4040\194\183 Not in WoW Forever|r"
local BaseSourceSummary = EverGear.GetSourceSummary
function EverGear:GetSourceSummary(item)
    local summary = BaseSourceSummary(self, item)
    local state = self.GetUnconfirmedState and self:GetUnconfirmedState(item)
    if state == "pending" then
        summary = summary .. self.UNCONFIRMED_TAG
    elseif state == "missing" then
        summary = summary .. self.NOT_IN_GAME_TAG
    end
    return summary
end
