local _, ns = ...

--------------------------------------------------
-- ELLESMEREUI UNLOCK MODE
-- With EllesmereUI loaded, both windows (open rolls and rolled items) show up as movers in its
-- Unlock Mode. The preview samples run while Unlock Mode is open so the windows have content.
-- Unlock Mode hands positions over as the frame's CENTER relative to UIParent's CENTER; they are
-- kept in Undrath_LootRollsDB in this addon's own form ({ x, top, bottom }), so growing up/down still works.
--------------------------------------------------
local EUI
local PLUGIN = "Undrath_LootRolls"   -- the settings page's plugin id

-- per element: the window, and the positions loadPos reported this session (a Cancel saves one back)
local ELEMENTS = {
    -- widthKey: the setting each window's width lives in (the cog's Width box and width matches set it)
    { key = "Undrath_LootRolls_Open", label = "Loot Rolls", window = "cards", order = 1, widthKey = "width", optionsHighlight = "Width: open rolls" },
    { key = "Undrath_LootRolls_Rolled", label = "Loot Rolls: Rolled", window = "rows", order = 2, widthKey = "rowsWidth", optionsHighlight = "Width: rolled" },
}

local function Window(e) return ns.windows and ns.windows[e.window] end

local function Size(w)
    local sc = w:GetScale()
    return w:GetWidth() * sc, math.max(w:GetHeight(), 20) * sc
end

-- width limits a width match or the cog's Width box can set
local MIN_W, MAX_W = 200, 800
local applyingEUIWidth   -- true while a width EllesmereUI set is being applied

local function SetWidth(e, w)
    w = tonumber(w)
    if not w or w ~= w then return end
    w = math.max(MIN_W, math.min(MAX_W, math.floor(w + 0.5)))
    if ns.db[e.widthKey] == w then return end
    ns.db[e.widthKey] = w
    -- EllesmereUI set this width (a width match or the cog): telling it back would loop
    applyingEUIWidth = true
    local ok, err = pcall(ns.ApplySettings)
    applyingEUIWidth = nil
    if not ok then error(err, 0) end
end

-- elements width-matched to a window follow a width or scale set in /ulr
function ns.NotifyEllesmereWidth()
    if not (EUI and EUI.NotifyElementResized) or applyingEUIWidth then return end
    for _, e in ipairs(ELEMENTS) do pcall(EUI.NotifyElementResized, e.key) end
end

local function LoadPos(e)
    local w = Window(e)
    local p = w and ns.db[w.posKey]
    if not (p and p.x) then return nil end
    local W, H = Size(w)
    local uiW, uiH = UIParent:GetSize()
    local cy
    if ns.db.growUp then cy = (p.bottom or 300) + H / 2 else cy = (p.top or 600) - H / 2 end
    local pos = { point = "CENTER", relPoint = "CENTER", x = p.x + W / 2 - uiW / 2, y = cy - uiH / 2 }
    e.reported = e.reported or {}
    e.reported[#e.reported + 1] = pos
    return { point = pos.point, relPoint = pos.relPoint, x = pos.x, y = pos.y }
end

local function SavePos(e, point, relPoint, x, y)
    local w = Window(e)
    if not w then return end
    if point == "CENTER" and relPoint == "CENTER" and x and y then
        -- the value loadPos handed out (Cancel restoring it): what is stored already stands
        for _, r in ipairs(e.reported or {}) do
            if r.x == x and r.y == y then return end
        end
        local W, H = Size(w)
        local uiW, uiH = UIParent:GetSize()
        local left, top = uiW / 2 + x - W / 2, uiH / 2 + y + H / 2
        ns.db[w.posKey] = { x = left, top = top, bottom = top - H }
    else
        ns.SavePosition(w)
    end
    if not ns.euiUnlock then ns.ApplyPosition(w) end
end

local function Register()
    local list = {}
    -- the cog menu's Element Options opens the settings page (EllesmereUI with elementOptions)
    local module = ns.euiPlugin and EUI.GetPluginModuleKey and EUI.GetPluginModuleKey(PLUGIN, "Settings")
    for _, e in ipairs(ELEMENTS) do
        list[#list + 1] = EUI.MakeUnlockElement({
            key = e.key,
            label = e.label,
            group = "Undrath Loot Rolls",
            order = 900 + e.order,
            setWidth = function(_, w) SetWidth(e, w) end,   -- no setHeight: the height follows the rolls shown
            noInitHook = true,     -- the addon places its windows itself (they grow from an edge)
            noSpecLayout = true,
            elementOptions = module and { module = module, page = "Settings", sectionName = "LAYOUT",
                highlightText = e.optionsHighlight } or nil,
            getFrame = function() return Window(e) end,
            -- in the window's own units (what setWidth takes; EllesmereUI converts between scales)
            getSize = function()
                local w = Window(e)
                if w then return w:GetWidth(), math.max(w:GetHeight(), 20) end
                return ns.db[e.widthKey] or ns.db.width, 60
            end,
            isHidden = function() return false end,
            savePos = function(_, point, relPoint, x, y) SavePos(e, point, relPoint, x, y) end,
            loadPos = function() return LoadPos(e) end,
            clearPos = function()
                local w = Window(e)
                if w then
                    ns.db[w.posKey] = nil
                    ns.ApplyPosition(w)
                end
            end,
            applyPos = function()
                local w = Window(e)
                if w and not ns.euiUnlock then ns.ApplyPosition(w) end
            end,
        })
    end
    EUI:RegisterUnlockElements(list, "Undrath_LootRolls")

    if EUI.RegisterUnlockModeListener then
        local saved
        EUI:RegisterUnlockModeListener("Undrath_LootRolls", function(active, closeAction)
            if active then
                saved = { pos = ns.db.pos and CopyTable(ns.db.pos), rowsPos = ns.db.rowsPos and CopyTable(ns.db.rowsPos) }
                for _, e in ipairs(ELEMENTS) do e.reported = nil end
                ns.euiUnlock = true
                ns.StartPreview("eui")
            else
                ns.euiUnlock = nil
                if closeAction == "discard" and saved then
                    ns.db.pos, ns.db.rowsPos = saved.pos, saved.rowsPos
                end
                saved = nil
                ns.StopPreview("eui")
                ns.ApplySettings()
            end
        end)
    end
end

--------------------------------------------------
-- SETTINGS PAGE in the EllesmereUI panel (its plugin API, see EllesmereUI/PLUGINS_API.md).
-- The same settings as the /ulr window; the sample rolls run while the page is shown.
--------------------------------------------------

local function Changed()
    ns.ApplySettings()
end

local function Slider(text, key, minV, maxV, step, tip)
    return { type = "slider", text = text, tooltip = tip, min = minV, max = maxV, step = step,
        getValue = function() return ns.db[key] end,
        setValue = function(v) ns.db[key] = v; Changed() end }
end

local function Percent(text, key, minV, maxV, step, tip)
    return { type = "slider", text = text, tooltip = tip, min = minV, max = maxV, step = step,
        getValue = function() return math.floor((ns.db[key] or 0) * 100 + 0.5) end,
        setValue = function(v) ns.db[key] = v / 100; Changed() end }
end

local function Toggle(text, key, tip)
    return { type = "toggle", text = text, tooltip = tip,
        getValue = function() return ns.db[key] and true or false end,
        setValue = function(v) ns.db[key] = v and true or false; Changed() end }
end

local SPACER = { type = "spacer" }

local function BuildPage(_, parent, yOffset)
    local W = EUI.Widgets
    local y = yOffset
    local _, h

    -- the sample rolls while this page shows (not in the search's hidden pre-build pass)
    if not (EUI.IsSearchPrebuild and EUI.IsSearchPrebuild()) then
        local watch = CreateFrame("Frame", nil, parent)
        watch:SetSize(1, 1)
        watch:SetPoint("TOPLEFT")
        watch:SetScript("OnShow", function() ns.StartPreview("euipage") end)
        watch:SetScript("OnHide", function() ns.StopPreview("euipage") end)
        if watch:IsVisible() then ns.StartPreview("euipage") end
    end

    _, h = W:SectionHeader(parent, "LAYOUT", y); y = y - h
    _, h = W:DualRow(parent, y,
        Percent("Scale (%)", "scale", 50, 200, 5),
        Slider("Width: open rolls", "width", 200, 800, 10,
            "EllesmereUI's Unlock Mode can match this to another element's width.")); y = y - h
    _, h = W:DualRow(parent, y,
        { type = "slider", text = "Width: rolled", min = 200, max = 800, step = 10,
          tooltip = "The rolled window. Until set, it uses the open rolls' width.",
          getValue = function() return ns.db.rowsWidth or ns.db.width end,
          setValue = function(v) ns.db.rowsWidth = v; Changed() end },
        SPACER); y = y - h
    _, h = W:DualRow(parent, y,
        Slider("Open rolls shown", "maxCards", 1, 8, 1,
            "Rolls beyond this wait their turn and show as \"+N more\"."),
        Slider("Rolled items shown", "maxRows", 0, 10, 1,
            "More rows than this can be scrolled with the mouse wheel.")); y = y - h
    _, h = W:DualRow(parent, y,
        Slider("Button height", "buttonSize", 16, 34, 1),
        Toggle("Grow upward", "growUp", "Anchor the windows at their bottom edge so new rolls push them up.")); y = y - h
    _, h = W:DualRow(parent, y,
        Toggle("Lock position", "locked",
            "Unlocked, the windows can be dragged by their headers. EllesmereUI's Unlock Mode moves them either way."),
        SPACER); y = y - h

    _, h = W:SectionHeader(parent, "LOOK", y); y = y - h
    _, h = W:DualRow(parent, y,
        { type = "dropdown", text = "Look",
          tooltip = "Roll Duel: big cards with the players' rolls as bars. Compact: a dense dark list with lettered keys.",
          values = { duel = "Roll Duel", compact = "Compact" }, order = { "duel", "compact" },
          getValue = function() return ns.db.look end,
          setValue = function(v)
              ns.db.look = v
              Changed()
              if EUI.RefreshPage then EUI:RefreshPage() end
          end },
        { type = "slider", text = "Players shown per roll", min = 0, max = 10, step = 1,
          tooltip = "How many of the best rolls show as bars on a card, besides your own.",
          disabled = function() return ns.db.look ~= "duel" end,
          disabledTooltip = "Only the Roll Duel look shows players' rolls as bars.",
          getValue = function() return ns.db.duelBars end,
          setValue = function(v) ns.db.duelBars = v; Changed() end }); y = y - h
    _, h = W:DualRow(parent, y,
        Percent("Background opacity (%)", "opacity", 0, 100, 5),
        Slider("Font size", "fontSize", 8, 18, 1)); y = y - h
    _, h = W:DualRow(parent, y,
        { type = "toggle", text = "Use EllesmereUI font",
          tooltip = "The font and outline mode set in EllesmereUI's Fonts settings. Off: the interface's own font.",
          getValue = function() return ns.db.euiFont and true or false end,
          setValue = function(v)
              ns.db.euiFont = v and true or false
              Changed()
              if EUI.RefreshPage then EUI:RefreshPage() end
          end },
        { type = "toggle", text = "Font outline",
          disabled = function() return ns.db.euiFont end,
          disabledTooltip = "The EllesmereUI font uses EllesmereUI's outline mode.",
          getValue = function() return ns.db.fontOutline and true or false end,
          setValue = function(v) ns.db.fontOutline = v and true or false; Changed() end }); y = y - h
    _, h = W:DualRow(parent, y,
        Toggle("Show header", "showHeader",
            "The header always shows while the preview runs or the windows are unlocked."),
        SPACER); y = y - h

    _, h = W:SectionHeader(parent, "INFORMATION", y); y = y - h
    _, h = W:DualRow(parent, y,
        Toggle("Item level and slot", "showItemLevel"),
        Toggle("Timer seconds", "showTimerText")); y = y - h
    _, h = W:DualRow(parent, y,
        Toggle("Roll count (3/5)", "showRollCount"),
        Toggle("Keep rolls I chose on as rows", "showRows",
            "Off: a roll leaves as soon as it closes.")); y = y - h
    _, h = W:DualRow(parent, y,
        Slider("Decided rows stay for (s)", "holdTime", 2, 30, 1),
        Toggle("Auto-confirm Bind on Pickup", "autoConfirmBind",
            "Skip the \"will bind it to you\" question when you choose on a Bind on Pickup item.")); y = y - h
    _, h = W:DualRow(parent, y,
        Toggle("Mark upgrades (Pawn)", "markUpgrades",
            "With Pawn loaded: a green arrow on the item's icon when Pawn calls it an upgrade."),
        -- until set, the value shown is the one taken from Relaxed Animations (ns.UpgradeMotion)
        { type = "toggle", text = "Animate upgrade arrow", tooltip = ns.UPGRADE_MOTION_TIP,
          getValue = function() return (ns.UpgradeMotion()) end,
          setValue = function(v) ns.db.animateUpgrade = v and true or false; Changed() end }); y = y - h

    _, h = W:SectionHeader(parent, "PREVIEW", y); y = y - h
    _, h = W:WideDualButton(parent, "Restart preview", "Reset position", y,
        function() ns.ShowSamples() end,
        function() ns.ResetPosition(); ns.Refresh() end); y = y - h

    return math.abs(y)
end

local function RegisterSettings()
    if not EUI.RegisterPlugin then return end
    ns.euiPlugin = EUI.RegisterPlugin(PLUGIN, {
        label = "Undrath Loot Rolls",
        modules = {
            {
                key = "Settings",
                title = "Loot Rolls",
                description = "Need / Greed / Pass roll windows. The sample rolls show while this page is open.",
                pages = { "Settings" },
                buildPage = BuildPage,
                onReset = function()
                    ns.ResetSettings()
                    Changed()
                end,
                onModuleLeave = function() ns.StopPreview("euipage") end,
            },
        },
    }) and true or false
end

-- opens the settings in the EllesmereUI panel; false when that is not possible (no EUI, combat)
function ns.OpenEllesmereSettings()
    if not ns.euiPlugin or not EUI.OpenPlugin then return false end
    return EUI.OpenPlugin(PLUGIN) and true or false
end

-- Relaxed Animations: whether a category is picked, and the Animation Speed as a factor on
-- durations; nil when this EllesmereUI has no such setting
local SPEED = { slower = 1.5, normal = 1, faster = 0.65 }
function ns.EuiMotion(category)
    local Motion = EUI and EUI.Motion
    if not (Motion and Motion.IsOn) then return nil end
    local ok, on = pcall(Motion.IsOn, category)
    if not ok then return nil end
    local speed = 1
    if Motion.Speed then
        local ok2, key = pcall(Motion.Speed)
        if ok2 then speed = SPEED[key] or 1 end
    end
    return on and true or false, speed
end

function ns.InitEllesmere()
    EUI = _G.EllesmereUI
    if not EUI then return end
    -- the picks changed in EllesmereUI: the upgrade arrows start or stop moving (its setters list
    -- is fed again on every change; appended with [#list + 1], as its file asks)
    local setters = EUI.Motion and EUI.Motion.setters
    if type(setters) == "table" then
        setters[#setters + 1] = function()
            if ns.Refresh then pcall(ns.Refresh) end
            if ns.SyncConfig then pcall(ns.SyncConfig) end   -- the derived checkbox in /ulr window
        end
    end
    -- a font changed in the EllesmereUI panel shows once the panel closes
    if EUI.RegisterOnHide then
        pcall(EUI.RegisterOnHide, EUI, function()
            if ns.db.euiFont then ns.ApplySettings() end
        end)
    end
    local ok, err = pcall(RegisterSettings)
    if not ok then ns.Print("EllesmereUI settings page failed: " .. tostring(err)) end
    if not (EUI.RegisterUnlockElements and EUI.MakeUnlockElement) then return end
    ok, err = pcall(Register)
    if not ok then ns.Print("EllesmereUI unlock mode hookup failed: " .. tostring(err)) end
end
