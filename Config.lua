local _, ns = ...

--------------------------------------------------
-- SETTINGS WINDOW (/ulr)
-- Opening it shows sample rolls in the real window (click their buttons to see a roll play out)
-- and unlocks it for dragging; every change applies to the samples at once.
--------------------------------------------------
local CreateFrame = CreateFrame
local math_floor = math.floor

local frame
local widgets = {}

local function Changed()
    ns.ApplySettings()
end

local function Round(v, step)
    return math_floor(v / step + 0.5) * step
end

local function Label(parent, text, template)
    local fs = parent:CreateFontString(nil, "OVERLAY", template or "GameFontNormalSmall")
    fs:SetText(text)
    fs:SetJustifyH("LEFT")
    return fs
end

local function Tooltip(region, tip)
    if not tip then return end
    region:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(tip, 1, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    region:SetScript("OnLeave", GameTooltip_Hide)
end

local function Check(parent, text, key, tip)
    local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    cb:SetSize(24, 24)
    if type(cb.Text) == "table" then cb.Text:SetText("") end
    if type(cb.text) == "table" then cb.text:SetText("") end
    local label = Label(cb, text, "GameFontHighlight")
    label:SetPoint("LEFT", cb, "RIGHT", 2, 1)
    cb:SetHitRectInsets(0, -(label:GetStringWidth() + 6), 0, 0)
    cb:SetScript("OnClick", function(self)
        ns.db[key] = self:GetChecked() and true or false
        Changed()
    end)
    Tooltip(cb, tip)
    cb.Sync = function() cb:SetChecked(ns.db[key] and true or false) end
    cb.height = 26
    widgets[#widgets + 1] = cb
    return cb
end

-- until set, it shows the value taken from EllesmereUI's Relaxed Animations (ns.UpgradeMotion)
local function AnimateCheck(parent)
    local cb = Check(parent, "Animate upgrade arrow", "animateUpgrade", ns.UPGRADE_MOTION_TIP)
    cb.Sync = function() cb:SetChecked((ns.UpgradeMotion())) end
    return cb
end

-- get / set in the slider's units (e.g. percent for the scale)
local function Slider(parent, text, minV, maxV, step, format, get, set, tip)
    local holder = CreateFrame("Frame", nil, parent)
    holder:SetSize(220, 38)
    local title = Label(holder, text)
    title:SetPoint("TOPLEFT", 2, 0)
    local value = Label(holder, "", "GameFontHighlightSmall")
    value:SetPoint("TOPRIGHT", -2, 0)
    local s = CreateFrame("Slider", nil, holder, "BackdropTemplate")
    s:SetOrientation("HORIZONTAL")
    s:SetHeight(17)
    s:SetPoint("TOPLEFT", 0, -14)
    s:SetPoint("TOPRIGHT", 0, -14)
    s:SetBackdrop({ bgFile = "Interface\\Buttons\\UI-SliderBar-Background",
        edgeFile = "Interface\\Buttons\\UI-SliderBar-Border", tile = true, tileSize = 8, edgeSize = 8,
        insets = { left = 3, right = 3, top = 6, bottom = 6 } })
    s:SetThumbTexture("Interface\\Buttons\\UI-SliderBar-Button-Horizontal")
    s:SetMinMaxValues(minV, maxV)
    s:SetValueStep(step)
    if s.SetObeyStepOnDrag then s:SetObeyStepOnDrag(true) end
    s:EnableMouseWheel(true)
    s:SetScript("OnMouseWheel", function(self, delta)
        self:SetValue(math.max(minV, math.min(maxV, self:GetValue() + delta * step)))
    end)
    s:SetScript("OnValueChanged", function(_, v)
        if holder.syncing then return end
        v = Round(v, step)
        value:SetText(format(v))
        if get() ~= v then
            set(v)
            Changed()
        end
    end)
    Tooltip(s, tip)
    holder.Sync = function()
        holder.syncing = true
        local v = get()
        s:SetValue(v)
        value:SetText(format(v))
        holder.syncing = false
    end
    holder.height = 42
    widgets[#widgets + 1] = holder
    return holder
end

local function KeySlider(parent, text, key, minV, maxV, step, format, tip)
    return Slider(parent, text, minV, maxV, step, format,
        function() return ns.db[key] end,
        function(v) ns.db[key] = v end, tip)
end

-- a button that steps through a few choices (right-click goes back)
local function Cycle(parent, text, key, options, tip)
    local holder = CreateFrame("Frame", nil, parent)
    holder:SetSize(220, 40)
    local title = Label(holder, text)
    title:SetPoint("TOPLEFT", 2, 0)
    local b = CreateFrame("Button", nil, holder, "UIPanelButtonTemplate")
    b:SetPoint("TOPLEFT", 0, -14)
    b:SetPoint("TOPRIGHT", 0, -14)
    b:SetHeight(22)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:SetScript("OnClick", function(_, button)
        local index = 1
        for i, o in ipairs(options) do
            if o[1] == ns.db[key] then index = i end
        end
        index = index + (button == "RightButton" and -1 or 1)
        if index > #options then index = 1 elseif index < 1 then index = #options end
        ns.db[key] = options[index][1]
        Changed()
    end)
    Tooltip(b, tip)
    holder.Sync = function()
        local label = options[1][2]
        for _, o in ipairs(options) do
            if o[1] == ns.db[key] then label = o[2] end
        end
        b:SetText(label .. "  |cff999999>|r")
    end
    holder.height = 44
    widgets[#widgets + 1] = holder
    return holder
end

local function Heading(parent, text)
    local fs = Label(parent, text, "GameFontNormal")
    fs.height = 22
    return fs
end

-- lays the given widgets out top to bottom in a column
local function Column(parent, x, items)
    local y = -44
    for _, w in ipairs(items) do
        w:ClearAllPoints()
        w:SetPoint("TOPLEFT", parent, "TOPLEFT", x + (w.indent or 0), y)
        if w.SetWidth and w.height ~= 26 and w.height ~= 22 then w:SetWidth(220) end
        y = y - w.height
    end
    return -y
end

function ns.SyncConfig()
    if not frame or not frame:IsShown() then return end
    for _, w in ipairs(widgets) do w.Sync() end
end

local function Build()
    frame = CreateFrame("Frame", "Undrath_LootRollsConfig", UIParent, "BackdropTemplate")
    frame:SetSize(520, 100)
    frame:SetPoint("LEFT", UIParent, "LEFT", 60, 40)
    frame:SetFrameStrata("DIALOG")
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        self:SetUserPlaced(false)
    end)
    frame:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark",
        edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border", tile = true, tileSize = 32, edgeSize = 24,
        insets = { left = 6, right = 6, top = 6, bottom = 6 } })
    frame:Hide()
    tinsert(UISpecialFrames, "Undrath_LootRollsConfig")   -- Escape closes it

    local title = Label(frame, "Undrath Loot Rolls", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 18, -16)
    local hint = Label(frame, "Changes show live on the sample rolls. Drag each window by its header.",
        "GameFontDisableSmall")
    hint:SetPoint("LEFT", title, "RIGHT", 10, -1)
    local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -4, -4)

    local pct = function(v) return v .. "%" end
    local px = function(v) return v .. " px" end
    local num = function(v) return tostring(v) end
    local sec = function(v) return v .. " s" end

    local left = {
        Heading(frame, "Layout"),
        Slider(frame, "Scale", 50, 200, 5, pct,
            function() return Round(ns.db.scale * 100, 1) end,
            function(v) ns.db.scale = v / 100 end),
        KeySlider(frame, "Width: open rolls", "width", 200, 800, 10, px),
        Slider(frame, "Width: rolled", 200, 800, 10, px,
            function() return ns.db.rowsWidth or ns.db.width end,
            function(v) ns.db.rowsWidth = v end),
        KeySlider(frame, "Open rolls shown (cards)", "maxCards", 1, 8, 1, num,
            "Rolls beyond this wait their turn and show as \"+N more\"."),
        KeySlider(frame, "Rolled items shown (rows)", "maxRows", 0, 10, 1, num,
            "More rows than this can be scrolled with the mouse wheel."),
        KeySlider(frame, "Button height", "buttonSize", 16, 34, 1, px),
        Check(frame, "Grow upward", "growUp", "Anchor the window at its bottom edge so new rolls push it up."),
        Check(frame, "Lock position", "locked", "Unlocked, the header can be dragged even outside the preview."),
    }
    local right = {
        Heading(frame, "Look"),
        Cycle(frame, "Look", "look", { { "duel", "Roll Duel" }, { "compact", "Compact" } },
            "Roll Duel: big cards with the top rolls as bars. Compact: a dense dark list with lettered keys."),
        KeySlider(frame, "Roll Duel: players shown per roll", "duelBars", 0, 10, 1, num,
            "How many of the best rolls show as bars on a card, besides your own."),
        Slider(frame, "Background opacity", 0, 100, 5, pct,
            function() return Round(ns.db.opacity * 100, 1) end,
            function(v) ns.db.opacity = v / 100 end),
        KeySlider(frame, "Font size", "fontSize", 8, 18, 1, num),
        Check(frame, "Font outline", "fontOutline", "Ignored while the EllesmereUI font is used: its outline mode applies."),
        Check(frame, "Use EllesmereUI font", "euiFont", "With EllesmereUI loaded: its global font and outline mode."),
        Check(frame, "Show header", "showHeader", "The header always shows while the preview runs or the window is unlocked."),
        Heading(frame, "Information"),
        Check(frame, "Item level and slot", "showItemLevel"),
        Check(frame, "Timer seconds", "showTimerText"),
        Check(frame, "Roll count (3/5)", "showRollCount"),
        Check(frame, "Mark upgrades (Pawn)", "markUpgrades",
            "With Pawn loaded: a green arrow on the item's icon when Pawn calls it an upgrade."),
        AnimateCheck(frame),
        Check(frame, "Keep rolls I chose on as rows", "showRows",
            "Off: a roll leaves the window as soon as you have chosen."),
        KeySlider(frame, "Decided rows stay for", "holdTime", 2, 30, 1, sec),
        Check(frame, "Auto-confirm Bind on Pickup", "autoConfirmBind",
            "Skip the \"will bind it to you\" question when you choose on a Bind on Pickup item."),
    }
    local h = math.max(Column(frame, 18, left), Column(frame, 276, right))

    local function Button(text, width, onClick)
        local b = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
        b:SetSize(width, 24)
        b:SetText(text)
        b:SetScript("OnClick", onClick)
        return b
    end
    local restart = Button("Restart preview", 130, function()
        ns.ShowSamples()
    end)
    restart:SetPoint("BOTTOMLEFT", 18, 16)
    local resetPos = Button("Reset position", 120, function()
        ns.ResetPosition()
        ns.Refresh()
    end)
    resetPos:SetPoint("LEFT", restart, "RIGHT", 6, 0)
    local defaults = Button("Defaults", 100, function()
        ns.ResetSettings()
        Changed()
    end)
    defaults:SetPoint("LEFT", resetPos, "RIGHT", 6, 0)
    local done = Button("Done", 90, function() frame:Hide() end)
    done:SetPoint("BOTTOMRIGHT", -18, 16)

    frame:SetHeight(h + 56)
    frame:SetScript("OnShow", function()
        ns.StartPreview("config")
        ns.SyncConfig()
    end)
    frame:SetScript("OnHide", function()
        ns.StopPreview("config")
    end)
end

function ns.ToggleConfig()
    if not frame then Build() end
    frame:SetShown(not frame:IsShown())
end

function ns.InitConfig()
    -- an entry in Options > AddOns that opens the window
    if Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory then
        pcall(function()
            local panel = CreateFrame("Frame")
            local text = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
            text:SetPoint("TOPLEFT", 16, -16)
            text:SetText("Undrath Loot Rolls is set up in its own window, with a live preview of the roll frames.")
            local b = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
            b:SetSize(200, 26)
            b:SetPoint("TOPLEFT", text, "BOTTOMLEFT", 0, -12)
            b:SetText("Open Undrath Loot Rolls settings")
            b:SetScript("OnClick", function()
                if SettingsPanel and SettingsPanel:IsShown() then HideUIPanel(SettingsPanel) end
                if not frame or not frame:IsShown() then ns.ToggleConfig() end
            end)
            local category = Settings.RegisterCanvasLayoutCategory(panel, "Undrath Loot Rolls")
            Settings.RegisterAddOnCategory(category)
        end)
    end
end
