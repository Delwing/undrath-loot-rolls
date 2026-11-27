local _, ns = ...

--------------------------------------------------
-- COMPACT (the "Raid Ledger" look)
-- One dark panel ruled into lines, built for many drops at once. An open roll is two lines: the
-- item with its level, then lettered NEED / GREED / PASS keys with the leader and seconds left, over
-- a timer bar in the item's quality color, ticked every 10 seconds. A decided roll is one line
-- with a WON / LOST / LEAD column. Color is kept for item names, class names and the keys' letters.
--------------------------------------------------
local UI = ns.UI
local M, Text = UI.M, UI.Text
local Safe, StateType = ns.Safe, ns.StateType
local CreateFrame, GetTime, ipairs, pairs = CreateFrame, GetTime, ipairs, pairs
local math_max, math_min, math_ceil, math_floor = math.max, math.min, math.ceil, math.floor

local WHITE = "Interface\\Buttons\\WHITE8x8"
local PANEL = { 0.03, 0.035, 0.045 }   -- the window's own ground (Window.lua COMPACT_WINDOW)

local D = {}
local function Measure()
    local db = ns.db
    local F = db.fontSize or 12
    D.W = M.inner
    D.RW = M.rowsInner   -- the rolled window has its own width
    D.pad = 8
    D.icon = F + 10
    D.key = math_max(18, (db.buttonSize or 22) - 2)
    D.bar = 3
    D.rowH = F + 10
    D.rowIcon = F + 2
    D.status = 44
end

local function Rule(f)
    local line = f:CreateTexture(nil, "BORDER")
    line:SetColorTexture(1, 1, 1, 0.05)
    line:SetHeight(1)
    line:SetPoint("BOTTOMLEFT", 0, 0)
    line:SetPoint("BOTTOMRIGHT", 0, 0)
    return line
end

local function ItemLevel(s)
    if not ns.db.showItemLevel or type(s.link) ~= "string" or not s.link:find("item:") then return nil end
    local GetLevel = (C_Item and C_Item.GetDetailedItemLevelInfo) or GetDetailedItemLevelInfo
    if not GetLevel then return nil end
    local ok, level = pcall(GetLevel, s.link)
    return ok and type(level) == "number" and level > 1 and level or nil
end

--------------------------------------------------
-- Keys: dark, lettered, the letters colored by what they do
--------------------------------------------------
local KEY = {
    [ns.NEED] = { text = { 1, 0.85, 0.29 }, edge = { 0.54, 0.43, 0.07 } },
    [ns.GREED] = { text = { 0.84, 0.87, 0.9 }, edge = { 0.36, 0.39, 0.42 } },
    [ns.DISENCHANT] = { text = { 0.78, 0.62, 0.98 }, edge = { 0.35, 0.25, 0.5 } },
    [ns.TRANSMOG] = { text = { 0.98, 0.64, 0.9 }, edge = { 0.45, 0.2, 0.4 } },
    [ns.PASS] = { text = { 0.6, 0.6, 0.6 }, edge = { 0.24, 0.24, 0.26 } },
}

local function OnKeyEnter(b)
    GameTooltip:SetOwner(b, "ANCHOR_TOP")
    GameTooltip:SetText(ns.LABEL[b.rollType])
    if b.reason then GameTooltip:AddLine(b.reason, 1, 0.2, 0.2, true) end
    GameTooltip:Show()
end

local function NewKey(card, rollType)
    local k = KEY[rollType]
    local b = CreateFrame("Button", nil, card, "BackdropTemplate")
    b:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 })
    b:SetBackdropColor(0, 0, 0, 0.45)
    b:SetBackdropBorderColor(k.edge[1], k.edge[2], k.edge[3], 1)
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetPoint("TOPLEFT", 1, -1)
    hl:SetPoint("BOTTOMRIGHT", -1, 1)
    hl:SetColorTexture(1, 1, 1, 0.08)
    b.label = UI.PlainText(Text(b, -2, "GameFontNormal"))
    b.label:SetPoint("CENTER", 0, 0)
    b.label:SetJustifyH("CENTER")
    b.label:SetText((ns.LABEL[rollType] or ""):upper())
    b.label:SetTextColor(k.text[1], k.text[2], k.text[3])
    UI.ButtonIcon(b, rollType)
    b:SetMotionScriptsWhileDisabled(true)
    b.rollType = rollType
    b:SetScript("OnClick", function()
        local s = card.session
        if s and GetTime() >= (card.guard or 0) then ns.Roll(s, rollType) end
    end)
    b:SetScript("OnEnter", OnKeyEnter)
    b:SetScript("OnLeave", GameTooltip_Hide)
    return b
end

local function SetKey(b, enabled, reason)
    b:Show()
    b:SetEnabled(enabled and true or false)
    b:SetAlpha(enabled and 1 or 0.3)
    b.reason = not enabled and reason and reason > 0 and _G["LOOT_ROLL_INELIGIBLE_REASON" .. reason] or nil
end

--------------------------------------------------
-- Open rolls
--------------------------------------------------
local function UpdateTimer(c)
    local s = c.session
    local left = s and ns.TimeLeft(s)
    if not left then
        c:SetScript("OnUpdate", nil)
        return
    end
    local f = s.duration > 0 and math_min(1, left / s.duration) or 0
    c.timer:SetValue(f)
    local second = math_ceil(left)
    if c.second ~= second then
        c.second = second
        local urgent = second <= UI.URGENT and not (s.choice or s.pending)
        c.seconds:SetText(ns.db.showTimerText and (second .. "s") or "")
        c.seconds:SetTextColor(urgent and 1 or 0.55, urgent and 0.35 or 0.56, urgent and 0.3 or 0.6)
        if urgent ~= c.pulse:IsPlaying() then
            if urgent then c.pulse:Play() else c.pulse:Stop() end
        end
        if urgent then
            c.timer:SetStatusBarColor(1, 0.3, 0.25)
        else
            local r, g, b = ns.QualityColor(s.quality)
            c.timer:SetStatusBarColor(r, g, b)
        end
    end
end

local function NewCard()
    local c = CreateFrame("Frame", nil, UI.Parent("card"))
    UI.Parts(c)
    c.won:SetAllPoints()
    c.rule = Rule(c)
    c.icon:SetPoint("TOPLEFT", 8, -6)
    c.ilvl = Text(c, -1)
    c.ilvl:SetJustifyH("RIGHT")
    c.keys = {}
    for _, t in ipairs(UI.BUTTON_ORDER) do c.keys[t] = NewKey(c, t) end
    c.keys[ns.PASS] = NewKey(c, ns.PASS)
    c.lead = Text(c, -1)
    c.lead:SetJustifyH("RIGHT")
    c.seconds = Text(c, -1)
    c.seconds:SetJustifyH("RIGHT")
    c.pulse = c.seconds:CreateAnimationGroup()
    c.pulse:SetLooping("BOUNCE")
    local dim = c.pulse:CreateAnimation("Alpha")
    dim:SetFromAlpha(1)
    dim:SetToAlpha(0.3)
    dim:SetDuration(0.3)
    c.timer = CreateFrame("StatusBar", nil, c)
    c.timer:SetStatusBarTexture(WHITE)
    c.timer:SetMinMaxValues(0, 1)
    local tbg = c.timer:CreateTexture(nil, "BACKGROUND")
    tbg:SetAllPoints()
    tbg:SetColorTexture(1, 1, 1, 0.07)
    c.ticks = {}
    return c
end

local function LayoutCard(c)
    Measure()
    c:SetWidth(D.W)
    c.icon:SetSize(D.icon, D.icon)
    c.ilvl:ClearAllPoints()
    c.ilvl:SetPoint("RIGHT", c, "TOPRIGHT", -D.pad, -(6 + D.icon / 2))
    c.name:ClearAllPoints()
    c.name:SetPoint("LEFT", c.icon, "RIGHT", 7, 0)
    c.keysY = 6 + D.icon + 5
    for _, b in pairs(c.keys) do
        b:SetHeight(D.key)
        b.iconW = UI.SizeButtonIcon(b)
    end
    c.seconds:ClearAllPoints()
    c.seconds:SetPoint("RIGHT", c, "TOPRIGHT", -D.pad, -(c.keysY + D.key / 2))
    local y = c.keysY + D.key + 6
    c.timer:ClearAllPoints()
    c.timer:SetPoint("TOPLEFT", D.pad, -y)
    c.timer:SetSize(D.W - 2 * D.pad, D.bar)
    c:SetHeight(y + D.bar + 7)
end

-- the keys of this roll, left to right; returns the x where they end
local function PlaceKeys(c, s)
    local open = s.status == "rolling" and s.loaded
    local x = D.pad
    for _, t in ipairs(UI.BUTTON_ORDER) do
        local b = c.keys[t]
        local wanted = open and (t == ns.NEED or t == ns.GREED
            or (t == ns.DISENCHANT and s.canDisenchant) or (t == ns.TRANSMOG and s.canTransmog))
        if wanted then
            if t == ns.NEED then SetKey(b, s.canNeed, s.reasonNeed)
            elseif t == ns.GREED then SetKey(b, s.canGreed, s.reasonGreed)
            elseif t == ns.DISENCHANT then SetKey(b, true, s.reasonDisenchant)
            else SetKey(b, true) end
            local w = math_ceil(b.label:GetUnboundedStringWidth() or 30) + 16 + (b.iconW or 0)
            b:SetWidth(w)
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", x, -c.keysY)
            x = x + w + 4
        else
            b:Hide()
        end
    end
    local pass = c.keys[ns.PASS]
    pass:SetShown(open)
    if open then
        SetKey(pass, true)
        x = x + 4
        local w = math_ceil(pass.label:GetUnboundedStringWidth() or 30) + 16 + (pass.iconW or 0)
        pass:SetWidth(w)
        pass:ClearAllPoints()
        pass:SetPoint("TOPLEFT", x, -c.keysY)
        x = x + w
    end
    return x
end

-- a tick every 10 seconds of the roll, cut into the timer bar
local function PlaceTicks(c, s)
    local n = s.duration > 10 and math_floor((s.duration - 0.01) / 10) or 0
    local w = c.timer:GetWidth()
    for i = 1, math_max(n, #c.ticks) do
        local t = c.ticks[i]
        if i <= n then
            if not t then
                t = c.timer:CreateTexture(nil, "OVERLAY")
                t:SetColorTexture(PANEL[1], PANEL[2], PANEL[3], 1)
                c.ticks[i] = t
            end
            t:ClearAllPoints()
            t:SetPoint("TOPLEFT", c.timer, "TOPLEFT", math_floor(w * i * 10 / s.duration), 0)
            t:SetSize(1, D.bar)
            t:Show()
        elseif t then
            t:Hide()
        end
    end
end

local function FillCard(c, s)
    Measure()
    if c.session ~= s then c.fade:Play() end
    c.session, s.frame = s, c
    local r, g, b = ns.QualityColor(s.quality)
    c.icon.texture:SetTexture(s.texture or 134400)
    c.icon.texture:SetDesaturated(false)
    c.icon.border:SetColorTexture(r, g, b, 1)
    c.name:SetText(s.name or _G.RETRIEVING_ITEM_INFO or "")
    c.name:SetTextColor(r, g, b)
    c.won:SetShown(ns.Won(s))

    local level = ItemLevel(s)
    UI.SetBind(c.icon, s)
    UI.SetUpgrade(c.icon, s)
    local tags = level and tostring(level) or ""
    c.ilvl:SetText(tags)
    local tagsW = tags ~= "" and (math_ceil(c.ilvl:GetUnboundedStringWidth() or 0) + 6) or 0
    c.name:SetWidth(math_max(20, D.W - D.pad - D.icon - 7 - tagsW - D.pad))

    local keysEnd = PlaceKeys(c, s)

    -- the leader (or your roll), then how many are in
    local d = s.drop
    local lead = d and Safe(d.currentLeader)
    local myRoll = ns.MyRoll(s)
    local text
    if (s.choice or s.pending) and myRoll then
        text = "you |cffffffff" .. myRoll .. "|r"
    elseif type(lead) == "table" and Safe(lead.roll) then
        text = UI.ChoiceMarkup(StateType(lead.state), 11) .. ns.ClassName(lead.playerName, lead.playerClass)
            .. " |cffffd100" .. Safe(lead.roll) .. "|r"
    else
        text = "|cff6f737b-|r"
    end
    if ns.db.showRollCount then
        local chose, waiting = ns.SortedRolls(d and d.rollInfos)
        local total = #chose + #waiting
        if total > 0 then text = text .. "  |cff6f737b" .. #chose .. "/" .. total .. "|r" end
    end
    c.lead:SetText(text)
    c.lead:ClearAllPoints()
    local secondsW = ns.db.showTimerText and 30 or 0
    c.lead:SetPoint("RIGHT", c, "TOPRIGHT", -D.pad - secondsW, -(c.keysY + D.key / 2))
    c.lead:SetWidth(math_max(10, D.W - D.pad - secondsW - keysEnd - 8))

    c.second = nil
    c.pulse:Stop()
    local left = ns.TimeLeft(s)
    c.timer:SetShown(left ~= nil)
    c.seconds:SetShown(left ~= nil)
    if left then
        PlaceTicks(c, s)
        UpdateTimer(c)
        c:SetScript("OnUpdate", UpdateTimer)
    else
        c:SetScript("OnUpdate", nil)
    end
    c:Show()
    if GameTooltip:IsOwned(c) then UI.RollsTooltip(c, s) end
end

--------------------------------------------------
-- Decided rolls: one line each
--------------------------------------------------
local function NewRow()
    local r = CreateFrame("Frame", nil, UI.Parent("row"))
    UI.Parts(r)
    r.won:SetAllPoints()
    r.rule = Rule(r)
    r.icon:SetPoint("LEFT", 8, 0)
    UI.fontStrings[r.name] = -1
    UI.StyleText(r.name)
    r.name:SetPoint("LEFT", r.icon, "RIGHT", 6, 0)
    r.status = Text(r, -2, "GameFontNormal")
    r.status:SetJustifyH("RIGHT")
    r.result = Text(r, -1)
    r.result:SetJustifyH("RIGHT")
    r:SetScript("OnMouseUp", function(self, button)
        if button == "RightButton" and self.session then
            GameTooltip:Hide()
            ns.Dismiss(self.session)
        end
    end)
    return r
end

local function LayoutRow(r)
    Measure()
    r:SetSize(D.RW, D.rowH)
    r.icon:SetSize(D.rowIcon, D.rowIcon)
    r.status:ClearAllPoints()
    r.status:SetPoint("RIGHT", -D.pad, 0)
    r.status:SetWidth(D.status)
    r.result:ClearAllPoints()
    r.result:SetPoint("RIGHT", r.status, "LEFT", -6, 0)
end

local function FillRow(r, s)
    Measure()
    if r.session ~= s then r.fade:Play() end
    r.session, s.frame = s, r
    local won, lost = ns.Outcome(s)
    local qr, qg, qb = ns.QualityColor(s.quality)
    r.icon.texture:SetTexture(s.texture or 134400)
    r.icon.texture:SetDesaturated(lost)
    r.icon.border:SetColorTexture(lost and 0.3 or qr, lost and 0.3 or qg, lost and 0.3 or qb, 1)
    r.name:SetText(s.name or "")
    if lost then r.name:SetTextColor(0.6, 0.6, 0.6) else r.name:SetTextColor(qr, qg, qb) end
    r.won:SetShown(won)

    local choice = s.choice or s.pending
    local roll = ns.MyRoll(s)
    local d = s.drop
    local winner = d and Safe(d.winner)
    local lead = d and Safe(d.currentLeader)
    local best = type(winner) == "table" and winner or (type(lead) == "table" and lead or nil)
    local bestRoll = best and Safe(best.roll)
    local leading = best and Safe(best.isSelf)

    local status, result
    if d and Safe(d.allPassed) then
        status, result = "|cff6f737b-|r", "|cff999999all passed|r"
    elseif won then
        status = "|cffffd100WON|r"
    elseif lost then
        status = "|cff777777LOST|r"
    elseif s.unknown then
        status = "|cff6f737b?|r"
    elseif leading then
        status = "|cff9fe07aLEAD|r"
    else
        status = "|cff6f737b...|r"
    end
    if not result then
        local mine = UI.ChoiceMarkup(choice, 11) .. (roll and ("|cffffffff" .. roll .. "|r") or "")
        if best and not leading and bestRoll then
            result = mine .. " |cff6f737bvs|r " .. ns.ClassName(best.playerName, best.playerClass) .. " " .. bestRoll
        else
            result = mine
        end
    end
    local tally = UI.Tally(s)
    if tally then result = result .. "  |cff6f737b" .. tally .. "|r" end
    r.status:SetText(status)
    r.result:SetText(result)
    local resultW = math_min(D.RW * 0.5, math_ceil(r.result:GetUnboundedStringWidth() or 0))
    r.result:SetWidth(math_max(1, resultW))
    r.name:SetWidth(math_max(20, D.RW - 8 - D.rowIcon - 6 - resultW - 6 - D.status - D.pad - 6))
    r:SetAlpha(lost and 0.55 or 1)
    r:Show()
    if GameTooltip:IsOwned(r) then UI.RollsTooltip(r, s) end
end

ns.LOOKS.compact = {
    card = { kind = "compact-card", New = NewCard, Layout = LayoutCard, Fill = FillCard },
    row = { kind = "compact-row", New = NewRow, Layout = LayoutRow, Fill = FillRow },
}
