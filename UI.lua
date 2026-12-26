--[[
    Xius One Bank — Default Blizzard UI Styled Unified Bank Frame
    Matches native WoW PortraitFrame / Inset / SearchBox / slot / Bag Slots styling.
]]

local addonName, ns = ...

local type = type
local ipairs = ipairs
local pairs = pairs
local pcall = pcall
local tostring = tostring
local tonumber = tonumber
local lower = string.lower
local find = string.find
local format = string.format
local math_max = math.max
local math_min = math.min
local math_floor = math.floor
local time = time

local CreateFrame = CreateFrame
local UIParent = UIParent
local GameTooltip = GameTooltip
local C_Container = C_Container
local IsModifiedClick = IsModifiedClick
local HandleModifiedItemClick = HandleModifiedItemClick
local PickupInventoryItem = PickupInventoryItem
local PickupContainerItem = C_Container and C_Container.PickupContainerItem
local CooldownFrame_Set = CooldownFrame_Set
local GetCoinTextureString = GetCoinTextureString
local GetMoney = GetMoney
local SetPortraitTexture = SetPortraitTexture
local SetPortraitToTexture = SetPortraitToTexture

local State = ns.State
local Fn = ns.Fn
local Data = ns.Data
local UI = ns.UI
local Options = ns.Options

local HEADER_TOP = 60
local BOTTOM_BAR_H = 28
local PAD = 10
local BAG_BTN_SZ = 32
local BAG_GAP = 6
local MIN_FRAME_W = 420

local WHITE = "Interface\\Buttons\\WHITE8X8"
local MAIN_ICON = "Interface\\Icons\\INV_Box_02"
local LOCK_ICON = "Interface\\PetBattles\\PetBattle-LockIcon"
local EMPTY_SLOT_TEX = "Interface\\Buttons\\UI-EmptySlot"
local WHITE_ICON_FRAME = "Interface\\Common\\WhiteIconFrame"
local ACTION_GLOW_TEX = "Interface\\Buttons\\UI-ActionButton-Border"
local HILIGHT_SQUARE = "Interface\\Buttons\\ButtonHilight-Square"
local QUEST_BANG_TEX = _G.TEXTURE_ITEM_QUEST_BANG or "Interface\\ContainerFrame\\UI-Icon-QuestBang"
local QUEST_BORDER_TEX = _G.TEXTURE_ITEM_QUEST_BORDER or "Interface\\ContainerFrame\\UI-Icon-QuestBorder"
local PAPERDOLL_BAG = "Interface\\PaperDoll\\UI-PaperDoll-Slot-Bag"
local DIVIDER_TEX = "Interface\\Common\\UI-TooltipDivider-Transparent"
local OPTIONS_TEX = "Interface\\Buttons\\UI-OptionsButton"
local BROOM_FALLBACK = "Interface\\Icons\\INV_Misc_Broom_01"

local mainFrame
local pendingPurchaseAction
local refs = {
    slotPool = {},
    bagBtnPool = {},
    headerPool = {},
    activeSlots = {},
    activeBagBtns = {},
    activeHeaders = {},
}

if StaticPopupDialogs then
    StaticPopupDialogs["XIUSONEBANK_PURCHASE_SLOT"] = {
        text = "Purchase the next bank slot/tab for %s?",
        button1 = YES or "Yes",
        button2 = NO or "No",
        OnAccept = function()
            if type(pendingPurchaseAction) == "function" then
                pcall(pendingPurchaseAction)
            end
            pendingPurchaseAction = nil
        end,
        OnCancel = function()
            pendingPurchaseAction = nil
        end,
        timeout = 0,
        whileDead = true,
        hideOnEscape = true,
        preferredIndex = 3,
    }
end

---------------------------------------------------------------------------
-- Native Template & Texture Helpers (Zero Secret Dimension Taint)
---------------------------------------------------------------------------

local function TryCreateFrame(frameType, name, parent, templates)
    for i = 1, #templates do
        local frame
        local ok = pcall(function()
            frame = CreateFrame(frameType, name, parent, templates[i])
        end)
        if ok and frame then
            return frame, templates[i]
        end
    end
    return CreateFrame(frameType, name, parent), nil
end

local function SetNativeTitle(f, text)
    if f.SetTitle then
        pcall(f.SetTitle, f, text)
    elseif f.TitleText then
        f.TitleText:SetText(text)
    elseif f.TitleContainer and f.TitleContainer.TitleText then
        f.TitleContainer.TitleText:SetText(text)
    end
end

local function ApplyEmptySlotArt(tex)
    if tex.SetAtlas then
        local ok = pcall(tex.SetAtlas, tex, "bags-item-slot64", false)
        if ok and tex:GetTexture() then
            tex:SetTexCoord(0, 1, 0, 1)
            return
        end
    end
    tex:SetTexture(EMPTY_SLOT_TEX)
    tex:SetTexCoord(0.14, 0.86, 0.14, 0.86)
end

local function UpdatePortrait(isOffline)
    if not mainFrame then
        return
    end
    local portrait = (mainFrame.PortraitContainer and mainFrame.PortraitContainer.portrait)
        or mainFrame.portrait
        or _G["XiusOneBankFramePortrait"]
    if not portrait then
        return
    end
    if mainFrame.PortraitContainer and mainFrame.PortraitContainer.Show then
        mainFrame.PortraitContainer:Show()
    end
    if not isOffline and State.bankOpen and type(SetPortraitTexture) == "function" then
        local ok = pcall(SetPortraitTexture, portrait, "npc")
        if ok and portrait:GetTexture() then
            return
        end
    end
    if type(SetPortraitToTexture) == "function" then
        local ok = pcall(SetPortraitToTexture, portrait, MAIN_ICON)
        if ok then
            return
        end
    end
    portrait:SetTexture(MAIN_ICON)
    portrait:SetTexCoord(0.07, 0.93, 0.07, 0.93)
end

local function MakeSortButton(parent, onClick)
    local btn = CreateFrame("Button", nil, parent)
    btn:SetSize(24, 24)
    btn:RegisterForClicks("LeftButtonUp")

    local usedAtlas = false
    if btn.SetNormalAtlas and btn.SetPushedAtlas then
        local ok = pcall(btn.SetNormalAtlas, btn, "bags-button-autosort-up")
        if ok and btn:GetNormalTexture() and btn:GetNormalTexture():GetTexture() then
            pcall(btn.SetPushedAtlas, btn, "bags-button-autosort-down")
            if btn.SetHighlightAtlas then
                pcall(btn.SetHighlightAtlas, btn, "bags-button-autosort-highlight", "ADD")
            end
            usedAtlas = true
        end
    end
    if not usedAtlas then
        btn:SetNormalTexture(BROOM_FALLBACK)
        local nt = btn:GetNormalTexture()
        if nt then
            nt:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        end
        btn:SetHighlightTexture(HILIGHT_SQUARE, "ADD")
    end

    btn:SetScript("OnClick", function(self)
        if type(onClick) == "function" then
            onClick(self)
        end
    end)
    btn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Sort Bank", 1, 0.82, 0)
        GameTooltip:AddLine("Sorts items across your bank bags.", 0.85, 0.85, 0.85)
        GameTooltip:Show()
    end)
    btn:SetScript("OnLeave", function(self)
        if GameTooltip:IsOwned(self) then
            GameTooltip:Hide()
        end
    end)
    return btn
end

local function FormatAge(ts)
    if type(ts) ~= "number" then
        return "no snapshot yet"
    end
    local delta = math_max(0, time() - ts)
    if delta < 60 then
        return "just now"
    elseif delta < 3600 then
        return format("%dm ago", math_floor(delta / 60))
    elseif delta < 86400 then
        return format("%dh ago", math_floor(delta / 3600))
    end
    return format("%dd ago", math_floor(delta / 86400))
end

---------------------------------------------------------------------------
-- Position Persistence
---------------------------------------------------------------------------

local function SaveFramePosition()
    if not mainFrame then
        return
    end
    local ok, p, _, rp, x, y = pcall(mainFrame.GetPoint, mainFrame, 1)
    if not ok or type(p) ~= "string" then
        return
    end
    local db = Fn.DB()
    db.pos = {
        point = p,
        relPoint = type(rp) == "string" and rp or "CENTER",
        x = Fn.Num(x, 0) or 0,
        y = Fn.Num(y, 0) or 0,
    }
end

local function ApplyFramePosition()
    if not mainFrame then
        return
    end
    local db = Fn.DB()
    mainFrame:ClearAllPoints()
    local pos = type(db.pos) == "table" and db.pos or nil
    if pos and type(pos.point) == "string" then
        mainFrame:SetPoint(pos.point, UIParent, pos.relPoint or pos.point, Fn.Num(pos.x, 0) or 0, Fn.Num(pos.y, 0) or 0)
    else
        mainFrame:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
    end
    if mainFrame.SetUserPlaced then
        mainFrame:SetUserPlaced(false)
    end
end

local function BeginDrag()
    if not mainFrame then
        return
    end
    local db = Fn.DB()
    local core = Fn.Core()
    local unlocked = (core and core.FramesUnlocked and core:FramesUnlocked()) or (not db.locked)
    if unlocked then
        mainFrame:StartMoving()
    end
end

local function EndDrag()
    if not mainFrame then
        return
    end
    mainFrame:StopMovingOrSizing()
    if mainFrame.SetUserPlaced then
        mainFrame:SetUserPlaced(false)
    end
    SaveFramePosition()
end

function UI.ResetPosition()
    local db = Fn.DB()
    db.pos = nil
    ApplyFramePosition()
end

---------------------------------------------------------------------------
-- Pooled Blizzard-Style Item Slots
---------------------------------------------------------------------------

local function SlotOnEnter(self)
    local item = self.itemData
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    if not State.offlineMode and State.bankOpen then
        local bagID, slotID = self.bagID, self.slotID
        if bagID and slotID then
            pcall(GameTooltip.SetBagItem, GameTooltip, bagID, slotID)
            local nLines = (GameTooltip.NumLines and Fn.Num(GameTooltip:NumLines(), 0)) or 0
            if nLines == 0 and bagID == -1 and type(_G.BankButtonIDToInvSlotID) == "function" and GameTooltip.SetInventoryItem then
                local okInv, invSlot = pcall(_G.BankButtonIDToInvSlotID, slotID)
                invSlot = okInv and Fn.Num(invSlot) or nil
                if invSlot then
                    pcall(GameTooltip.SetInventoryItem, GameTooltip, "player", invSlot)
                end
            end
        end
    elseif item and item.link then
        pcall(GameTooltip.SetHyperlink, GameTooltip, item.link)
    elseif self.bagInfo then
        GameTooltip:SetText(self.bagInfo.name or "Empty Bank Slot", 1, 0.82, 0.25)
        if self.bagInfo.familyName then
            GameTooltip:AddLine(self.bagInfo.familyName .. " slot", 0.72, 0.84, 0.96)
        end
    else
        GameTooltip:Hide()
        return
    end
    GameTooltip:Show()
end

local function SlotOnLeave(self)
    if GameTooltip:IsOwned(self) then
        GameTooltip:Hide()
    end
end

local function MarkSlotPending(self)
    if self.icon and self.itemData then
        self.icon:SetDesaturated(true)
        self.itemData.locked = true
    end
end

local function UseBankSlot(bagID, slotID)
    if C_Container and C_Container.UseContainerItem then
        C_Container.UseContainerItem(bagID, slotID)
        return
    end
    if type(_G.UseContainerItem) == "function" then
        _G.UseContainerItem(bagID, slotID)
    end
end

local function PickupBankSlot(bagID, slotID)
    if C_Container and C_Container.PickupContainerItem then
        C_Container.PickupContainerItem(bagID, slotID)
        return
    end
    if type(_G.PickupContainerItem) == "function" then
        _G.PickupContainerItem(bagID, slotID)
    end
end

local function SlotSplitStack(self, amount)
    if not State.bankOpen or State.offlineMode then
        return
    end
    if C_Container and C_Container.SplitContainerItem and self.bagID and self.slotID then
        C_Container.SplitContainerItem(self.bagID, self.slotID, amount)
    elseif type(_G.SplitContainerItem) == "function" and self.bagID and self.slotID then
        _G.SplitContainerItem(self.bagID, self.slotID, amount)
    end
end

local function SlotOnClick(self, button)
    local item = self.itemData
    if State.offlineMode or not State.bankOpen then
        if item and item.link and IsModifiedClick and IsModifiedClick() and HandleModifiedItemClick then
            pcall(HandleModifiedItemClick, item.link)
        end
        return
    end
    local bagID, slotID = self.bagID, self.slotID
    if not (bagID and slotID) then
        return
    end
    if InCombatLockdown and InCombatLockdown() then
        return
    end
    if button == "RightButton" then
        MarkSlotPending(self)
        UseBankSlot(bagID, slotID)
        return
    end
    if item and item.link and IsModifiedClick and (IsModifiedClick("CHATLINK") or IsModifiedClick("DRESSUP")) and HandleModifiedItemClick then
        if HandleModifiedItemClick(item.link) then
            return
        end
    end
    if item and (item.count or 1) > 1 and IsModifiedClick and IsModifiedClick("SPLITSTACK") and _G.StackSplitFrame then
        pcall(_G.StackSplitFrame.OpenStackSplitFrame, _G.StackSplitFrame, item.count, self, "BOTTOMRIGHT", "TOPRIGHT")
        return
    end
    MarkSlotPending(self)
    PickupBankSlot(bagID, slotID)
end

local function SlotOnDrag(self)
    if State.offlineMode or not State.bankOpen then
        return
    end
    if self.bagID and self.slotID then
        MarkSlotPending(self)
        PickupBankSlot(self.bagID, self.slotID)
    end
end

local function AcquireSlot(parent)
    local n = #refs.slotPool
    if n > 0 then
        local btn = refs.slotPool[n]
        refs.slotPool[n] = nil
        if btn:GetParent() ~= parent then
            btn:SetParent(parent)
        end
        return btn
    end

    local btn = CreateFrame("Button", nil, parent)
    btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    btn:RegisterForDrag("LeftButton")
    btn.SplitStack = SlotSplitStack
    btn:SetHighlightTexture(HILIGHT_SQUARE, "ADD")

    local slotBg = btn:CreateTexture(nil, "BACKGROUND", nil, 0)
    slotBg:SetAllPoints(btn)
    ApplyEmptySlotArt(slotBg)
    btn.slotBg = slotBg

    local icon = btn:CreateTexture(nil, "ARTWORK", nil, 0)
    icon:SetPoint("TOPLEFT", btn, "TOPLEFT", 2, -2)
    icon:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -2, 2)
    icon:SetTexCoord(0.06, 0.94, 0.06, 0.94)
    btn.icon = icon

    local border = btn:CreateTexture(nil, "OVERLAY", nil, 1)
    border:SetAllPoints(btn)
    border:SetTexture(WHITE_ICON_FRAME)
    border:Hide()
    btn.border = border

    local pip = btn:CreateTexture(nil, "OVERLAY", nil, 2)
    pip:SetSize(6, 6)
    pip:SetPoint("TOPRIGHT", btn, "TOPRIGHT", -2, -2)
    pip:SetTexture(WHITE)
    pip:Hide()
    btn.pip = pip

    local glow = btn:CreateTexture(nil, "OVERLAY", nil, 3)
    glow:SetPoint("CENTER", btn, "CENTER", 0, 0)
    glow:SetTexture(ACTION_GLOW_TEX)
    glow:SetBlendMode("ADD")
    glow:Hide()
    btn.glow = glow

    local quest = btn:CreateTexture(nil, "OVERLAY", nil, 2)
    quest:SetAllPoints(btn)
    quest:SetTexCoord(0, 1, 0, 1)
    quest:SetTexture(QUEST_BANG_TEX)
    quest:Hide()
    btn.quest = quest

    local count = btn:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
    count:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -2, 2)
    count:SetJustifyH("RIGHT")
    btn.count = count

    local ilvl = btn:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
    ilvl:SetPoint("TOPLEFT", btn, "TOPLEFT", 2, -2)
    ilvl:SetJustifyH("LEFT")
    ilvl:SetShadowOffset(1, -1)
    btn.ilvl = ilvl

    local cd = CreateFrame("Cooldown", nil, btn, "CooldownFrameTemplate")
    cd:SetAllPoints(icon)
    cd:Hide()
    btn.cooldown = cd

    local dim = btn:CreateTexture(nil, "OVERLAY", nil, 4)
    dim:SetAllPoints(btn)
    dim:SetColorTexture(0, 0, 0, 0.70)
    dim:Hide()
    btn.dim = dim

    btn:SetScript("OnEnter", SlotOnEnter)
    btn:SetScript("OnLeave", SlotOnLeave)
    btn:SetScript("OnClick", SlotOnClick)
    btn:SetScript("OnDragStart", SlotOnDrag)
    btn:SetScript("OnReceiveDrag", SlotOnDrag)
    return btn
end

---------------------------------------------------------------------------
-- Pooled Bag Bar Buttons & Section Headers
---------------------------------------------------------------------------

local function CanSwapBankBag(bag)
    if not bag or bag.kind ~= "bag" or not bag.purchased then
        return false
    end
    if bag.socketBagID and bag.socketSlotID then
        return true
    end
    return bag.invSlotID ~= nil
end

local function PickupBankBag(bag)
    if not CanSwapBankBag(bag) then
        return
    end
    if bag.socketBagID and bag.socketSlotID and PickupContainerItem then
        pcall(PickupContainerItem, bag.socketBagID, bag.socketSlotID)
        return
    end
    if bag.invSlotID and PickupInventoryItem then
        PickupInventoryItem(bag.invSlotID)
    end
end

local function BagBtnOnEnter(self)
    local bag = self.bagData
    if not bag then
        return
    end
    State.hoveredBagID = bag.bagID
    UI.ApplyHighlights()

    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    if bag.purchased then
        local usedBagTip = false
        if bag.socketBagID and bag.socketSlotID and GameTooltip.SetBagItem and not State.offlineMode and State.bankOpen then
            local okTip, shown = pcall(GameTooltip.SetBagItem, GameTooltip, bag.socketBagID, bag.socketSlotID)
            usedBagTip = okTip and shown and true or false
        end
        if not usedBagTip then
            GameTooltip:SetText(bag.name or "Bank Bag", 1, 0.84, 0.25)
            if bag.familyName then
                local fc = bag.familyColor or { 0.7, 0.85, 1.0 }
                GameTooltip:AddLine(bag.familyName, fc[1], fc[2], fc[3])
            end
        end
        GameTooltip:AddLine(format("%d / %d free slots", bag.freeSlots or 0, bag.slots or 0), 0.85, 0.85, 0.90)
        GameTooltip:AddLine("Hover: highlight slots  •  Right-click: show/hide", 0.65, 0.68, 0.75)
        if CanSwapBankBag(bag) and not State.offlineMode and State.bankOpen then
            GameTooltip:AddLine("Left-click: pick up / swap bag", 0.45, 0.85, 0.55)
        end
    else
        GameTooltip:SetText(bag.name or "Locked Bank Slot", 0.85, 0.35, 0.35)
        GameTooltip:AddLine("Unpurchased bank bag slot.", 0.75, 0.75, 0.80)
    end
    GameTooltip:Show()
end

local function BagBtnOnLeave(self)
    if State.hoveredBagID == (self.bagData and self.bagData.bagID) then
        State.hoveredBagID = nil
        UI.ApplyHighlights()
    end
    if GameTooltip:IsOwned(self) then
        GameTooltip:Hide()
    end
end

local function BagBtnOnClick(self, button)
    local bag = self.bagData
    if not bag or not bag.purchased then
        return
    end
    if button == "RightButton" or (IsModifiedClick and IsModifiedClick("CHATLINK")) then
        local hidden = Fn.HiddenBags()
        hidden[bag.bagID] = not hidden[bag.bagID] and true or nil
        Fn.RefreshNow()
        return
    end
    if button == "LeftButton" and State.bankOpen and not State.offlineMode then
        PickupBankBag(bag)
    end
end

local function BagBtnOnReceiveDrag(self)
    local bag = self.bagData
    if State.bankOpen and not State.offlineMode then
        PickupBankBag(bag)
    end
end

local function AcquireBagBtn(parent)
    local n = #refs.bagBtnPool
    if n > 0 then
        local btn = refs.bagBtnPool[n]
        refs.bagBtnPool[n] = nil
        if btn:GetParent() ~= parent then
            btn:SetParent(parent)
        end
        return btn
    end
    local btn = CreateFrame("Button", nil, parent)
    btn:SetSize(BAG_BTN_SZ, BAG_BTN_SZ)
    btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    btn:RegisterForDrag("LeftButton")
    btn:SetHighlightTexture(HILIGHT_SQUARE, "ADD")

    local slotBg = btn:CreateTexture(nil, "BACKGROUND", nil, 0)
    slotBg:SetAllPoints(btn)
    ApplyEmptySlotArt(slotBg)

    local icon = btn:CreateTexture(nil, "ARTWORK", nil, 0)
    icon:SetPoint("TOPLEFT", btn, "TOPLEFT", 2, -2)
    icon:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -2, 2)
    icon:SetTexCoord(0.06, 0.94, 0.06, 0.94)
    btn.icon = icon

    local border = btn:CreateTexture(nil, "OVERLAY", nil, 1)
    border:SetAllPoints(btn)
    border:SetTexture(WHITE_ICON_FRAME)
    btn.border = border

    local lock = btn:CreateTexture(nil, "OVERLAY", nil, 3)
    lock:SetSize(16, 16)
    lock:SetPoint("CENTER")
    lock:SetTexture(LOCK_ICON)
    lock:Hide()
    btn.lock = lock

    local badge = btn:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
    badge:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -1, 1)
    badge:SetJustifyH("RIGHT")
    btn.badge = badge

    local hiddenMark = btn:CreateTexture(nil, "OVERLAY", nil, 4)
    hiddenMark:SetAllPoints(btn)
    hiddenMark:SetColorTexture(0.32, 0.04, 0.04, 0.55)
    hiddenMark:Hide()
    btn.hiddenMark = hiddenMark

    btn:SetScript("OnEnter", BagBtnOnEnter)
    btn:SetScript("OnLeave", BagBtnOnLeave)
    btn:SetScript("OnClick", BagBtnOnClick)
    btn:SetScript("OnReceiveDrag", BagBtnOnReceiveDrag)
    return btn
end

local function AcquireHeader(parent)
    local n = #refs.headerPool
    if n > 0 then
        local fs = refs.headerPool[n]
        refs.headerPool[n] = nil
        if fs:GetParent() ~= parent then
            fs:SetParent(parent)
        end
        return fs
    end
    local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    fs:SetJustifyH("LEFT")
    fs:SetTextColor(1.0, 0.82, 0.0)
    return fs
end

---------------------------------------------------------------------------
-- Live Search & Hover Bag Highlighting (Zero Grid Rebuild)
---------------------------------------------------------------------------

function UI.ApplyHighlights()
    local q = lower(State.searchQuery or "")
    q = q:gsub("^%s+", ""):gsub("%s+$", "")
    local hasSearch = q ~= ""
    local hoveredBag = State.hoveredBagID

    for _, btn in ipairs(refs.activeSlots) do
        local item = btn.itemData
        local bagMatch = (hoveredBag == nil) or (btn.bagID == hoveredBag)
        local searchMatch = true
        if hasSearch then
            searchMatch = (item ~= nil) and (find(item.searchText or "", q, 1, true) ~= nil)
        end

        local dimmed = (not bagMatch) or (not searchMatch)
        btn.dim:SetShown(dimmed)

        if hoveredBag and btn.bagID == hoveredBag then
            btn.glow:SetVertexColor(1.0, 0.84, 0.18, 0.95)
            btn.glow:Show()
        elseif hasSearch and searchMatch then
            btn.glow:SetVertexColor(0.25, 0.95, 0.40, 0.95)
            btn.glow:Show()
        else
            btn.glow:Hide()
        end
    end
end

local function FormatCoin(copper)
    copper = math_floor(Fn.Num(copper, 0) or 0)
    local fn = _G.GetCoinTextureString or (_G.C_CurrencyInfo and _G.C_CurrencyInfo.GetCoinTextureString)
    if type(fn) == "function" then
        local ok, s = pcall(fn, copper)
        if ok and type(s) == "string" and s ~= "" then
            return s
        end
    end
    local g = math_floor(copper / 10000)
    local s = math_floor((copper % 10000) / 100)
    local c = copper % 100
    local parts = {}
    if g > 0 then
        parts[#parts + 1] = g .. "|TInterface\\MoneyFrame\\UI-GoldIcon:12:12:2:0|t"
    end
    if s > 0 or g > 0 then
        parts[#parts + 1] = s .. "|TInterface\\MoneyFrame\\UI-SilverIcon:12:12:2:0|t"
    end
    parts[#parts + 1] = c .. "|TInterface\\MoneyFrame\\UI-CopperIcon:12:12:2:0|t"
    return table.concat(parts, " ")
end

function UI.UpdateMoney()
    if not refs.moneyText then
        return
    end
    local money = (GetMoney and Fn.Num(GetMoney(), 0)) or 0
    refs.moneyText:SetText(FormatCoin(money))
    if refs.moneyBox and refs.moneyText.GetStringWidth then
        local w = Fn.Num(refs.moneyText:GetStringWidth(), 80) or 80
        refs.moneyBox:SetWidth(math_max(96, w + 16))
    end
end

---------------------------------------------------------------------------
-- Frame Construction (Native Blizzard PortraitFrame + Inset)
---------------------------------------------------------------------------

local function EnsureMainFrame()
    if mainFrame then
        return mainFrame
    end

    local f = TryCreateFrame("Frame", "XiusOneBankFrame", UIParent, {
        "PortraitFrameTemplate",
        "ButtonFrameTemplate",
        "BasicFrameTemplateWithInset",
    })
    f:SetSize(480, 440)
    f:SetFrameStrata("HIGH")
    f:SetToplevel(true)
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:Hide()

    SetNativeTitle(f, "Bank")

    f:SetScript("OnDragStart", BeginDrag)
    f:SetScript("OnDragStop", EndDrag)

    local dragBar = CreateFrame("Frame", nil, f)
    dragBar:SetPoint("TOPLEFT", f, "TOPLEFT", 44, 0)
    dragBar:SetPoint("BOTTOMRIGHT", f, "TOPRIGHT", -28, -28)
    dragBar:SetFrameLevel(f:GetFrameLevel() + 10)
    dragBar:EnableMouse(true)
    dragBar:RegisterForDrag("LeftButton")
    dragBar:SetScript("OnDragStart", BeginDrag)
    dragBar:SetScript("OnDragStop", EndDrag)
    refs.dragBar = dragBar

    local closeBtn = f.CloseButton or f.closeButton
    if closeBtn then
        closeBtn:SetScript("OnClick", function()
            if State.bankOpen then
                Fn.CloseBank()
            end
            UI.Hide()
        end)
    end

    -- Content Container sitting directly on Blizzard's warm PortraitFrame rock/parchment background
    if f.Inset then
        if f.Inset.Bg then
            f.Inset.Bg:Hide()
        end
        if f.Inset.NineSlice then
            f.Inset.NineSlice:Hide()
        end
        f.Inset:Hide()
    end
    local inset = CreateFrame("Frame", nil, f)
    inset:SetPoint("TOPLEFT", f, "TOPLEFT", 8, -HEADER_TOP)
    inset:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -8, BOTTOM_BAR_H)
    refs.inset = inset

    local bottomRule = f:CreateTexture(nil, "BORDER")
    bottomRule:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 6, BOTTOM_BAR_H - 2)
    bottomRule:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -6, BOTTOM_BAR_H - 2)
    bottomRule:SetHeight(2)
    bottomRule:SetTexture(DIVIDER_TEX)
    bottomRule:SetVertexColor(0.75, 0.65, 0.45, 0.60)

    -- Top Toolbar Band (clean: only Search + Sort broom + subtle Options gear, plus Warband tabs if unlocked)
    local toolbar = CreateFrame("Frame", nil, f)
    toolbar:SetPoint("TOPLEFT", f, "TOPLEFT", 64, -29)
    toolbar:SetPoint("TOPRIGHT", f, "TOPRIGHT", -12, -29)
    toolbar:SetHeight(24)
    refs.toolbar = toolbar

    local charBtn = CreateFrame("Button", nil, toolbar, "UIPanelButtonTemplate")
    charBtn:SetSize(48, 20)
    charBtn:SetPoint("LEFT", toolbar, "LEFT", 0, 0)
    charBtn:SetText("Bank")
    charBtn:SetScript("OnClick", function()
        State.activeMode = "character"
        State.hoveredBagID = nil
        Fn.RefreshNow()
    end)
    charBtn:Hide()
    refs.charBtn = charBtn

    local warBtn = CreateFrame("Button", nil, toolbar, "UIPanelButtonTemplate")
    warBtn:SetSize(68, 20)
    warBtn:SetPoint("LEFT", charBtn, "RIGHT", 3, 0)
    warBtn:SetText("Warband")
    warBtn:SetScript("OnClick", function()
        State.activeMode = "account"
        State.hoveredBagID = nil
        Fn.RefreshNow()
    end)
    warBtn:Hide()
    refs.warBtn = warBtn

    local sortBtn = MakeSortButton(toolbar, function()
        if Data.SortBank then
            Data.SortBank(State.activeMode)
        end
    end)
    sortBtn:SetPoint("RIGHT", toolbar, "RIGHT", 0, 0)
    refs.sortBtn = sortBtn

    local searchBox, usedSearchTpl = TryCreateFrame("EditBox", "XiusOneBankSearchBox", toolbar, {
        "SearchBoxTemplate",
        "InputBoxTemplate",
    })
    searchBox:SetSize(144, 20)
    searchBox:SetAutoFocus(false)
    searchBox:SetMaxLetters(48)
    if usedSearchTpl == "InputBoxTemplate" then
        local ph = searchBox:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        ph:SetPoint("LEFT", 4, 0)
        ph:SetText("Search")
        refs.searchPlaceholder = ph
    elseif searchBox.Instructions then
        searchBox.Instructions:SetText("Search")
    end
    searchBox:SetScript("OnTextChanged", function(self)
        local txt = self:GetText() or ""
        State.searchQuery = txt
        if refs.searchPlaceholder then
            refs.searchPlaceholder:SetShown(txt == "")
        elseif _G.SearchBoxTemplate_OnTextChanged then
            pcall(_G.SearchBoxTemplate_OnTextChanged, self)
        end
        UI.ApplyHighlights()
    end)
    searchBox:SetScript("OnEscapePressed", function(self)
        if (self:GetText() or "") ~= "" then
            self:SetText("")
        end
        self:ClearFocus()
    end)
    refs.searchBox = searchBox

    local optBtn = CreateFrame("Button", nil, toolbar)
    optBtn:SetSize(18, 18)
    optBtn:SetAlpha(0.65)
    optBtn:SetNormalTexture(OPTIONS_TEX)
    optBtn:SetHighlightTexture(HILIGHT_SQUARE, "ADD")
    optBtn:SetScript("OnClick", function()
        if Options.Open then
            Options.Open()
        end
    end)
    optBtn:SetScript("OnEnter", function(self)
        self:SetAlpha(1.0)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Xius One Bank Settings", 1, 0.82, 0)
        GameTooltip:AddLine("Configure columns, slot size, borders & offline cache.", 0.85, 0.85, 0.85)
        GameTooltip:Show()
    end)
    optBtn:SetScript("OnLeave", function(self)
        self:SetAlpha(0.65)
        if GameTooltip:IsOwned(self) then
            GameTooltip:Hide()
        end
    end)
    refs.optBtn = optBtn

    -- Bottom Bag Slots & Purchase Strip inside Inset
    local bagSection = CreateFrame("Frame", nil, inset)
    bagSection:SetPoint("BOTTOMLEFT", inset, "BOTTOMLEFT", 8, 6)
    bagSection:SetPoint("BOTTOMRIGHT", inset, "BOTTOMRIGHT", -8, 6)
    bagSection:SetHeight(44)
    refs.bagSection = bagSection

    local divider = bagSection:CreateTexture(nil, "ARTWORK")
    divider:SetPoint("TOPLEFT", bagSection, "TOPLEFT", 2, 0)
    divider:SetPoint("TOPRIGHT", bagSection, "TOPRIGHT", -2, 0)
    divider:SetHeight(2)
    divider:SetTexture(DIVIDER_TEX)
    divider:SetVertexColor(0.75, 0.65, 0.45, 0.65)

    local bagRow = CreateFrame("Frame", nil, bagSection)
    bagRow:SetPoint("TOP", bagSection, "TOP", 0, -7)
    bagRow:SetHeight(BAG_BTN_SZ)
    refs.bagRow = bagRow

    local bagLabel = bagRow:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    bagLabel:SetPoint("LEFT", bagRow, "LEFT", 0, 0)
    bagLabel:SetText("Bag Slots:")
    refs.bagLabel = bagLabel

    local buyRow = CreateFrame("Frame", nil, bagSection)
    buyRow:SetPoint("TOP", bagRow, "BOTTOM", 0, -6)
    buyRow:SetSize(220, 22)
    buyRow:Hide()
    refs.buyRow = buyRow

    local buyCost = buyRow:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    buyCost:SetPoint("LEFT", buyRow, "LEFT", 0, 0)
    refs.buyCost = buyCost

    local buyBtn = CreateFrame("Button", nil, buyRow, "UIPanelButtonTemplate")
    buyBtn:SetSize(118, 22)
    buyBtn:SetPoint("LEFT", buyCost, "RIGHT", 12, 0)
    buyBtn:SetText("Purchase")
    buyBtn:SetScript("OnClick", function()
        if not refs.purchaseInfo or not StaticPopup_Show then
            return
        end
        pendingPurchaseAction = refs.purchaseInfo.confirm
        StaticPopup_Show("XIUSONEBANK_PURCHASE_SLOT", FormatCoin(refs.purchaseInfo.cost or 0))
    end)
    refs.buyBtn = buyBtn

    -- Scrollable Item Grid inside Inset
    local scroll = CreateFrame("ScrollFrame", nil, inset)
    scroll:SetPoint("TOPLEFT", inset, "TOPLEFT", 10, -10)
    scroll:SetPoint("TOPRIGHT", inset, "TOPRIGHT", -10, -10)
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(self, delta)
        local maxScroll = self:GetVerticalScrollRange() or 0
        if maxScroll <= 0 then
            return
        end
        local cur = self:GetVerticalScroll() or 0
        local nxt = math_max(0, math_min(maxScroll, cur - delta * 38))
        self:SetVerticalScroll(nxt)
    end)
    refs.scroll = scroll

    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(200, 200)
    scroll:SetScrollChild(content)
    refs.content = content

    local emptyNote = inset:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    emptyNote:SetPoint("CENTER", scroll, "CENTER", 0, 0)
    emptyNote:SetWidth(300)
    emptyNote:SetWordWrap(true)
    emptyNote:SetTextColor(0.75, 0.75, 0.80)
    emptyNote:Hide()
    refs.emptyNote = emptyNote

    -- Bottom Footer Money Bar
    local hintText = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    hintText:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 12, 8)
    hintText:SetJustifyH("LEFT")
    refs.hintText = hintText

    local moneyBox = CreateFrame("Frame", nil, f)
    moneyBox:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -10, 4)
    moneyBox:SetSize(110, 19)
    local mbFill = moneyBox:CreateTexture(nil, "BACKGROUND")
    mbFill:SetAllPoints(moneyBox)
    mbFill:SetColorTexture(0, 0, 0, 0.45)
    local mbRule = moneyBox:CreateTexture(nil, "BORDER")
    mbRule:SetPoint("TOPLEFT", moneyBox, "TOPLEFT", 0, 0)
    mbRule:SetPoint("TOPRIGHT", moneyBox, "TOPRIGHT", 0, 0)
    mbRule:SetHeight(1)
    mbRule:SetColorTexture(0.35, 0.30, 0.22, 0.75)
    refs.moneyBox = moneyBox

    local moneyText = moneyBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    moneyText:SetPoint("RIGHT", moneyBox, "RIGHT", -6, 0)
    moneyText:SetJustifyH("RIGHT")
    refs.moneyText = moneyText

    f:SetScript("OnHide", function()
        State.hoveredBagID = nil
        if GameTooltip and GameTooltip.IsOwned and mainFrame then
            if GameTooltip:IsOwned(mainFrame) then
                GameTooltip:Hide()
            end
        end
        if not State._hidingFromEvent and State.bankOpen then
            Fn.CloseBank()
        end
    end)

    if _G.UISpecialFrames then
        _G.UISpecialFrames[#_G.UISpecialFrames + 1] = "XiusOneBankFrame"
    end

    local core = Fn.Core()
    if core and type(core.RegisterMover) == "function" then
        core:RegisterMover("XiusOneBank", f, "Xius One Bank", function(unlocked)
            local db = Fn.DB()
            if unlocked then
                db.locked = false
            end
        end)
    end

    mainFrame = f
    ApplyFramePosition()
    return f
end

---------------------------------------------------------------------------
-- Layout & Grid Rendering
---------------------------------------------------------------------------

local function RecyclePool(active, pool)
    for i = #active, 1, -1 do
        local obj = active[i]
        obj:Hide()
        pool[#pool + 1] = obj
        active[i] = nil
    end
end

function UI.ApplyLayout()
    if not mainFrame then
        return
    end
    local db = Fn.DB()
    local scale = math_max(0.75, math_min(1.35, Fn.Num(db.scale, 1.0) or 1.0))
    local alpha = math_max(0.50, math_min(1.0, Fn.Num(db.bgAlpha, 1.0) or 1.0))
    mainFrame:SetScale(scale)

    local bg = mainFrame.Bg or (mainFrame.NineSlice and mainFrame.NineSlice.Bg)
    if bg and bg.SetAlpha then
        bg:SetAlpha(alpha)
    end
    if refs.inset and refs.inset.Bg and refs.inset.Bg.SetAlpha then
        refs.inset.Bg:SetAlpha(alpha)
    end
end

local function RefreshCooldown(btn, bagID, slotID, hasItem)
    if not btn.cooldown then
        return
    end
    if hasItem and not State.offlineMode and State.bankOpen and C_Container and type(C_Container.GetContainerItemCooldown) == "function" then
        local ok, start, duration, enable = pcall(C_Container.GetContainerItemCooldown, bagID, slotID)
        start = ok and Fn.Num(start, 0) or 0
        duration = ok and Fn.Num(duration, 0) or 0
        enable = ok and Fn.Num(enable, 0) or 0
        if start > 0 and duration > 0 and enable == 1 then
            btn.cooldown:Show()
            if type(CooldownFrame_Set) == "function" then
                pcall(CooldownFrame_Set, btn.cooldown, start, duration, enable)
            elseif btn.cooldown.SetCooldown then
                pcall(btn.cooldown.SetCooldown, btn.cooldown, start, duration)
            end
            return
        end
    end
    btn.cooldown:Hide()
end

local function ConfigureSlotBorder(btn, bag, item, db, slotSz)
    local showBorder = false
    local r, g, b, a = 0.62, 0.62, 0.62, 0.85
    local showPip = false

    if bag.familyColor and db.tintSpecialBags ~= false then
        showBorder = true
        showPip = true
        r, g, b, a = bag.familyColor[1], bag.familyColor[2], bag.familyColor[3], 0.90
    end
    if item and db.showQualityBorders ~= false and (item.quality or 1) >= 2 then
        showBorder = true
        r, g, b = Data.GetQualityColor(item.quality)
        a = 0.96
    end

    if showBorder then
        btn.border:SetVertexColor(r, g, b, a)
        btn.border:Show()
    else
        btn.border:Hide()
    end

    if showPip and bag.familyColor then
        btn.pip:SetVertexColor(bag.familyColor[1], bag.familyColor[2], bag.familyColor[3], 0.95)
        btn.pip:Show()
    else
        btn.pip:Hide()
    end

    local glowSz = math_floor(slotSz * 1.65)
    btn.glow:SetSize(glowSz, glowSz)
end

local function PaintSlotButton(btn, bag, slotID, item, db, slotSz, updateCooldown)
    btn.bagID = bag.bagID
    btn.slotID = slotID
    btn.bagInfo = bag
    btn.itemData = item
    if item then
        local iconTex = item.icon
        if iconTex == nil or iconTex == 0 or iconTex == "" then
            iconTex = "Interface\\Icons\\INV_Misc_QuestionMark"
        end
        if btn._iconTex ~= iconTex then
            btn.icon:SetTexture(iconTex)
            btn._iconTex = iconTex
        end
        btn.icon:SetDesaturated(item.locked and true or false)
        btn.icon:Show()
        local countText = (item.count and item.count > 1) and tostring(item.count) or ""
        if btn._countText ~= countText then
            btn.count:SetText(countText)
            btn._countText = countText
        end
        if item.itemLevel and db.showItemLevel == true then
            local qr, qg, qb = Data.GetQualityColor(item.quality)
            btn.ilvl:SetText(tostring(item.itemLevel))
            btn.ilvl:SetTextColor(qr, qg, qb)
            btn.ilvl:Show()
        else
            btn.ilvl:Hide()
        end
        if item.isQuestStarter then
            btn.quest:SetTexture(QUEST_BANG_TEX)
            btn.quest:Show()
        elseif item.isQuest then
            btn.quest:SetTexture(QUEST_BORDER_TEX)
            btn.quest:Show()
        else
            btn.quest:Hide()
        end
    else
        btn._iconTex = nil
        btn._countText = ""
        btn.icon:Hide()
        btn.count:SetText("")
        btn.ilvl:Hide()
        btn.quest:Hide()
        if btn.cooldown then
            btn.cooldown:Hide()
        end
    end
    ConfigureSlotBorder(btn, bag, item, db, slotSz)
    if updateCooldown ~= false then
        RefreshCooldown(btn, bag.bagID, slotID, item ~= nil)
    end
    btn:Show()
end

local function PopulateSlotButton(parent, bag, slotID, item, db, slotSz, x, y)
    local btn = AcquireSlot(parent)
    btn:SetSize(slotSz, slotSz)
    btn:ClearAllPoints()
    btn:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    PaintSlotButton(btn, bag, slotID, item, db, slotSz, true)
    refs.activeSlots[#refs.activeSlots + 1] = btn
end

local function HiddenBagSig()
    local hidden = Fn.HiddenBags()
    local parts = {}
    for bagID, flagged in pairs(hidden) do
        if flagged then
            parts[#parts + 1] = tostring(bagID)
        end
    end
    table.sort(parts)
    return table.concat(parts, ",")
end

local function BuildLayoutSig(snap, db)
    local parts = {
        tostring(State.activeMode or "character"),
        tostring(State.bankOpen and true or false),
        tostring(State.offlineMode and true or false),
        tostring(db.columns),
        tostring(db.slotSize),
        tostring(db.slotSpacing),
        tostring(db.showEmptySlots ~= false),
        tostring(db.breakByBag and true or false),
        tostring(db.showBagBar ~= false),
        tostring(db.showQualityBorders ~= false),
        tostring(db.tintSpecialBags ~= false),
        tostring(db.showItemLevel and true or false),
        HiddenBagSig(),
    }
    local occupancyMatters = (db.showEmptySlots == false) or (db.breakByBag and true or false)
    for _, bag in ipairs(snap.containers or {}) do
        parts[#parts + 1] = format("%s:%s:%s:%s", tostring(bag.bagID), tostring(bag.slots or 0), bag.purchased and "1" or "0", bag.inBagBar and "1" or "0")
        if occupancyMatters and bag.purchased and (bag.slots or 0) > 0 then
            for slotID = 1, bag.slots do
                parts[#parts + 1] = (bag.items and bag.items[slotID]) and "1" or "0"
            end
        end
    end
    return table.concat(parts, "|")
end

local function CollectVisibleSlots(snap, db)
    local hidden = Fn.HiddenBags()
    local visible = {}
    if db.breakByBag then
        for _, bag in ipairs(snap.containers or {}) do
            if bag.purchased and (bag.slots or 0) > 0 and not hidden[bag.bagID] then
                local bagHasVisible = false
                for slotID = 1, bag.slots do
                    if db.showEmptySlots ~= false or (bag.items and bag.items[slotID]) then
                        bagHasVisible = true
                        break
                    end
                end
                if bagHasVisible then
                    for slotID = 1, bag.slots do
                        local item = bag.items and bag.items[slotID] or nil
                        if item or db.showEmptySlots ~= false then
                            visible[#visible + 1] = { bag = bag, slotID = slotID, item = item }
                        end
                    end
                end
            end
        end
    else
        for _, bag in ipairs(snap.containers or {}) do
            if bag.purchased and (bag.slots or 0) > 0 and not hidden[bag.bagID] then
                for slotID = 1, bag.slots do
                    local item = bag.items and bag.items[slotID] or nil
                    if item or db.showEmptySlots ~= false then
                        visible[#visible + 1] = { bag = bag, slotID = slotID, item = item }
                    end
                end
            end
        end
    end
    return visible
end

local function TryIncrementalRefresh(snap, db)
    if not refs.layoutSig or refs.layoutSig ~= BuildLayoutSig(snap, db) then
        return false
    end
    local visible = CollectVisibleSlots(snap, db)
    if #visible ~= #refs.activeSlots then
        return false
    end
    local slotSz = math_max(28, math_min(52, math_floor(Fn.Num(db.slotSize, 37) or 37)))
    for i = 1, #visible do
        local btn = refs.activeSlots[i]
        local entry = visible[i]
        if not btn or btn.bagID ~= entry.bag.bagID or btn.slotID ~= entry.slotID then
            return false
        end
        PaintSlotButton(btn, entry.bag, entry.slotID, entry.item, db, slotSz, false)
    end

    local isOffline = snap.offline or not State.bankOpen
    if isOffline then
        refs.hintText:SetText(format("Offline (%s)  •  %d / %d free", FormatAge(snap.updatedAt), snap.freeSlots or 0, snap.totalSlots or 0))
    else
        refs.hintText:SetText(format("%d / %d free", snap.freeSlots or 0, snap.totalSlots or 0))
    end
    UI.UpdateMoney()
    UI.ApplyHighlights()
    return true
end

function UI.UpdateLocks()
    if State.offlineMode or not State.bankOpen then
        return
    end
    for _, btn in ipairs(refs.activeSlots) do
        if btn.itemData and btn.bagID and btn.slotID and btn.icon then
            local locked = Data.ReadSlotLocked and Data.ReadSlotLocked(btn.bagID, btn.slotID) or false
            btn.itemData.locked = locked
            btn.icon:SetDesaturated(locked and true or false)
        end
    end
end

function UI.UpdateCooldowns()
    if State.offlineMode or not State.bankOpen then
        return
    end
    for _, btn in ipairs(refs.activeSlots) do
        if btn.bagID and btn.slotID then
            RefreshCooldown(btn, btn.bagID, btn.slotID, btn.itemData ~= nil)
        end
    end
end

function UI.Refresh(snap)
    local f = EnsureMainFrame()
    UI.ApplyLayout()
    local db = Fn.DB()
    snap = snap or State.snapshot or { containers = {}, totalSlots = 0, freeSlots = 0, offline = true }
    State.snapshot = snap

    if TryIncrementalRefresh(snap, db) then
        return
    end

    local isOffline = snap.offline or not State.bankOpen
    SetNativeTitle(f, isOffline and "Bank (Offline)" or (State.activeMode == "account" and "Warband Bank" or "Bank"))
    UpdatePortrait(isOffline)

    -- Warband switcher (only shown when account bank tabs are unlocked and live)
    local hasAccount = (not isOffline) and Data.HasAccountBank and Data.HasAccountBank()
    refs.charBtn:SetShown(hasAccount)
    refs.warBtn:SetShown(hasAccount)
    if hasAccount then
        if State.activeMode == "account" then
            refs.charBtn:SetAlpha(0.75)
            refs.warBtn:SetAlpha(1.0)
        else
            refs.charBtn:SetAlpha(1.0)
            refs.warBtn:SetAlpha(0.75)
        end
    end

    -- Top Toolbar Layout (clean: Search + Sort broom + subtle Settings gear)
    local showSort = not isOffline
    refs.sortBtn:SetShown(showSort)

    refs.searchBox:ClearAllPoints()
    if showSort then
        refs.searchBox:SetPoint("RIGHT", refs.sortBtn, "LEFT", -6, 0)
    else
        refs.searchBox:SetPoint("RIGHT", refs.toolbar, "RIGHT", 0, 0)
    end
    refs.optBtn:ClearAllPoints()
    refs.optBtn:SetPoint("RIGHT", refs.searchBox, "LEFT", -6, 0)

    -- Bottom Bag Slots & Purchase Strip (only equipped/locked bank bag slots, matching default Bank!)
    RecyclePool(refs.activeBagBtns, refs.bagBtnPool)
    local bagBarEntries = {}
    for _, bag in ipairs(snap.containers or {}) do
        if bag.inBagBar then
            bagBarEntries[#bagBarEntries + 1] = bag
        end
    end
    local showBagBar = (db.showBagBar ~= false) and (#bagBarEntries > 0)
    refs.bagSection:SetShown(showBagBar)
    local hidden = Fn.HiddenBags()
    local bx = math_floor((refs.bagLabel:GetStringWidth() or 66) + 10)
    if showBagBar then
        for _, bag in ipairs(bagBarEntries) do
            local bbtn = AcquireBagBtn(refs.bagRow)
            bbtn:ClearAllPoints()
            bbtn:SetPoint("LEFT", refs.bagRow, "LEFT", bx, 0)
            bbtn.bagData = bag
            if bag.purchased then
                local bIcon = bag.icon
                if bIcon == nil or bIcon == 0 or bIcon == "" or bIcon == 134400 then
                    bIcon = PAPERDOLL_BAG
                end
                bbtn.icon:SetTexture(bIcon)
                bbtn.icon:SetDesaturated(hidden[bag.bagID] and true or false)
                bbtn.lock:Hide()
                bbtn.badge:SetText("")
                bbtn.hiddenMark:SetShown(hidden[bag.bagID] and true or false)
                if bag.familyColor and db.tintSpecialBags ~= false then
                    bbtn.border:SetVertexColor(bag.familyColor[1], bag.familyColor[2], bag.familyColor[3], 0.95)
                    bbtn.border:Show()
                else
                    bbtn.border:SetVertexColor(0.55, 0.48, 0.34, 0.70)
                    bbtn.border:Show()
                end
            else
                bbtn.icon:SetTexture(PAPERDOLL_BAG)
                bbtn.icon:SetDesaturated(true)
                bbtn.lock:Show()
                bbtn.badge:SetText("")
                bbtn.hiddenMark:Hide()
                bbtn.border:SetVertexColor(0.35, 0.30, 0.25, 0.70)
                bbtn.border:Show()
            end
            bbtn:Show()
            refs.activeBagBtns[#refs.activeBagBtns + 1] = bbtn
            bx = bx + BAG_BTN_SZ + BAG_GAP
        end
        refs.bagRow:SetWidth(math_max(120, bx - BAG_GAP))
    end

    local pInfo = showBagBar and (not isOffline) and Data.GetPurchaseInfo and Data.GetPurchaseInfo(State.activeMode) or nil
    refs.purchaseInfo = pInfo
    local bagSectionH = 0
    if showBagBar then
        if pInfo and pInfo.cost then
            refs.buyCost:SetText("Cost:  " .. FormatCoin(pInfo.cost))
            local rowW = (refs.buyCost:GetStringWidth() or 70) + 132
            refs.buyRow:SetWidth(rowW)
            refs.buyRow:Show()
            bagSectionH = 74
        else
            refs.buyRow:Hide()
            bagSectionH = 44
        end
        refs.bagSection:SetHeight(bagSectionH)
    end

    refs.scroll:ClearAllPoints()
    refs.scroll:SetPoint("TOP", refs.inset, "TOP", 0, -10)
    if showBagBar then
        refs.scroll:SetPoint("BOTTOM", refs.bagSection, "TOP", 0, 6)
    else
        refs.scroll:SetPoint("BOTTOM", refs.inset, "BOTTOM", 0, 10)
    end

    -- Unified Item Grid
    RecyclePool(refs.activeSlots, refs.slotPool)
    RecyclePool(refs.activeHeaders, refs.headerPool)

    local cols = math_max(6, math_min(20, math_floor(Fn.Num(db.columns, 10) or 10)))
    local slotSz = math_max(28, math_min(52, math_floor(Fn.Num(db.slotSize, 37) or 37)))
    local gap = math_max(2, math_min(10, math_floor(Fn.Num(db.slotSpacing, 6) or 6)))
    local step = slotSz + gap
    local contentW = cols * slotSz + math_max(0, cols - 1) * gap

    local col = 0
    local yCursor = 0
    local shownAnySlot = false

    if db.breakByBag then
        for _, bag in ipairs(snap.containers or {}) do
            if bag.purchased and (bag.slots or 0) > 0 and not hidden[bag.bagID] then
                local bagHasVisible = false
                for slotID = 1, bag.slots do
                    if db.showEmptySlots ~= false or (bag.items and bag.items[slotID]) then
                        bagHasVisible = true
                        break
                    end
                end
                if bagHasVisible then
                    if col > 0 then
                        col = 0
                        yCursor = yCursor + step
                    end
                    local hdr = AcquireHeader(refs.content)
                    hdr:ClearAllPoints()
                    hdr:SetPoint("TOPLEFT", refs.content, "TOPLEFT", 0, -yCursor)
                    hdr:SetText(format("%s (%d/%d free)", bag.name or "Bag", bag.freeSlots or 0, bag.slots or 0))
                    hdr:Show()
                    refs.activeHeaders[#refs.activeHeaders + 1] = hdr
                    yCursor = yCursor + 16
                    shownAnySlot = true

                    for slotID = 1, bag.slots do
                        local item = bag.items and bag.items[slotID] or nil
                        if item or db.showEmptySlots ~= false then
                            PopulateSlotButton(refs.content, bag, slotID, item, db, slotSz, col * step, -yCursor)
                            col = col + 1
                            if col >= cols then
                                col = 0
                                yCursor = yCursor + step
                            end
                        end
                    end
                    if col > 0 then
                        col = 0
                        yCursor = yCursor + step
                    end
                    yCursor = yCursor + 4
                end
            end
        end
    else
        for _, bag in ipairs(snap.containers or {}) do
            if bag.purchased and (bag.slots or 0) > 0 and not hidden[bag.bagID] then
                for slotID = 1, bag.slots do
                    local item = bag.items and bag.items[slotID] or nil
                    if item or db.showEmptySlots ~= false then
                        shownAnySlot = true
                        PopulateSlotButton(refs.content, bag, slotID, item, db, slotSz, col * step, -yCursor)
                        col = col + 1
                        if col >= cols then
                            col = 0
                            yCursor = yCursor + step
                        end
                    end
                end
            end
        end
        if col > 0 then
            yCursor = yCursor + step
        end
    end

    local contentH = math_max(slotSz, yCursor - gap)
    if not shownAnySlot then
        contentH = 110
        if isOffline and #(snap.containers or {}) == 0 then
            refs.emptyNote:SetText("No cached bank snapshot yet.\nVisit a banker once to populate Xius One Bank.")
        else
            refs.emptyNote:SetText("No matching bank slots are visible.")
        end
        refs.emptyNote:Show()
    else
        refs.emptyNote:Hide()
    end

    refs.content:SetSize(contentW, contentH)
    refs.scroll:SetWidth(contentW)

    local bagWidthMin = showBagBar and ((refs.bagRow:GetWidth() or 0) + 28) or 0
    local leftToolbarW = 64 + (hasAccount and 130 or 12)
    local rightToolbarW = (showSort and 30 or 0) + 152 + 24
    local toolbarMin = leftToolbarW + rightToolbarW + 18
    local frameW = math_max(MIN_FRAME_W, toolbarMin, contentW + PAD * 2 + 20, bagWidthMin + PAD * 2 + 8)
    local overhead = HEADER_TOP + 10 + (showBagBar and (bagSectionH + 12) or 10) + BOTTOM_BAR_H + 6
    local screenMaxH = (UIParent and UIParent.GetHeight and math_floor((Fn.Num(UIParent:GetHeight(), 900) or 900) * 0.72)) or 640
    local frameH = math_min(screenMaxH, contentH + overhead)

    f:SetSize(frameW, frameH)
    local keepScroll = refs.scroll:GetVerticalScroll() or 0
    local maxScroll = refs.scroll:GetVerticalScrollRange() or 0
    refs.scroll:SetVerticalScroll(math_max(0, math_min(keepScroll, maxScroll)))
    refs.layoutSig = BuildLayoutSig(snap, db)

    if isOffline then
        refs.hintText:SetText(format("Offline (%s)  •  %d / %d free", FormatAge(snap.updatedAt), snap.freeSlots or 0, snap.totalSlots or 0))
    else
        refs.hintText:SetText(format("%d / %d free", snap.freeSlots or 0, snap.totalSlots or 0))
    end
    UI.UpdateMoney()
    UI.ApplyHighlights()
end

function UI.Show(snap)
    local f = EnsureMainFrame()
    UI.Refresh(snap)
    ApplyFramePosition()
    f:Show()
end

function UI.Hide(fromEvent)
    if not mainFrame then
        return
    end
    State._hidingFromEvent = fromEvent and true or false
    mainFrame:Hide()
    State._hidingFromEvent = false
end

function UI.IsShown()
    return mainFrame and mainFrame:IsShown() or false
end
