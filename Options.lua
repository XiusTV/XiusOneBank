--[[
    Xius One Bank — Options (XiusCore Integration)
    Registers OneBank settings page with General and Layout & Appearance tabs.
]]

local addonName, ns = ...

local type = type
local pcall = pcall
local tonumber = tonumber
local CreateFrame = CreateFrame
local UIParent = UIParent

local Const = ns.Const
local Fn = ns.Fn
local UI = ns.UI
local Options = ns.Options

local SUB_TABS = {
    { id = "general", text = "General", width = 90 },
    { id = "layout", text = "Layout & Appearance", width = 150 },
}

local fallbackFrame

local function SettingsLib()
    return _G.XiusCoreSettingsLib or _G.XiusUISettingsLib
end

local function CoreLoaded()
    if _G.XiusCore and _G.XiusCore.isCore then
        return true
    end
    if SettingsLib() then
        return true
    end
    if C_AddOns and C_AddOns.IsAddOnLoaded then
        local ok, loaded = pcall(C_AddOns.IsAddOnLoaded, "XiusCore")
        if ok and loaded then
            return true
        end
    end
    return false
end

local function RefreshPage()
    local Lib = SettingsLib()
    local function Go()
        if Lib and Lib.ShowPage and Lib.page == "OneBank" and Lib.frame and Lib.frame:IsShown() then
            Lib:ShowPage("OneBank", true)
        elseif Lib and Lib.RefreshPage then
            Lib:RefreshPage()
        end
    end
    if C_Timer and C_Timer.After then
        C_Timer.After(0, Go)
    else
        Go()
    end
end

local function BuildGeneral(api, db)
    api:AddSection("Enable")
    api:AddCheckbox("Enable Xius One Bank", function()
        return db.enabled ~= false
    end, function(value)
        db.enabled = value and true or false
        Fn.ApplyLive()
    end, "Replaces the Blizzard multi-tab bank with a single unified Xius One Bank window.")

    api:AddCheckbox("Enable offline bank viewing (/xbank)", function()
        return db.enableOffline ~= false
    end, function(value)
        db.enableOffline = value and true or false
    end, "Saves a snapshot of your bank when you visit a banker so you can browse items anywhere via /xbank.")

    api:AddSection("Contents & Visuals")
    api:AddCheckbox("Show bag & tab bar", function()
        return db.showBagBar ~= false
    end, function(value)
        db.showBagBar = value and true or false
        Fn.ApplyLive()
    end, "Shows the collapsible bag/tab row to hover-highlight slots, swap bags, toggle visibility, or buy slots.")

    api:AddCheckbox("Show empty slots", function()
        return db.showEmptySlots ~= false
    end, function(value)
        db.showEmptySlots = value and true or false
        Fn.ApplyLive()
    end, "Displays empty bank slots alongside filled items in the unified grid.")

    api:AddCheckbox("Show item quality borders", function()
        return db.showQualityBorders ~= false
    end, function(value)
        db.showQualityBorders = value and true or false
        Fn.ApplyLive()
    end, "Tints slot borders using each item's rarity color.")

    api:AddCheckbox("Tint specialty bag slots", function()
        return db.tintSpecialBags ~= false
    end, function(value)
        db.tintSpecialBags = value and true or false
        Fn.ApplyLive()
    end, "Adds subtle color accents and corner pips for Herb, Enchanting, Soul, Engineering, Quiver, Mining, Gem, and Reagent slots.")

    api:AddCheckbox("Show item level on equipment", function()
        return db.showItemLevel and true or false
    end, function(value)
        db.showItemLevel = value and true or false
        Fn.ApplyLive()
    end, "Displays item level in the top-left corner of equippable armor and weapons.")

    api:AddCheckbox("Separate bags onto new rows", function()
        return db.breakByBag and true or false
    end, function(value)
        db.breakByBag = value and true or false
        Fn.ApplyLive()
    end, "Groups each bank bag or tab under its own compact row header inside the single window.")

    api:AddSection("Window")
    api:AddCheckbox("Lock window position", function()
        return db.locked and true or false
    end, function(value)
        db.locked = value and true or false
    end, "Prevents dragging the Xius One Bank frame.")

    api:AddButtonRow("Window position & viewer", "Toggle Bank", function()
        Fn.ToggleOfflineBank()
    end, "Opens or closes the Xius One Bank window.")

    api:AddButtonRow("Reset window position", "Reset Position", function()
        db.pos = nil
        if UI.ResetPosition then
            UI.ResetPosition()
        end
        Fn.Print("Window position reset.")
    end, "Recenters Xius One Bank on screen.")
end

local function BuildLayout(api, db)
    api:AddSection("Grid Sizing")
    api:AddSlider("Columns", 8, 18, 1, function()
        return tonumber(db.columns) or 10
    end, function(value)
        db.columns = value
        Fn.ApplyLive()
    end, "Number of item columns across the unified bank grid.")

    api:AddSlider("Slot size", 30, 48, 1, function()
        return tonumber(db.slotSize) or 37
    end, function(value)
        db.slotSize = value
        Fn.ApplyLive()
    end, "Width and height of each item slot in pixels.")

    api:AddSlider("Slot spacing", 2, 8, 1, function()
        return tonumber(db.slotSpacing) or 6
    end, function(value)
        db.slotSpacing = value
        Fn.ApplyLive()
    end, "Pixel gap between item slots.")

    api:AddSection("Frame Appearance")
    api:AddSlider("Frame scale", 0.75, 1.35, 0.05, function()
        return tonumber(db.scale) or 1.0
    end, function(value)
        db.scale = value
        Fn.ApplyLive()
    end, "Overall scale of the Xius One Bank window.")

    api:AddSlider("Background opacity", 0.50, 1.00, 0.02, function()
        return tonumber(db.bgAlpha) or 1.0
    end, function(value)
        db.bgAlpha = value
        Fn.ApplyLive()
    end, "Transparency of the dark-charcoal bank background.")

    api:AddSection("Reset")
    api:AddButtonRow("Restore default settings", "Reset Defaults", function()
        Fn.ResetDefaults()
        RefreshPage()
        Fn.ApplyLive()
    end, "Resets all Xius One Bank layout and display settings to defaults.")
end

function Options.Setup()
    if Options.ready then
        return
    end
    local Lib = SettingsLib()
    if not Lib or not Lib.RegisterModule then
        return
    end
    Lib:RegisterModule({
        id = "OneBank",
        title = "Xius One Bank",
        menuTitle = "One Bank",
        group = "Utilities & System",
        order = 56,
        hidePageTitle = true,
        activeSubTab = "general",
        subTabs = SUB_TABS,
        defaults = Const.DEFAULTS,
        getDB = function()
            return Fn.DB()
        end,
        onResetDefaults = function()
            Fn.ResetDefaults()
            Fn.ApplyLive()
        end,
        buildContent = function(_, api, spec, subTab)
            local db = Fn.DB()
            if not db then
                api:AddNote("Xius One Bank is still loading.")
                return
            end
            local tab = subTab or (spec and spec.activeSubTab) or "general"
            if tab == "layout" then
                BuildLayout(api, db)
            else
                BuildGeneral(api, db)
            end
        end,
    })
    Options.ready = true
end

local function EnsureFallback()
    if fallbackFrame then
        return fallbackFrame
    end
    local f = CreateFrame("Frame", "XiusOneBankFallbackOptions", UIParent)
    f:SetSize(360, 180)
    f:SetPoint("CENTER")
    f:SetFrameStrata("DIALOG")
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:Hide()

    local bg = f:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(f)
    bg:SetColorTexture(0.06, 0.06, 0.08, 0.95)

    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOP", 0, -14)
    title:SetTextColor(1, 0.82, 0)
    title:SetText("Xius One Bank")

    local note = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    note:SetPoint("TOP", 0, -48)
    note:SetWidth(300)
    note:SetWordWrap(true)
    note:SetText("Enable XiusCore for the full settings panel.\n\nSlash: /xbank, /xob, /xbank sort")

    local close = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    close:SetSize(80, 22)
    close:SetPoint("BOTTOM", 0, 16)
    close:SetText("Close")
    close:SetScript("OnClick", function()
        f:Hide()
    end)

    if _G.UISpecialFrames then
        _G.UISpecialFrames[#_G.UISpecialFrames + 1] = "XiusOneBankFallbackOptions"
    end
    fallbackFrame = f
    return f
end

function Options.Open(subTab)
    if CoreLoaded() then
        if not Options.ready then
            Options.Setup()
        end
        local Lib = SettingsLib()
        if Lib and Lib.OpenModule then
            Lib:OpenModule("OneBank", subTab)
            return
        end
    end
    EnsureFallback():Show()
end

function Options.OnLoaded()
    if CoreLoaded() then
        Options.Setup()
    end
end

local waiter = CreateFrame("Frame")
waiter:RegisterEvent("ADDON_LOADED")
waiter:SetScript("OnEvent", function(self, _, name)
    if name == "XiusCore" or name == addonName then
        if CoreLoaded() then
            Options.Setup()
            if Options.ready then
                self:UnregisterEvent("ADDON_LOADED")
            end
        end
    end
end)
