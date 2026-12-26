-- Unconfirmed items (item.unverified: not seen in WoW Forever yet, above the
-- beta's level cap) are checked against the game while playing. Sources don't
-- change in Forever, only stats, so:
--   * an item the game has: its stats are read from the game's own tooltip
--     (they replace the data's, which stay in item.dataStats for debug mode)
--     and it's shown like any confirmed item, without the Unconfirmed tag;
--   * an item the game doesn't have (not in its item files): left out of
--     suggestions, and tagged "Not in WoW Forever" where it still shows (a
--     gear set or the Wanted list);
--   * until the game answers: tagged Unconfirmed, scored with the data's stats.
-- After login every unconfirmed item is checked a few at a time; items not in
-- the client's cache yet are requested, and GET_ITEM_INFO_RECEIVED finishes
-- them.

EverGear = EverGear or {}

-- Items are checked in short time slices (about this many milliseconds per frame) rather
-- than a fixed count: reading a tooltip costs real time and a lot of short-lived strings,
-- and a few thousand items are unconfirmed.
local SLICE_MS = 1.5
local START_DELAY = 15  -- seconds after login, so the checks do not compete with loading in
local states = {}  -- itemId -> "live" | "missing"; absent while still pending
local queue, queueIndex
local ready, readyIndex = {}, 0  -- items the game has answered for: read before asking for more
local refreshPending = false

local function ItemExists(itemId)
    if C_Item and C_Item.DoesItemExistByID then return C_Item.DoesItemExistByID(itemId) end
    local instant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    return instant ~= nil and instant(itemId) ~= nil
end

-- One window refresh for a burst of answers. A refresh re-scores every item for every slot,
-- so answers that keep arriving share one refresh every few seconds.
local REFRESH_DELAY = 3
local function ScheduleRefresh()
    if refreshPending then return end
    refreshPending = true
    local function run()
        refreshPending = false
        if EverGear.Frame and EverGear.Frame:IsShown() then EverGear:RefreshUI() end
    end
    if C_Timer and C_Timer.After then C_Timer.After(REFRESH_DELAY, run) else run() end
end

-- Reads one unconfirmed item from the game. Returns true once it is settled ("live" or
-- "missing"), false when the client has not loaded the item yet (the caller asks for it).
local function Settle(item)
    if states[item.id] then return true end
    if not ItemExists(item.id) then
        states[item.id] = "missing"
        return true
    end
    local record, reason
    if EverGear.BuildLiveItemRecord then
        record, reason = EverGear:BuildLiveItemRecord("item:" .. item.id, true)
    end
    if record and record.stats then
        item.dataStats = item.dataStats or item.stats
        -- The whole record (tooltip lines and all) is only for the debug report; keeping one
        -- per item is a lot of memory when thousands of items are unconfirmed.
        if EverGearDB and EverGearDB.debugMode then item.liveRecord = record end
        item.stats = record.stats
        -- The game just told us the rarity; no need to ask again later.
        if record.quality and not item.quality then item.quality = record.quality end
        states[item.id] = "live"
        return true
    end
    if reason and reason ~= "uncached" then
        -- The game has it but its tooltip can't be read as gear stats (a
        -- random-suffix item, say): keep the data's stats.
        states[item.id] = "live"
        return true
    end
    return false
end

-- Items the client has not loaded are asked for a few dozen at a time. Asking for thousands at
-- once left most of them unanswered (the client drops or delays that many requests), so they
-- stayed "pending" for the whole session. An unanswered request is repeated after a while.
local MAX_OUTSTANDING = 60
local ANSWER_TIMEOUT = 6   -- seconds before an unanswered request is repeated
local MAX_TRIES = 4
local requested = {}       -- itemId -> time it was asked for
local tries = {}           -- itemId -> how many times it was asked for
local outstanding = 0
local lastSweep = 0

local function Release(itemId)
    if requested[itemId] then
        requested[itemId] = nil
        outstanding = outstanding - 1
    end
end

local checker = CreateFrame("Frame", "EverGearUnconfirmedChecker")
checker:Hide()
checker:SetScript("OnUpdate", function(self)
    local changed = false
    local now = GetTime()
    if now - lastSweep >= 1 then
        lastSweep = now
        for id, askedAt in pairs(requested) do
            if now - askedAt > ANSWER_TIMEOUT then
                Release(id)
                local item = EverGear.Items[id]
                if item and not states[id] and (tries[id] or 0) < MAX_TRIES then queue[#queue + 1] = item end
            end
        end
    end
    local started = debugprofilestop and debugprofilestop() or 0
    repeat
        local answered = ready[readyIndex + 1]
        if answered then
            readyIndex = readyIndex + 1
            ready[readyIndex] = false
            if not states[answered.id] and Settle(answered) then changed = true end
            if readyIndex >= 500 and readyIndex == #ready then ready, readyIndex = {}, 0 end
        else
            local item = queue[queueIndex + 1]
            if not item then
                if outstanding == 0 then
                    self:Hide()
                    EverGear:ScheduleNextRound()
                end
                break
            end
            if states[item.id] or requested[item.id] then
                queueIndex = queueIndex + 1
            elseif Settle(item) then
                queueIndex = queueIndex + 1
                changed = true
            elseif (tries[item.id] or 0) >= MAX_TRIES then
                queueIndex = queueIndex + 1  -- asked often enough; it stays pending
            elseif outstanding >= MAX_OUTSTANDING then
                break  -- wait for answers before asking for more
            else
                queueIndex = queueIndex + 1
                local load = C_Item and C_Item.RequestLoadItemDataByID
                if load then load(item.id) end
                requested[item.id] = now
                tries[item.id] = (tries[item.id] or 0) + 1
                outstanding = outstanding + 1
            end
        end
    until not debugprofilestop or debugprofilestop() - started > SLICE_MS
    if changed then ScheduleRefresh() end
end)

-- The game answers slowly for some items: one that stayed unanswered through its tries is
-- asked for again in a later round, a limited number of times.
local MAX_ROUNDS = 12
local ROUND_DELAY = 20
local rounds, roundScheduled = 0, false
function EverGear:ScheduleNextRound()
    if roundScheduled or rounds >= MAX_ROUNDS or not (C_Timer and C_Timer.After) then return end
    local settled, total = self:GetUnconfirmedProgress()
    if settled >= total then return end
    roundScheduled = true
    C_Timer.After(ROUND_DELAY, function()
        roundScheduled = false
        rounds = rounds + 1
        tries = {}
        self:CheckUnconfirmedItems()
    end)
end

function EverGear:CheckUnconfirmedItems()
    queue, queueIndex = {}, 0
    for _, item in pairs(self.Items) do
        if item.unverified and not states[item.id] then queue[#queue + 1] = item end
    end
    if #queue > 0 then checker:Show() end
end

-- How far the checking has got: settled, still waiting, and the total.
function EverGear:GetUnconfirmedProgress()
    local settled, total = 0, 0
    for _, item in pairs(self.Items) do
        if item.unverified then
            total = total + 1
            if states[item.id] then settled = settled + 1 end
        end
    end
    return settled, total
end

local events = CreateFrame("Frame", "EverGearUnconfirmedEvents")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("GET_ITEM_INFO_RECEIVED")
events:SetScript("OnEvent", function(_, event, itemId, success)
    if event == "PLAYER_LOGIN" then
        if C_Timer and C_Timer.After then
            C_Timer.After(START_DELAY, function() EverGear:CheckUnconfirmedItems() end)
        else
            EverGear:CheckUnconfirmedItems()
        end
        return
    end
    local item = EverGear.Items[itemId]
    if not (item and item.unverified) or states[itemId] then return end
    Release(itemId)
    if success == false then
        states[itemId] = "missing"
        ScheduleRefresh()
    elseif queue then
        -- Thousands of answers can arrive in one burst after the requests; reading a tooltip
        -- for each inside the event would stall a frame, so they join the time-sliced queue.
        ready[#ready + 1] = item
        checker:Show()
    end
end)

-- nil for a confirmed item; "live" (the game has it), "missing" (it doesn't)
-- or "pending" (no answer yet) for an unconfirmed one.
function EverGear:GetUnconfirmedState(item)
    if not item or not item.unverified then return nil end
    return states[item.id] or "pending"
end

-- ===== Debug report =====

-- Every unconfirmed item and what the game said about it, as JSON for the
-- backend, keyed by item id like a capture: "live" items carry the game's
-- record (with _diffs against the data, "ok" or "differs"), "missing" ones
-- aren't in the game. /eg debug unconfirmed shows it.
function EverGear:BuildUnconfirmedReportJSON()
    local out, counts = {}, { ok = 0, differs = 0, missing = 0, pending = 0 }
    for id, item in pairs(self.Items) do
        local state = self:GetUnconfirmedState(item)
        if state then
            local entry
            if state == "live" and item.liveRecord then
                entry = {}
                for k, v in pairs(item.liveRecord) do entry[k] = v end
                local diffs = self.CompareLiveToDatabase and self:CompareLiveToDatabase(item.liveRecord, item) or {}
                entry._status = #diffs > 0 and "differs" or "ok"
                entry._diffs = #diffs > 0 and diffs or nil
                entry._addonStats = item.dataStats
                if entry._status == "ok" then entry._tooltipLines = nil end
            else
                entry = { id = id, name = item.name, _status = (state == "live") and "ok" or state }
            end
            counts[entry._status] = (counts[entry._status] or 0) + 1
            out[tostring(id)] = entry
        end
    end
    out._summary = counts
    return self.JSON.encode(out), counts
end
