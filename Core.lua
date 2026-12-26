--[[
    Xius One Bank — Core Coordinator, Defaults, Services & BankFrame Suppression
    Combines all bank containers into a single unified frame integrated with XiusCore.
]]

local addonName, ns = ...

local type = type
local pairs = pairs
local pcall = pcall
local tostring = tostring
local tonumber = tonumber
local lower = string.lower
local trim = function(s)
    return type(s) == "string" and s:gsub("^%s+", ""):gsub("%s+$", "") or ""
end

local CreateFrame = CreateFrame
local InCombatLockdown = InCombatLockdown
local UIParent = UIParent
local C_Timer = C_Timer
local C_Bank = C_Bank
local hooksecurefunc = hooksecurefunc

local Const = {}
local State = {
    bankOpen = false,
    offlineMode = false,
    activeMode = "character",
    hoveredBagID = nil,
    searchQuery = "",
    refreshQueued = false,
    cacheSaveQueued = false,
    snapshot = nil,
    bankHooksDone = false,
    origBankAnchor = nil,
    charKey = nil,
    services = {},
}
local Fn = {}
local Data = {}
local UI = {}
local Options = {}

ns.Const = Const
ns.State = State
ns.Fn = Fn
ns.Data = Data
ns.UI = UI
ns.Options = Options

Const.ADDON_NAME = addonName
Const.TITLE = "Xius One Bank"
Const.VERSION = "1.1.2"

Const.DEFAULTS = {
    enabled = true,
    columns = 10,
    slotSize = 37,
    slotSpacing = 6,
    scale = 1.0,
    bgAlpha = 1.0,
    showBagBar = true,
    showEmptySlots = true,
    showQualityBorders = true,
    tintSpecialBags = true,
    showItemLevel = false,
    breakByBag = false,
    enableOffline = true,
    locked = false,
    pos = nil,
}

---------------------------------------------------------------------------
-- XiusCore Service Bindings (with secret-safe fallbacks)
---------------------------------------------------------------------------

function Fn.Core()
    local core = _G.XiusCore or _G.XiusUI
    if type(core) == "table" then
        return core
    end
    return nil
end

function Fn.Service(name)
    local cached = State.services[name]
    if cached ~= nil then
        return cached or nil
    end
    local core = Fn.Core()
    if core and type(core.UseService) == "function" then
        local ok, svc = pcall(core.UseService, core, name)
        if ok and type(svc) == "table" then
            State.services[name] = svc
            return svc
        end
    end
    return nil
end

function Fn.IsSecret(value)
    local sv = Fn.Service("SecretValue")
    if sv and sv.IsSecret then
        return sv:IsSecret(value)
    end
    if issecretvalue then
        local ok, sec = pcall(issecretvalue, value)
        if ok and sec then
            return true
        end
    end
    if issecrettable then
        local ok, sec = pcall(issecrettable, value)
        if ok and sec then
            return true
        end
    end
    return false
end

function Fn.Num(value, fallback)
    local sv = Fn.Service("SecretValue")
    if sv and sv.ReadableNumber then
        return sv:ReadableNumber(value, fallback)
    end
    if Fn.IsSecret(value) then
        return fallback
    end
    if type(value) == "number" then
        return value
    end
    if type(value) == "string" then
        local n = tonumber(value)
        if n then
            return n
        end
    end
    return fallback
end

function Fn.Str(value, fallback)
    local sv = Fn.Service("SecretValue")
    if sv and sv.SafeString then
        return sv:SafeString(value, fallback)
    end
    if Fn.IsSecret(value) or type(value) ~= "string" then
        return fallback
    end
    return value
end

function Fn.Bool(value, fallback)
    local sv = Fn.Service("SecretValue")
    if sv and sv.ReadableBool then
        return sv:ReadableBool(value, fallback)
    end
    if Fn.IsSecret(value) then
        return fallback
    end
    if value == true or value == 1 then
        return true
    end
    if value == false or value == 0 then
        return false
    end
    return fallback
end

function Fn.Table(value)
    local sv = Fn.Service("SecretValue")
    if sv and sv.SafeTable then
        return sv:SafeTable(value)
    end
    if Fn.IsSecret(value) or type(value) ~= "table" then
        return nil
    end
    return value
end

function Fn.Defer(key, fn)
    local cg = Fn.Service("CombatGate")
    if cg and type(cg.Defer) == "function" then
        return cg:Defer(key, fn)
    end
    if InCombatLockdown and InCombatLockdown() then
        return false
    end
    pcall(fn)
    return true
end

function Fn.Print(msg)
    local core = Fn.Core()
    if core and type(core.Print) == "function" then
        core:Print("|cffFFD100[One Bank]|r " .. tostring(msg), true)
        return
    end
    if DEFAULT_CHAT_FRAME and DEFAULT_CHAT_FRAME.AddMessage then
        DEFAULT_CHAT_FRAME:AddMessage("|cffFFD100[Xius One Bank]|r " .. tostring(msg))
    end
end

function Fn.CharKey()
    if State.charKey then
        return State.charKey
    end
    local name = Fn.Str(UnitName and UnitName("player")) or "Player"
    local realm = Fn.Str(GetRealmName and GetRealmName()) or "Realm"
    State.charKey = name .. " - " .. realm
    return State.charKey
end

---------------------------------------------------------------------------
-- SavedVariables
---------------------------------------------------------------------------

local function CopyDefaults(dst, defaults)
    for k, v in pairs(defaults) do
        if dst[k] == nil then
            if type(v) == "table" then
                dst[k] = {}
                CopyDefaults(dst[k], v)
            else
                dst[k] = v
            end
        elseif type(v) == "table" and type(dst[k]) == "table" then
            CopyDefaults(dst[k], v)
        end
    end
end

function Fn.InitDB()
    if type(_G.XiusOneBankDB) ~= "table" then
        _G.XiusOneBankDB = {}
    end
    local root = _G.XiusOneBankDB
    if type(root.settings) ~= "table" then
        root.settings = {}
    end
    if type(root.charCache) ~= "table" then
        root.charCache = {}
    end
    if type(root.hiddenBags) ~= "table" then
        root.hiddenBags = {}
    end
    CopyDefaults(root.settings, Const.DEFAULTS)
    if not root.settings._freeMoveV1 then
        root.settings.locked = false
        root.settings._freeMoveV1 = true
    end
    local ck = Fn.CharKey()
    if type(root.hiddenBags[ck]) ~= "table" then
        root.hiddenBags[ck] = {}
    end
    ns.db = root.settings
    State.rootDB = root
    return ns.db
end

function Fn.DB()
    return ns.db or Fn.InitDB()
end

function Fn.HiddenBags()
    Fn.DB()
    local root = State.rootDB
    local ck = Fn.CharKey()
    if type(root.hiddenBags[ck]) ~= "table" then
        root.hiddenBags[ck] = {}
    end
    return root.hiddenBags[ck]
end

function Fn.ResetDefaults()
    local root = _G.XiusOneBankDB or {}
    root.settings = {}
    CopyDefaults(root.settings, Const.DEFAULTS)
    ns.db = root.settings
    State.rootDB = root
end

---------------------------------------------------------------------------
-- Blizzard BankFrame Suppression (never :Hide() while bank interaction is open)
---------------------------------------------------------------------------

local function PositionBankOffscreen(bf)
    if InCombatLockdown and InCombatLockdown() then
        return
    end
    if not State.origBankAnchor and bf.GetPoint then
        local ok, p, rel, rp, x, y = pcall(bf.GetPoint, bf, 1)
        if ok and type(p) == "string" then
            local relName = (rel and rel.GetName and rel:GetName()) or nil
            State.origBankAnchor = {
                point = p,
                relName = relName,
                relPoint = type(rp) == "string" and rp or "TOPLEFT",
                x = Fn.Num(x, 16) or 16,
                y = Fn.Num(y, -116) or -116,
            }
        end
    end
    bf:ClearAllPoints()
    bf:SetPoint("BOTTOMRIGHT", UIParent, "TOPLEFT", -2000, 2000)
end

function Fn.SuppressBlizzardBank()
    local bf = _G.BankFrame
    if not bf then
        return
    end
    bf._xiusSuppressed = true
    pcall(bf.SetAlpha, bf, 0)
    pcall(bf.EnableMouse, bf, false)
    if bf.BankPanel and bf.BankPanel.EnableMouse then
        pcall(bf.BankPanel.EnableMouse, bf.BankPanel, false)
    end
    PositionBankOffscreen(bf)
end

function Fn.RestoreBlizzardBank()
    local bf = _G.BankFrame
    if not bf or not bf._xiusSuppressed then
        return
    end
    bf._xiusSuppressed = nil
    pcall(bf.SetAlpha, bf, 1)
    pcall(bf.EnableMouse, bf, true)
    if bf.BankPanel and bf.BankPanel.EnableMouse then
        pcall(bf.BankPanel.EnableMouse, bf.BankPanel, true)
    end
    Fn.Defer("XiusOneBank_RestoreBank", function()
        if not bf or bf._xiusSuppressed then
            return
        end
        local anchor = State.origBankAnchor
        bf:ClearAllPoints()
        if anchor then
            local rel = (anchor.relName and _G[anchor.relName]) or UIParent
            bf:SetPoint(anchor.point, rel, anchor.relPoint, anchor.x, anchor.y)
        else
            bf:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 16, -116)
        end
    end)
end

function Fn.CloseBank()
    State.bankOpen = false
    State.offlineMode = false
    if C_Bank and type(C_Bank.CloseBankFrame) == "function" then
        pcall(C_Bank.CloseBankFrame)
    elseif type(_G.CloseBankFrame) == "function" then
        pcall(_G.CloseBankFrame)
    end
end

local function EnsureBankHooks()
    if State.bankHooksDone then
        return
    end
    local bf = _G.BankFrame
    if not bf then
        return
    end
    State.bankHooksDone = true
    if bf.HookScript then
        bf:HookScript("OnShow", function()
            local db = Fn.DB()
            if db.enabled ~= false and State.bankOpen then
                Fn.SuppressBlizzardBank()
            end
        end)
    end
    if type(hooksecurefunc) == "function" and type(_G.UpdateUIPanelPositions) == "function" then
        hooksecurefunc("UpdateUIPanelPositions", function()
            local db = Fn.DB()
            if db.enabled ~= false and State.bankOpen and _G.BankFrame and _G.BankFrame:IsShown() then
                Fn.SuppressBlizzardBank()
            end
        end)
    end
end

---------------------------------------------------------------------------
-- Coalesced Refresh & Event Handling
---------------------------------------------------------------------------

function Fn.SaveCacheNow()
    State.cacheSaveQueued = false
    if State.snapshot and not State.snapshot.offline and State.snapshot.mode == "character" and Data.SaveOfflineCache then
        Data.SaveOfflineCache(Fn.CharKey(), State.snapshot)
    end
end

function Fn.ScheduleCacheSave()
    if State.cacheSaveQueued then
        return
    end
    if not (State.snapshot and not State.snapshot.offline and State.snapshot.mode == "character") then
        return
    end
    State.cacheSaveQueued = true
    if C_Timer and C_Timer.After then
        C_Timer.After(0.80, Fn.SaveCacheNow)
    else
        Fn.SaveCacheNow()
    end
end

function Fn.RefreshNow()
    State.refreshQueued = false
    local db = Fn.DB()
    if State.bankOpen and db.enabled ~= false then
        if Data.HasAccountBank and not Data.HasAccountBank() and State.activeMode == "account" then
            State.activeMode = "character"
        end
        local snap = Data.ReadLiveSnapshot and Data.ReadLiveSnapshot(State.activeMode) or nil
        State.snapshot = snap
        if snap and State.activeMode == "character" then
            Fn.ScheduleCacheSave()
        end
    elseif State.offlineMode then
        State.snapshot = Data.LoadOfflineCache and Data.LoadOfflineCache(Fn.CharKey()) or nil
    end
    if UI.Refresh and UI.IsShown and UI.IsShown() then
        UI.Refresh(State.snapshot)
    end
end

function Fn.ScheduleRefresh()
    if State.refreshQueued then
        return
    end
    if not (State.bankOpen or (UI.IsShown and UI.IsShown())) then
        return
    end
    State.refreshQueued = true
    if C_Timer and C_Timer.After then
        C_Timer.After(0, Fn.RefreshNow)
    else
        Fn.RefreshNow()
    end
end

function Fn.ApplyLive()
    local db = Fn.DB()
    if db.enabled == false then
        Fn.RestoreBlizzardBank()
        if UI.Hide then
            UI.Hide(true)
        end
        return
    end
    if State.bankOpen then
        Fn.SuppressBlizzardBank()
    end
    if UI.ApplyLayout then
        UI.ApplyLayout()
    end
    if UI.IsShown and UI.IsShown() then
        Fn.RefreshNow()
    end
end

function Fn.OpenLiveBank()
    local db = Fn.DB()
    if db.enabled == false then
        Fn.RestoreBlizzardBank()
        return
    end
    EnsureBankHooks()
    State.bankOpen = true
    State.offlineMode = false
    State.activeMode = "character"
    State.hoveredBagID = nil
    Fn.SuppressBlizzardBank()
    local snap = Data.ReadLiveSnapshot and Data.ReadLiveSnapshot("character") or nil
    State.snapshot = snap
    if snap then
        Fn.SaveCacheNow()
    end
    if UI.Show then
        UI.Show(snap)
    end
end

function Fn.ToggleOfflineBank()
    local db = Fn.DB()
    if UI.IsShown and UI.IsShown() then
        if State.bankOpen then
            Fn.CloseBank()
        end
        if UI.Hide then
            UI.Hide()
        end
        return
    end
    if State.bankOpen then
        Fn.OpenLiveBank()
        return
    end
    if db.enableOffline == false then
        Fn.Print("Offline bank viewing is disabled in settings.")
        return
    end
    State.offlineMode = true
    State.activeMode = "character"
    State.hoveredBagID = nil
    local cached = Data.LoadOfflineCache and Data.LoadOfflineCache(Fn.CharKey()) or nil
    State.snapshot = cached
    if UI.Show then
        UI.Show(cached)
    end
end

local function HandleBankClosed()
    local wasOpen = State.bankOpen
    if wasOpen then
        Fn.SaveCacheNow()
    end
    State.bankOpen = false
    State.hoveredBagID = nil
    Fn.RestoreBlizzardBank()
    if wasOpen and not State.offlineMode and UI.Hide then
        UI.Hide(true)
    end
end

local function BankerInteractionType()
    local enum = _G.Enum and _G.Enum.PlayerInteractionType
    return (enum and Fn.Num(enum.Banker)) or 8
end

local CORE_EVENTS = {
    "ADDON_LOADED",
    "PLAYER_LOGIN",
    "BANKFRAME_OPENED",
    "BANKFRAME_CLOSED",
    "PLAYER_INTERACTION_MANAGER_FRAME_SHOW",
    "PLAYER_INTERACTION_MANAGER_FRAME_HIDE",
}

local LIVE_BANK_EVENTS = {
    "BAG_UPDATE",
    "BAG_UPDATE_DELAYED",
    "BAG_UPDATE_COOLDOWN",
    "BAG_CONTAINER_UPDATE",
    "ITEM_LOCK_CHANGED",
    "PLAYERBANKSLOTS_CHANGED",
    "PLAYERBANKBAGSLOTS_CHANGED",
    "BANK_BAG_SLOT_FLAGS_UPDATED",
    "BANK_TABS_CHANGED",
    "BANK_TAB_SETTINGS_UPDATED",
    "PLAYER_MONEY",
    "GET_ITEM_INFO_RECEIVED",
}

local eventFrame = CreateFrame("Frame")
for i = 1, #CORE_EVENTS do
    pcall(eventFrame.RegisterEvent, eventFrame, CORE_EVENTS[i])
end

local liveEventsActive = false
local function SetLiveBankEvents(active)
    if liveEventsActive == active then
        return
    end
    liveEventsActive = active
    for i = 1, #LIVE_BANK_EVENTS do
        if active then
            pcall(eventFrame.RegisterEvent, eventFrame, LIVE_BANK_EVENTS[i])
        else
            pcall(eventFrame.UnregisterEvent, eventFrame, LIVE_BANK_EVENTS[i])
        end
    end
end

eventFrame:SetScript("OnEvent", function(_, event, arg1)
    if event == "ADDON_LOADED" then
        if arg1 == addonName then
            Fn.InitDB()
            if Options.OnLoaded then
                Options.OnLoaded()
            end
            eventFrame:UnregisterEvent("ADDON_LOADED")
        end
        return
    end
    if event == "PLAYER_LOGIN" then
        EnsureBankHooks()
        local core = Fn.Core()
        if core and type(core.RegisterCallback) == "function" then
            core:RegisterCallback("XIUS_INVENTORY_UPDATED", ns, function()
                if State.offlineMode and UI.IsShown and UI.IsShown() then
                    Fn.ScheduleRefresh()
                end
            end)
        end
        -- Warm InventoryCache service if XiusCore provides it.
        Fn.Service("InventoryCache")
        eventFrame:UnregisterEvent("PLAYER_LOGIN")
        return
    end
    if event == "BANKFRAME_OPENED" then
        SetLiveBankEvents(true)
        Fn.OpenLiveBank()
        return
    end
    if event == "PLAYER_INTERACTION_MANAGER_FRAME_SHOW" then
        if Fn.Num(arg1) == BankerInteractionType() and not State.bankOpen then
            SetLiveBankEvents(true)
            Fn.OpenLiveBank()
        end
        return
    end
    if event == "BANKFRAME_CLOSED" then
        SetLiveBankEvents(false)
        HandleBankClosed()
        return
    end
    if event == "PLAYER_INTERACTION_MANAGER_FRAME_HIDE" then
        if Fn.Num(arg1) == BankerInteractionType() then
            SetLiveBankEvents(false)
            HandleBankClosed()
        end
        return
    end
    if event == "PLAYER_MONEY" then
        if UI.UpdateMoney and UI.IsShown and UI.IsShown() then
            UI.UpdateMoney()
        end
        return
    end
    if event == "GET_ITEM_INFO_RECEIVED" then
        if Data.ClearItemCache then
            Data.ClearItemCache(arg1)
        end
        if UI.IsShown and UI.IsShown() then
            Fn.ScheduleRefresh()
        end
        return
    end
    if event == "ITEM_LOCK_CHANGED" then
        if UI.UpdateLocks and UI.IsShown and UI.IsShown() and State.bankOpen and not State.offlineMode then
            UI.UpdateLocks()
        end
        return
    end
    if event == "BAG_UPDATE_COOLDOWN" then
        if UI.UpdateCooldowns and UI.IsShown and UI.IsShown() and State.bankOpen and not State.offlineMode then
            UI.UpdateCooldowns()
        end
        return
    end
    if State.bankOpen or (UI.IsShown and UI.IsShown() and not State.offlineMode) then
        Fn.ScheduleRefresh()
    end
end)

---------------------------------------------------------------------------
-- Slash Commands
---------------------------------------------------------------------------

_G.SLASH_XIUSONEBANK1 = "/xbank"
_G.SLASH_XIUSONEBANK2 = "/xob"
_G.SLASH_XIUSONEBANK3 = "/xiusbank"
_G.SlashCmdList["XIUSONEBANK"] = function(msg)
    msg = lower(trim(Fn.Str(msg, "")))
    if msg == "config" or msg == "options" or msg == "settings" then
        if Options.Open then
            Options.Open()
        end
        return
    end
    if msg == "reset" then
        local db = Fn.DB()
        db.pos = nil
        if UI.ResetPosition then
            UI.ResetPosition()
        end
        Fn.Print("Window position reset.")
        return
    end
    if msg == "sort" then
        if not State.bankOpen then
            Fn.Print("Visit a banker to sort your bank.")
            return
        end
        if Data.SortBank then
            Data.SortBank(State.activeMode)
        end
        return
    end
    if msg == "debug" then
        local containers = Data.CollectContainers and Data.CollectContainers(State.activeMode) or {}
        local hasAccount = Data.HasAccountBank and Data.HasAccountBank() and true or false
        Fn.Print("bankOpen=" .. tostring(State.bankOpen) .. " mode=" .. tostring(State.activeMode) .. " hasAccount=" .. tostring(hasAccount) .. " containers=" .. tostring(#containers))
        for i = 1, #containers do
            local c = containers[i]
            Fn.Print("  [" .. tostring(c.bagID) .. "] kind=" .. tostring(c.kind) .. " slots=" .. tostring(c.slots) .. " purchased=" .. tostring(c.purchased) .. " name=" .. tostring(c.name))
        end
        return
    end
    Fn.ToggleOfflineBank()
end
