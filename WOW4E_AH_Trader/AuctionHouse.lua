local AHT = WOW4E_AHT

AHT.AH = {
    queue = {},
    active = nil,
    serial = 0,
    pumpScheduled = false,
    retryLimit = 2,
    timeout = 15,
}

local THROTTLE_EVENTS = {
    AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED = true,
    AUCTION_HOUSE_THROTTLED_MESSAGE_QUEUED = true,
    AUCTION_HOUSE_THROTTLED_MESSAGE_RESPONSE_RECEIVED = true,
    AUCTION_HOUSE_THROTTLED_MESSAGE_SENT = true,
    AUCTION_HOUSE_THROTTLED_SYSTEM_READY = true,
}

local function SafeCall(fn, ...)
    if type(fn) ~= "function" then return false end
    return pcall(fn, ...)
end

function AHT.AH:IsReady()
    if C_AuctionHouse and C_AuctionHouse.IsThrottledMessageSystemReady then
        local ok, ready = pcall(C_AuctionHouse.IsThrottledMessageSystemReady)
        return ok and ready == true
    end
    return true
end

function AHT.AH:SchedulePump(delay)
    if self.pumpScheduled then return end
    self.pumpScheduled = true
    if C_Timer and C_Timer.After then
        C_Timer.After(delay or 0, function()
            self.pumpScheduled = false
            self:Pump()
        end)
    else
        self.pumpScheduled = false
        self:Pump()
    end
end

function AHT.AH:Search(target, callback)
    if not target or not target.itemID then
        if callback then callback({}, { error = "item_id_missing" }) end
        return false
    end
    self.serial = self.serial + 1
    table.insert(self.queue, {
        id = self.serial,
        target = target,
        callback = callback,
        retries = 0,
    })
    self:SchedulePump()
    return true
end

local function FindChildObject(parent, objectType, depth, predicate)
    if not parent or depth > 4 or type(parent.GetChildren) ~= "function" then return nil end
    local children = { parent:GetChildren() }
    for _, child in ipairs(children) do
        if child and type(child.IsObjectType) == "function" then
            local ok, matches = pcall(child.IsObjectType, child, objectType)
            if ok and matches and (not predicate or predicate(child)) then return child end
        end
        local nested = FindChildObject(child, objectType, depth + 1, predicate)
        if nested then return nested end
    end
end

local function FindSearchControl(parent, names, objectType)
    for _, name in ipairs(names) do
        local control = parent and parent[name]
        if control then return control end
    end
    return FindChildObject(parent, objectType, 0)
end

local function FindSearchButton(parent)
    for _, name in ipairs({ "SearchButton", "searchButton", "Search", "searchButtonFrame" }) do
        local named = parent and parent[name]
        if named and type(named.Click) == "function" then return named end
    end
    local byText = FindChildObject(parent, "Button", 0, function(button)
        if type(button.GetText) ~= "function" then return false end
        local ok, text = pcall(button.GetText, button)
        text = string.lower(tostring(ok and text or ""))
        return text == "suchen" or text == "search"
    end)
    return byText
end

function AHT.AH:OpenItemInAuctionHouse(target)
    if not target or not target.itemID then return false, "item_id_missing" end
    if not AHT.AHOpen then return false, "auction_house_closed" end

    local frame = _G.AuctionHouseFrame
    if not frame then return false, "auction_house_frame_missing" end
    if frame.Show then frame:Show() end

    local searchBar = frame.SearchBar or frame.searchBar or frame.SearchPanel or frame.searchPanel or frame
    local searchBox = FindSearchControl(searchBar, {
        "SearchBox", "searchBox", "SearchTextBox", "searchTextBox", "EditBox", "editBox",
    }, "EditBox")
    local searchButton = FindSearchButton(searchBar)
    local itemName = AHT:GetItemInfo(target.itemID)
    -- The Blizzard AH browse search expects the resolved item name. Passing a
    -- raw item hyperlink falls back to an empty/broad browse query on Forever.
    local query = itemName or target.name or tostring(target.itemID)

    if type(frame.SetDisplayMode) == "function" and type(AuctionHouseFrameDisplayMode) == "table" and AuctionHouseFrameDisplayMode.Buy then
        pcall(frame.SetDisplayMode, frame, AuctionHouseFrameDisplayMode.Buy)
    end

    local searchTextSet = false
    if type(frame.SetSearchText) == "function" then
        local ok, accepted = pcall(frame.SetSearchText, frame, query)
        searchTextSet = ok and accepted ~= false
    elseif searchBar and type(searchBar.SetSearchText) == "function" then
        local ok = pcall(searchBar.SetSearchText, searchBar, query)
        searchTextSet = ok
    end

    if searchBox and searchBox.SetText then
        local ok = pcall(searchBox.SetText, searchBox, query)
        if ok then searchTextSet = true end
        if searchBox.ClearFocus then pcall(searchBox.ClearFocus, searchBox) end
    end

    -- Submit the visible query through the AH's own search bar. On the Forever
    -- client QueryItem may update the text without starting a results request.
    if searchBar and type(searchBar.StartSearch) == "function" and searchTextSet then
        local ok, result = pcall(searchBar.StartSearch, searchBar)
        if ok and result ~= false then return true end
    end

    local itemKey = target.itemKey or AHT:MakeItemKey(target.itemID)

    -- Prefer the client's own submit control so its result panel, filters and
    -- selected item state stay synchronized with the query field.
    if searchButton and searchButton.Click then
        local ok, result = pcall(searchButton.Click, searchButton)
        if ok and result ~= false then return true end
    end
    if searchBox and searchBox.GetScript then
        local handler = searchBox:GetScript("OnEnterPressed")
        if type(handler) == "function" then
            local ok = pcall(handler, searchBox)
            if ok then return true end
        end
    end

    local directSearch = searchBar.SearchForItem or searchBar.searchForItem or frame.SearchForItem or frame.searchForItem
    if type(directSearch) == "function" then
        local owner = frame
        if searchBar.SearchForItem == directSearch or searchBar.searchForItem == directSearch then
            owner = searchBar
        end
        local ok = pcall(directSearch, owner, query)
        if ok then return true end
    end

    -- Last-resort exact-item fallback for client builds without a usable
    -- search-bar submit control. The AH listens for this official result event.
    if C_AuctionHouse and C_AuctionHouse.SendSearchQuery then
        local ok = pcall(C_AuctionHouse.SendSearchQuery, itemKey, { { sortOrder = 0, reverseSort = false } }, false)
        if ok then return true end
    end
    return false, "auction_house_search_control_missing"
end

function AHT.AH:Pump()
    if self.active then return end
    if #self.queue == 0 then return end
    if AHT.Buyer and AHT.Buyer.pending and AHT.Buyer.pending.state ~= "refreshing" then self:SchedulePump(0.1) return end
    if not AHT.AHOpen then
        while #self.queue > 0 do
            local operation = table.remove(self.queue, 1)
            if operation.callback then operation.callback({}, { error = "auction_house_closed" }) end
        end
        return
    end
    if not self:IsReady() then
        self:SchedulePump(0.1)
        return
    end

    local operation = table.remove(self.queue, 1)
    if not operation then return end
    local target = operation.target
    operation.itemKey = target.itemKey or AHT:MakeItemKey(target.itemID)
    operation.startedAt = GetTime and GetTime() or 0
    operation.state = "waiting_cache"
    self.active = operation
    AHT.State.lastOperation = operation
    AHT.State.status = "ah_query"

    self:SendActiveSearch()
end

function AHT.AH:SendActiveSearch()
    local operation = self.active
    if not operation or not AHT.AHOpen or not self:IsReady() then return end
    local now = GetTime and GetTime() or 0
    operation.nextSendAt = now + 0.25

    -- GetItemKeyInfo requests missing cache data. Do not send a query that the
    -- client can silently ignore while that data is still loading.
    if C_AuctionHouse and C_AuctionHouse.GetItemKeyInfo then
        local ok, info = pcall(C_AuctionHouse.GetItemKeyInfo, operation.itemKey)
        if not ok or not info then
            operation.state = "waiting_cache"
            return
        end
    end

    if not C_AuctionHouse or not C_AuctionHouse.SendSearchQuery then
        self:Finish({}, { error = "send_search_query_missing" })
        return
    end

    -- A valid modern sort descriptor is required by the client. We sort the
    -- returned rows ourselves, so the commodity price order is sufficient for
    -- both commodity and item searches.
    local sorts = { { sortOrder = 0, reverseSort = false } }
    operation.state = "sent"
    local ok, err = SafeCall(C_AuctionHouse.SendSearchQuery, operation.itemKey, sorts, false)
    if not ok or err == false then
        self:Finish({}, { error = tostring(err or "send_search_query_failed") })
    end
end

function AHT.AH:Retry(reason)
    local operation = self.active
    if not operation then return end
    if operation.retries < self.retryLimit and AHT.AHOpen then
        self.active = nil
        operation.retries = operation.retries + 1
        table.insert(self.queue, 1, operation)
        AHT.State.status = "ah_retry"
        self:SchedulePump()
    else
        self:Finish({}, { error = reason, operationID = operation.id })
        AHT.State.status = "ah_error"
    end
end

function AHT.AH:OnUpdate()
    local operation = self.active
    if not operation or not operation.startedAt then return end
    local now = GetTime and GetTime() or 0
    if now - operation.startedAt >= self.timeout then
        self:Retry(operation.state == "waiting_cache" and "item_key_timeout" or "timeout")
    elseif operation.state == "waiting_cache" and now >= (operation.nextSendAt or 0) then
        self:SendActiveSearch()
    elseif operation.state == "waiting_results" and now >= operation.nextSendAt then
        self:Retry("search_results_unavailable")
    end
end

function AHT.AH:CheckSearchResults(operation, commodity)
    local ref = commodity and operation.target.itemID or operation.itemKey
    local kind = commodity and "Commodity" or "Item"
    local fullFunction = C_AuctionHouse["HasFull" .. kind .. "SearchResults"]
    local quantityFunction = C_AuctionHouse["Get" .. kind .. "SearchResultsQuantity"]
    if not quantityFunction then
        quantityFunction = C_AuctionHouse["GetNum" .. kind .. "SearchResults"]
    end
    local ready, full = true, true
    if C_AuctionHouse.HasSearchResults then
        local ok, has = pcall(C_AuctionHouse.HasSearchResults, operation.itemKey)
        ready = ok and has == true
    end
    if ready and fullFunction then
        local ok, value = pcall(fullFunction, ref)
        ready, full = ok, value == true
        if ready and not full and quantityFunction then
            local quantityOK, quantity = pcall(quantityFunction, ref)
            ready = quantityOK and (tonumber(quantity) or 0) > 0
        end
    end
    if not ready then
        -- A matching event can precede usable results. Leave the callback and
        -- market history untouched, then retry within the existing limit.
        if operation.state ~= "waiting_results" then
            operation.nextSendAt = (GetTime and GetTime() or 0) + 1
        end
        operation.state = "waiting_results"
    end
    return ready, full
end

local function IsOwned(info)
    return info and (info.containsOwnerItem or info.containsAccountItem) == true
end

function AHT.AH:CollectItemResults(operation)
    local results = {}
    local prices = {}
    local totalQuantity = 0
    local count = 0
    if not C_AuctionHouse.GetNumItemSearchResults or not C_AuctionHouse.GetItemSearchResultInfo then
        return results, { error = "item_result_api_missing" }
    end

    local total = C_AuctionHouse.GetNumItemSearchResults(operation.itemKey) or 0
    for index = 1, total do
        local info = C_AuctionHouse.GetItemSearchResultInfo(operation.itemKey, index)
        if info then
            local quantity = tonumber(info.quantity) or 0
            local buyout = tonumber(info.buyoutAmount) or 0
            if quantity > 0 and buyout > 0 and not IsOwned(info) then
                count = count + 1
                totalQuantity = totalQuantity + quantity
                -- Forever reports quantity > 1 for non-stackable items (saved data: recipe, quantity 5,
                -- buyout 199950 = per auction). Only a real stack's buyout is split per unit.
                local stackCount = tonumber((select(8, AHT:GetItemInfo(operation.target.itemID)))) or 1
                local unitPrice = math.floor(buyout / (stackCount > 1 and quantity or 1))
                for _ = 1, math.min(quantity, 50) do table.insert(prices, unitPrice) end
                table.insert(results, {
                    kind = "item",
                    itemID = operation.target.itemID,
                    itemKey = info.itemKey or operation.itemKey,
                    itemLink = info.itemLink,
                    auctionID = info.auctionID,
                    quantity = quantity,
                    buyoutAmount = buyout,
                    unitPrice = unitPrice,
                    owners = info.owners,
                    timeLeft = info.timeLeft,
                    containsOwnerItem = info.containsOwnerItem,
                })
            end
        end
    end
    table.sort(results, function(a, b) return a.unitPrice < b.unitPrice end)
    return results, { kind = "item", listingCount = count, totalQuantity = totalQuantity, prices = prices }
end

function AHT.AH:CollectCommodityResults(operation)
    local results = {}
    local prices = {}
    local totalQuantity = 0
    local count = 0
    if not C_AuctionHouse.GetNumCommoditySearchResults or not C_AuctionHouse.GetCommoditySearchResultInfo then
        return results, { error = "commodity_result_api_missing" }
    end

    local total = C_AuctionHouse.GetNumCommoditySearchResults(operation.target.itemID) or 0
    for index = 1, total do
        local info = C_AuctionHouse.GetCommoditySearchResultInfo(operation.target.itemID, index)
        if info and (tonumber(info.quantity) or 0) > 0 and (tonumber(info.unitPrice) or 0) > 0 and not IsOwned(info) then
            count = count + 1
            totalQuantity = totalQuantity + info.quantity
            table.insert(prices, info.unitPrice)
            table.insert(results, {
                kind = "commodity",
                itemID = operation.target.itemID,
                auctionID = info.auctionID,
                quantity = info.quantity,
                unitPrice = info.unitPrice,
                owners = info.owners,
                timeLeftSeconds = info.timeLeftSeconds,
                containsOwnerItem = info.containsOwnerItem,
            })
        end
    end
    table.sort(results, function(a, b) return a.unitPrice < b.unitPrice end)
    return results, { kind = "commodity", listingCount = count, totalQuantity = totalQuantity, prices = prices }
end

function AHT.AH:CallCallback(operation, results, meta)
    if operation and operation.callback then
        local ok, err = pcall(operation.callback, results, meta or {})
        if not ok then AHT:Print("Callback-Fehler: " .. tostring(err)) end
    end
end

function AHT.AH:Finish(results, meta)
    local operation = self.active
    self.active = nil
    if operation then
        meta = meta or {}
        self.sessionToken = self.sessionToken or (tostring(AHT:Now()) .. ":" .. tostring(GetTime and GetTime() or 0))
        meta.operationID = self.sessionToken .. ":" .. tostring(operation.id)
        self.lastResults = { [tostring(operation.target.itemID)] = results }
        if not meta.error and AHT.Store then
            meta.minPrice = results[1] and results[1].unitPrice or nil
            meta.source = "detailed"
            meta.depth = {}
            for _, offer in ipairs(results or {}) do
                table.insert(meta.depth, { unitPrice = offer.unitPrice, quantity = offer.quantity,
                    kind = offer.kind, buyoutAmount = offer.buyoutAmount })
            end
            AHT.Store:RecordMarket(operation.target, meta)
        end
        self:CallCallback(operation, results, meta)
    end
    AHT.State.status = AHT.AHOpen and "ah_open" or "ready"
    self:SchedulePump()
end

function AHT.AH:OnEvent(eventName, itemRef)
    if THROTTLE_EVENTS[eventName] then
        if eventName == "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED" and self.active then
            self:Retry("throttled")
        elseif eventName == "AUCTION_HOUSE_THROTTLED_SYSTEM_READY" then
            self:SchedulePump()
        end
        return
    end

    if not self.active or self.active.state == "waiting_cache" then return end
    if eventName == "ITEM_SEARCH_RESULTS_UPDATED" then
        local operation = self.active
        -- Other AH addons can receive the same global event. Only consume the
        -- event when Blizzard supplied a matching item key; older clients may
        -- omit the argument, in which case the timeout remains the fallback.
        if itemRef and type(itemRef) == "table" and operation.itemKey and
                AHT:ItemKeyString(itemRef) ~= AHT:ItemKeyString(operation.itemKey) then
            return
        end
        local ready, full = self:CheckSearchResults(operation, false)
        if not ready then return end
        local results, meta = self:CollectItemResults(operation)
        if not full then
            local ok, accepted = SafeCall(C_AuctionHouse.RequestMoreItemSearchResults, operation.itemKey)
            if ok and accepted ~= false then operation.state = "sent"; return end
            meta.error = "item_pagination_failed"
        end
        self:Finish(results, meta)
    elseif eventName == "COMMODITY_SEARCH_RESULTS_UPDATED" then
        local operation = self.active
        if itemRef and tonumber(itemRef) and tonumber(itemRef) ~= tonumber(operation.target.itemID) then
            return
        end
        local ready, full = self:CheckSearchResults(operation, true)
        if not ready then return end
        local results, meta = self:CollectCommodityResults(operation)
        if not full then
            local ok, accepted = SafeCall(C_AuctionHouse.RequestMoreCommoditySearchResults, operation.target.itemID)
            if ok and accepted ~= false then operation.state = "sent"; return end
            meta.error = "commodity_pagination_failed"
        end
        self:Finish(results, meta)
    end
end

function AHT.AH:Cancel(reason)
    self.queue = {}
    local operation = self.active
    self.active = nil
    if operation then self:CallCallback(operation, {}, { error = reason or "cancelled" }) end
    AHT.State.status = AHT.AHOpen and "ah_open" or "ready"
end
