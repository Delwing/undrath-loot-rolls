local _, ns = ...

--------------------------------------------------
-- ROLL SESSIONS
-- One session per open roll (START_LOOT_ROLL), matched to the game's loot history to show
-- everyone's rolls, the leader and the winner. The session / loot history handling follows
-- FlareUI's LootRolls module by Malkkav, itself after ForeverLootRoll by AKIMRX (both MIT).
--------------------------------------------------
local Safe, StateType, ItemID = ns.Safe, ns.StateType, ns.ItemID
local GetTime, tremove, ipairs, pairs, type = GetTime, table.remove, ipairs, pairs, type
local math_max = math.max

local sessions, order = {}, {}   -- rollID -> session; sessions in order of arrival
local bound = {}                  -- "encounter:lootListKey" -> session, or true once forgotten
ns.sessions, ns.order = sessions, order

local RESULT_GRACE = 30   -- seconds after a roll's end to wait for its result
local ITEM_RETRY = 0.25

local function Refresh()
    if ns.Refresh then ns.Refresh() end
end

-- /ulr debug: what happens to each roll, in the chat
local function Debug(fmt, ...)
    if ns.db and ns.db.debug then ns.Print("|cff888888" .. fmt:format(...) .. "|r") end
end
local function Label(s)
    return ("#%s %s"):format(tostring(s.rollID), tostring(s.link or s.name or "?"))
end

local BindAll

local function RemoveQuiet(s)
    sessions[s.rollID] = nil
    for i = #order, 1, -1 do
        if order[i] == s then tremove(order, i) end
    end
    if s.key then bound[s.key] = true end
end

local function Forget(s)
    if sessions[s.rollID] ~= s then return end
    -- the row under the pointer stays until the pointer leaves
    local f = s.frame
    if f and f.session == s and f:IsShown() and f:IsMouseOver() then
        C_Timer.After(1, function() Forget(s) end)
        return
    end
    Debug("forget %s", Label(s))
    RemoveQuiet(s)
    Refresh()
end

-- won or lost: the row leaves after holdTime
function ns.Settle(s)
    if s.settled or s.keep then return end
    s.settled = true
    C_Timer.After(ns.db.holdTime or 6, function() Forget(s) end)
end

local function Finish(s)
    if s.status == "done" then return end
    s.status = "done"
    Debug("done %s: %s", Label(s), s.unknown and "no result" or "result in")
    ns.Settle(s)
end

local function Close(s)
    if s.status ~= "rolling" then return end
    s.status = "waiting"
    if s.pending and s.asked and not s.confirmed and GetTime() >= s.t0 + s.duration - 1 then
        s.pending = nil   -- the "will bind to you" question was never answered
    end
    s.choice = s.choice or s.pending or 0   -- no click: it timed out, a pass
    s.pending = nil
    Debug("close %s: choice %s", Label(s), tostring(s.choice))
    if StaticPopup_Hide then StaticPopup_Hide("CONFIRM_LOOT_ROLL", s.rollID) end
    local rollEnd = math_max(0, s.t0 + s.duration - GetTime())
    C_Timer.After(rollEnd + RESULT_GRACE, function()
        if sessions[s.rollID] == s and s.status == "waiting" then
            s.unknown = true
            Finish(s)
            Refresh()
        end
    end)
    BindAll()
end

local function NewSession(rollID, seconds)
    local s = { rollID = rollID, status = "rolling", t0 = GetTime(), duration = seconds or 60 }
    sessions[rollID] = s
    order[#order + 1] = s
    return s
end

local function ReadItem(s)
    local texture, name, count, quality, bop, canNeed, canGreed, canDisenchant,
        reasonNeed, reasonGreed, reasonDisenchant, _, canTransmog = GetLootRollItemInfo(s.rollID)
    if not name then
        if s.status == "rolling" then
            C_Timer.After(ITEM_RETRY, function()
                if sessions[s.rollID] == s then ReadItem(s) end
            end)
        end
        return
    end
    s.texture, s.name, s.count, s.quality, s.bop = texture, name, count or 1, quality, bop
    s.canNeed, s.canGreed, s.canDisenchant, s.canTransmog = canNeed, canGreed, canDisenchant, canTransmog
    s.reasonNeed, s.reasonGreed, s.reasonDisenchant = reasonNeed, reasonGreed, reasonDisenchant
    s.link = GetLootRollItemLink(s.rollID)
    s.loaded = true
    Debug("item %s", Label(s))
    ns.CheckUpgrade(s)
    BindAll()
    Refresh()
end

--------------------------------------------------
-- Upgrades: Pawn's verdict, when Pawn is loaded (the same check as its bag arrows)
--------------------------------------------------
local UPGRADE_RETRY, UPGRADE_TRIES = 0.25, 40

-- sets s.upgrade to true / false once Pawn knows; nil means "not sure yet" (the item's data is
-- still loading, or Pawn is over its time budget), so ask again shortly while the roll is open
function ns.CheckUpgrade(s, tries)
    tries = tries or 0
    if s.sample or s.upgrade ~= nil or not s.link or not ns.db.markUpgrades then return end
    local IsUpgrade = PawnShouldItemLinkHaveUpgradeArrow
    if type(IsUpgrade) ~= "function" then return end
    local answer
    if PawnIsInitialized then
        local ok, result = pcall(IsUpgrade, s.link, true)   -- true: mind the item's required level
        if ok then answer = result end
    end
    if answer ~= nil then
        s.upgrade = answer and true or false
        Debug("upgrade %s: %s", Label(s), tostring(s.upgrade))
        if s.upgrade then Refresh() end
    elseif tries < UPGRADE_TRIES then
        C_Timer.After(UPGRADE_RETRY, function()
            if sessions[s.rollID] == s and s.status == "rolling" then ns.CheckUpgrade(s, tries + 1) end
        end)
    end
end

-- the setting turned on: check the rolls already open
function ns.CheckUpgrades()
    for _, s in ipairs(order) do
        if s.status == "rolling" and s.loaded then ns.CheckUpgrade(s) end
    end
end

local function StartRoll(rollID, rollTimeMs, restored)
    if sessions[rollID] then return end
    rollTimeMs = rollTimeMs or (C_Loot and C_Loot.GetLootRollDuration and C_Loot.GetLootRollDuration(rollID))
    local s = NewSession(rollID, (rollTimeMs or 60000) / 1000)
    s.restored = restored   -- open again after a loading screen or /reload: you may have chosen already
    Debug("start #%s (%ds)%s", tostring(rollID), s.duration, restored and " restored" or "")
    local since = C_LootHistory and C_LootHistory.GetLootHistoryTime and Safe(C_LootHistory.GetLootHistoryTime())
    s.since = type(since) == "number" and since or nil
    -- the roll's end event can be missed (a loading screen): close it after its time anyway
    C_Timer.After(s.duration + 5, function()
        if sessions[rollID] == s and s.status == "rolling" then
            Close(s)
            Refresh()
        end
    end)
    ReadItem(s)
    Refresh()
end

function ns.TimeLeft(s)
    if s.status ~= "rolling" then return nil end
    if s.sample then
        -- the preview's timers run and loop so the bar can be seen moving
        return s.duration - ((GetTime() - s.t0) % s.duration)
    end
    local left = GetLootRollTimeLeft(s.rollID)
    return left and left / 1000 or nil
end

--------------------------------------------------
-- Rolling
--------------------------------------------------
local SampleRoll

function ns.Roll(s, rollType)
    if s.status ~= "rolling" then return end
    if s.sample then return SampleRoll(s, rollType) end
    s.pending, s.asked, s.confirmed = rollType, nil, nil
    -- a Bind-on-Pickup item asks first: the choice counts once the dialog is accepted
    RollOnLoot(s.rollID, rollType)
    Refresh()
end

-- Blizzard's "will bind to you" dialog: closed without OK, the roll is still open
local function WatchConfirm(s)
    s.asked, s.confirmed = true, nil
    local seen, waited = false, 0
    local ticker
    ticker = C_Timer.NewTicker(0.1, function()
        if sessions[s.rollID] ~= s or s.status ~= "rolling" or s.confirmed or not s.pending then
            ticker:Cancel()
            return
        end
        local dialog = StaticPopup_FindVisible and StaticPopup_FindVisible("CONFIRM_LOOT_ROLL", s.rollID)
        if dialog and dialog.data == s.rollID then
            seen = true
        elseif seen or waited >= 1 then
            ticker:Cancel()
            if seen then
                Debug("bind dialog closed without OK %s", Label(s))
                s.pending, s.asked = nil, nil
                Refresh()
            end
        end
        waited = waited + 0.1
    end)
end

--------------------------------------------------
-- Loot history: who rolled what, the leader, the winner
--------------------------------------------------
-- can this drop be the one this roll is for?
local function Fits(s, mine, finished)
    local own = s.choice or s.pending
    if own then
        -- Disenchant shows in the loot history as Greed
        own = StateType(ns.TYPE_TO_STATE[own])
        if mine and own ~= mine then return false end
    elseif mine and s.status == "rolling" and not s.restored then
        return false   -- you chose on that drop, not on this roll
    end
    if finished and s.status == "rolling" and not s.restored then
        -- a decided drop is not a roll still open here (with a moment's grace: the roll's
        -- end event can come after the loot history's result)
        local left = GetLootRollTimeLeft(s.rollID)
        if left and left > 3000 then return false end
    end
    return true
end

local function Pick(drop)
    local link = Safe(drop.itemHyperlink)
    if type(link) ~= "string" then link = nil end
    local start = Safe(drop.startTime)
    if type(start) ~= "number" then start = nil end
    local mine, id = StateType(drop.playerRollState), ItemID(link)
    local finished = Safe(drop.winner) or Safe(drop.allPassed)
    local exact, loose = {}, {}
    for _, s in pairs(sessions) do
        if not s.key and not s.sample and s.loaded and not (s.since and start and start < s.since - 5) then
            local pool
            if link and s.link == link then
                pool = exact
            elseif id and id == ItemID(s.link) then
                pool = loose
            end
            if pool and Fits(s, mine, finished) then pool[#pool + 1] = s end
        end
    end
    local pool = #exact > 0 and exact or loose
    if #pool == 1 then return pool[1] end
    -- the same item more than once: wait until your choice tells them apart
    if not mine then return nil end
    local best
    for _, s in ipairs(pool) do
        if not best or s.rollID < best.rollID then best = s end
    end
    return best
end

local function DropKey(encounterID, drop)
    encounterID, drop = Safe(encounterID), Safe(drop)
    local listKey = type(drop) == "table" and Safe(drop.lootListKey) or nil
    if encounterID == nil or listKey == nil then return nil end
    return encounterID .. ":" .. listKey
end

local function OnDrop(encounterID, drop)
    local key = DropKey(encounterID, drop)
    if not key then return end
    local s = bound[key]
    if s == true then return end
    if not s then
        s = Pick(drop)
        if not s then return end
        s.key, bound[key] = key, s
        Debug("bind %s -> %s (you: %s)", key, Label(s), tostring(StateType(drop.playerRollState)))
    end
    s.drop = drop
    local mine = StateType(drop.playerRollState)
    if mine then s.choice, s.pending = mine, nil end
    if Safe(drop.winner) or Safe(drop.allPassed) then
        Close(s)
        s.unknown = nil
        Finish(s)
    end
    Refresh()
end

local function HasUnbound()
    for _, s in ipairs(order) do
        if not s.key and not s.sample and s.status ~= "done" then return true end
    end
    return false
end

function BindAll(encounterID)
    if not (C_LootHistory and C_LootHistory.GetSortedDropsForEncounter) or not HasUnbound() then return end
    local list = encounterID and { { encounterID = encounterID } } or C_LootHistory.GetAllEncounterInfos() or {}
    for _, e in ipairs(list) do
        local id = Safe(e.encounterID)
        if id ~= nil then
            for _, drop in ipairs(C_LootHistory.GetSortedDropsForEncounter(id) or {}) do
                local key = DropKey(id, drop)
                if key and bound[key] == nil then OnDrop(id, drop) end
            end
        end
    end
end

--------------------------------------------------
-- Reading a session (used by the window)
--------------------------------------------------
-- everyone who chose, best first; the ones still choosing apart
function ns.SortedRolls(rollInfos)
    local chose, waiting = {}, {}
    for _, info in ipairs(rollInfos or {}) do
        if Safe(info.playerName) then
            if StateType(info.state) then chose[#chose + 1] = info else waiting[#waiting + 1] = info end
        end
    end
    local function R(info)
        local roll = Safe(info.roll)
        return type(roll) == "number" and roll or 0
    end
    table.sort(chose, function(a, b)
        local ra, rb = ns.RANK[StateType(a.state)] or 9, ns.RANK[StateType(b.state)] or 9
        if ra ~= rb then return ra < rb end
        return R(a) > R(b)
    end)
    return chose, waiting
end

function ns.MyRoll(s)
    local roll
    for _, info in ipairs(s.drop and s.drop.rollInfos or {}) do
        if Safe(info.isSelf) then roll = Safe(info.roll) or roll end
    end
    return roll
end

function ns.Won(s)
    local winner = s.drop and Safe(s.drop.winner)
    return type(winner) == "table" and Safe(winner.isSelf) and true or false
end

-- the leader already beats your choice and roll
local function Beaten(s, choice, roll)
    local lead = s.drop and Safe(s.drop.currentLeader)
    if type(lead) ~= "table" or Safe(lead.isSelf) then return false end
    local mine, theirs = ns.RANK[choice], ns.RANK[StateType(lead.state)]
    if not mine or not theirs then return false end
    if theirs ~= mine then return theirs < mine end
    local leadRoll = Safe(lead.roll)
    return type(roll) == "number" and type(leadRoll) == "number" and leadRoll > roll
end

-- you lead and the whole group has chosen
local function Decided(s)
    local d = s.drop
    local lead = d and Safe(d.currentLeader)
    if type(lead) ~= "table" or not Safe(lead.isSelf) then return false end
    local chose, waiting = ns.SortedRolls(d.rollInfos)
    local members = s.sample and #chose or GetNumGroupMembers()
    return #waiting == 0 and #chose >= math_max(1, members)
end

-- won, lost: how a roll you chose on stands for you
function ns.Outcome(s)
    local choice = s.choice or s.pending
    local won = ns.Won(s) or Decided(s)
    return won, not won and (s.status == "done" or Beaten(s, choice, choice and ns.MyRoll(s)))
end

function ns.Shown(s)
    if s.dismissed then return false end
    -- a roll you passed on (or let run out) leaves at once
    return not (s.choice == 0 and s.status ~= "rolling")
end

function ns.Dismiss(s)
    s.dismissed = true
    if s.sample then RemoveQuiet(s) end
    Refresh()
end

--------------------------------------------------
-- PREVIEW: sample rolls you can click on
--------------------------------------------------
local nextSample = 0
local sampleItems = {}   -- itemID -> sessions waiting for its info

local function FillSampleItem(s)
    local name, link, quality, _, _, _, _, _, _, icon = C_Item.GetItemInfo(s.itemID)
    if name then
        s.name, s.link, s.quality, s.texture = name, link, quality, icon
    else
        s.texture = s.texture or (C_Item.GetItemIconByID and C_Item.GetItemIconByID(s.itemID)) or 134400
        sampleItems[s.itemID] = sampleItems[s.itemID] or {}
        table.insert(sampleItems[s.itemID], s)
        if C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(s.itemID) end
    end
end

local function Sample(itemID, fallbackName, quality, extra)
    nextSample = nextSample - 1
    local s = NewSession(nextSample, extra.duration or 45)
    s.sample, s.keep, s.loaded = true, true, true
    s.itemID, s.name, s.quality, s.count = itemID, fallbackName, quality, 1
    s.canNeed, s.canGreed = true, true
    s.t0 = GetTime() - (extra.elapsed or 0)
    for k, v in pairs(extra) do s[k] = v end
    FillSampleItem(s)
    return s
end

local NAMES = {
    { "Arvel", "PALADIN" }, { "Miri", "MAGE" }, { "Tharok", "WARRIOR" }, { "Lyss", "PRIEST" },
    { "Korrin", "HUNTER" }, { "Vexa", "WARLOCK" }, { "Doran", "DRUID" }, { "Sel", "ROGUE" },
}

local function Player(i, state, roll)
    return { playerName = NAMES[i][1], playerClass = NAMES[i][2], state = state, roll = roll }
end

local function Me(state, roll)
    local _, class = UnitClass("player")
    return { playerName = UnitName("player"), playerClass = class, state = state, roll = roll, isSelf = true }
end

local function Lead(s)
    local chose = ns.SortedRolls(s.drop.rollInfos)
    s.drop.currentLeader = chose[1]
end

function ns.HideSamples(quiet)
    for i = #order, 1, -1 do
        if order[i].sample then RemoveQuiet(order[i]) end
    end
    wipe(sampleItems)
    if not quiet then Refresh() end
end

function ns.ShowSamples()
    ns.HideSamples(true)
    local RS = ns.RS
    -- open, the leader on Need
    local a = Sample(19019, "Thunderfury, Blessed Blade of the Windseeker", 5,
        { bop = true, elapsed = 8, duration = 60, upgrade = true })
    a.drop = { rollInfos = { Player(1, RS.NeedMainSpec, 87), Player(2, RS.Greed, 64), Player(3, RS.Pass),
        Player(4, RS.NoRoll), Me(RS.NoRoll) } }
    Lead(a)
    -- open, nobody has rolled; Need not allowed
    local b = Sample(1482, "Shadowfang", 3, { elapsed = 25, duration = 40, canNeed = false, reasonNeed = 1 })
    b.drop = { rollInfos = { Player(5, RS.NoRoll), Player(6, RS.NoRoll), Me(RS.NoRoll) } }
    -- you chose Need and lead
    local c = Sample(1728, "Teebu's Blazing Longsword", 4, { status = "waiting", choice = 1 })
    c.drop = { rollInfos = { Me(RS.NeedMainSpec, 92), Player(7, RS.Greed, 99), Player(8, RS.NoRoll) } }
    Lead(c)
    -- won
    local d = Sample(6448, "Tail Spike", 3, { status = "done", choice = 2 })
    d.drop = { rollInfos = { Me(RS.Greed, 71), Player(2, RS.Greed, 40) } }
    d.drop.winner = d.drop.rollInfos[1]
    -- lost
    local e = Sample(2244, "Krol Blade", 4, { status = "done", choice = 2 })
    e.drop = { rollInfos = { Player(2, RS.NeedMainSpec, 98), Me(RS.Greed, 23) } }
    e.drop.winner = e.drop.rollInfos[1]
    Refresh()
end

-- a click on a sample: you roll, the others finish a moment later, the row settles
function SampleRoll(s, rollType)
    s.keep = nil
    s.choice = rollType
    if rollType == ns.PASS then
        s.status = "done"
        Refresh()
        C_Timer.After(0.5, function() RemoveQuiet(s) end)
        return
    end
    s.status = "waiting"
    local roll = math.random(1, 100)
    for _, info in ipairs(s.drop.rollInfos) do
        if info.isSelf then info.state, info.roll = ns.TYPE_TO_STATE[rollType], roll end
    end
    Lead(s)
    Refresh()
    C_Timer.After(2.5, function()
        if sessions[s.rollID] ~= s then return end
        for _, info in ipairs(s.drop.rollInfos) do
            if not StateType(info.state) then info.state, info.roll = ns.RS.Greed, math.random(1, 100) end
        end
        Lead(s)
        s.drop.winner = s.drop.currentLeader
        Finish(s)
        Refresh()
    end)
end

--------------------------------------------------
-- Blizzard's roll frames: kept working underneath but invisible and click-through
-- (hiding their container from addon code would taint the bottom managed frames)
--------------------------------------------------
local function MuteRollFrame(frame)
    frame:SetAlpha(0)
    frame:EnableMouse(false)
    if frame.IconFrame then frame.IconFrame:EnableMouse(false) end
    local buttons = frame.LootButtonContainer or frame
    for _, key in ipairs({ "NeedButton", "PassButton", "GreedButton", "DisenchantButton", "TransmogButton" }) do
        if buttons[key] then buttons[key]:EnableMouse(false) end
    end
end

local function MuteBlizzardRolls()
    for i = 1, (NUM_GROUP_LOOT_FRAMES or 4) do
        local frame = _G["GroupLootFrame" .. i]
        if frame then
            MuteRollFrame(frame)
            frame:HookScript("OnShow", MuteRollFrame)
        end
    end
    local container = _G.GroupLootContainer
    if container and container.SetHeight then
        local sizing = false
        hooksecurefunc(container, "SetHeight", function(self, height)
            if sizing or height == 1 then return end
            sizing = true
            self:SetHeight(1)
            sizing = false
        end)
        if container:GetHeight() ~= 1 then container:SetHeight(1) end
    end
end

--------------------------------------------------
-- Setup
--------------------------------------------------
function ns.InitRolls()
    -- Blizzard's roll frames get START_LOOT_ROLL through GameEvent: they stay closed
    if GameEvent and GameEvent.UnregisterInternalEvent then
        pcall(GameEvent.UnregisterInternalEvent, "START_LOOT_ROLL")
    end
    MuteBlizzardRolls()
    hooksecurefunc("ConfirmLootRoll", function(rollID)
        local s = sessions[Safe(rollID) or false]
        if s then s.confirmed = true end
    end)

    local events = CreateFrame("Frame")
    for _, event in ipairs({ "START_LOOT_ROLL", "CONFIRM_LOOT_ROLL", "CANCEL_LOOT_ROLL", "CANCEL_ALL_LOOT_ROLLS",
            "PLAYER_ENTERING_WORLD", "GET_ITEM_INFO_RECEIVED", "LOOT_HISTORY_UPDATE_DROP",
            "LOOT_HISTORY_UPDATE_ENCOUNTER", "LOOT_HISTORY_CLEAR_HISTORY" }) do
        pcall(events.RegisterEvent, events, event)
    end
    events:SetScript("OnEvent", function(_, event, a, b)
        if event == "START_LOOT_ROLL" then
            StartRoll(a, b)
        elseif event == "CONFIRM_LOOT_ROLL" then
            local s = sessions[a]
            if s and s.status == "rolling" then
                if ns.db.autoConfirmBind and b then
                    -- the setting: answer "will bind to you" with OK, and close Blizzard's dialog
                    -- (shown by its own handler for this event, which may run after this one)
                    ConfirmLootRoll(a, b)
                    local id = a
                    if StaticPopup_Hide then
                        StaticPopup_Hide("CONFIRM_LOOT_ROLL", id)
                        C_Timer.After(0, function() StaticPopup_Hide("CONFIRM_LOOT_ROLL", id) end)
                    end
                else
                    WatchConfirm(s)
                end
            end
        elseif event == "CANCEL_LOOT_ROLL" then
            local s = sessions[a]
            if s then
                Close(s)
                Refresh()
            end
        elseif event == "CANCEL_ALL_LOOT_ROLLS" then
            for _, s in ipairs(order) do
                if not s.sample then Close(s) end
            end
            Refresh()
        elseif event == "LOOT_HISTORY_UPDATE_DROP" then
            OnDrop(a, C_LootHistory.GetSortedInfoForDrop(a, b))
        elseif event == "LOOT_HISTORY_UPDATE_ENCOUNTER" then
            BindAll(a)
        elseif event == "LOOT_HISTORY_CLEAR_HISTORY" then
            wipe(bound)
        elseif event == "GET_ITEM_INFO_RECEIVED" then
            local waiting = sampleItems[a]
            if waiting then
                sampleItems[a] = nil
                for _, s in ipairs(waiting) do FillSampleItem(s) end
                Refresh()
            end
        elseif event == "PLAYER_ENTERING_WORLD" then
            -- rolls still open after a loading screen or /reload
            for _, rollID in ipairs(GetActiveLootRollIDs and GetActiveLootRollIDs() or {}) do StartRoll(rollID, nil, true) end
        end
    end)
end
