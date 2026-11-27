local ADDON, ns = ...
_G.Undrath_LootRolls = ns   -- for /dump and other addons

--------------------------------------------------
-- Settings
--------------------------------------------------
ns.DEFAULTS = {
    look = "duel",            -- "duel" (Roll Duel) or "compact"
    duelBars = 4,             -- Roll Duel: top rolls shown as bars (plus your own lane)
    -- layout
    scale = 1,
    width = 330,
    rowsWidth = nil,          -- the rolled window; nil = the same as width
    maxCards = 4,
    maxRows = 5,
    growUp = false,
    buttonSize = 22,
    -- look
    opacity = 0.85,
    fontSize = 12,
    fontOutline = false,
    euiFont = true,           -- with EllesmereUI loaded: its global font and outline mode
    showHeader = true,
    -- info
    showItemLevel = true,
    showTimerText = true,
    showRollCount = true,
    markUpgrades = true,      -- with Pawn loaded: a green arrow on items it calls an upgrade
    animateUpgrade = nil,     -- the arrow bobs; nil until set: follows EllesmereUI's Relaxed Animations
                              -- ("Bar & Icon Effects"), or on without EllesmereUI
    showRows = true,          -- keep rolls you chose on as compact rows until decided
    holdTime = 6,             -- seconds a decided row stays
    autoConfirmBind = false,  -- answer "this will bind the item to you" with OK by itself
    -- position
    locked = true,
    pos = nil,                -- open rolls window: { x, top, bottom } in UIParent units
    rowsPos = nil,            -- rolled window: the same; nil = just under the open rolls
}

local function CopyDefaults(dst, src)
    for k, v in pairs(src) do
        if dst[k] == nil and v ~= nil then
            dst[k] = type(v) == "table" and CopyTable(v) or v
        end
    end
end

function ns.ResetSettings()
    local pos, rowsPos = ns.db.pos, ns.db.rowsPos
    wipe(ns.db)
    CopyDefaults(ns.db, ns.DEFAULTS)
    ns.db.pos, ns.db.rowsPos = pos, rowsPos
    ns.db.dbVersion = 1
end

--------------------------------------------------
-- Helpers shared by the files
--------------------------------------------------
function ns.Print(msg)
    DEFAULT_CHAT_FRAME:AddMessage("|cffffd100Undrath Loot Rolls:|r " .. tostring(msg))
end

-- A value the game hands over (loot history), or nil when addon code may not read it.
local canaccessvalue, issecretvalue = canaccessvalue, issecretvalue
function ns.Safe(value)
    if canaccessvalue then
        if not canaccessvalue(value) then return nil end
    elseif issecretvalue and issecretvalue(value) then
        return nil
    end
    return value
end

-- roll types as RollOnLoot takes them
ns.PASS, ns.NEED, ns.GREED, ns.DISENCHANT, ns.TRANSMOG = 0, 1, 2, 3, 4

ns.RS = (Enum and Enum.EncounterLootDropRollState)
    or { NeedMainSpec = 0, NeedOffSpec = 1, Transmog = 2, Greed = 3, NoRoll = 4, Pass = 5 }
local RS = ns.RS
local STATE_TO_TYPE = { [RS.NeedMainSpec] = 1, [RS.NeedOffSpec] = 1, [RS.Greed] = 2, [RS.Transmog] = 4, [RS.Pass] = 0 }
ns.TYPE_TO_STATE = { [0] = RS.Pass, [1] = RS.NeedMainSpec, [2] = RS.Greed, [3] = RS.Greed, [4] = RS.Transmog }

-- loot history roll state -> roll type, or nil while the player is still choosing
function ns.StateType(state)
    state = ns.Safe(state)
    return state ~= nil and STATE_TO_TYPE[state] or nil
end

ns.LABEL = {
    [0] = _G.PASS or "Pass",
    [1] = _G.NEED or "Need",
    [2] = _G.GREED or "Greed",
    [3] = _G.ROLL_DISENCHANT or "Disenchant",
    [4] = _G.TRANSMOGRIFICATION or "Transmog",
}
-- lower beats higher
ns.RANK = { [1] = 1, [4] = 2, [2] = 3, [3] = 3, [0] = 4 }

function ns.ItemID(link)
    return type(link) == "string" and tonumber(link:match("item:(%d+)")) or nil
end

function ns.QualityColor(q)
    local c = q and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
    if c then return c.r, c.g, c.b end
    return 1, 1, 1
end

function ns.ClassName(name, class)
    name = ns.Safe(name) or "?"
    class = ns.Safe(class)
    local color = class and C_ClassColor and C_ClassColor.GetClassColor(class)
    if not color and class and RAID_CLASS_COLORS then color = RAID_CLASS_COLORS[class] end
    if color and color.WrapTextInColorCode then return color:WrapTextInColorCode(name) end
    return name
end

--------------------------------------------------
-- Boot
--------------------------------------------------
local boot = CreateFrame("Frame")
boot:RegisterEvent("ADDON_LOADED")
boot:RegisterEvent("PLAYER_LOGIN")
boot:SetScript("OnEvent", function(self, event, name)
    if event == "ADDON_LOADED" and name == ADDON then
        Undrath_LootRollsDB = Undrath_LootRollsDB or {}
        ns.db = Undrath_LootRollsDB
        CopyDefaults(ns.db, ns.DEFAULTS)
        -- the settings' layout version, for migrations in later releases
        ns.db.dbVersion = ns.db.dbVersion or 1
    elseif event == "PLAYER_LOGIN" then
        ns.InitWindow()
        ns.InitRolls()
        ns.InitConfig()
        ns.InitEllesmere()
        self:UnregisterAllEvents()
    end
end)

--------------------------------------------------
-- Slash commands and the addon compartment
--------------------------------------------------
-- the settings: in the EllesmereUI panel when it is there, else the addon's own window
function ns.OpenSettings()
    if ns.OpenEllesmereSettings and ns.OpenEllesmereSettings() then return end
    ns.ToggleConfig()
end

SLASH_UNDRATHLOOTROLLS1, SLASH_UNDRATHLOOTROLLS2 = "/ulr", "/lootrolls"
SlashCmdList.UNDRATHLOOTROLLS = function(msg)
    msg = (msg or ""):lower():match("^%s*(.-)%s*$")
    if msg == "" or msg == "config" or msg == "options" then
        ns.OpenSettings()
    elseif msg == "window" then
        ns.ToggleConfig()
    elseif msg == "test" or msg == "preview" then
        if ns.previewing then ns.StopPreview("slash") else ns.StartPreview("slash") end
    elseif msg == "lock" or msg == "unlock" then
        ns.db.locked = msg == "lock"
        ns.ApplySettings()
        ns.Print(ns.db.locked and "position locked" or "position unlocked - drag the header to move")
    elseif msg == "debug" then
        ns.db.debug = not ns.db.debug or nil
        ns.Print(ns.db.debug and "debug log on - each roll's start, match, close and result print here"
            or "debug log off")
    elseif msg == "reset" then
        ns.db.pos, ns.db.rowsPos = nil, nil
        ns.ApplySettings()
        ns.Print("position reset")
    else
        ns.Print("/ulr - settings (in the EllesmereUI panel when it is loaded)")
        ns.Print("/ulr window - the addon's own settings window with a live preview")
        ns.Print("/ulr test - toggle sample rolls")
        ns.Print("/ulr lock | unlock - lock or unlock the windows")
        ns.Print("/ulr reset - move both windows back to their default spots")
    end
end

function Undrath_LootRolls_OnAddonCompartmentClick()
    ns.OpenSettings()
end
