-- Custom EP (scoring weight) profiles.
-- ("EP" -- previously called
-- "EQ" in this addon -- is short for the Equipment Points a player's custom
-- scoring weights produce; renamed throughout per user request, user-facing
-- text included.)
--
-- A "profile" is the same shape as one EverGear.SPEC_PROFILES[class][spec]
-- entry:
--   {
--     stats = { STRENGTH = 3.0, AGILITY = 0.3, STAMINA = 1.5, INTELLECT = 0.05, SPIRIT = 0.1 },
--     armorWeight = 0.15,
--     dpsWeight = 3.0,         -- melee weapon DPS (main hand / off hand)
--     rangedDpsWeight = 0,     -- ranged-slot weapon DPS (bow/gun/crossbow/thrown/wand)
--     secondary = { ATTACK_POWER = 0.5, SPELL_DAMAGE = 0, ... },
--   }
-- `stats` always names all 5 main stats explicitly by their real name --
-- there's no more generic "primary stat" field here (removed per user
-- feedback: a profile used to carry a single opaque `primaryStatWeight`
-- applied to whichever stat a hidden per-class/role table picked, which made
-- the editor UI show a "Primary Stat" row with no indication of which real
-- stat it actually weighted). Every spec just lists its own 5 stat weights
-- directly now, so e.g. a Warrior's editor row reads "Strength", not
-- "Primary Stat".
--
-- Every numeric value in here is expected to already be clamped via
-- EverGear:ClampWeight -- callers that accept outside input (the editor UI in
-- a later milestone, JSON import in M2) are responsible for running values
-- through it before they reach the functions below.
--
-- Storage (EverGearDB, account-wide -- NOT per-character, see plan
-- assumption 1): a custom profile tuned on one alt is available to every
-- character of that class.
--   EverGearDB.customProfiles = {
--     [classToken] = {
--       [specName] = {
--         [profileId] = { name = "My Fury Profile", weights = { ... } },
--       },
--     },
--   }
-- The *active* profile choice is per-character (extends the existing
-- charDB.spec pattern): charDB.profileId, "default" or absent meaning the
-- read-only builtin. Switching the spec dropdown (UI.lua, M3) is responsible
-- for resetting charDB.profileId back to "default" -- a profile id from one
-- spec means nothing for another, and this file doesn't second-guess that;
-- it just resolves whatever id it's given against the CURRENT class+spec's
-- own custom-profile table.

EverGear = EverGear or {}
EverGearDB = EverGearDB or {}

local DEFAULT_PROFILE_ID = "default"

-- "Arms Default", "Fury Default", etc. -- per user feedback, a bare
-- "Default" read ambiguously once more than one spec's dropdown/editor list
-- could be open to compare (which spec is THIS "Default"?). specName is
-- already the real display name CLASS_SPECS/the spec dropdown use elsewhere
-- (Upgrades.lua), so no separate humanizing needed here.
local function DefaultProfileName(specName)
    return (specName or "") .. " Default"
end

-- ===== Weight validation =====

-- Rounds to the nearest 0.01 and clamps to [0, 100] -- the single source of
-- truth for "is this a legal weight" used by the (future) editor UI's input
-- filter and by JSON import validation alike, so a value can never sneak in
-- through one path with different rules than the other.
--
-- Was [0, 5] at step 0.1 until the real sixtyupgrades-derived weights
-- arrived (Hunter/Fury/Warrior Protection) with values up to 100 (e.g.
-- HASTE = 100) and 2 decimal places (e.g. CRIT_CHANCE = 28.57) -- that old
-- range/step was an arbitrary UI-slider-friendly number from before any
-- real data existed, not a mechanically meaningful limit (a weight is a
-- multiplier applied to a stat value, not a percentage itself), and it was
-- silently clamping those real weights down to 5 on every read. 100 covers
-- the highest value derived so far with headroom; bump it again if a future
-- class ever needs more.
function EverGear:ClampWeight(value)
    value = tonumber(value)
    if not value then return 0 end
    value = math.floor(value * 100 + 0.5) / 100
    if value < 0 then value = 0 end
    if value > 100 then value = 100 end
    return value
end

-- Weights a player can set in a custom profile for the stats that only apply against one
-- creature type. No builtin profile has them (sixtyupgrades only weighs Beasts, Humanoids and
-- Undead), so they are not in SPEC_PROFILES: the editor adds them, at 0, to a custom profile
-- it opens, and they are saved with the profile once the player sets one.
EverGear.CREATURE_WEIGHT_KEYS = {
    "ATTACK_POWER_VS_DEMONS", "ATTACK_POWER_VS_DRAGONKIN", "ATTACK_POWER_VS_ELEMENTALS",
    "ATTACK_POWER_VS_GIANTS", "SPELL_DAMAGE_VS_DEMONS", "SPELL_DAMAGE_VS_ELEMENTALS",
    "SPELL_DAMAGE_VS_UNDEAD",
}

-- Fills in any of those keys the profile lacks, at 0. Changes `weights` itself, so it is only
-- for a working copy (never a builtin).
function EverGear:AddCreatureWeightKeys(weights)
    weights.secondary = weights.secondary or {}
    for _, key in ipairs(self.CREATURE_WEIGHT_KEYS) do
        if weights.secondary[key] == nil then weights.secondary[key] = 0 end
    end
    return weights
end

-- ===== Internal helpers =====

-- Deep-copies a flat-ish weights table (scalars + stats{}/secondary{} sub-
-- tables -- never anything deeper than that in a profile's shape), running
-- every numeric leaf through ClampWeight so a copy can never carry forward
-- an out-of-range or unrounded value from whatever table it was sourced
-- from (a SPEC_PROFILES entry that predates this clamp, a half-validated
-- JSON import, etc).
local function CloneWeights(source)
    local out = {}
    for key, value in pairs(source or {}) do
        if type(value) == "table" then
            local sub = {}
            for subKey, subValue in pairs(value) do
                if type(subValue) == "number" then
                    sub[subKey] = EverGear:ClampWeight(subValue)
                end
            end
            out[key] = sub
        elseif type(value) == "number" then
            out[key] = EverGear:ClampWeight(value)
        end
    end
    return out
end

-- Merges `overlay`'s keys onto a clone of `base`: scalars overwrite
-- directly, stats{}/secondary{} sub-tables merge key-by-key rather than
-- replacing the whole sub-table wholesale. A key `overlay` doesn't define
-- is left at `base`'s value -- this is what lets CopyProfile move a profile
-- between specs with different stats key sets (plan assumption 6) without
-- ever leaving a key nil: `base` is always the TARGET spec's own builtin
-- defaults, so every key the target actually uses is guaranteed present
-- before `overlay` (the source profile) gets a chance to overwrite any of
-- them.
local function MergeWeightsOnto(base, overlay, classToken)
    local merged = CloneWeights(base)
    for key, value in pairs(overlay or {}) do
        if type(value) == "table" then
            merged[key] = merged[key] or {}
            for subKey, subValue in pairs(value) do
                if type(subValue) == "number" then
                    merged[key][subKey] = EverGear:ClampWeight(subValue)
                end
            end
        elseif type(value) == "number" then
            merged[key] = EverGear:ClampWeight(value)
        end
    end
    -- Profiles saved or exported before DODGE_PARRY_REDUCTION existed have no weight for it.
    -- Merging onto the builtin would give them the builtin's value, which is 0 for a profile
    -- built on a preset that doesn't weight Hit (a Protection Warrior built on Threat, say,
    -- falls back to the Mitigation preset). Derive it from the profile's own Hit weight
    -- instead, the same 1.5x the builtin profiles use. Hunters stay at 0 (ranged).
    local own = overlay and overlay.secondary
    if own and own.DODGE_PARRY_REDUCTION == nil and classToken ~= "HUNTER"
        and type(own.HIT_CHANCE) == "number" and own.HIT_CHANCE > 0 then
        merged.secondary = merged.secondary or {}
        merged.secondary.DODGE_PARRY_REDUCTION = EverGear:ClampWeight(own.HIT_CHANCE * 1.5)
    end
    -- Profiles saved or exported before spell power was scored as spell damage
    -- plus healing (Upgrades.lua's ScoreItem) carry their own SPELL_POWER
    -- weight. It becomes the spell damage weight when that one is 0, so such a
    -- profile scores spell power items as before; either way the key goes, so
    -- the editor doesn't show it.
    local secondary = merged.secondary
    if secondary and secondary.SPELL_POWER then
        if secondary.SPELL_POWER > 0 and (secondary.SPELL_DAMAGE or 0) == 0 then
            secondary.SPELL_DAMAGE = secondary.SPELL_POWER
        end
        secondary.SPELL_POWER = nil
    end
    return merged
end

-- Short, collision-safe-enough id -- profiles are created interactively by
-- one player clicking a button, not machine-generated in bulk, so
-- time()+a random suffix is plenty; no need for a persisted counter.
local function GenerateProfileId()
    return string.format("%x-%x", time(), math.random(0, 0xFFFFFF))
end

local function GetCustomProfileTable(classToken, specName, create)
    EverGearDB.customProfiles = EverGearDB.customProfiles or {}
    local byClass = EverGearDB.customProfiles[classToken]
    if not byClass then
        if not create then return nil end
        byClass = {}
        EverGearDB.customProfiles[classToken] = byClass
    end
    local bySpec = byClass[specName]
    if not bySpec then
        if not create then return nil end
        bySpec = {}
        byClass[specName] = bySpec
    end
    return bySpec
end

-- ===== Builtin (read-only) profile(s) =====

-- Almost every class+spec has exactly one builtin profile (a flat
-- {stats=..., secondary=...} table), but a spec whose single talent tree
-- serves genuinely different goals (Warrior Protection: survive vs generate
-- threat) can instead define SEVERAL named builtin VARIANTS, each a full
-- profile in its own right:
--   Protection = {
--       variants = {
--           { id = "mitigation", name = "Mitigation", profile = {...} },
--           { id = "threat", name = "Threat", profile = {...} },
--       },
--   },
-- The variant's `id` is internal/stable (used in the "default:<id>" profile
-- id below); `name` is what the player sees. The FIRST variant listed is
-- the fallback used wherever older code asks for "the" builtin profile
-- without naming a variant (CopyProfile's merge target, etc.) -- order
-- matters for that reason, not just display order.
local function ResolveBuiltinSource(classToken, specName, profileId)
    local classProfiles = EverGear.SPEC_PROFILES[classToken]
    local source = classProfiles and classProfiles[specName]
    if not source then
        -- Same defensive fallback GetScoringProfile used before this file
        -- existed -- should never trigger (every CLASS_SPECS entry has a
        -- matching SPEC_PROFILES entry), but better a sane default than an
        -- error if the two ever drift apart.
        return EverGear.SPEC_PROFILES.WARRIOR.Arms
    end
    if source.variants then
        local variantId = type(profileId) == "string" and profileId:match("^default:(.+)$")
        for _, variant in ipairs(source.variants) do
            if variant.id == variantId then return variant.profile end
        end
        return source.variants[1].profile  -- no/unrecognized variant id -> first variant
    end
    return source
end

-- True for nil/absent (never-set charDB.profileId), the single-variant
-- "default", or any "default:<variantId>" id -- i.e. anything that refers to
-- a read-only builtin rather than a player-saved custom profile. Every spot
-- that used to compare a profileId to the literal string "default" now goes
-- through this instead, since a multi-variant spec's builtin ids don't look
-- like that bare string any more.
function EverGear:IsBuiltinProfileId(profileId)
    if not profileId or profileId == DEFAULT_PROFILE_ID then return true end
    return type(profileId) == "string" and profileId:sub(1, #DEFAULT_PROFILE_ID + 1) == (DEFAULT_PROFILE_ID .. ":")
end

-- The profileId a spec should fall back to/start from -- "default" for a
-- normal single-profile spec, "default:<firstVariantId>" for a multi-variant
-- one. Used wherever code used to hardcode the literal "default" as a reset
-- target (switching spec, self-healing a stale charDB.profileId, etc).
function EverGear:GetDefaultProfileId(classToken, specName)
    local classProfiles = self.SPEC_PROFILES[classToken]
    local source = classProfiles and classProfiles[specName]
    if source and source.variants then
        return DEFAULT_PROFILE_ID .. ":" .. source.variants[1].id
    end
    return DEFAULT_PROFILE_ID
end

-- Wraps today's EverGear.SPEC_PROFILES lookup (Upgrades.lua), returning a
-- fresh, independent, fully-populated copy rather than the live SPEC_PROFILES
-- table itself -- nothing should ever mutate what this returns, since
-- SPEC_PROFILES is shared, hand-tuned, committed data (plan assumption 2:
-- the builtin is read-only, full stop, not just "undeletable"). `profileId`
-- is optional and only matters for a multi-variant spec (see
-- ResolveBuiltinSource) -- every other caller can omit it exactly like
-- before and gets that spec's one-and-only builtin.
function EverGear:GetBuiltinProfile(classToken, specName, profileId)
    local source = ResolveBuiltinSource(classToken, specName, profileId)
    return {
        stats = CloneWeights(source.stats),
        armorWeight = self:ClampWeight(source.armorWeight),
        dpsWeight = self:ClampWeight(source.dpsWeight),
        -- DPS weight for ranged-slot weapons; a SPEC_PROFILES entry that doesn't set
        -- one scores ranged weapons with dpsWeight, exactly as before the split.
        rangedDpsWeight = self:ClampWeight(source.rangedDpsWeight ~= nil and source.rangedDpsWeight or source.dpsWeight),
        -- Weapon speed/damage-range scoring, beyond raw DPS (see ScoreItem's
        -- comment in Upgrades.lua for what each one means). `or 0` via
        -- ClampWeight(nil) is deliberate: every SPEC_PROFILES entry as of
        -- this writing omits these keys entirely, which this clamps down to
        -- a flatly-irrelevant 0 rather than nil -- no existing profile's
        -- score changes until someone (the editor UI, a future hand-tune of
        -- SPEC_PROFILES) sets one explicitly.
        avgDamageWeight = self:ClampWeight(source.avgDamageWeight),
        maxDamageWeight = self:ClampWeight(source.maxDamageWeight),
        fastWeaponWeight = self:ClampWeight(source.fastWeaponWeight),
        slowWeaponWeight = self:ClampWeight(source.slowWeaponWeight),
        rangedSpeedWeight = self:ClampWeight(source.rangedSpeedWeight),
        secondary = CloneWeights(source.secondary),
    }
end

-- ===== Custom profile CRUD =====

-- Ordered list of every profile selectable for this class+spec: the
-- synthesized builtin(s) first, then custom profiles sorted by name. Shape:
-- { { id = "default", name = "Arms Default", builtin = true }, { id = "...", name = "...", builtin = false }, ... }
-- A multi-variant spec (Warrior Protection) lists ONE builtin entry per
-- variant instead of a single "default" entry -- e.g. "Protection Default
-- (Mitigation)" and "Protection Default (Threat)", ids "default:mitigation"/
-- "default:threat" -- rather than a single blended "Protection Default".
function EverGear:GetProfileList(classToken, specName)
    local list = {}
    local classProfiles = self.SPEC_PROFILES[classToken]
    local specEntry = classProfiles and classProfiles[specName]
    if specEntry and specEntry.variants then
        for _, variant in ipairs(specEntry.variants) do
            table.insert(list, {
                id = DEFAULT_PROFILE_ID .. ":" .. variant.id,
                name = DefaultProfileName(specName) .. " (" .. variant.name .. ")",
                builtin = true,
            })
        end
    else
        table.insert(list, { id = DEFAULT_PROFILE_ID, name = DefaultProfileName(specName), builtin = true })
    end
    local customTable = GetCustomProfileTable(classToken, specName, false)
    if customTable then
        local customList = {}
        for id, entry in pairs(customTable) do
            table.insert(customList, { id = id, name = entry.name, builtin = false })
        end
        table.sort(customList, function(a, b) return a.name < b.name end)
        for _, entry in ipairs(customList) do
            table.insert(list, entry)
        end
    end
    return list
end

-- Raw weights for one profile id (builtin or custom), with no charDB/
-- "active selection" involvement -- used both by GetActiveProfile below and
-- by CopyProfile, which needs to resolve a specific source profile that may
-- not be the one currently active on this character. Returns nil if
-- profileId isn't "default" and doesn't exist in this class+spec's custom
-- table (e.g. deleted from another character since).
function EverGear:GetProfileWeights(classToken, specName, profileId)
    if self:IsBuiltinProfileId(profileId) then
        return self:GetBuiltinProfile(classToken, specName, profileId)
    end
    local customTable = GetCustomProfileTable(classToken, specName, false)
    local entry = customTable and customTable[profileId]
    if not entry then return nil end
    -- Merge onto the builtin defaults (not a bare clone of entry.weights) so
    -- a profile saved before a new stat key existed in SPEC_PROFILES still
    -- scores that key sanely (at the current default) instead of it being
    -- missing/nil in arithmetic -- same safety net CopyProfile relies on.
    return MergeWeightsOnto(self:GetBuiltinProfile(classToken, specName), entry.weights, classToken)
end

-- Makes profileId this character's active profile, and remembers it as the
-- one last used for the current spec (charDB.profileBySpec), so switching
-- back to that spec later picks it again instead of the default.
function EverGear:SetActiveProfileId(profileId)
    local charDB = self:GetCharDB()
    charDB.profileId = profileId
    if charDB.spec then
        charDB.profileBySpec = charDB.profileBySpec or {}
        charDB.profileBySpec[charDB.spec] = profileId
    end
end

-- The profile this character last used for specName, or the spec's default
-- if there isn't one (or it has since been deleted).
function EverGear:GetRememberedProfileId(classToken, specName)
    local charDB = self:GetCharDB()
    local profileId = charDB.profileBySpec and charDB.profileBySpec[specName]
    if profileId and self:GetProfileWeights(classToken, specName, profileId) then
        return profileId
    end
    return self:GetDefaultProfileId(classToken, specName)
end

-- Resolves this CHARACTER's active profile for classToken+specName (reads
-- charDB.profileId). Falls back to -- and self-heals charDB.profileId back
-- to -- the builtin default if the saved id no longer exists (e.g. deleted
-- from a different character sharing this account-wide profile table).
function EverGear:GetActiveProfile(classToken, specName)
    local charDB = self:GetCharDB()
    local profileId = charDB.profileId
    local weights = self:GetProfileWeights(classToken, specName, profileId)
    if not weights then
        local defaultId = self:GetDefaultProfileId(classToken, specName)
        charDB.profileId = defaultId
        weights = self:GetBuiltinProfile(classToken, specName, defaultId)
    end
    return weights
end

-- Creates a new custom profile from a fully-formed weights table (same
-- shape GetBuiltinProfile returns). Callers that build `weights` from
-- partial input (the editor UI, JSON import) should merge onto
-- GetBuiltinProfile(classToken, specName) themselves first -- this function
-- clones/clamps whatever it's given but doesn't fill in missing keys.
-- Returns the new profile's id.
-- Profile names are unique within a class+spec (built-in ones included),
-- ignoring case and outer spaces, so the Profile dropdown never shows two
-- entries that look the same. exceptId lets a profile be "renamed" to its
-- own name.
function EverGear:IsProfileNameTaken(classToken, specName, name, exceptId)
    local wanted = strlower(strtrim(name or ""))
    for _, p in ipairs(self:GetProfileList(classToken, specName)) do
        if p.id ~= exceptId and strlower(strtrim(p.name or "")) == wanted then return true end
    end
    return false
end

local function NameTakenMessage(name)
    return "There's already a profile called \"" .. strtrim(name) .. "\" for this spec."
end

-- Limits: custom profiles per class+spec (built-in ones don't count), and
-- profile name length in characters.
EverGear.MAX_CUSTOM_PROFILES_PER_SPEC = 8
EverGear.MAX_PROFILE_NAME_LENGTH = 30

-- Character count, not bytes, so accented names aren't cut short.
local function NameLength(name)
    return strlenutf8 and strlenutf8(name) or #name
end

function EverGear:CountCustomProfiles(classToken, specName)
    local count = 0
    for _ in pairs(GetCustomProfileTable(classToken, specName, false) or {}) do count = count + 1 end
    return count
end

local function NameTooLongMessage()
    return "Profile names can be at most " .. EverGear.MAX_PROFILE_NAME_LENGTH .. " characters."
end

-- Returns the new profile's id, or nil + a reason string (name taken or too
-- long, or the spec already has the most custom profiles allowed).
function EverGear:CreateCustomProfile(classToken, specName, name, weights)
    if self:CountCustomProfiles(classToken, specName) >= self.MAX_CUSTOM_PROFILES_PER_SPEC then
        return nil, "This spec already has " .. self.MAX_CUSTOM_PROFILES_PER_SPEC .. " custom profiles, the most allowed. Delete one first."
    end
    if NameLength(strtrim(name)) > self.MAX_PROFILE_NAME_LENGTH then
        return nil, NameTooLongMessage()
    end
    if self:IsProfileNameTaken(classToken, specName, name) then
        return nil, NameTakenMessage(name)
    end
    local customTable = GetCustomProfileTable(classToken, specName, true)
    local id = GenerateProfileId()
    customTable[id] = { name = strtrim(name), weights = CloneWeights(weights) }
    return id
end

-- Returns true, or false + a reason string (e.g. for the editor UI to show)
-- on failure. Refuses to delete "default" (plan assumption 2 -- it isn't
-- saved data in the first place, there's nothing TO delete) and silently
-- succeeds on an id that's already gone (nothing left to do).
function EverGear:DeleteCustomProfile(classToken, specName, profileId)
    if self:IsBuiltinProfileId(profileId) then
        return false, "The default profile can't be deleted."
    end
    local customTable = GetCustomProfileTable(classToken, specName, false)
    if customTable then
        customTable[profileId] = nil
    end
    return true
end

function EverGear:RenameCustomProfile(classToken, specName, profileId, newName)
    if self:IsBuiltinProfileId(profileId) then
        return false, "The default profile can't be renamed."
    end
    local customTable = GetCustomProfileTable(classToken, specName, false)
    local entry = customTable and customTable[profileId]
    if not entry then
        return false, "That profile no longer exists."
    end
    if NameLength(strtrim(newName)) > self.MAX_PROFILE_NAME_LENGTH then
        return false, NameTooLongMessage()
    end
    if self:IsProfileNameTaken(classToken, specName, newName, profileId) then
        return false, NameTakenMessage(newName)
    end
    entry.name = strtrim(newName)
    return true
end

-- Overwrites an existing custom profile's weights in place (the editor's
-- Save button, M4) -- refuses "default" for the same reason as above.
function EverGear:SaveCustomProfile(classToken, specName, profileId, weights)
    if self:IsBuiltinProfileId(profileId) then
        return false, "The default profile can't be edited -- duplicate it first."
    end
    local customTable = GetCustomProfileTable(classToken, specName, false)
    local entry = customTable and customTable[profileId]
    if not entry then
        return false, "That profile no longer exists."
    end
    entry.weights = CloneWeights(weights)
    return true
end

-- ===== Cross-spec/cross-class copy (plan assumption 6) =====

-- Copies fromProfileId (class+spec `fromClass`/`fromSpec`) onto a brand new
-- custom profile under `toClass`/`toSpec`, named `newName`. Merge rule: the
-- new profile starts from the TARGET spec's own builtin defaults (so every
-- key the target actually uses -- its own stats set in particular, which
-- can differ from the source spec's -- gets a sane value), then every key
-- the SOURCE profile defines overwrites that. The source doesn't have to be
-- the character's currently-active profile, and the target doesn't have to
-- be the same class -- both are just class+spec+profileId triples resolved
-- independently. Returns the new profile's id, or nil + a reason string if
-- the source profile couldn't be resolved or the name is taken.
function EverGear:CopyProfile(fromClass, fromSpec, fromProfileId, toClass, toSpec, newName)
    local sourceWeights = self:GetProfileWeights(fromClass, fromSpec, fromProfileId)
    if not sourceWeights then
        return nil, "The source profile no longer exists."
    end
    local targetDefaults = self:GetBuiltinProfile(toClass, toSpec)
    local merged = MergeWeightsOnto(targetDefaults, sourceWeights, toClass)
    return self:CreateCustomProfile(toClass, toSpec, newName, merged)
end

-- ===== JSON export / import (M2) =====
-- WoW addons have no filesystem access, so "export to / import from a JSON
-- file" is copy/paste text, not a real file picker -- see plan assumption 3.
-- The UI side (a popup with a selectable/editable multi-line EditBox) is
-- M5; this is just the (de)serialization logic, independently testable
-- without it.

local SCALAR_WEIGHT_KEYS = {
    "armorWeight", "dpsWeight", "rangedDpsWeight",
    "avgDamageWeight", "maxDamageWeight", "fastWeaponWeight", "slowWeaponWeight", "rangedSpeedWeight",
}
local SUBTABLE_WEIGHT_KEYS = { "stats", "secondary" }

-- ===== sixtyupgrades flat JSON =====
-- sixtyupgrades.com's weight export is one flat object of camelCase keys
-- ({ "stamina": 1, "hit": 6.858, "dps": 3.084, ... }), in its own scale. The
-- built-in defaults are stored in that same scale, so converting either way
-- is a plain key rename: no rescaling. A stat the JSON leaves out is an
-- explicit 0 (the same convention the defaults use).
--
-- hit/crit/haste mean the physical stats for melee/ranged specs and the spell
-- stats for caster/healer specs, so those three are mapped per role.
-- "armor" and "armorBonus" are both just Armor in this game (there is one
-- Armor value per item), so both read into armorWeight.
local SU_STATS = {
    strength = "STRENGTH", agility = "AGILITY", stamina = "STAMINA",
    intellect = "INTELLECT", spirit = "SPIRIT",
}
local SU_SECONDARY = {
    attackPower = "ATTACK_POWER", expertise = "DODGE_PARRY_REDUCTION",
    defense = "DEFENSE", dodge = "DODGE_CHANCE",
    spellDamage = "SPELL_DAMAGE", healing = "SPELL_HEALING",
    arcaneDamage = "ARCANE_DAMAGE", fireDamage = "FIRE_DAMAGE", frostDamage = "FROST_DAMAGE",
    natureDamage = "NATURE_DAMAGE", shadowDamage = "SHADOW_DAMAGE", holyDamage = "HOLY_DAMAGE",
    spellPen = "SPELL_PENETRATION", mp5 = "MP5", mana = "MANA_REGEN", health = "HEALTH",
    rangedAttackPower = "RANGED_ATTACK_POWER", parry = "PARRY_CHANCE", blockValue = "BLOCK_VALUE",
}
-- The game has one Hit, one Crit and one Haste stat, and each applies to both
-- spells and melee/ranged attacks. So sixtyupgrades' hit/crit/haste always set
-- the plain stat (what nearly every item grants). Caster and healer specs ALSO
-- set the spell-only variant (the few effects that say "spell"), so those are
-- valued for them; physical specs leave it at 0 so spell-only gear is never
-- suggested to them. Export reads the plain stat, falling back to the spell one.
local SU_RATINGS = {
    hit = { "HIT_CHANCE", "SPELL_HIT_CHANCE" },
    crit = { "CRIT_CHANCE", "SPELL_CRIT_CHANCE" },
    haste = { "HASTE", "SPELL_HASTE" },
}
-- "armor" is listed first so it wins if "armor" and "armorBonus" ever differ.
local SU_SCALARS = {
    { "armor", "armorWeight" }, { "armorBonus", "armorWeight" },
    { "dps", "dpsWeight" }, { "weaponDamage", "avgDamageWeight" },
    { "rangedDps", "rangedDpsWeight" }, { "rangedSpeed", "rangedSpeedWeight" },
    -- Melee weapon speed (per point of speed, so a higher weight prefers a slower weapon).
    { "speed", "slowWeaponWeight" },
}

local function SuUsesSpellStats(classToken, specName)
    local role = EverGear:GetRoleForSpec(classToken, specName)
    return role == "Caster DPS" or role == "Healer"
end

local function IsSixtyUpgradesTable(decoded)
    if decoded.weights ~= nil then return false end
    local function known(key)
        if SU_STATS[key] or SU_SECONDARY[key] or SU_RATINGS[key] or key == "blockValueBonus" then return true end
        for _, pair in ipairs(SU_SCALARS) do if pair[1] == key then return true end end
        return false
    end
    for key in pairs(decoded) do
        if known(key) then return true end
    end
    return false
end

-- sixtyupgrades flat table -> weights for classToken/specName, or nil + error.
-- Second result is a list of keys it didn't recognize (left out of the
-- profile), third a list of notes (e.g. armor/armorBonus disagreeing).
function EverGear:SixtyUpgradesToWeights(su, classToken, specName)
    if not classToken or not specName then
        return nil, "Can't import sixtyupgrades weights without a class and spec."
    end
    -- Every key the target spec has starts at 0 so a stat the JSON omits is 0,
    -- not the old default.
    local base = self:GetBuiltinProfile(classToken, specName)
    local weights = { stats = {}, secondary = { HEALTH = 0 } }
    for key in pairs(base.stats) do weights.stats[key] = 0 end
    for key in pairs(base.secondary) do weights.secondary[key] = 0 end
    for _, key in ipairs(SCALAR_WEIGHT_KEYS) do weights[key] = 0 end

    local spellStats = SuUsesSpellStats(classToken, specName)
    local ignored, notes, seen = {}, {}, {}
    -- "blockValueBonus" is just Block Value (like armorBonus is just Armor);
    -- "blockValue" wins if both are present and differ.
    if su.blockValueBonus ~= nil then
        local copy = {}
        for key, value in pairs(su) do copy[key] = value end
        if copy.blockValue == nil then
            copy.blockValue = su.blockValueBonus
        elseif copy.blockValue ~= su.blockValueBonus then
            notes[#notes + 1] = "\"blockValueBonus\" differs from \"blockValue\"; used \"blockValue\"."
        end
        copy.blockValueBonus = nil
        su = copy
    end
    local keys = {}
    for key in pairs(su) do keys[#keys + 1] = key end
    table.sort(keys)
    for _, key in ipairs(keys) do
        local value = su[key]
        if type(value) ~= "number" then
            return nil, "\"" .. key .. "\" must be a number."
        end
        local clamped = self:ClampWeight(value)
        if SU_STATS[key] then
            weights.stats[SU_STATS[key]] = clamped
        elseif SU_SECONDARY[key] then
            weights.secondary[SU_SECONDARY[key]] = clamped
        elseif SU_RATINGS[key] then
            weights.secondary[SU_RATINGS[key][1]] = clamped
            if spellStats then weights.secondary[SU_RATINGS[key][2]] = clamped end
        else
            local handled = false
            for _, pair in ipairs(SU_SCALARS) do
                if pair[1] == key then
                    handled = true
                    if seen[pair[2]] and weights[pair[2]] ~= clamped then
                        notes[#notes + 1] = "\"" .. key .. "\" differs from \"" .. seen[pair[2]] .. "\"; used \"" .. seen[pair[2]] .. "\"."
                    elseif not seen[pair[2]] then
                        weights[pair[2]] = clamped
                        seen[pair[2]] = key
                    end
                end
            end
            if not handled then ignored[#ignored + 1] = key end
        end
    end
    return weights, ignored, notes
end

-- Weights -> sixtyupgrades flat table. Only non-zero weights are written, as
-- sixtyupgrades does. Anything sixtyupgrades has no key for (ranged weapon
-- DPS, resistances, the per-creature attack power bonuses, ...) is left out;
-- the EverGear format exports those.
function EverGear:WeightsToSixtyUpgrades(weights, classToken, specName)
    local out = {}
    local function put(key, value)
        if type(value) == "number" and value ~= 0 then out[key] = self:ClampWeight(value) end
    end
    for suKey, key in pairs(SU_STATS) do put(suKey, weights.stats and weights.stats[key]) end
    for suKey, key in pairs(SU_SECONDARY) do put(suKey, weights.secondary and weights.secondary[key]) end
    for suKey, keys in pairs(SU_RATINGS) do
        local secondary = weights.secondary or {}
        local value = secondary[keys[1]]
        if type(value) ~= "number" or value == 0 then value = secondary[keys[2]] end
        put(suKey, value)
    end
    if out.blockValue then out.blockValueBonus = out.blockValue end
    put("armor", weights.armorWeight)
    put("armorBonus", weights.armorWeight)
    put("dps", weights.dpsWeight)
    put("weaponDamage", weights.avgDamageWeight)
    put("rangedDps", weights.rangedDpsWeight)
    put("rangedSpeed", weights.rangedSpeedWeight)
    put("speed", weights.slowWeaponWeight)
    return out
end

-- format: "sixtyupgrades" (flat, what sixtyupgrades.com reads) or "evergear"
-- (the full profile, including class/spec/name and every weight).
function EverGear:SerializeProfileAs(format, classToken, specName, profileName, weights)
    if format == "sixtyupgrades" then
        return self.JSON.encode(self:WeightsToSixtyUpgrades(weights, classToken, specName))
    end
    return self:SerializeProfile(classToken, specName, profileName, weights)
end

-- JSON string -> { class, spec, name, weights }. Self-describing (carries
-- the class/spec/name it was exported from) rather than a bare number blob,
-- so an imported profile doesn't need the player to re-specify what it's
-- for. Field order in the output is alphabetical (JSON.lua's encoder sorts
-- object keys) so two exports of the same profile diff cleanly.
function EverGear:SerializeProfile(classToken, specName, profileName, weights)
    return self.JSON.encode({
        class = classToken,
        spec = specName,
        name = profileName,
        weights = weights,
    })
end

-- JSON string -> profileData, errorMessage. profileData is
-- { class, spec, name, weights } with weights containing ONLY the
-- recognized fields (SCALAR_WEIGHT_KEYS / SUBTABLE_WEIGHT_KEYS), every
-- numeric leaf run through ClampWeight. Returns nil + a human-readable
-- message instead of throwing -- callers (the M5 import popup) are
-- expected to show that message inline rather than letting a bad paste
-- produce a Lua error.
--
-- Deliberately permissive about EXTRA top-level fields (an export might
-- pick up e.g. a future "exportedAt" timestamp some day; ignoring unknown
-- keys rather than rejecting the whole import keeps old exports importable
-- after the addon grows new metadata) but strict about the recognized
-- weight fields themselves: if a field is present at all, it must be the
-- right type, or the import is rejected outright rather than silently
-- dropping/zeroing a value the player presumably meant to set.
function EverGear:DeserializeProfile(jsonString, classToken, specName)
    local ok, decoded = pcall(self.JSON.decode, jsonString)
    if not ok then
        return nil, "Couldn't parse that as JSON (" .. tostring(decoded) .. ")."
    end
    if type(decoded) ~= "table" then
        return nil, "Expected a JSON object, not a bare value."
    end
    if IsSixtyUpgradesTable(decoded) then
        local weights, ignored, notes = self:SixtyUpgradesToWeights(decoded, classToken, specName)
        if not weights then return nil, ignored end
        return { weights = weights, ignored = ignored, notes = notes }
    end
    if type(decoded.weights) ~= "table" then
        return nil, "Missing or invalid \"weights\" object."
    end

    local weights = {}
    for _, key in ipairs(SCALAR_WEIGHT_KEYS) do
        local value = decoded.weights[key]
        if value ~= nil then
            if type(value) ~= "number" then
                return nil, "\"" .. key .. "\" must be a number."
            end
            weights[key] = self:ClampWeight(value)
        end
    end
    for _, key in ipairs(SUBTABLE_WEIGHT_KEYS) do
        local sub = decoded.weights[key]
        if sub ~= nil then
            if type(sub) ~= "table" then
                return nil, "\"" .. key .. "\" must be an object."
            end
            local cleanSub = {}
            for subKey, subValue in pairs(sub) do
                if type(subValue) ~= "number" then
                    return nil, "\"" .. key .. "." .. subKey .. "\" must be a number."
                end
                cleanSub[subKey] = self:ClampWeight(subValue)
            end
            weights[key] = cleanSub
        end
    end

    if decoded.class ~= nil and type(decoded.class) ~= "string" then
        return nil, "\"class\" must be a string."
    end
    if decoded.spec ~= nil and type(decoded.spec) ~= "string" then
        return nil, "\"spec\" must be a string."
    end
    if decoded.name ~= nil and type(decoded.name) ~= "string" then
        return nil, "\"name\" must be a string."
    end

    return {
        class = decoded.class,
        spec = decoded.spec,
        name = decoded.name,
        weights = weights,
    }
end

-- Creates a new custom profile for classToken+specName from DESERIALIZED
-- weights (DeserializeProfile's output -- already shape-validated and
-- clamped), merging them onto the TARGET spec's own builtin defaults first --
-- the same merge rule CopyProfile uses (plan assumption 6). This is what
-- makes importing a profile exported from a different class/spec safe: every
-- key the target actually uses (its own `stats`/`secondary` set, which can
-- differ from the exported one) gets a sane value before the imported data
-- overwrites whatever keys it defines, rather than the new profile ending up
-- with gaps. The M5 import popup is the only caller; kept here rather than in
-- ProfileEditor.lua since it's data-layer logic, not UI. Returns the new
-- profile's id.
function EverGear:ImportProfileWeights(classToken, specName, name, weights)
    local merged = MergeWeightsOnto(self:GetBuiltinProfile(classToken, specName), weights, classToken)
    return self:CreateCustomProfile(classToken, specName, name, merged)
end

-- ===== Field layout for the editor UI (M4) =====
-- pairs() iteration order over stats{}/secondary{} is NOT guaranteed
-- stable in Lua, which would make the editor's field grid re-shuffle itself
-- on every reload -- this builds a deterministic, grouped, human-labeled
-- field list instead, generated from whatever keys the profile actually has
-- (not a hand-maintained list -- a new stat key added to SPEC_PROFILES later
-- just shows up here too).

-- The 5 main stats (read from/written to weights.stats -- see each field's
-- explicit `subtable` below) plus armor/weapon-DPS (plain scalars on
-- `weights` itself) all grouped into one "Core" section, per user feedback:
-- these are the numbers people actually tune first, and they belong
-- together rather than split across a "Primary Stat"/"Stamina"/"Off-Stats"
-- set of sections that didn't say which real stat each one was.
local CORE_STAT_FIELDS = {
    { key = "STRENGTH", label = "Strength" },
    { key = "AGILITY", label = "Agility" },
    { key = "STAMINA", label = "Stamina" },
    { key = "INTELLECT", label = "Intellect" },
    { key = "SPIRIT", label = "Spirit" },
}
local CORE_SCALAR_FIELDS = {
    { key = "armorWeight", label = "Armor" },
    { key = "dpsWeight", label = "Melee Weapon DPS" },
    { key = "rangedDpsWeight", label = "Ranged Weapon DPS" },
    { key = "avgDamageWeight", label = "Avg Weapon Damage" },
    { key = "maxDamageWeight", label = "Max Weapon Damage" },
    { key = "fastWeaponWeight", label = "Fast Weapon" },
    { key = "slowWeaponWeight", label = "Slow Weapon" },
    { key = "rangedSpeedWeight", label = "Ranged Weapon Speed" },
}

-- "ATTACK_POWER_VS_UNDEAD" -> "Attack Power Vs Undead". Good enough for
-- display purposes -- this addon has no other source of "pretty" stat names
-- (Constants.lua's FRIENDLY_SLOT_NAMES is slot tokens, not stat keys).
local function HumanizeStatKey(key)
    local words = {}
    for word in key:gmatch("[A-Za-z0-9]+") do
        table.insert(words, word:sub(1, 1):upper() .. word:sub(2):lower())
    end
    return table.concat(words, " ")
end

-- Returns an ordered list of sections for the editor to render:
--   { { title = "Core",
--       fields = { { key, label, subtable = weights.stats (stat rows) or
--                                nil (armor/DPS rows, read off `weights`
--                                itself) }, ... } },
--     { title = "Secondary Stats", fields = {...}, subtable = weights.secondary } }
-- Every field now carries its OWN `subtable` (falling back to the section's,
-- if any) rather than one subtable per whole section -- Core needs that,
-- since its stat rows live in weights.stats but its armor/DPS rows are
-- top-level scalars on `weights` directly.
-- `weights` must be a fully-populated profile table (e.g. from
-- GetBuiltinProfile/GetActiveProfile/GetProfileWeights) -- this only reads
-- its shape, never mutates it.
function EverGear:GetWeightFieldLayout(weights)
    local sections = {}

    local coreFields = {}
    for _, f in ipairs(CORE_STAT_FIELDS) do
        table.insert(coreFields, { key = f.key, label = f.label, subtable = weights.stats })
    end
    for _, f in ipairs(CORE_SCALAR_FIELDS) do
        table.insert(coreFields, { key = f.key, label = f.label })
    end
    table.insert(sections, { title = "Core", fields = coreFields })

    -- Ordered by category (per user feedback) rather than alphabetically --
    -- physical-damage stats first, then spell-damage/caster stats, then
    -- defensive/survivability stats, so a quick scan down the grid roughly
    -- matches "offense, then defense" instead of an arbitrary A-Z jumble.
    -- Alphabetical WITHIN each category (no finer ordering requested yet).
    -- Any key not listed here (a new stat added to SPEC_PROFILES's
    -- `secondary` tables later, say) falls into "Other" at the very bottom
    -- rather than being silently dropped -- same spirit as this whole
    -- function already being generated from whatever keys actually exist
    -- instead of a hand-maintained list.
    -- Resistances sit in their own category, last of all -- per user
    -- feedback, below even "Other" (they used to live inside "Defensive",
    -- but the player wants them dropped to the very bottom of the list
    -- rather than mixed in with mitigation/avoidance stats).
    local SECONDARY_CATEGORY_ORDER = { "Physical Damage", "Spell Damage", "Defensive", "Other", "Resistances" }
    local SECONDARY_STAT_CATEGORY = {
        -- Physical Damage
        ATTACK_POWER = "Physical Damage", RANGED_ATTACK_POWER = "Physical Damage",
        HIT_CHANCE = "Physical Damage", CRIT_CHANCE = "Physical Damage", HASTE = "Physical Damage",
        ARMOR_PENETRATION = "Physical Damage", DODGE_PARRY_REDUCTION = "Physical Damage",
        PHYSICAL_DAMAGE = "Physical Damage", RANGED_HIT_CHANCE = "Physical Damage", WEAPON_DAMAGE_BONUS = "Physical Damage",
        ATTACK_POWER_VS_BEASTS = "Physical Damage",
        ATTACK_POWER_VS_HUMANOIDS = "Physical Damage", ATTACK_POWER_VS_UNDEAD = "Physical Damage",
        ATTACK_POWER_VS_DEMONS = "Physical Damage", ATTACK_POWER_VS_DRAGONKIN = "Physical Damage",
        ATTACK_POWER_VS_ELEMENTALS = "Physical Damage", ATTACK_POWER_VS_GIANTS = "Physical Damage",
        -- Spell Damage (includes healing -- same "caster" stat family, and
        -- MP5, whose entire relevance is feeding spellcasting)
        SPELL_HEALING = "Spell Damage", SPELL_HIT_CHANCE = "Spell Damage",
        SPELL_CRIT_CHANCE = "Spell Damage", SPELL_HASTE = "Spell Damage", MANA_REGEN = "Spell Damage",
        SPELL_PENETRATION = "Spell Damage", SPELL_DAMAGE = "Spell Damage", FIRE_DAMAGE = "Spell Damage",
        SHADOW_DAMAGE = "Spell Damage", ARCANE_DAMAGE = "Spell Damage", FROST_DAMAGE = "Spell Damage",
        NATURE_DAMAGE = "Spell Damage", HOLY_DAMAGE = "Spell Damage", MP5 = "Spell Damage",
        SPELL_DAMAGE_VS_DEMONS = "Spell Damage", SPELL_DAMAGE_VS_ELEMENTALS = "Spell Damage",
        SPELL_DAMAGE_VS_UNDEAD = "Spell Damage",
        -- Defensive (mitigation/avoidance, and HP5/threat reduction --
        -- survivability, not offense; resistances used to live here too,
        -- see "Resistances" below)
        DODGE_CHANCE = "Defensive", PARRY_CHANCE = "Defensive", BLOCK_CHANCE = "Defensive",
        BLOCK_VALUE = "Defensive", DEFENSE = "Defensive",
        MOVEMENT_IMPAIRING_REDUCTION = "Defensive", SPELL_DAMAGE_REDUCTION = "Defensive",
        HP5 = "Defensive", THREAT_REDUCTION = "Defensive", HEALTH = "Defensive",
        -- Resistances (last of all -- see comment on SECONDARY_CATEGORY_ORDER)
        ARCANE_RESISTANCE = "Resistances", FIRE_RESISTANCE = "Resistances", FROST_RESISTANCE = "Resistances",
        NATURE_RESISTANCE = "Resistances", SHADOW_RESISTANCE = "Resistances", HOLY_RESISTANCE = "Resistances",
    }
    local SECONDARY_CATEGORY_RANK = {}
    for i, name in ipairs(SECONDARY_CATEGORY_ORDER) do SECONDARY_CATEGORY_RANK[name] = i end

    local function addSubtableSection(title, subtable)
        local keys = {}
        for k in pairs(subtable or {}) do table.insert(keys, k) end
        table.sort(keys, function(a, b)
            local rankA = SECONDARY_CATEGORY_RANK[SECONDARY_STAT_CATEGORY[a] or "Other"]
            local rankB = SECONDARY_CATEGORY_RANK[SECONDARY_STAT_CATEGORY[b] or "Other"]
            if rankA ~= rankB then return rankA < rankB end
            return a < b
        end)
        local fields = {}
        for _, k in ipairs(keys) do
            table.insert(fields, { key = k, label = HumanizeStatKey(k) })
        end
        table.insert(sections, { title = title, fields = fields, subtable = subtable })
    end

    addSubtableSection("Secondary Stats", weights.secondary)

    return sections
end
