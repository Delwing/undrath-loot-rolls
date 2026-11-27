local _, ns = ...

--------------------------------------------------
-- THE ROLL WINDOW
-- Every roll still open gets a card (item, Need / Greed / Pass, timer, the leader). A roll you
-- chose on becomes a one-line row with your roll and the leader or winner, until it is decided.
-- Everything here reads ns.db on each layout pass, so the settings apply live.
--------------------------------------------------
local Safe, StateType = ns.Safe, ns.StateType
local CreateFrame, GetTime, ipairs, pairs, tremove = CreateFrame, GetTime, ipairs, pairs, table.remove
local math_max, math_min = math.max, math.min

local WHITE = "Interface\\Buttons\\WHITE8x8"
local GUARD = 0.25   -- seconds a card's buttons ignore clicks after it moved (no Need by accident)
local URGENT = 5     -- last seconds of a roll you have not chosen on: the timer text pulses red

-- the window behind the cards, per look
local DUEL_WINDOW = { pad = 0, headerBg = true }   -- Roll Duel: no panel, the cards float on their own
local COMPACT_WINDOW = { pad = 0, headerBg = false, -- Compact: one dark panel, rows ruled off inside it
    win = { bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 },
    winBg = { 0.03, 0.035, 0.045 }, winEdge = { 0, 0, 0, 1 } }

local function Style()
    return ns.db.look == "compact" and COMPACT_WINDOW or DUEL_WINDOW
end

--------------------------------------------------
-- Roll button art: the modern atlases, or the classic dice / coin / pass textures
--------------------------------------------------
local ART = {
    [0] = { atlas = "lootroll-toast-icon-pass", tex = "Interface\\Buttons\\UI-GroupLoot-Pass" },
    [1] = { atlas = "lootroll-toast-icon-need", tex = "Interface\\Buttons\\UI-GroupLoot-Dice" },
    [2] = { atlas = "lootroll-toast-icon-greed", tex = "Interface\\Buttons\\UI-GroupLoot-Coin" },
    [3] = { atlas = "lootroll-toast-icon-disenchant", tex = "Interface\\Buttons\\UI-GroupLoot-DE" },
    [4] = { atlas = "lootroll-toast-icon-transmog", tex = "Interface\\Buttons\\UI-GroupLoot-Coin" },
}
for _, art in pairs(ART) do
    art.hasAtlas = C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(art.atlas .. "-up") ~= nil
end

local function ChoiceMarkup(rollType, size)
    local art = rollType and ART[rollType]
    if not art then return "" end
    size = size or 12
    if art.hasAtlas then return ("|A:%s-up:%d:%d|a "):format(art.atlas, size, size) end
    return ("|T%s-Up:%d:%d|t "):format(art.tex, size, size)
end

local function SetChoiceTexture(tex, rollType)
    local art = ART[rollType] or ART[0]
    if art.hasAtlas then tex:SetAtlas(art.atlas .. "-up") else tex:SetTexture(art.tex .. "-Up") end
end

-- the Need / Greed / Pass ... icon in front of a roll button's label (b.label, centered on b)
local function ButtonIcon(b, rollType)
    b.glyph = b:CreateTexture(nil, "OVERLAY")
    SetChoiceTexture(b.glyph, rollType)
end

-- sizes the icon to the font and centers icon + label together; returns the extra width it takes
local function SizeButtonIcon(b)
    if not b.glyph then return 0 end
    local size = math_max(10, math_min((ns.db.fontSize or 12) + 4, (b:GetHeight() or 20) - 4))
    local gap = 3
    b.glyph:SetSize(size, size)
    b.label:ClearAllPoints()
    b.label:SetPoint("CENTER", (size + gap) / 2, 0)
    b.glyph:ClearAllPoints()
    b.glyph:SetPoint("RIGHT", b.label, "LEFT", -gap, 0)
    return size + gap
end

--------------------------------------------------
-- Fonts: every font string remembers its size offset, so a font change restyles them all
--------------------------------------------------
local fontStrings = {}   -- fs -> size offset from db.fontSize

-- EllesmereUI's global font and outline, when it is loaded and the setting asks for them
local function EuiFont()
    local EUI = ns.db.euiFont and _G.EllesmereUI
    if not (EUI and EUI.GetFontPath) then return nil end
    local ok, path = pcall(EUI.GetFontPath)
    if not ok or type(path) ~= "string" then return nil end
    local flags, shadow = "", true
    if EUI.GetFontOutlineFlag then
        local okF, f = pcall(EUI.GetFontOutlineFlag)
        if okF and type(f) == "string" then flags = f end
    end
    if EUI.GetFontUseShadow then
        local okS, s = pcall(EUI.GetFontUseShadow)
        if okS then shadow = s and true or false end
    end
    return path, flags, shadow
end
ns.UsingEuiFont = function() return EuiFont() ~= nil end

-- font strings that never take an outline (button labels: an outline smears dark text on the light
-- Need / Greed buttons); they keep the drop shadow instead
local plain = setmetatable({}, { __mode = "k" })

local function StyleText(fs)
    local db = ns.db
    local size = math_max(6, (db.fontSize or 12) + (fontStrings[fs] or 0))
    local path, flags, shadow = EuiFont()
    if not path then
        path = (GameFontNormal and GameFontNormal:GetFont()) or STANDARD_TEXT_FONT
        flags = db.fontOutline and "OUTLINE" or ""
        shadow = not db.fontOutline
    end
    if plain[fs] then flags, shadow = "", true end
    fs:SetFont(path, size, flags)
    if not fs:GetFont() then
        -- a face the client cannot load: fall back to the interface font
        fs:SetFont((GameFontNormal and GameFontNormal:GetFont()) or STANDARD_TEXT_FONT, size, flags)
    end
    if shadow then fs:SetShadowOffset(1, -1) else fs:SetShadowOffset(0, 0) end
end

local function Text(parent, offset, template)
    local fs = parent:CreateFontString(nil, "OVERLAY", template or "GameFontHighlight")
    fontStrings[fs] = offset or 0
    StyleText(fs)
    fs:SetJustifyH("LEFT")
    fs:SetWordWrap(false)
    return fs
end

local function PlainText(fs)
    plain[fs] = true
    StyleText(fs)
    return fs
end

--------------------------------------------------
-- Sizes, worked out from the settings
--------------------------------------------------
local M = {}

local function Measure()
    local db, st = ns.db, Style()
    local F = db.fontSize or 12
    M.W = db.width
    M.pad = st.pad
    M.inner = M.W - 2 * M.pad
    M.RW = db.rowsWidth or db.width   -- the rolled window; nil = the same as the open rolls
    M.rowsInner = M.RW - 2 * M.pad
    M.box = 8                      -- the "+N more" lines' indent
    M.lineH = F + 3
    M.headerOn = db.showHeader or ns.previewing or not db.locked
    M.header = M.headerOn and math_max(22, F + 12) or 0
    if db.look == "compact" then
        M.cardGap, M.rowGap = 0, 0   -- one panel: the looks rule their own lines apart
    else
        M.cardGap, M.rowGap = 5, 3
    end
end

-- two windows, each movable on its own: the rolls you have not chosen on yet (cards), and the
-- rolls you chose on, until they are decided (rows)
local win, rwin                  -- cards window, rows ("rolled") window
local more, queued
local live, free = {}, {}   -- frames in use; spare frames by kind
local scroll = 0
ns.layoutVersion = 1

--------------------------------------------------
-- Tooltips
--------------------------------------------------
local function RollsTooltip(owner, s)
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:AddLine(s.link or s.name or "?")
    local chose, waiting = ns.SortedRolls(s.drop and s.drop.rollInfos)
    if #chose == 0 and #waiting == 0 then GameTooltip:AddLine("No rolls yet", 0.6, 0.6, 0.6) end
    for _, info in ipairs(chose) do
        local roll = Safe(info.roll)
        local rollType = StateType(info.state)
        local right = ChoiceMarkup(rollType) .. (ns.LABEL[rollType] or "") .. (roll and ("  " .. roll) or "")
        if Safe(info.isWinner) or (s.drop and s.drop.winner == info) then right = "|cff40ff40" .. right .. "|r" end
        local you = Safe(info.isSelf) and "  |cff999999(you)|r" or ""
        GameTooltip:AddDoubleLine(ns.ClassName(info.playerName, info.playerClass) .. you, right, 1, 1, 1, 0.9, 0.9, 0.9)
    end
    for _, info in ipairs(waiting) do
        GameTooltip:AddDoubleLine(ns.ClassName(info.playerName, info.playerClass), "...", 1, 1, 1, 0.5, 0.5, 0.5)
    end
    if s.sample then GameTooltip:AddLine("Preview sample", 0.4, 0.8, 1) end
    GameTooltip:Show()
end

local function ItemTooltip(owner, s)
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    if not s.sample and s.status == "rolling" then
        GameTooltip:SetLootRollItem(s.rollID)
    elseif s.link and s.link:find("item:") then
        GameTooltip:SetHyperlink(s.link)
    elseif s.itemID then
        GameTooltip:SetItemByID(s.itemID)
    end
    GameTooltip:Show()
end

--------------------------------------------------
-- Text pieces
--------------------------------------------------
local function InfoText(s)
    local link = s.link
    if not ns.db.showItemLevel or type(link) ~= "string" or not link:find("item:") then return "" end
    local GetInstant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    if not GetInstant then return "" end
    local _, _, subType, equipLoc, _, classID, subClassID = GetInstant(link)
    local slot = equipLoc and equipLoc ~= "" and equipLoc ~= "INVTYPE_NON_EQUIP_IGNORE" and _G[equipLoc]
    if not slot then return "" end
    local kind = slot
    if classID == 2 then
        kind = subType or slot
    elseif classID == 4 and subClassID and subClassID >= 1 and subClassID <= 4 and subType then
        kind = slot .. ", " .. subType
    end
    local GetLevel = (C_Item and C_Item.GetDetailedItemLevelInfo) or GetDetailedItemLevelInfo
    local ok, level = false, nil
    if GetLevel then ok, level = pcall(GetLevel, link) end
    local text = "|cffb0b0b0" .. kind .. "|r"
    if ok and type(level) == "number" and level > 1 then text = level .. "  " .. text end
    return text
end

-- your choice and roll, or what to know before choosing
local function MineText(s)
    local choice = s.choice or s.pending
    if not choice then
        return InfoText(s)
    end
    local roll = ns.MyRoll(s)
    return "You: " .. ChoiceMarkup(choice) .. (ns.LABEL[choice] or "?") .. (roll and (" |cffffffff" .. roll .. "|r") or "")
end

-- the leader, then the winner; short: name and roll only (the rows)
local function ResultText(s, short)
    local d = s.drop
    if d then
        if Safe(d.allPassed) then return "|cff999999Everyone passed|r" end
        local winner = Safe(d.winner)
        if type(winner) == "table" then
            local roll = Safe(winner.roll)
            local text = ChoiceMarkup(StateType(winner.state)) .. ns.ClassName(winner.playerName, winner.playerClass)
                .. (roll and (" |cff40ff40" .. roll .. "|r") or "")
            return short and text or ("Winner: " .. text)
        end
    end
    if s.unknown then return "|cff999999No result|r" end
    local lead = d and Safe(d.currentLeader)
    local leadRoll = type(lead) == "table" and Safe(lead.roll) or nil
    if leadRoll then
        local text = ChoiceMarkup(StateType(lead.state)) .. ns.ClassName(lead.playerName, lead.playerClass)
            .. " |cffffd100" .. leadRoll .. "|r"
        return short and text or ("Leading: " .. text)
    end
    return short and "" or "|cff999999No rolls yet|r"
end

-- "3/5": how many have chosen, while the roll is not decided yet (nil once it is, or with the
-- roll count setting off)
local function Tally(s)
    if not ns.db.showRollCount or s.status == "done" or s.unknown then return nil end
    local d = s.drop
    if not d or Safe(d.winner) or Safe(d.allPassed) then return nil end
    local chose, waiting = ns.SortedRolls(d.rollInfos)
    local total = #chose + #waiting
    if total == 0 then return nil end
    return #chose .. "/" .. total
end

--------------------------------------------------
-- Shared card / row parts (each look in Duel.lua / Compact.lua builds on these)
--------------------------------------------------
local function IconButton(parent)
    local icon = CreateFrame("Button", nil, parent)
    icon.border = icon:CreateTexture(nil, "BACKGROUND")
    icon.border:SetPoint("TOPLEFT", -1, 1)
    icon.border:SetPoint("BOTTOMRIGHT", 1, -1)
    icon.border:SetColorTexture(0, 0, 0, 1)
    icon.texture = icon:CreateTexture(nil, "ARTWORK")
    icon.texture:SetAllPoints()
    icon.texture:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    icon:SetScript("OnEnter", function(self)
        local s = parent.session
        if s then ItemTooltip(self, s) end
    end)
    icon:SetScript("OnLeave", GameTooltip_Hide)
    icon:SetScript("OnClick", function()
        local s = parent.session
        if s and s.link then HandleModifiedItemClick(s.link) end
    end)
    return icon
end

-- "BoP" / "BoE" / "BoU" in the icon's corner (open-roll cards; row icons are too small)
local BIND = {
    [1] = { "BoP", 1, 0.54, 0.29 },
    [2] = { "BoE", 0.45, 0.95, 0.45 },
    [3] = { "BoU", 0.55, 0.75, 1 },
}

local function BindType(s)
    if s.bop then return 1 end
    local item = s.link or s.itemID
    if not item then return nil end
    local GetInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    if not GetInfo then return nil end
    local ok, _, _, _, _, _, _, _, _, _, _, _, _, _, bindType = pcall(GetInfo, item)
    if ok then return bindType end
end

local function SetBind(icon, s)
    local b = BIND[BindType(s) or 0]
    if not b then
        if icon.bind then icon.bind:Hide(); icon.bindBg:Hide() end
        return
    end
    if not icon.bind then
        -- above the cooldown swipe, which is a child frame of the icon
        icon.bindTop = CreateFrame("Frame", nil, icon)
        icon.bindTop:SetAllPoints()
        icon.bindBg = icon.bindTop:CreateTexture(nil, "OVERLAY", nil, 1)
        icon.bindBg:SetColorTexture(0, 0, 0, 0.7)
        icon.bind = Text(icon.bindTop, -3)
        icon.bind:SetDrawLayer("OVERLAY", 2)
        icon.bind:SetPoint("TOPLEFT", 2, -2)
        icon.bindBg:SetPoint("TOPLEFT", icon.bind, "TOPLEFT", -2, 2)
        icon.bindBg:SetPoint("BOTTOMRIGHT", icon.bind, "BOTTOMRIGHT", 2, -1)
    end
    icon.bindTop:SetFrameLevel(icon:GetFrameLevel() + 5)
    icon.bind:SetText(b[1])
    icon.bind:SetTextColor(b[2], b[3], b[4])
    icon.bind:Show()
    icon.bindBg:Show()
end

-- a green "upgrade" arrow in the icon's bottom-left corner (open-roll cards), from Pawn's verdict
local UPGRADE_ATLAS = "bags-greenarrow"
local PAWN_ARROW = "Interface\\AddOns\\Pawn\\Textures\\UpgradeArrow"
local hasUpgradeAtlas = C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(UPGRADE_ATLAS) ~= nil

-- the "Animate upgrade arrow" setting's value, and a factor on the arrow's pace. Until the setting
-- is first set, its value follows EllesmereUI's Relaxed Animations ("Bar & Icon Effects"), or is
-- on without EllesmereUI; once set it is the player's own. The pace is EllesmereUI's Animation
-- Speed either way (normal without it).
function ns.UpgradeMotion()
    local euiOn, speed
    if ns.EuiMotion then euiOn, speed = ns.EuiMotion("effects") end
    local on = ns.db.animateUpgrade
    if on == nil then on = euiOn ~= false end
    return on and true or false, speed or 1
end
local UpgradeMotion = ns.UpgradeMotion

ns.UPGRADE_MOTION_TIP = "The upgrade arrow bobs gently.\n\nUntil you change this, it follows "
    .. "EllesmereUI's Relaxed Animations (\"Bar & Icon Effects\"); without EllesmereUI it starts on. "
    .. "The arrow moves at EllesmereUI's Animation Speed. Defaults puts it back to following."

local BOB_TIME = 0.6   -- seconds of one rise (then it sinks back as long)

-- a slow bob up and down on the arrow alone (a text-free texture: nothing else on the card moves)
local function BobArrow(tex)
    local on, speed = UpgradeMotion()
    if not on then
        if tex.bob then tex.bob:Stop() end
        return
    end
    if not tex.bob then
        -- up, then down, repeated: the loop starts over at rest. (A BOUNCE loop turned around at
        -- the top with a one-frame jump back to rest.)
        tex.bob = tex:CreateAnimationGroup()
        tex.bob:SetLooping("REPEAT")
        tex.bobUp = tex.bob:CreateAnimation("Translation")
        tex.bobUp:SetOrder(1)
        tex.bobUp:SetSmoothing("IN_OUT")
        tex.bobDown = tex.bob:CreateAnimation("Translation")
        tex.bobDown:SetOrder(2)
        tex.bobDown:SetSmoothing("IN_OUT")
    end
    local lift = math_max(2, math.floor((tex:GetHeight() or 0) * 0.2 + 0.5))
    local time = BOB_TIME * (speed or 1)
    if tex.bobLift ~= lift or tex.bobTime ~= time then
        tex.bob:Stop()
        tex.bobUp:SetOffset(0, lift)
        tex.bobDown:SetOffset(0, -lift)
        tex.bobUp:SetDuration(time)
        tex.bobDown:SetDuration(time)
        tex.bobLift, tex.bobTime = lift, time
    end
    if not tex.bob:IsPlaying() then tex.bob:Play() end
end

local function SetUpgrade(icon, s)
    if not (ns.db.markUpgrades and s.upgrade == true) then
        if icon.upgrade then
            if icon.upgrade.bob then icon.upgrade.bob:Stop() end
            icon.upgrade:Hide()
        end
        return
    end
    if not icon.upgrade then
        -- above the cooldown swipe, like the bind tag
        icon.upgradeTop = CreateFrame("Frame", nil, icon)
        icon.upgradeTop:SetAllPoints()
        icon.upgrade = icon.upgradeTop:CreateTexture(nil, "OVERLAY", nil, 3)
        if hasUpgradeAtlas then icon.upgrade:SetAtlas(UPGRADE_ATLAS) else icon.upgrade:SetTexture(PAWN_ARROW) end
        icon.upgrade:SetPoint("BOTTOMLEFT", 1, 1)
    end
    icon.upgradeTop:SetFrameLevel(icon:GetFrameLevel() + 5)
    local size = math_max(10, math.floor((icon:GetWidth() or 0) * 0.4 + 0.5))
    icon.upgrade:SetSize(size, size)
    icon.upgrade:Show()
    BobArrow(icon.upgrade)
end

local function Release(f)
    f.session = nil
    f:SetScript("OnUpdate", nil)
    if f.pulse then f.pulse:Stop() end
    f:Hide()
    if live[f] then
        live[f] = nil
        free[f.kind] = free[f.kind] or {}
        local pool = free[f.kind]
        pool[#pool + 1] = f
    end
end

local function Parts(f)
    f:EnableMouse(true)
    f.icon = IconButton(f)
    f.name = Text(f, 0, "GameFontNormal")
    f.won = f:CreateTexture(nil, "BACKGROUND", nil, 1)
    -- a faint flat tint: a gradient's alpha is not kept on this client and filled the row in gold
    f.won:SetColorTexture(1, 0.82, 0, 0.08)
    f.fade = f:CreateAnimationGroup()
    local a = f.fade:CreateAnimation("Alpha")
    a:SetFromAlpha(0)
    a:SetToAlpha(1)
    a:SetDuration(0.2)
    f:SetScript("OnEnter", function(self)
        if self.session then RollsTooltip(self, self.session) end
    end)
    f:SetScript("OnLeave", GameTooltip_Hide)
end

local BUTTON_ORDER = { ns.NEED, ns.GREED, ns.DISENCHANT, ns.TRANSMOG }

-- each look: { card = { kind, New, Layout, Fill }, row = { ... } }, added by Duel.lua and Compact.lua
ns.LOOKS = {}

-- the pieces Duel.lua builds on
ns.UI = {
    M = M, Text = Text, StyleText = StyleText, fontStrings = fontStrings, Parts = Parts, ART = ART,
    ChoiceMarkup = ChoiceMarkup, SetChoiceTexture = SetChoiceTexture, InfoText = InfoText,
    ButtonIcon = ButtonIcon, SizeButtonIcon = SizeButtonIcon, SetBind = SetBind, SetUpgrade = SetUpgrade, PlainText = PlainText,
    ResultText = ResultText, RollsTooltip = RollsTooltip, Tally = Tally, GUARD = GUARD, URGENT = URGENT,
    BUTTON_ORDER = BUTTON_ORDER,
    Parent = function(kind) return kind == "row" and rwin or win end,
}

--------------------------------------------------
-- Placement and refresh
--------------------------------------------------
local function Place(s, kind, y)
    local look = ns.LOOKS[ns.db.look] or ns.LOOKS.duel
    local impl = look[kind]
    local parent = kind == "row" and rwin or win
    local f = s.frame
    if not f or f.kind ~= impl.kind or f.session ~= s then
        f = (free[impl.kind] and tremove(free[impl.kind])) or impl.New()
        f.kind = impl.kind
        live[f] = true
        f.y = nil
    end
    if f:GetParent() ~= parent then f:SetParent(parent) end
    if f.layout ~= ns.layoutVersion then
        impl.Layout(f)
        f.layout = ns.layoutVersion
    end
    if kind == "card" and f.y ~= y then f.guard = GetTime() + GUARD end
    impl.Fill(f, s)
    f:ClearAllPoints()
    f:SetPoint("TOPLEFT", parent, "TOPLEFT", M.pad, -y)
    f.y = y
    return f
end

-- shows or hides a window's header; returns where the content starts
local function Header(w, shown)
    w.header:SetShown(shown)
    if not shown then return M.pad end
    w.header:SetHeight(M.header)
    return M.pad + M.header + 3
end

-- sizes a window to its content (or a placeholder line), then shows or hides it
local function Close(w, y, tail, hasContent, placeholder)
    placeholder = not hasContent and placeholder or nil
    w.empty:SetShown(placeholder ~= nil)
    if placeholder then
        w.empty:ClearAllPoints()
        w.empty:SetPoint("TOP", w, "TOP", 0, -y - 4)
        w.empty:SetText(placeholder)
        y = y + M.lineH + 10
        tail = 0
    end
    w:SetHeight(math_max(1, y - tail + M.pad))
    if hasContent or placeholder then
        if not w:IsShown() then
            w:Show()
            w.fade:Play()
        end
    else
        w:Hide()
    end
end

local ApplyPosition

function ns.Refresh()
    if not win then return end
    local db = ns.db
    Measure()
    -- open: rolls still running (cards); rest / lost: rolls that closed, until decided (rows)
    local open, rest, lost, active = {}, {}, {}, 0
    for _, s in ipairs(ns.order) do
        if ns.Shown(s) then
            if s.status ~= "done" then active = active + 1 end
            if s.status == "rolling" then
                open[#open + 1] = s
            else
                local won, beaten = ns.Outcome(s)
                if won or beaten then ns.Settle(s) end
                if db.showRows then
                    local group = beaten and lost or rest
                    group[#group + 1] = s
                end
            end
        end
    end
    for _, s in ipairs(lost) do rest[#rest + 1] = s end
    local unlocked = ns.previewing or not db.locked

    -- the cards
    local used = {}
    local y, tail = Header(win, M.headerOn), 0
    for i = 1, math_min(#open, db.maxCards) do
        local f = Place(open[i], "card", y)
        used[f] = true
        y = y + f:GetHeight() + M.cardGap
        tail = M.cardGap
    end
    local waiting = #open - db.maxCards
    queued:SetShown(waiting > 0)
    if waiting > 0 then
        queued:ClearAllPoints()
        queued:SetPoint("TOPLEFT", M.pad + M.box, -y)
        queued:SetText(("+%d more waiting"):format(waiting))
        y = y + M.lineH + 2
        tail = 2
    end
    win.count:SetText(active > 0 and ("(" .. active .. ")") or "")
    win.tag:SetShown(ns.previewing)
    Close(win, y, tail, #open > 0, unlocked and (ns.previewing and "No open rolls - press Restart preview"
        or "Open rolls show here. Drag the header to move, /ulr lock to lock") or nil)

    -- the rows, in their own window
    -- more rows than fit: the mouse wheel scrolls them (only then, so the camera keeps its wheel)
    y, tail = Header(rwin, unlocked), 0
    local maxRows = db.maxRows
    local maxScroll = math_max(0, #rest - maxRows)
    scroll = math_max(0, math_min(scroll, maxScroll))
    rwin:EnableMouseWheel(maxScroll > 0)
    for i = scroll + 1, math_min(#rest, scroll + maxRows) do
        local f = Place(rest[i], "row", y)
        used[f] = true
        y = y + f:GetHeight() + M.rowGap
        tail = M.rowGap
    end
    local extra = #rest - scroll - maxRows
    more:SetShown(extra > 0)
    if extra > 0 then
        more:ClearAllPoints()
        more:SetPoint("TOPLEFT", M.pad + M.box, -y - 1)
        more:SetText(("+%d more (scroll)"):format(extra))
        y = y + M.lineH + 2
        tail = 2
    end
    Close(rwin, y, tail, #rest > 0 and maxRows > 0,
        unlocked and db.showRows and maxRows > 0 and "Rolls you chose on show here" or nil)

    for f in pairs(live) do
        if not used[f] then Release(f) end
    end
    -- the rows window, never moved on its own, hangs under the cards: keep it next to what shows
    if not db.rowsPos and not rwin.moving and not ns.euiUnlock then ApplyPosition(rwin) end
end

--------------------------------------------------
-- Position: each window keeps { x, top, bottom } in UIParent units under its own key
--------------------------------------------------
local function SavePosition(w)
    local sc = w:GetScale()
    local left, top, bottom = w:GetLeft(), w:GetTop(), w:GetBottom()
    if not left then return end
    ns.db[w.posKey] = { x = left * sc, top = top * sc, bottom = bottom * sc }
end

function ApplyPosition(w)
    local db, sc = ns.db, w:GetScale()
    w:ClearAllPoints()
    local p = db[w.posKey]
    if p and p.x then
        if db.growUp then
            w:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", p.x / sc, (p.bottom or 300) / sc)
        else
            w:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", p.x / sc, (p.top or 600) / sc)
        end
    elseif w == rwin then
        -- not placed yet: just past the cards (or where they would be, while none show)
        local shown = win:IsShown()
        if db.growUp then
            w:SetPoint("BOTTOMLEFT", win, shown and "TOPLEFT" or "BOTTOMLEFT", 0, shown and 6 or 0)
        else
            w:SetPoint("TOPLEFT", win, shown and "BOTTOMLEFT" or "TOPLEFT", 0, shown and -6 or 0)
        end
    elseif db.growUp then
        w:SetPoint("BOTTOM", UIParent, "BOTTOM", 0, 260 / sc)
    else
        w:SetPoint("TOP", UIParent, "TOP", 0, -200 / sc)
    end
end

ns.ResetPosition = function()
    ns.db.pos, ns.db.rowsPos = nil, nil
    ApplyPosition(win)
    ApplyPosition(rwin)
end

--------------------------------------------------
-- Style and settings
--------------------------------------------------
local function ApplyWindowStyle(w)
    local st, db = Style(), ns.db
    if st.win then
        w:SetBackdrop(st.win)
        local bg, edge = st.winBg, st.winEdge
        w:SetBackdropColor(bg[1], bg[2], bg[3], db.opacity)
        w:SetBackdropBorderColor(edge[1], edge[2], edge[3], (edge[4] or 1) * math_max(db.opacity, 0.35))
    else
        w:SetBackdrop(nil)
    end
    local header = w.header
    header.bg:SetShown(st.headerBg and true or false)
    header.bg:SetColorTexture(0.035, 0.04, 0.05, 0.75 * math_max(db.opacity, 0.3))
    w:SetWidth(w == rwin and (db.rowsWidth or db.width) or db.width)
    w:SetScale(db.scale)
    header:ClearAllPoints()
    header:SetPoint("TOPLEFT", st.pad, -st.pad)
    header:SetPoint("TOPRIGHT", -st.pad, -st.pad)
end

local lastWidthSig
function ns.ApplySettings()
    if not win then return end
    ns.layoutVersion = ns.layoutVersion + 1
    if ns.CheckUpgrades then ns.CheckUpgrades() end
    for fs in pairs(fontStrings) do StyleText(fs) end
    ApplyWindowStyle(win)
    ApplyWindowStyle(rwin)
    if not ns.euiUnlock then
        ApplyPosition(win)
        ApplyPosition(rwin)
    end
    ns.Refresh()
    if ns.SyncConfig then ns.SyncConfig() end
    -- EllesmereUI elements width-matched to the open rolls follow a width or scale change
    local sig = (ns.db.width or 0) .. ":" .. (ns.db.rowsWidth or 0) .. ":" .. (ns.db.scale or 1)
    if sig ~= lastWidthSig then
        lastWidthSig = sig
        if ns.NotifyEllesmereWidth then ns.NotifyEllesmereWidth() end
    end
end

-- the preview: samples while at least one reason ("config", "slash", "eui") wants them
local previewReasons = {}
function ns.StartPreview(reason)
    previewReasons[reason or "slash"] = true
    if not ns.previewing then
        ns.previewing = true
        ns.ShowSamples()
    end
    ns.Refresh()
end

function ns.StopPreview(reason)
    previewReasons[reason or "slash"] = nil
    if next(previewReasons) then return end
    ns.previewing = false
    ns.HideSamples()
end

--------------------------------------------------
-- Setup
--------------------------------------------------
local function HeaderButton(parent, texture, tip, onClick)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(16, 16)
    b:SetNormalTexture(texture)
    b:SetHighlightTexture(texture, "ADD")
    b:GetNormalTexture():SetVertexColor(0.8, 0.8, 0.8)
    b:SetScript("OnClick", onClick)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(tip)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", GameTooltip_Hide)
    return b
end

-- a window with a header to drag it by, a placeholder line, and its own saved spot
local function NewWindow(name, posKey, titleText)
    local w = CreateFrame("Frame", name, UIParent, "BackdropTemplate")
    w.posKey = posKey
    w:SetFrameStrata("HIGH")
    w:SetClampedToScreen(true)
    w:SetMovable(true)
    w:SetSize(ns.db.width, 60)
    w:Hide()
    w.fade = w:CreateAnimationGroup()
    local a = w.fade:CreateAnimation("Alpha")
    a:SetFromAlpha(0)
    a:SetToAlpha(1)
    a:SetDuration(0.15)

    local header = CreateFrame("Frame", nil, w)
    header.bg = header:CreateTexture(nil, "BACKGROUND")
    header.bg:SetAllPoints()
    header:EnableMouse(true)
    header:RegisterForDrag("LeftButton")
    header:SetScript("OnDragStart", function()
        if ns.previewing or not ns.db.locked then
            w.moving = true
            w:StartMoving()
        end
    end)
    header:SetScript("OnDragStop", function()
        if not w.moving then return end
        w.moving = nil
        w:StopMovingOrSizing()
        w:SetUserPlaced(false)   -- the spot lives in Undrath_LootRollsDB, not the layout cache
        SavePosition(w)
        ApplyPosition(w)
    end)
    local title = Text(header, 0, "GameFontNormal")
    title:SetPoint("LEFT", 8, 0)
    title:SetText(titleText)
    title:SetTextColor(1, 0.82, 0)
    w.title = title
    local line = header:CreateTexture(nil, "ARTWORK")
    line:SetColorTexture(1, 1, 1, 0.12)
    line:SetHeight(1)
    line:SetPoint("BOTTOMLEFT", 0, -2)
    line:SetPoint("BOTTOMRIGHT", 0, -2)
    w.header = header

    w.empty = Text(w, -1, "GameFontDisableSmall")
    w.empty:SetJustifyH("CENTER")
    return w
end

function ns.InitWindow()
    win = NewWindow("Undrath_LootRollsFrame", "pos", "Loot Rolls")
    rwin = NewWindow("Undrath_LootRollsRolledFrame", "rowsPos", "Rolled")
    ns.windows = { cards = win, rows = rwin }
    ns.SavePosition, ns.ApplyPosition = SavePosition, ApplyPosition

    local header = win.header
    win.count = Text(header, -2, "GameFontDisableSmall")
    win.count:SetPoint("LEFT", win.title, "RIGHT", 4, 0)
    win.tag = Text(header, -2)
    win.tag:SetPoint("LEFT", win.count, "RIGHT", 6, 0)
    win.tag:SetText("|cff66ccffPREVIEW - drag to move|r")
    local gear = HeaderButton(header, "Interface\\WorldMap\\Gear_64Grey", "Settings  (/ulr)", function() ns.OpenSettings() end)
    gear:SetPoint("RIGHT", -2, 0)
    if ToggleLootHistoryFrame then
        local hist = HeaderButton(header, "Interface\\Buttons\\UI-GuildButton-PublicNote-Up", "Loot History",
            function() ToggleLootHistoryFrame() end)
        hist:SetPoint("RIGHT", gear, "LEFT", -4, 0)
    end
    queued = Text(win, -2, "GameFontDisableSmall")

    more = Text(rwin, -2, "GameFontDisableSmall")
    rwin:SetScript("OnMouseWheel", function(_, delta)
        scroll = scroll - delta
        ns.Refresh()
    end)

    ApplyWindowStyle(win)
    ApplyWindowStyle(rwin)
    ApplyPosition(win)
    ApplyPosition(rwin)
end
