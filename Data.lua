--[[
    Xius One Bank — Bank Container Discovery, Item Reader, Search & Offline Cache
    Supports Classic Bank Bags, Modern Character Bank Tabs, Reagent Bank, and Warband Tabs.
]]

local addonName, ns = ...

local type = type
local pairs = pairs
local ipairs = ipairs
local pcall = pcall
local tostring = tostring
local tonumber = tonumber
local lower = string.lower
local format = string.format
local time = time
local bit_band = bit and bit.band

local C_Container = C_Container
local C_Item = C_Item
local C_Bank = C_Bank
local Enum = Enum

local Fn = ns.Fn
local Data = ns.Data

local BANK_MAIN_ICON = "Interface\\Icons\\INV_Box_02"
local REAGENT_ICON = "Interface\\Icons\\INV_Misc_Bag_10_Green"
local DEFAULT_BAG_ICON = "Interface\\PaperDoll\\UI-PaperDoll-Slot-Bag"
local TAB_FALLBACK_ICON = "Interface\\Icons\\INV_Box_01"
local QUESTION_MARK_ICON = 134400

local QUALITY_NAMES = {
    [0] = "poor junk gray grey",
    [1] = "common white",
    [2] = "uncommon green",
    [3] = "rare blue",
    [4] = "epic purple",
    [5] = "legendary orange",
    [6] = "artifact gold",
    [7] = "heirloom",
}

local QUALITY_COLORS = {
    [0] = { 0.62, 0.62, 0.62 },
    [1] = { 0.90, 0.90, 0.90 },
    [2] = { 0.12, 1.00, 0.00 },
    [3] = { 0.00, 0.44, 0.87 },
    [4] = { 0.64, 0.21, 0.93 },
    [5] = { 1.00, 0.50, 0.00 },
    [6] = { 0.90, 0.80, 0.50 },
    [7] = { 0.00, 0.80, 1.00 },
}

local BAG_FAMILIES = {
    { mask = 0x0001, name = "Quiver",         color = { 0.86, 0.72, 0.36 } },
    { mask = 0x0002, name = "Ammo Pouch",     color = { 0.86, 0.72, 0.36 } },
    { mask = 0x0004, name = "Soul Bag",       color = { 0.68, 0.42, 0.95 } },
    { mask = 0x0008, name = "Leatherworking", color = { 0.82, 0.52, 0.28 } },
    { mask = 0x0010, name = "Inscription",    color = { 0.50, 0.72, 0.96 } },
    { mask = 0x0020, name = "Herb Bag",       color = { 0.28, 0.84, 0.44 } },
    { mask = 0x0040, name = "Enchanting",     color = { 0.32, 0.82, 0.95 } },
    { mask = 0x0080, name = "Engineering",    color = { 0.94, 0.68, 0.24 } },
    { mask = 0x0200, name = "Gem Bag",        color = { 0.35, 0.78, 0.96 } },
    { mask = 0x0400, name = "Mining Bag",     color = { 0.56, 0.74, 0.88 } },
    { mask = 0x0800, name = "Reagent Bag",    color = { 0.34, 0.86, 0.78 } },
    { mask = 0x10000, name = "Tackle Box",    color = { 0.38, 0.78, 0.88 } },
    { mask = 0x20000, name = "Cooking Bag",   color = { 0.92, 0.56, 0.30 } },
}

local itemMetaCache = {}
local itemMetaCount = 0

function Data.ClearItemCache(itemID)
    itemID = Fn.Num(itemID)
    if not itemID then
        for k in pairs(itemMetaCache) do
            itemMetaCache[k] = nil
        end
        itemMetaCount = 0
        return
    end
    local needle = "item:" .. itemID .. ":"
    for k in pairs(itemMetaCache) do
        if k == itemID or k == ("id:" .. itemID) or (type(k) == "string" and k:find(needle, 1, true)) then
            itemMetaCache[k] = nil
            if itemMetaCount > 0 then
                itemMetaCount = itemMetaCount - 1
            end
        end
    end
end

function Data.GetQualityColor(quality)
    if C_Item and type(C_Item.GetItemQualityColor) == "function" and type(quality) == "number" then
        local ok, r, g, b = pcall(C_Item.GetItemQualityColor, quality)
        r = ok and Fn.Num(r) or nil
        g = ok and Fn.Num(g) or nil
        b = ok and Fn.Num(b) or nil
        if r and g and b then
            return r, g, b
        end
    end
    local c = QUALITY_COLORS[quality or 1] or QUALITY_COLORS[1]
    return c[1], c[2], c[3]
end

local function GetSlotCount(bagID)
    if C_Container and type(C_Container.GetContainerNumSlots) == "function" then
        local ok, n = pcall(C_Container.GetContainerNumSlots, bagID)
        return ok and (Fn.Num(n, 0) or 0) or 0
    end
    return 0
end

local function GetFreeAndType(bagID)
    if C_Container and type(C_Container.GetContainerNumFreeSlots) == "function" then
        local ok, free, bagType = pcall(C_Container.GetContainerNumFreeSlots, bagID)
        if ok then
            return Fn.Num(free, 0) or 0, Fn.Num(bagType, 0) or 0
        end
    end
    return 0, 0
end

function Data.GetBagFamilyInfo(bagID, kind)
    if kind == "reagent" then
        return "reagent", "Reagent Bank", { 0.34, 0.86, 0.78 }
    end
    local free, bagType = GetFreeAndType(bagID)
    if bagType and bagType > 0 and bit_band then
        for _, fam in ipairs(BAG_FAMILIES) do
            if bit_band(bagType, fam.mask) ~= 0 then
                return fam.name, fam.name, fam.color, free
            end
        end
    end
    return nil, nil, nil, free
end

function Data.GetItemMeta(link, itemID)
    local key = link or (itemID and ("id:" .. itemID))
    if not key then
        return nil
    end
    local cached = itemMetaCache[key]
    if cached then
        return cached
    end

    local query = link or itemID
    local name, itemType, subType, equipLoc, icon, classID, quality, itemLevel
    if C_Item and type(C_Item.GetItemInfo) == "function" then
        local ok, iName, _, iQuality, iLvl, _, iType, iSubType, _, iEquipLoc, iTex, _, iClassID = pcall(C_Item.GetItemInfo, query)
        if ok then
            name = Fn.Str(iName)
            quality = Fn.Num(iQuality)
            itemLevel = Fn.Num(iLvl)
            itemType = Fn.Str(iType)
            subType = Fn.Str(iSubType)
            equipLoc = Fn.Str(iEquipLoc)
            icon = Fn.Num(iTex) or Fn.Str(iTex)
            classID = Fn.Num(iClassID)
        end
    end
    if C_Item and type(C_Item.GetItemInfoInstant) == "function" then
        local ok, _, iType, iSubType, iEquipLoc, iTex, iClassID = pcall(C_Item.GetItemInfoInstant, query)
        if ok then
            itemType = itemType or Fn.Str(iType)
            subType = subType or Fn.Str(iSubType)
            equipLoc = equipLoc or Fn.Str(iEquipLoc)
            icon = icon or Fn.Num(iTex) or Fn.Str(iTex)
            classID = classID or Fn.Num(iClassID)
        end
    end
    if link and C_Item and type(C_Item.GetDetailedItemLevelInfo) == "function" then
        local ok, effLvl = pcall(C_Item.GetDetailedItemLevelInfo, link)
        local n = ok and Fn.Num(effLvl)
        if n and n > 0 then
            itemLevel = n
        end
    end

    if name then
        local isEquippable = (classID == 2 or classID == 4) and equipLoc and equipLoc ~= "" and equipLoc ~= "INVTYPE_BAG"
        local qText = QUALITY_NAMES[quality or 1] or ""
        local searchText = lower(format("%s %s %s %s", name or "", itemType or "", subType or "", qText))
        local meta = {
            name = name,
            quality = quality,
            itemLevel = itemLevel,
            itemType = itemType,
            subType = subType,
            equipLoc = equipLoc,
            icon = icon,
            classID = classID,
            isEquippable = isEquippable,
            searchText = searchText,
        }
        if itemMetaCache[key] == nil then
            itemMetaCount = itemMetaCount + 1
            if itemMetaCount > 512 then
                for k in pairs(itemMetaCache) do
                    itemMetaCache[k] = nil
                end
                itemMetaCount = 1
            end
        end
        itemMetaCache[key] = meta
        return meta
    end
    return nil
end

local function CleanIcon(val, fallback)
    if val == nil or val == 0 or val == "" or val == "0" or val == QUESTION_MARK_ICON then
        return fallback
    end
    return val
end

local function CharacterBankSocketID()
    local bagEnum = Enum and Enum.BagIndex
    return (type(bagEnum) == "table" and Fn.Num(bagEnum.Characterbanktab)) or -2
end

local function FetchBankTabCounts(bankType)
    local purchased, maxTabs = 0, 0
    if not (C_Bank and bankType ~= nil) then
        return purchased, maxTabs
    end
    if type(C_Bank.FetchNumPurchasedBankTabs) == "function" then
        local ok, n = pcall(C_Bank.FetchNumPurchasedBankTabs, bankType)
        purchased = ok and (Fn.Num(n, 0) or 0) or 0
    end
    if type(C_Bank.FetchMaxNumBankTabs) == "function" then
        local ok, n = pcall(C_Bank.FetchMaxNumBankTabs, bankType)
        maxTabs = ok and (Fn.Num(n, 0) or 0) or 0
    end
    return purchased, maxTabs
end

-- Forever bank bags sit in sockets (Characterbanktab = -2, slot). Slot 1 is the
-- bagless base bank; bag buttons start at slot 2, matching Blizzard BankFrame.
local function ReadBankBagSocket(socketSlot)
    socketSlot = Fn.Num(socketSlot)
    if not socketSlot then
        return nil
    end
    local socketBag = CharacterBankSocketID()
    local icon, link, name, itemID

    if C_Container and type(C_Container.GetContainerItemInfo) == "function" then
        local ok, raw = pcall(C_Container.GetContainerItemInfo, socketBag, socketSlot)
        local info = ok and Fn.Table(raw) or nil
        if info then
            icon = CleanIcon(Fn.Num(info.iconFileID) or Fn.Str(info.iconFileID), nil)
            link = Fn.Str(info.hyperlink)
            name = Fn.Str(info.itemName)
            itemID = Fn.Num(info.itemID)
        end
    end
    if not link and C_Container and type(C_Container.GetContainerItemLink) == "function" then
        local okLink, rawLink = pcall(C_Container.GetContainerItemLink, socketBag, socketSlot)
        link = okLink and Fn.Str(rawLink) or nil
    end
    if not itemID and C_Container and type(C_Container.GetContainerItemID) == "function" then
        local okID, rawID = pcall(C_Container.GetContainerItemID, socketBag, socketSlot)
        itemID = okID and Fn.Num(rawID) or nil
    end
    if link or itemID then
        local meta = Data.GetItemMeta(link, itemID)
        if meta then
            name = name or meta.name
            icon = icon or CleanIcon(meta.icon, nil)
        end
    end
    if not icon and itemID and C_Item and type(C_Item.GetItemIconByID) == "function" then
        local okIcon, tex = pcall(C_Item.GetItemIconByID, itemID)
        if okIcon then
            icon = CleanIcon(Fn.Num(tex) or Fn.Str(tex), nil)
        end
    end
    if not icon and not link and not name and not itemID then
        return nil
    end
    return {
        icon = icon,
        link = link,
        name = name,
        itemID = itemID,
        socketBagID = socketBag,
        socketSlotID = socketSlot,
    }
end

local function FetchPurchasedTabs(bankTypeEnum)
    local byID = {}
    if not (C_Bank and type(C_Bank.FetchPurchasedBankTabData) == "function" and bankTypeEnum ~= nil) then
        return byID
    end
    local ok, list = pcall(C_Bank.FetchPurchasedBankTabData, bankTypeEnum)
    list = ok and Fn.Table(list) or nil
    if not list then
        return byID
    end
    for _, tab in ipairs(list) do
        local t = Fn.Table(tab)
        if t then
            local id = Fn.Num(t.ID)
            if id then
                local rawIcon = Fn.Num(t.icon) or Fn.Str(t.icon)
                byID[id] = {
                    name = Fn.Str(t.name),
                    icon = CleanIcon(rawIcon, nil),
                }
            end
        end
    end
    return byID
end

local function IsForeverClient()
    local core = _G.XiusCore
    if core and type(core.IsForeverClient) == "function" then
        return core:IsForeverClient()
    end
    local proj = _G.WOW_PROJECT_ID
    local camelot = _G.WOW_PROJECT_CAMELOT
    return proj ~= nil and camelot ~= nil and proj == camelot
end

function Data.HasAccountBank()
    if IsForeverClient() then
        return false
    end
    local enum = Enum and Enum.BagIndex
    if type(enum) ~= "table" then
        return false
    end
    for i = 1, 5 do
        local id = Fn.Num(enum["AccountBankTab_" .. i])
        if id and GetSlotCount(id) > 0 then
            return true
        end
    end
    return false
end

local function UsesModernBankTabs()
    local enum = Enum and Enum.BagIndex
    if type(enum) ~= "table" then
        return false
    end
    local mainID = Fn.Num(enum.Bank) or Fn.Num(_G.BANK_CONTAINER)
    if mainID and GetSlotCount(mainID) > 0 then
        return false
    end
    for i = 1, 6 do
        local id = Fn.Num(enum["CharacterBankTab_" .. i])
        if id and GetSlotCount(id) > 0 then
            return true
        end
    end
    return false
end

function Data.CollectContainers(mode)
    local containers = {}
    local seen = {}
    local enum = Enum and Enum.BagIndex

    local function Add(entry)
        if seen[entry.bagID] then
            return
        end
        seen[entry.bagID] = true
        containers[#containers + 1] = entry
    end

    if mode == "account" then
        local tabType = Enum and Enum.BankType and Enum.BankType.Account
        local tabData = FetchPurchasedTabs(tabType)
        if type(enum) == "table" then
            for i = 1, 5 do
                local id = Fn.Num(enum["AccountBankTab_" .. i])
                if id then
                    local slots = GetSlotCount(id)
                    if slots > 0 then
                        local td = tabData[id]
                        local free = GetFreeAndType(id)
                        Add({
                            bagID = id,
                            kind = "accountTab",
                            name = (td and td.name) or ("Warband Tab " .. i),
                            icon = (td and td.icon) or TAB_FALLBACK_ICON,
                            slots = slots,
                            freeSlots = free,
                            purchased = true,
                        })
                    end
                end
            end
        end
        return containers
    end

    -- 1. Check CharacterBankTab_1 first (on WoW: Forever, -1 maps to Keyring while CharacterBankTab_1 is the main bank!)
    local charTabType = Enum and Enum.BankType and Enum.BankType.Character
    local charTab1 = (type(enum) == "table") and Fn.Num(enum.CharacterBankTab_1) or nil
    local charTab1Slots = charTab1 and GetSlotCount(charTab1) or 0

    local purchasedTabs, maxTabs = FetchBankTabCounts(charTabType)
    local numPurchased = 0
    if purchasedTabs > 0 then
        numPurchased = purchasedTabs - 1
        if numPurchased < 0 then
            numPurchased = 0
        end
    elseif type(_G.GetNumBankSlots) == "function" then
        local ok, np = pcall(_G.GetNumBankSlots)
        numPurchased = ok and (Fn.Num(np, 0) or 0) or 0
    end

    if charTab1 and charTab1Slots > 0 then
        local free1 = GetFreeAndType(charTab1)
        Add({
            bagID = charTab1,
            kind = "main",
            inBagBar = false,
            name = "Bank",
            icon = BANK_MAIN_ICON,
            slots = charTab1Slots,
            freeSlots = free1,
            purchased = true,
        })

        local maxBagSlots = (maxTabs > 1) and (maxTabs - 1) or (Fn.Num(_G.NUM_BANKBAGSLOTS) or 7)
        if maxBagSlots < 8 then
            maxBagSlots = 8
        end
        for idx = 1, maxBagSlots do
            local bagID = (type(enum) == "table") and (Fn.Num(enum["CharacterBankTab_" .. (idx + 1)]) or Fn.Num(enum["BankBag_" .. idx])) or nil
            local socketSlot = idx + 1
            if bagID and not seen[bagID] then
                local slots = GetSlotCount(bagID)
                local purchased = (idx <= numPurchased) or (slots > 0)
                local socket = purchased and ReadBankBagSocket(socketSlot) or nil
                local invSlotID
                if C_Bank and type(C_Bank.BankBagTypeAndIDToInvSlot) == "function" and charTabType ~= nil then
                    local okInv, rawInv = pcall(C_Bank.BankBagTypeAndIDToInvSlot, charTabType, socketSlot)
                    local mapped = okInv and Fn.Num(rawInv) or nil
                    if mapped then
                        invSlotID = mapped + 1
                    end
                end
                if not invSlotID and C_Container and type(C_Container.ContainerIDToInventoryID) == "function" then
                    local okInv, rawInv = pcall(C_Container.ContainerIDToInventoryID, bagID)
                    invSlotID = okInv and Fn.Num(rawInv) or nil
                end
                local bagIcon = socket and socket.icon or nil
                if not bagIcon and invSlotID and GetInventoryItemTexture then
                    local okTex, texVal = pcall(GetInventoryItemTexture, "player", invSlotID)
                    if okTex then
                        bagIcon = CleanIcon(Fn.Num(texVal) or Fn.Str(texVal), nil)
                    end
                end
                local bagLink = socket and socket.link or nil
                if not bagLink and invSlotID and GetInventoryItemLink then
                    local okLink, rawLink = pcall(GetInventoryItemLink, "player", invSlotID)
                    bagLink = okLink and Fn.Str(rawLink) or nil
                end
                local bagMeta = bagLink and Data.GetItemMeta(bagLink) or nil
                local bagName = (socket and socket.name)
                    or (bagMeta and bagMeta.name)
                    or (purchased and ("Bank Bag " .. idx))
                    or "Locked Bank Slot"
                local famKey, famName, famColor, free = Data.GetBagFamilyInfo(bagID, "bag")
                Add({
                    bagID = bagID,
                    kind = "bag",
                    inBagBar = true,
                    bagIndex = idx,
                    invSlotID = invSlotID,
                    socketBagID = (socket and socket.socketBagID) or CharacterBankSocketID(),
                    socketSlotID = socketSlot,
                    bagLink = bagLink,
                    name = bagName,
                    icon = CleanIcon(bagIcon, DEFAULT_BAG_ICON),
                    slots = slots,
                    freeSlots = free,
                    purchased = purchased,
                    family = famKey,
                    familyName = famName,
                    familyColor = famColor,
                })
            else
                Add({
                    bagID = -(100 + idx),
                    kind = "bag",
                    inBagBar = true,
                    bagIndex = idx,
                    name = "Locked Bank Slot",
                    icon = DEFAULT_BAG_ICON,
                    slots = 0,
                    freeSlots = 0,
                    purchased = false,
                })
            end
        end
    else
        -- Classic fallback: main bank (-1) + equipped bank bags
        local mainID = (type(enum) == "table" and Fn.Num(enum.Bank)) or Fn.Num(_G.BANK_CONTAINER) or -1
        local mainSlots = GetSlotCount(mainID)
        if mainSlots > 0 then
            local free = GetFreeAndType(mainID)
            Add({
                bagID = mainID,
                kind = "main",
                inBagBar = false,
                name = "Bank",
                icon = BANK_MAIN_ICON,
                slots = mainSlots,
                freeSlots = free,
                purchased = true,
            })
        end

        local bagIDs = {}
        if type(enum) == "table" then
            for i = 1, 8 do
                local id = Fn.Num(enum["BankBag_" .. i])
                if id then
                    bagIDs[#bagIDs + 1] = id
                end
            end
        end
        if #bagIDs == 0 then
            local base = Fn.Num(_G.NUM_TOTAL_EQUIPPED_BAG_SLOTS) or Fn.Num(_G.NUM_BAG_SLOTS) or 4
            local count = Fn.Num(_G.NUM_BANKBAGSLOTS) or 7
            for i = 1, count do
                bagIDs[#bagIDs + 1] = base + i
            end
        end

        for idx, bagID in ipairs(bagIDs) do
            if not seen[bagID] then
                local slots = GetSlotCount(bagID)
                local purchased = (idx <= numPurchased) or (slots > 0)
                local okInv, rawInv = C_Container and C_Container.ContainerIDToInventoryID and pcall(C_Container.ContainerIDToInventoryID, bagID)
                local invSlotID = okInv and Fn.Num(rawInv) or nil
                local bagIcon
                if invSlotID and GetInventoryItemTexture then
                    local okTex, texVal = pcall(GetInventoryItemTexture, "player", invSlotID)
                    if okTex then
                        bagIcon = CleanIcon(Fn.Num(texVal) or Fn.Str(texVal), nil)
                    end
                end
                local okLink, rawLink = invSlotID and GetInventoryItemLink and pcall(GetInventoryItemLink, "player", invSlotID)
                local bagLink = okLink and Fn.Str(rawLink) or nil
                local bagName = bagLink and (Data.GetItemMeta(bagLink) and Data.GetItemMeta(bagLink).name) or ("Bank Bag " .. idx)
                local famKey, famName, famColor, free = Data.GetBagFamilyInfo(bagID, "bag")
                Add({
                    bagID = bagID,
                    kind = "bag",
                    inBagBar = true,
                    bagIndex = idx,
                    invSlotID = invSlotID,
                    bagLink = bagLink,
                    name = bagName,
                    icon = CleanIcon(bagIcon, DEFAULT_BAG_ICON),
                    slots = slots,
                    freeSlots = free,
                    purchased = purchased,
                    family = famKey,
                    familyName = famName,
                    familyColor = famColor,
                })
            end
        end
    end

    -- 4. Reagent Bank (if unlocked)
    local reagentID = (type(enum) == "table" and Fn.Num(enum.Reagentbank)) or Fn.Num(_G.REAGENTBANK_CONTAINER)
    if reagentID and not seen[reagentID] then
        local unlocked = true
        if type(_G.IsReagentBankUnlocked) == "function" then
            local ok, res = pcall(_G.IsReagentBankUnlocked)
            unlocked = ok and Fn.Bool(res, false) == true
        end
        local rSlots = unlocked and GetSlotCount(reagentID) or 0
        if rSlots > 0 then
            local famKey, famName, famColor, free = Data.GetBagFamilyInfo(reagentID, "reagent")
            Add({
                bagID = reagentID,
                kind = "reagent",
                name = "Reagent Bank",
                icon = REAGENT_ICON,
                slots = rSlots,
                freeSlots = free,
                purchased = true,
                family = famKey,
                familyName = famName,
                familyColor = famColor,
            })
        end
    end

    return containers
end

local function ReadSlotItem(bagID, slotID)
    if not (C_Container and type(C_Container.GetContainerItemInfo) == "function") then
        return nil
    end
    local ok, raw = pcall(C_Container.GetContainerItemInfo, bagID, slotID)
    local info = ok and Fn.Table(raw) or nil
    if not info then
        return nil
    end
    local link = Fn.Str(info.hyperlink)
    local itemID = Fn.Num(info.itemID)
    if not link and not itemID then
        return nil
    end
    local icon = Fn.Num(info.iconFileID) or Fn.Str(info.iconFileID)
    local count = Fn.Num(info.stackCount, 1) or 1
    local quality = Fn.Num(info.quality)
    local locked = Fn.Bool(info.isLocked, false) == true

    local meta = Data.GetItemMeta(link, itemID)
    if meta then
        icon = icon or meta.icon
        quality = quality or meta.quality
    end

    local isQuest, questID, isActive = false, nil, false
    if C_Container and type(C_Container.GetContainerItemQuestInfo) == "function" then
        local okQ, qRaw = pcall(C_Container.GetContainerItemQuestInfo, bagID, slotID)
        local q = okQ and Fn.Table(qRaw) or nil
        if q then
            isQuest = Fn.Bool(q.isQuestItem, false) == true
            questID = Fn.Num(q.questID)
            isActive = Fn.Bool(q.isActive, false) == true
        end
    end

    return {
        bagID = bagID,
        slotID = slotID,
        link = link,
        itemID = itemID,
        icon = icon,
        count = count,
        quality = quality or 1,
        locked = locked,
        itemLevel = (meta and meta.isEquippable) and meta.itemLevel or nil,
        isQuest = isQuest or (questID ~= nil),
        isQuestStarter = (questID ~= nil and not isActive),
        isQuestActive = isActive,
        searchText = (meta and meta.searchText) or lower(Fn.Str(link, "") or ""),
    }
end

function Data.ReadSlotLocked(bagID, slotID)
    if not (C_Container and type(C_Container.GetContainerItemInfo) == "function") then
        return false
    end
    local ok, raw = pcall(C_Container.GetContainerItemInfo, bagID, slotID)
    local info = ok and Fn.Table(raw) or nil
    if not info then
        return false
    end
    return Fn.Bool(info.isLocked, false) == true
end

function Data.ReadLiveSnapshot(mode)
    mode = mode or "character"
    local containers = Data.CollectContainers(mode)
    local hidden = Fn.HiddenBags()
    local totalSlots = 0
    local freeSlots = 0

    for _, bag in ipairs(containers) do
        local n = bag.slots or 0
        local items = {}
        local actualFree = 0
        if bag.purchased and n > 0 then
            for slotID = 1, n do
                local item = ReadSlotItem(bag.bagID, slotID)
                if item then
                    items[slotID] = item
                else
                    actualFree = actualFree + 1
                end
            end
            bag.freeSlots = actualFree
            if not hidden[bag.bagID] then
                totalSlots = totalSlots + n
                freeSlots = freeSlots + actualFree
            end
        end
        bag.items = items
    end

    return {
        mode = mode,
        offline = false,
        updatedAt = time(),
        containers = containers,
        totalSlots = totalSlots,
        freeSlots = freeSlots,
    }
end

function Data.SaveOfflineCache(charKey, snap)
    if not snap or snap.offline or snap.mode ~= "character" then
        return
    end
    Fn.DB()
    local root = _G.XiusOneBankDB
    if type(root) ~= "table" or type(root.charCache) ~= "table" then
        return
    end
    local savedBags = {}
    for _, bag in ipairs(snap.containers or {}) do
        local compactItems = {}
        for slotID, item in pairs(bag.items or {}) do
            compactItems[slotID] = {
                link = item.link,
                itemID = item.itemID,
                icon = item.icon,
                count = item.count,
                quality = item.quality,
                itemLevel = item.itemLevel,
                isQuest = item.isQuest and true or nil,
                isQuestStarter = item.isQuestStarter and true or nil,
            }
        end
        savedBags[#savedBags + 1] = {
            bagID = bag.bagID,
            kind = bag.kind,
            inBagBar = bag.inBagBar,
            bagIndex = bag.bagIndex,
            name = bag.name,
            icon = bag.icon,
            bagLink = bag.bagLink,
            socketBagID = bag.socketBagID,
            socketSlotID = bag.socketSlotID,
            slots = bag.slots,
            freeSlots = bag.freeSlots,
            purchased = bag.purchased,
            family = bag.family,
            familyName = bag.familyName,
            familyColor = bag.familyColor,
            items = compactItems,
        }
    end
    root.charCache[charKey] = {
        updatedAt = snap.updatedAt or time(),
        totalSlots = snap.totalSlots or 0,
        freeSlots = snap.freeSlots or 0,
        containers = savedBags,
    }
end

function Data.LoadOfflineCache(charKey)
    Fn.DB()
    local root = _G.XiusOneBankDB
    local raw = root and root.charCache and root.charCache[charKey]
    if type(raw) ~= "table" or type(raw.containers) ~= "table" then
        return {
            mode = "character",
            offline = true,
            updatedAt = nil,
            containers = {},
            totalSlots = 0,
            freeSlots = 0,
        }
    end
    local hidden = Fn.HiddenBags()
    local containers = {}
    local totalSlots = 0
    local freeSlots = 0
    for _, bag in ipairs(raw.containers) do
        local items = {}
        for slotID, it in pairs(bag.items or {}) do
            local meta = Data.GetItemMeta(it.link, it.itemID)
            items[slotID] = {
                bagID = bag.bagID,
                slotID = slotID,
                link = it.link,
                itemID = it.itemID,
                icon = it.icon or (meta and meta.icon),
                count = it.count or 1,
                quality = it.quality or (meta and meta.quality) or 1,
                locked = false,
                itemLevel = it.itemLevel or ((meta and meta.isEquippable) and meta.itemLevel or nil),
                isQuest = it.isQuest and true or false,
                isQuestStarter = it.isQuestStarter and true or false,
                searchText = (meta and meta.searchText) or lower(Fn.Str(it.link, "") or ""),
            }
        end
        local copy = {
            bagID = bag.bagID,
            kind = bag.kind,
            inBagBar = bag.inBagBar,
            bagIndex = bag.bagIndex,
            name = bag.name,
            icon = bag.icon,
            bagLink = bag.bagLink,
            socketBagID = bag.socketBagID,
            socketSlotID = bag.socketSlotID,
            slots = bag.slots or 0,
            freeSlots = bag.freeSlots or 0,
            purchased = bag.purchased,
            family = bag.family,
            familyName = bag.familyName,
            familyColor = bag.familyColor,
            items = items,
        }
        containers[#containers + 1] = copy
        if copy.purchased and (copy.slots or 0) > 0 and not hidden[copy.bagID] then
            totalSlots = totalSlots + copy.slots
            freeSlots = freeSlots + copy.freeSlots
        end
    end
    return {
        mode = "character",
        offline = true,
        updatedAt = raw.updatedAt,
        containers = containers,
        totalSlots = totalSlots,
        freeSlots = freeSlots,
    }
end

function Data.GetPurchaseInfo(mode)
    if not ns.State.bankOpen then
        return nil
    end
    if C_Bank and Enum and Enum.BankType and (IsForeverClient() or UsesModernBankTabs()) then
        local bankType = (mode == "account") and Enum.BankType.Account or Enum.BankType.Character
        if type(C_Bank.CanPurchaseBankTab) == "function" then
            local okCan, canBuy = pcall(C_Bank.CanPurchaseBankTab, bankType)
            if okCan and Fn.Bool(canBuy, false) == true and type(C_Bank.FetchNextPurchasableBankTabData) == "function" then
                local okNext, tabData = pcall(C_Bank.FetchNextPurchasableBankTabData, bankType)
                local td = okNext and Fn.Table(tabData) or nil
                local cost = td and Fn.Num(td.tabCost)
                if cost and cost > 0 then
                    return {
                        kind = "bankTab",
                        label = "Buy Bank Slot",
                        cost = cost,
                        confirm = function()
                            if type(C_Bank.PurchaseBankTab) == "function" then
                                pcall(C_Bank.PurchaseBankTab, bankType)
                            end
                        end,
                    }
                end
            end
        end
    end

    if mode ~= "account" and type(_G.GetNumBankSlots) == "function" then
        local ok, numSlots, full = pcall(_G.GetNumBankSlots)
        local n = ok and Fn.Num(numSlots)
        local isFull = ok and Fn.Bool(full, false)
        if n and not isFull and type(_G.GetBankSlotCost) == "function" then
            local okCost, cost = pcall(_G.GetBankSlotCost, n)
            local c = okCost and Fn.Num(cost)
            if c and c > 0 then
                return {
                    kind = "bagSlot",
                    label = "Buy Bank Slot",
                    cost = c,
                    confirm = function()
                        if type(_G.PurchaseSlot) == "function" then
                            pcall(_G.PurchaseSlot)
                        end
                    end,
                }
            end
        end
    end
    return nil
end

function Data.CanDepositReagents()
    if not ns.State.bankOpen then
        return false
    end
    if type(_G.DepositReagentBank) == "function" and type(_G.IsReagentBankUnlocked) == "function" then
        local ok, unlocked = pcall(_G.IsReagentBankUnlocked)
        if ok and Fn.Bool(unlocked, false) then
            return true
        end
    end
    if not IsForeverClient() and UsesModernBankTabs() and C_Bank and type(C_Bank.AutoDepositItemsIntoBank) == "function" and Enum and Enum.BankType then
        return true
    end
    return false
end

function Data.DepositReagents(mode)
    if InCombatLockdown and InCombatLockdown() then
        Fn.Print("Leave combat before depositing items.")
        return
    end
    if not ns.State.bankOpen then
        return
    end
    if mode ~= "account" and type(_G.DepositReagentBank) == "function" and type(_G.IsReagentBankUnlocked) == "function" then
        local ok, unlocked = pcall(_G.IsReagentBankUnlocked)
        if ok and Fn.Bool(unlocked, false) then
            pcall(_G.DepositReagentBank)
            return
        end
    end
    if not IsForeverClient() and UsesModernBankTabs() and C_Bank and type(C_Bank.AutoDepositItemsIntoBank) == "function" and Enum and Enum.BankType then
        local bankType = (mode == "account") and Enum.BankType.Account or Enum.BankType.Character
        pcall(C_Bank.AutoDepositItemsIntoBank, bankType)
    end
end

function Data.SortBank(mode)
    if InCombatLockdown and InCombatLockdown() then
        Fn.Print("Leave combat before sorting your bank.")
        return
    end
    if not ns.State.bankOpen then
        return
    end
    if not IsForeverClient() and C_Container and type(C_Container.SortBank) == "function" and Enum and Enum.BankType then
        local bankType = (mode == "account") and Enum.BankType.Account or Enum.BankType.Character
        local ok = pcall(C_Container.SortBank, bankType)
        if ok then
            return
        end
    end
    if C_Container and type(C_Container.SortBankBags) == "function" then
        pcall(C_Container.SortBankBags)
        if not IsForeverClient() and mode ~= "account" and C_Container.SortReagentBankBags then
            pcall(C_Container.SortReagentBankBags)
        end
        return
    end
    if type(_G.SortBankBags) == "function" then
        pcall(_G.SortBankBags)
    end
end
