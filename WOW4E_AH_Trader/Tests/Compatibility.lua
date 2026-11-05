local AHT = WOW4E_AHT
local passed = 0
local function equal(actual, expected)
    assert(actual == expected, tostring(actual) .. " ~= " .. tostring(expected))
end
local function test(name, fn)
    fn(); passed = passed + 1; print("PASS " .. name)
end

local function searchScenario(fn, cached)
    TEST.Flush()
    local original, originalTime = C_AuctionHouse, TEST.now
    local s = { cached = cached ~= false, available = true, full = true, rows = {}, sent = 0, callbacks = 0, pages = 0 }
    C_AuctionHouse = {
        MakeItemKey = original.MakeItemKey,
        GetItemKeyInfo = function() if s.cached then return {} end end,
        HasSearchResults = function() return s.available end,
        HasFullItemSearchResults = function() return s.full end,
        HasFullCommoditySearchResults = function() return s.full end,
        GetNumItemSearchResults = function() return #s.rows end,
        GetNumCommoditySearchResults = function() return #s.rows end,
        GetItemSearchResultInfo = function(_, index) return s.rows[index] end,
        GetCommoditySearchResultInfo = function(_, index) return s.rows[index] end,
        SendSearchQuery = function() s.sent = s.sent + 1 end,
        RequestMoreItemSearchResults = function() s.pages = s.pages + 1 end,
        RequestMoreCommoditySearchResults = function() s.pages = s.pages + 1 end,
    }
    AHT.AHOpen = true; AHT.Buyer.pending = nil
    AHT.AH:Search({ itemID = 910 }, function(rows, meta)
        s.callbacks = s.callbacks + 1; s.results = rows; s.meta = meta
    end)
    TEST.Flush()
    function s:event(commodity)
        AHT.AH:OnEvent(commodity and "COMMODITY_SEARCH_RESULTS_UPDATED" or "ITEM_SEARCH_RESULTS_UPDATED",
            commodity and 910 or AHT:MakeItemKey(910))
    end
    function s:advance(seconds)
        TEST.now = TEST.now + seconds; AHT.AH:OnUpdate(); TEST.Flush()
    end
    fn(s)
    AHT.AH:Cancel("test_cleanup"); TEST.Flush()
    C_AuctionHouse, TEST.now = original, originalTime
end

test("uncached item waits before sending and ignores early events", function()
    searchScenario(function(s)
        equal(s.sent, 0)
        s:event(false); equal(s.callbacks, 0)
        s:advance(0.25); equal(s.sent, 0)
        s.cached = true; s:advance(0.25); equal(s.sent, 1)
        s:event(false); equal(s.callbacks, 1); equal(s.meta.error, nil)
    end, false)
end)

test("permanently missing item cache times out within retry limit", function()
    searchScenario(function(s)
        for _ = 1, AHT.AH.retryLimit + 1 do s:advance(AHT.AH.timeout) end
        equal(s.callbacks, 1); equal(s.meta.error, "item_key_timeout"); equal(AHT.AH.active, nil)
        equal(#AHT.AH.queue, 0); equal(s.sent, 0)
    end, false)
end)

test("unavailable results retry then accept delayed item listings", function()
    searchScenario(function(s)
        s.available = false; s:event(false); equal(s.callbacks, 0)
        s:advance(0.5); equal(s.sent, 1)
        s:advance(0.5); equal(s.sent, 2)
        s.available = true
        s.rows = { { quantity = 2, buyoutAmount = 84, auctionID = 123 } }
        s:event(false); equal(s.callbacks, 1); equal(s.meta.error, nil); equal(s.results[1].unitPrice, 42)
    end)
end)

test("unavailable commodity results fail without recording empty history", function()
    searchScenario(function(s)
        local history = AHT.DB.history[AHT:ItemKeyString(AHT:MakeItemKey(910))]
        s.available = false
        for _ = 1, AHT.AH.retryLimit + 1 do s:event(true); s:advance(1) end
        equal(s.callbacks, 1); equal(s.meta.error, "search_results_unavailable")
        equal(s.sent, AHT.AH.retryLimit + 1)
        equal(AHT.DB.history[AHT:ItemKeyString(AHT:MakeItemKey(910))], history)
    end)
end)

test("available empty item and commodity searches are valid", function()
    for _, commodity in ipairs({ false, true }) do
        searchScenario(function(s)
            s:event(commodity); equal(s.callbacks, 1); equal(#s.results, 0); equal(s.meta.error, nil)
        end)
    end
end)

test("zero incomplete results wait and matching later events can complete", function()
    for _, commodity in ipairs({ false, true }) do
        searchScenario(function(s)
            s.full = false; s:event(commodity); equal(s.callbacks, 0); equal(s.pages, 0)
            s:advance(0.5); s:event(commodity)
            s:advance(0.5); equal(s.sent, 2) -- repeated events do not postpone retry
            s.full = true; s:event(commodity); equal(s.callbacks, 1); equal(s.meta.error, nil)
        end)
    end
end)

test("pagination rejection and repeated partial pages remain bounded", function()
    searchScenario(function(s)
        s.full = false; s.rows = { { quantity = 1, unitPrice = 40 } }
        C_AuctionHouse.RequestMoreCommoditySearchResults = function() return false end
        s:event(true); equal(s.callbacks, 1); equal(s.meta.error, "commodity_pagination_failed")
    end)
    searchScenario(function(s)
        s.full = false; s.rows = { { quantity = 1, unitPrice = 40 } }
        for _ = 1, AHT.AH.retryLimit + 1 do
            s:event(true); s:advance(AHT.AH.timeout - 1); s:event(true); s:advance(1)
        end
        equal(s.callbacks, 1); equal(s.meta.error, "timeout"); equal(AHT.AH.active, nil)
    end)
end)

test("optional cache APIs and cache errors have controlled fallbacks", function()
    searchScenario(function(s)
        C_AuctionHouse.GetItemKeyInfo = nil; C_AuctionHouse.HasSearchResults = nil
        C_AuctionHouse.HasFullCommoditySearchResults = nil
        s:event(true); equal(s.callbacks, 1); equal(s.meta.error, nil)
    end)
    searchScenario(function(s)
        C_AuctionHouse.HasSearchResults = function() error("unavailable") end
        s:event(false); equal(s.callbacks, 0)
        AHT.AH:Cancel("auction_house_closed"); equal(s.callbacks, 1); equal(s.meta.error, "auction_house_closed")
        s:advance(100); equal(s.sent, 1); equal(s.callbacks, 1)
    end)
end)

local function purchaseScenario(kind, fn)
    local plan = { target = { itemID = 910 }, quantity = 2, total = 84, lines = {
        { offer = { kind = kind, itemID = 910, quantity = 2, auctionID = 123, buyoutAmount = 84 } },
    } }
    local s = { notifications = {} }
    AHT.Buyer.pending = { state = "ready_to_buy", plan = plan, callback = function(state, data)
        table.insert(s.notifications, state); s.data = data
    end }
    assert(AHT.Buyer:StartPendingPurchase()); equal(AHT.Buyer.pending.kind, kind)
    if kind == "commodity" then
        AHT.Buyer:OnEvent("COMMODITY_PRICE_UPDATED", 42, 84)
        assert(AHT.Buyer:ConfirmCommodity())
    end
    s.count = #s.notifications
    fn(s)
    AHT.Buyer.pending = nil
end

test("commodity success and failure cannot complete or cancel an item purchase", function()
    purchaseScenario("item", function(s)
        AHT.Buyer:OnEvent("COMMODITY_PURCHASE_SUCCEEDED")
        AHT.Buyer:OnEvent("COMMODITY_PURCHASE_FAILED")
        equal(#s.notifications, s.count); equal(AHT.Buyer.pending.state, "awaiting_completion")
        AHT.Buyer:OnEvent("AUCTION_HOUSE_PURCHASE_COMPLETED")
        equal(AHT.Buyer.pending, nil); equal(s.data.purchasedQuantity, 2); equal(s.data.actualTotal, 84)
    end)
end)

test("item success and failure cannot complete or cancel a commodity purchase", function()
    purchaseScenario("commodity", function(s)
        AHT.Buyer:OnEvent("AUCTION_HOUSE_PURCHASE_COMPLETED")
        AHT.Buyer:OnEvent("AUCTION_HOUSE_PURCHASE_FAILED")
        equal(#s.notifications, s.count); equal(AHT.Buyer.pending.state, "awaiting_completion")
        AHT.Buyer:OnEvent("COMMODITY_PURCHASE_SUCCEEDED")
        equal(AHT.Buyer.pending, nil); equal(s.data.purchasedQuantity, 2); equal(s.data.actualTotal, 84)
    end)
end)

test("purchase events cannot change a refreshing or ready purchase", function()
    for _, state in ipairs({ "refreshing", "ready_to_buy" }) do
        for _, kind in ipairs({ "item", "commodity" }) do
            local called = false
            AHT.Buyer.pending = { kind = kind, state = state, callback = function() called = true end }
            for _, event in ipairs({ "COMMODITY_PRICE_UPDATED", "COMMODITY_PRICE_UNAVAILABLE", "COMMODITY_PURCHASE_SUCCEEDED",
                    "COMMODITY_PURCHASE_FAILED", "AUCTION_HOUSE_PURCHASE_COMPLETED", "AUCTION_HOUSE_PURCHASE_FAILED" }) do
                AHT.Buyer:OnEvent(event, 42, 84)
            end
            equal(called, false); equal(AHT.Buyer.pending.state, state)
        end
    end
    AHT.Buyer.pending = nil
end)

test("matching purchase failures still report failure", function()
    for _, kind in ipairs({ "item", "commodity" }) do
        purchaseScenario(kind, function(s)
            AHT.Buyer:OnEvent(kind == "commodity" and "COMMODITY_PURCHASE_FAILED" or "AUCTION_HOUSE_PURCHASE_FAILED")
            equal(AHT.Buyer.pending, nil); equal(s.notifications[#s.notifications], "error"); equal(s.data, "purchase_failed")
        end)
    end
end)

print(string.format("Compatibility regression tests passed: %d (Lua 5.1, mocked WoW APIs)", passed))
