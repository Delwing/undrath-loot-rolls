local _, ns = ...

--------------------------------------------------
-- ROLL DUEL (the default look)
-- A card per open roll: the item name on a band in its quality color, the icon overlapping it
-- with a cooldown swipe for the timer, the top rolls as class-colored bars (length = roll) with a
-- lane of your own, and wide Need / Greed / Pass buttons. Decided rolls are slim rows with a small
-- bar comparing your roll to the winner's. Text uses the EllesmereUI font when that is loaded and
-- enabled, otherwise the interface's own font (see StyleText in Window.lua).
--------------------------------------------------
local UI = ns.UI
local M, Text = UI.M, UI.Text
local Safe, StateType = ns.Safe, ns.StateType
local CreateFrame, GetTime, ipairs = CreateFrame, GetTime, ipairs
local math_max, math_min, math_ceil, math_floor = math.max, math.min, math.ceil, math.floor

local WHITE = "Interface\\Buttons\\WHITE8x8"
local BG = { 0.035, 0.04, 0.05 }

local function Gradient(tex, orientation, from, to)
    tex:SetColorTexture(1, 1, 1, 1)
    if CreateColor and tex.SetGradient then
        tex:SetGradient(orientation, CreateColor(from[1], from[2], from[3], from[4] or 1),
            CreateColor(to[1], to[2], to[3], to[4] or 1))
    else
        tex:SetColorTexture(from[1], from[2], from[3], from[4] or 1)
    end
end

local function ClassRGB(class)
    class = Safe(class)
    local c = class and ((C_ClassColor and C_ClassColor.GetClassColor(class)) or (RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]))
    if c then return c.r, c.g, c.b end
    return 0.7, 0.7, 0.7
end

local function Panel(f, edgeA)
    f:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 })
    f:SetBackdropColor(BG[1], BG[2], BG[3], 0.92 * math_max(ns.db.opacity, 0.2))
    f:SetBackdropBorderColor(1, 1, 1, edgeA or 0.07)
end

-- sizes from the settings
local D = {}
local function Measure()
    local db = ns.db
    local F = db.fontSize or 12
    D.W = M.inner
    D.RW = M.rowsInner   -- the rolled window has its own width
    D.pad = 9
    D.icon = math_max(36, F * 3 + 10)
    D.band = math_max(28, F + 20)
    D.info = db.showItemLevel and (F + 4) or 0
    D.lane = F + 5
    D.laneGap = 3
    D.lanes = (db.duelBars or 4) + 1
    D.btn = math_max(20, (db.buttonSize or 22) + 4)
    D.left = D.pad + D.icon + 9
    D.rowH = math_max(26, F + 14)
    D.rowIcon = D.rowH - 8
end

--------------------------------------------------
-- Buttons: wide, lettered, colored by what they do
--------------------------------------------------
local SCHEME = {
    [ns.NEED] = { top = { 1, 0.85, 0.29 }, bottom = { 0.79, 0.6, 0.07 }, edge = { 0.43, 0.33, 0.02 }, text = { 0.1, 0.07, 0 }, light = true },
    [ns.GREED] = { top = { 0.9, 0.92, 0.95 }, bottom = { 0.6, 0.64, 0.68 }, edge = { 0.3, 0.33, 0.36 }, text = { 0.07, 0.09, 0.1 }, light = true },
    [ns.DISENCHANT] = { top = { 0.78, 0.62, 0.98 }, bottom = { 0.46, 0.3, 0.72 }, edge = { 0.25, 0.15, 0.4 }, text = { 0.08, 0.03, 0.12 }, light = true },
    [ns.TRANSMOG] = { top = { 0.98, 0.64, 0.9 }, bottom = { 0.66, 0.3, 0.6 }, edge = { 0.38, 0.14, 0.34 }, text = { 0.12, 0.03, 0.1 }, light = true },
    [ns.PASS] = { top = { 0.12, 0.13, 0.15 }, bottom = { 0.1, 0.11, 0.13 }, edge = { 0.23, 0.24, 0.27 }, text = { 0.67, 0.67, 0.67 } },
}

local function OnButtonEnter(b)
    GameTooltip:SetOwner(b, "ANCHOR_TOP")
    GameTooltip:SetText(ns.LABEL[b.rollType])
    if b.reason then GameTooltip:AddLine(b.reason, 1, 0.2, 0.2, true) end
    GameTooltip:Show()
end

local function NewButton(card, rollType)
    local sc = SCHEME[rollType]
    local b = CreateFrame("Button", nil, card, "BackdropTemplate")
    b:SetBackdrop({ edgeFile = WHITE, edgeSize = 1 })
    b:SetBackdropBorderColor(sc.edge[1], sc.edge[2], sc.edge[3], 1)
    b.fill = b:CreateTexture(nil, "BACKGROUND")
    b.fill:SetPoint("TOPLEFT", 1, -1)
    b.fill:SetPoint("BOTTOMRIGHT", -1, 1)
    Gradient(b.fill, "VERTICAL", sc.bottom, sc.top)   -- VERTICAL runs bottom -> top
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints(b.fill)
    hl:SetColorTexture(1, 1, 1, sc.light and 0.18 or 0.08)
    b.label = UI.PlainText(Text(b, -1, "GameFontNormal"))
    b.label:SetPoint("CENTER", 0, 0)
    b.label:SetJustifyH("CENTER")
    b.label:SetText((ns.LABEL[rollType] or ""):upper())
    b.label:SetTextColor(sc.text[1], sc.text[2], sc.text[3])
    if sc.light then b.label:SetShadowColor(1, 1, 1, 0.35) end
    UI.ButtonIcon(b, rollType)
    b:SetMotionScriptsWhileDisabled(true)
    b.rollType = rollType
    b:SetScript("OnClick", function()
        local s = card.session
        if s and GetTime() >= (card.guard or 0) then ns.Roll(s, rollType) end
    end)
    b:SetScript("OnEnter", OnButtonEnter)
    b:SetScript("OnLeave", GameTooltip_Hide)
    return b
end

local function SetButton(b, enabled, reason)
    b:Show()
    b:SetEnabled(enabled and true or false)
    b:SetAlpha(enabled and 1 or 0.3)
    b.reason = not enabled and reason and reason > 0 and _G["LOOT_ROLL_INELIGIBLE_REASON" .. reason] or nil
end

--------------------------------------------------
-- Leaderboard lanes
--------------------------------------------------
local function NewLane(card)
    local l = CreateFrame("Frame", nil, card, "BackdropTemplate")
    l.bg = l:CreateTexture(nil, "BACKGROUND")
    l.bg:SetAllPoints()
    l.bg:SetColorTexture(1, 1, 1, 0.04)
    l.fill = l:CreateTexture(nil, "BORDER")
    l.fill:SetPoint("TOPLEFT")
    l.fill:SetPoint("BOTTOMLEFT")
    l.mark = l:CreateTexture(nil, "ARTWORK")
    l.mark:SetPoint("LEFT", 4, 0)
    l.name = Text(l, -1)
    l.name:SetPoint("LEFT", l.mark, "RIGHT", 4, 0)
    l.roll = Text(l, -1)
    l.roll:SetPoint("RIGHT", -5, 0)
    l.roll:SetJustifyH("RIGHT")
    return l
end

-- info: a roll from the loot history; text: a line instead of a roll
local function FillLane(l, info, text, isMe)
    if isMe then
        l:SetBackdrop({ edgeFile = WHITE, edgeSize = 1 })
        l:SetBackdropBorderColor(1, 1, 1, 0.22)
    else
        l:SetBackdrop(nil)
    end
    local w = l:GetWidth()
    if info then
        local rollType = StateType(info.state)
        local roll = Safe(info.roll)
        local r, g, b = ClassRGB(info.playerClass)
        l.fill:SetShown(type(roll) == "number")
        if type(roll) == "number" then
            l.fill:SetWidth(math_max(1, w * math_min(roll, 100) / 100))
            l.fill:SetColorTexture(r, g, b, 0.32)
        end
        l.mark:Show()
        UI.SetChoiceTexture(l.mark, rollType)
        l.name:SetText(ns.ClassName(info.playerName, info.playerClass) .. (isMe and " |cff999999(you)|r" or ""))
        l.roll:SetText(type(roll) == "number" and roll or "")
        if Safe(info.isWinner) then l.roll:SetTextColor(0.25, 1, 0.25) else l.roll:SetTextColor(1, 1, 1) end
    else
        l.fill:Hide()
        l.mark:Hide()
        l.name:SetText(text and ("|cff8b8f98" .. text .. "|r") or "")
        l.roll:SetText("")
    end
    l.name:ClearAllPoints()
    if info then l.name:SetPoint("LEFT", l.mark, "RIGHT", 4, 0) else l.name:SetPoint("LEFT", 6, 0) end
    l.name:SetWidth(math_max(10, w - 40 - (info and 0 or -14)))
    l:Show()
end

--------------------------------------------------
-- Cards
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
    -- a preview timer loops: start the swipe over with it
    if c.lastLeft and left > c.lastLeft + 1 and s.duration > 0 then
        c.swipe:SetCooldown(GetTime() - (s.duration - left), s.duration)
    end
    c.lastLeft = left
    local second = math_ceil(left)
    if c.second ~= second then
        c.second = second
        c.timeText:SetText(ns.db.showTimerText and second or "")
        local urgent = second <= UI.URGENT and not (s.choice or s.pending)
        if urgent ~= c.pulse:IsPlaying() then
            if urgent then c.pulse:Play() else c.pulse:Stop() end
        end
        c.timeText:SetTextColor(1, urgent and 0.35 or 1, urgent and 0.3 or 1)
        c.timer:SetStatusBarColor(1, urgent and 0.3 or 0.82, urgent and 0.25 or 0)
    end
end

local function NewCard()
    local c = CreateFrame("Frame", nil, UI.Parent("card"), "BackdropTemplate")
    UI.Parts(c)   -- icon, name, the won glow, fade-in, everyone's rolls on hover
    c.won:SetAllPoints()
    c.band = c:CreateTexture(nil, "BORDER")
    c.band:SetPoint("TOPLEFT", 1, -1)
    c.band:SetPoint("TOPRIGHT", -1, -1)
    c.icon:SetFrameLevel(c:GetFrameLevel() + 3)
    c.icon:SetPoint("TOPLEFT", 9, -6)
    c.swipe = CreateFrame("Cooldown", nil, c.icon, "CooldownFrameTemplate")
    c.swipe:SetAllPoints()
    c.swipe:SetReverse(true)
    if c.swipe.SetHideCountdownNumbers then c.swipe:SetHideCountdownNumbers(true) end
    if c.swipe.SetDrawEdge then c.swipe:SetDrawEdge(false) end
    c.count = c.icon:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
    c.count:SetPoint("BOTTOMRIGHT", -2, 2)
    c.name:SetTextColor(1, 1, 1)
    c.name:SetShadowColor(0, 0, 0, 0.9)
    c.timeText = Text(c, 0, "GameFontNormal")
    c.timeText:SetJustifyH("RIGHT")
    c.pulse = c.timeText:CreateAnimationGroup()
    c.pulse:SetLooping("BOUNCE")
    local dim = c.pulse:CreateAnimation("Alpha")
    dim:SetFromAlpha(1)
    dim:SetToAlpha(0.3)
    dim:SetDuration(0.3)
    c.info = Text(c, -1)
    c.lanes = {}
    c.buttons = {}
    for _, t in ipairs(UI.BUTTON_ORDER) do c.buttons[t] = NewButton(c, t) end
    c.buttons[ns.PASS] = NewButton(c, ns.PASS)
    c.timer = CreateFrame("StatusBar", nil, c)
    c.timer:SetStatusBarTexture(WHITE)
    c.timer:SetMinMaxValues(0, 1)
    local tbg = c.timer:CreateTexture(nil, "BACKGROUND")
    tbg:SetAllPoints()
    tbg:SetColorTexture(1, 1, 1, 0.06)
    return c
end

local function LayoutCard(c)
    Measure()
    c:SetWidth(D.W)
    c.band:SetHeight(D.band - 1)
    c.icon:SetSize(D.icon, D.icon)
    c.name:ClearAllPoints()
    c.name:SetPoint("LEFT", c, "TOPLEFT", D.left, -D.band / 2)
    c.timeText:ClearAllPoints()
    c.timeText:SetPoint("RIGHT", c, "TOPRIGHT", -D.pad, -D.band / 2)
    c.name:SetWidth(D.W - D.left - D.pad - 26)
    local y = D.band + 6
    c.info:ClearAllPoints()
    c.info:SetPoint("TOPLEFT", D.left, -y)
    c.info:SetWidth(D.W - D.left - D.pad)
    c.info:SetShown(D.info > 0)
    y = y + (D.info > 0 and (D.info + 2) or 0)
    for i = 1, math_max(#c.lanes, D.lanes) do
        local l = c.lanes[i]
        if i <= D.lanes then
            if not l then
                l = NewLane(c)
                c.lanes[i] = l
            end
            l:ClearAllPoints()
            l:SetPoint("TOPLEFT", D.left, -y)
            l:SetSize(D.W - D.left - D.pad, D.lane)
            l.mark:SetSize(D.lane - 4, D.lane - 4)
            y = y + D.lane + D.laneGap
        elseif l then
            l:Hide()
        end
    end
    y = math_max(y - D.laneGap + 8, 6 + D.icon + 8)
    c.buttonsY = y
    for _, b in pairs(c.buttons) do
        b:SetHeight(D.btn)
        UI.SizeButtonIcon(b)
    end
    y = y + D.btn + 4
    c.timer:ClearAllPoints()
    c.timer:SetPoint("TOPLEFT", D.pad, -y)
    c.timer:SetSize(D.W - 2 * D.pad, 2)
    c:SetHeight(y + 2 + 7)
end

local function PlaceButtons(c, s)
    local open = s.status == "rolling" and s.loaded
    local list = {}
    for _, t in ipairs(UI.BUTTON_ORDER) do
        local b = c.buttons[t]
        local wanted = open and (t == ns.NEED or t == ns.GREED
            or (t == ns.DISENCHANT and s.canDisenchant) or (t == ns.TRANSMOG and s.canTransmog))
        if wanted then
            list[#list + 1] = b
            if t == ns.NEED then SetButton(b, s.canNeed, s.reasonNeed)
            elseif t == ns.GREED then SetButton(b, s.canGreed, s.reasonGreed)
            elseif t == ns.DISENCHANT then SetButton(b, true, s.reasonDisenchant)
            else SetButton(b, true) end
        else
            b:Hide()
        end
    end
    local pass = c.buttons[ns.PASS]
    pass:SetShown(open)
    if not open then return end
    SetButton(pass, true)
    local gap = 4
    local passW = math_floor(math_max(56, D.btn * 2.4))
    local n = #list
    local w = math_floor((D.W - 2 * D.pad - passW - n * gap) / n)
    for i, b in ipairs(list) do
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", D.pad + (i - 1) * (w + gap), -c.buttonsY)
        b:SetWidth(w)
    end
    pass:ClearAllPoints()
    pass:SetPoint("TOPRIGHT", -D.pad, -c.buttonsY)
    pass:SetWidth(passW)
end

local function FillCard(c, s)
    Measure()
    if c.session ~= s then c.fade:Play() end
    c.session, s.frame = s, c
    Panel(c)
    local r, g, b = ns.QualityColor(s.quality)
    Gradient(c.band, "HORIZONTAL", { r * 0.55, g * 0.55, b * 0.55, 1 }, { r * 0.12, g * 0.12, b * 0.12, 1 })
    c.icon.texture:SetTexture(s.texture or 134400)
    c.icon.texture:SetDesaturated(false)
    c.icon.border:SetColorTexture(r, g, b, 1)
    c.name:SetText(s.name or _G.RETRIEVING_ITEM_INFO or "")
    c.won:Hide()
    if ns.Won(s) then c:SetBackdropBorderColor(1, 0.82, 0, 0.75) end
    c.count:SetText((s.count or 1) > 1 and s.count or "")

    UI.SetBind(c.icon, s)
    UI.SetUpgrade(c.icon, s)
    c.info:SetText(UI.InfoText(s))

    -- the top rolls (not yours, not passes), then your lane
    local chose, waiting = ns.SortedRolls(s.drop and s.drop.rollInfos)
    local top, me = {}, nil
    for _, i in ipairs(chose) do
        if Safe(i.isSelf) then me = i
        elseif StateType(i.state) ~= ns.PASS then top[#top + 1] = i end
    end
    local shownTop = D.lanes - 1
    for i = 1, shownTop do
        local l = c.lanes[i]
        if l then
            if top[i] then FillLane(l, top[i])
            elseif i == 1 then FillLane(l, nil, "No rolls yet")
            else FillLane(l, nil, nil) end
        end
    end
    local mine = c.lanes[D.lanes]
    if mine then
        local total = #chose + #waiting
        local tally = (ns.db.showRollCount and total > 0) and ("  ·  " .. #chose .. "/" .. total .. " in") or ""
        local choice = s.choice or s.pending
        if me and StateType(me.state) ~= ns.PASS then
            FillLane(mine, me, nil, true)
        elseif choice then
            FillLane(mine, nil, "You: " .. (ns.LABEL[choice] or "?") .. "  (rolling...)" .. tally, true)
        else
            FillLane(mine, nil, "You haven't rolled" .. tally, true)
        end
    end

    PlaceButtons(c, s)

    c.second, c.lastLeft = nil, nil
    c.pulse:Stop()
    local left = ns.TimeLeft(s)
    c.timer:SetShown(left ~= nil)
    c.timeText:SetShown(left ~= nil)
    if left then
        if s.duration > 0 then c.swipe:SetCooldown(GetTime() - (s.duration - left), s.duration) end
        c.swipe:Show()
        UpdateTimer(c)
        c:SetScript("OnUpdate", UpdateTimer)
    else
        c.swipe:Hide()
        c:SetScript("OnUpdate", nil)
    end
    c:Show()
    if GameTooltip:IsOwned(c) then UI.RollsTooltip(c, s) end
end

--------------------------------------------------
-- Rows (decided, or waiting on the others)
--------------------------------------------------
local function NewRow()
    local r = CreateFrame("Frame", nil, UI.Parent("row"), "BackdropTemplate")
    UI.Parts(r)
    r.won:SetAllPoints()
    r.icon:SetPoint("LEFT", 5, 0)
    r.name:SetPoint("LEFT", r.icon, "RIGHT", 7, 0)
    UI.fontStrings[r.name] = -1
    UI.StyleText(r.name)
    r.label = Text(r, -1)
    r.label:SetJustifyH("RIGHT")
    r.label:SetPoint("RIGHT", -8, 0)
    r.mini = r:CreateTexture(nil, "ARTWORK")
    r.mini:SetColorTexture(1, 1, 1, 0.08)
    r.mini:SetSize(64, 5)
    r.lead = r:CreateTexture(nil, "ARTWORK", nil, 1)
    r.lead:SetColorTexture(1, 1, 1, 0.25)
    r.mine = r:CreateTexture(nil, "ARTWORK", nil, 2)
    r.lead:SetPoint("TOPLEFT", r.mini)
    r.lead:SetPoint("BOTTOMLEFT", r.mini)
    r.mine:SetPoint("TOPLEFT", r.mini)
    r.mine:SetPoint("BOTTOMLEFT", r.mini)
    -- right-click a row to dismiss it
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
end

local function FillRow(r, s)
    Measure()
    if r.session ~= s then r.fade:Play() end
    r.session, s.frame = s, r
    local won, lost = ns.Outcome(s)
    -- the rows keep a dark ground whatever the opacity: item names in quality colors need it
    r:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 })
    r:SetBackdropColor(BG[1], BG[2], BG[3], math_max(0.88 * ns.db.opacity, 0.7))
    if won then
        r:SetBackdropBorderColor(1, 0.82, 0, 0.75)   -- a win: gold outline, no fill
    else
        r:SetBackdropBorderColor(1, 1, 1, 0.08)
    end
    local qr, qg, qb = ns.QualityColor(s.quality)
    r.icon.texture:SetTexture(s.texture or 134400)
    r.icon.texture:SetDesaturated(lost)
    r.icon.border:SetColorTexture(lost and 0.3 or qr, lost and 0.3 or qg, lost and 0.3 or qb, 1)
    r.name:SetText(s.name or "")
    if lost then r.name:SetTextColor(0.6, 0.6, 0.6) else r.name:SetTextColor(qr, qg, qb) end
    r.won:Hide()

    local choice = s.choice or s.pending
    local roll = ns.MyRoll(s)
    local d = s.drop
    local winner = d and Safe(d.winner)
    local lead = d and Safe(d.currentLeader)
    local best = type(winner) == "table" and winner or (type(lead) == "table" and lead or nil)
    local bestRoll = best and Safe(best.roll)
    local leading = best and Safe(best.isSelf)

    local text
    if d and Safe(d.allPassed) then
        text = "|cff999999Everyone passed|r"
    elseif won then
        text = "|cffffd100Won " .. (roll or "") .. "|r"
    elseif lost and best then
        text = (roll and (roll .. " · ") or "") .. ns.ClassName(best.playerName, best.playerClass)
            .. " " .. (bestRoll or "")
    elseif s.unknown then
        text = "|cff999999No result|r"
    elseif leading and roll then
        text = "|cffffffff" .. roll .. "|r |cff999999leading|r"
    elseif roll then
        text = roll .. (best and bestRoll and (" · " .. ns.ClassName(best.playerName, best.playerClass) .. " " .. bestRoll) or "")
    else
        text = UI.ChoiceMarkup(choice) .. (ns.LABEL[choice] or "") .. " |cff999999...|r"
    end
    local tally = UI.Tally(s)
    if tally then text = text .. "  |cff999999" .. tally .. "|r" end
    r.label:SetText(text)
    local labelW = math_min(D.RW * 0.45, math_ceil(r.label:GetUnboundedStringWidth() or 0))
    r.label:SetWidth(math_max(1, labelW))

    local showMini = type(roll) == "number"
    r.mini:SetShown(showMini)
    r.lead:SetShown(showMini and type(bestRoll) == "number" and not leading)
    r.mine:SetShown(showMini)
    local miniW = 0
    if showMini then
        r.mini:ClearAllPoints()
        r.mini:SetPoint("RIGHT", r.label, "LEFT", -8, 0)
        if type(bestRoll) == "number" then r.lead:SetWidth(math_max(1, 64 * math_min(bestRoll, 100) / 100)) end
        r.mine:SetWidth(math_max(1, 64 * math_min(roll, 100) / 100))
        local cr, cg, cb = ClassRGB(select(2, UnitClass("player")))
        r.mine:SetColorTexture(cr, cg, cb, lost and 0.5 or 0.9)
        miniW = 64 + 8
    end
    r.name:SetWidth(math_max(20, D.RW - 5 - D.rowIcon - 7 - miniW - labelW - 8 - 10))
    r:SetAlpha(lost and 0.55 or 1)
    r:Show()
    if GameTooltip:IsOwned(r) then UI.RollsTooltip(r, s) end
end

ns.LOOKS.duel = {
    card = { kind = "duel-card", New = NewCard, Layout = LayoutCard, Fill = FillCard },
    row = { kind = "duel-row", New = NewRow, Layout = LayoutRow, Fill = FillRow },
}
