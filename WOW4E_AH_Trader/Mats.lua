local AHT = WOW4E_AHT

AHT.Mats = {}

function AHT.Mats:Add(value)
    local itemID = AHT:GetItemID(value)
    if not itemID then
        AHT:Print(AHT.L.noItemID)
        return false
    end
    local name = AHT:GetItemInfo(itemID)
    AHT.Store:AddMaterial(itemID, name or tostring(itemID))
    AHT:Print("Material überwacht: " .. (name or tostring(itemID)))
    if AHT.UI then AHT.UI:SetView(AHT.UI.viewMode == "watched" and "watched" or "materials") end
    return true
end

-- Ctrl+Left-click on an item link/AH row adds it to the watch list without switching views.
function AHT.Mats:HookModifiedClick()
    if self.hooked or type(hooksecurefunc) ~= "function" or type(HandleModifiedItemClick) ~= "function" then return end
    self.hooked = true
    hooksecurefunc("HandleModifiedItemClick", function(link)
        if not (AHT.AHOpen and AHT.Initialized and type(link) == "string" and IsControlKeyDown() and not IsShiftKeyDown()) then return end
        local itemID = AHT:GetItemID(link)
        if itemID then self:Watch(itemID, true) end
    end)
end

-- Adds an item to the watch list; quiet=false reports "already watched" too.
function AHT.Mats:Watch(itemID, verbose)
    local name = AHT:GetItemInfo(itemID) or tostring(itemID)
    if AHT.DB.materials and AHT.DB.materials[tostring(itemID)] then
        if verbose then AHT:Print("Bereits in Beobachten: " .. name) end
        return
    end
    AHT.Store:AddMaterial(itemID, name)
    AHT:Print("Zu Beobachten hinzugefügt: " .. name)
    if AHT.UI and AHT.UI.frame and AHT.UI.frame:IsShown() then AHT.UI:Refresh() end
end

function AHT.Mats:Remove(value)
    local itemID = AHT:GetItemID(value)
    if not itemID then
        AHT:Print(AHT.L.noItemID)
        return false
    end
    AHT.Store:RemoveMaterial(itemID)
    AHT:Print("Material entfernt: " .. tostring(itemID))
    if AHT.UI then AHT.UI:SetView(AHT.UI.viewMode == "watched" and "watched" or "materials") end
    return true
end

function AHT.Mats:Targets()
    local targets = {}
    for _, material in pairs(AHT.DB.materials or {}) do
        if material.enabled ~= false then table.insert(targets, material) end
    end
    return targets
end

function AHT.Mats:Print()
    if AHT.UI then
        AHT.UI:SetView(AHT.UI.viewMode == "watched" and "watched" or "materials")
        return
    end
    AHT:Print("Keine Materialien. /aht mats add <Item-Link oder Item-ID>")
end
