local AHT = WOW4E_AHT
local passed = 0
local function equal(actual, expected)
    assert(actual == expected, tostring(actual) .. " ~= " .. tostring(expected))
end
local function test(name, fn) fn(); passed = passed + 1; print("PASS " .. name) end
local function row(id)
    return { itemKey = AHT:MakeItemKey(id), minPrice = 42, totalQuantity = 20 }
end

local function scenario(fn)
    TEST.Flush()
    local originalAPI, originalUI, originalDetails = C_AuctionHouse, AHT.UI, AHT.Scanner.StartCandidateDetails
    local originalAfter, originalTime = C_Timer.After, TEST.now
    local s = { ready = true, full = false, sent = 0, pages = 0, details = 0, delays = {}, rows = {} }
    AHT.UI = { AddMessage = function() end, RefreshStatus = function() end, Refresh = function() end }
    AHT.Scanner.StartCandidateDetails = function() s.details = s.details + 1 end
    AHT.AHOpen = true
    AHT.DB.market, AHT.DB.history, AHT.DB.dailyHistory, AHT.DB.byItemID = {}, {}, {}, {}
    AHT.DB.lastCompletedMarketScanAt = 12345
    AHT.Store:Save()
    C_Timer.After = function(delay, callback)
        table.insert(s.delays, delay)
        originalAfter(delay, callback)
    end
    C_AuctionHouse = {
        MakeItemKey = originalAPI.MakeItemKey,
        IsThrottledMessageSystemReady = function() return s.ready end,
        SendBrowseQuery = function() s.sent = s.sent + 1 end,
        GetBrowseResults = function() return s.rows end,
        HasFullBrowseResults = function() return s.full end,
        RequestMoreBrowseResults = function() s.pages = s.pages + 1 end,
    }
    function s:event(rows, full, updated)
        self.rows, self.full = rows, full == true
        AHT.Scanner:OnEvent(updated and "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED" or "AUCTION_HOUSE_BROWSE_RESULTS_ADDED", rows)
    end
    function s:advance(seconds)
        TEST.now = TEST.now + seconds
        AHT.Scanner:OnUpdate()
    end
    fn(s)
    AHT.Scanner:Stop("user")
    AHT.AH:Cancel("test_cleanup")
    TEST.Flush()
    C_AuctionHouse, AHT.UI, AHT.Scanner.StartCandidateDetails = originalAPI, originalUI, originalDetails
    C_Timer.After, TEST.now = originalAfter, originalTime
end

test("browse streams 1000 prices with no page timers or automatic detail searches", function()
    scenario(function(s)
        assert(AHT.Scanner:StartMarketDiscovery()); equal(s.sent, 1)
        for page = 1, 10 do
            local rows = {}
            for i = 1, 100 do rows[i] = row(10000 + (page - 1) * 100 + i) end
            s:event(rows, page == 10, page == 1)
            equal(s.pages, math.min(page, 9))
        end
        equal(AHT.Scanner.marketDiscovery, nil); equal(AHT.Scanner.running, false)
        equal(AHT.DB.scan.mode, "market"); equal(AHT.DB.scan.status, "completed")
        equal(AHT.DB.scan.itemCount, 1000); equal(AHT.DB.scan.pageCount, 10)
        equal(s.details, 0); equal(#s.delays, 0); equal(#AHT.AH.queue, 0)
        equal(AHT.DB.lastCompletedMarketScanAt, TEST.now)
        local snapshot = assert(AHT.Store:GetMarketSnapshot(10001))
        equal(snapshot.source, "browse"); equal(snapshot.currentPrice, 42)
        equal(snapshot.listingCount, nil)
    end)
end)

test("cumulative browse updates do not duplicate price history", function()
    scenario(function(s)
        assert(AHT.Scanner:StartMarketDiscovery())
        local first, second = row(12001), row(12002)
        s:event({ first }, false, true)
        s:event({ first, second }, true, true)
        equal(AHT.DB.scan.itemCount, 2); equal(AHT.DB.scan.pageCount, 2)
        equal(#AHT.DB.history[AHT:ItemKeyString(first.itemKey)], 1)
        equal(#AHT.DB.history[AHT:ItemKeyString(second.itemKey)], 1)
    end)
end)

test("browse obeys the shared throttle for initial and subsequent requests", function()
    scenario(function(s)
        s.ready = false
        assert(AHT.Scanner:StartMarketDiscovery()); equal(s.sent, 0)
        s:event({ row(12003) }, true, true); equal(AHT.DB.scan.itemCount, 0)
        s.ready = true
        AHT.Scanner:OnEvent("AUCTION_HOUSE_THROTTLED_SYSTEM_READY"); equal(s.sent, 1)
        AHT.Scanner:OnEvent("AUCTION_HOUSE_THROTTLED_SYSTEM_READY"); equal(s.sent, 1)
        s.ready = false; s:event({ row(12003) }, false, true); equal(s.pages, 0)
        s:advance(1); equal(s.pages, 0)
        s.ready = true; s:advance(0); equal(s.pages, 1)
        AHT.Scanner:OnEvent("AUCTION_HOUSE_THROTTLED_SYSTEM_READY"); equal(s.pages, 1)
        s:event({ row(12004) }, true); equal(AHT.DB.scan.status, "completed")
    end)
end)

test("ADDED pages respect the cap and a full final capped page completes", function()
    for _, full in ipairs({ false, true }) do
        scenario(function(s)
            assert(AHT.Scanner:StartMarketDiscovery())
            for page = 1, 100 do s:event({ row(13000 + page) }, page == 100 and full, page == 1) end
            equal(AHT.Scanner.marketDiscovery, nil); equal(s.pages, 99)
            equal(AHT.DB.scan.pageCount, 100)
            equal(AHT.DB.scan.status, full and "completed" or "partial")
            equal(AHT.DB.lastCompletedMarketScanAt, full and TEST.now or 12345)
        end)
    end
end)

test("initial rejection and API errors fail immediately", function()
    for _, throws in ipairs({ false, true }) do
        scenario(function(s)
            C_AuctionHouse.SendBrowseQuery = function() if throws then error("rejected") end; return false end
            equal(AHT.Scanner:StartMarketDiscovery(), false)
            equal(AHT.DB.scan.status, "failed"); equal(AHT.DB.scan.reason, "browse_query_failed")
            equal(AHT.DB.lastCompletedMarketScanAt, 12345)
        end)
    end
end)

test("rejected pagination preserves partial prices without claiming completeness", function()
    for _, throws in ipairs({ false, true }) do
        scenario(function(s)
            C_AuctionHouse.RequestMoreBrowseResults = function() if throws then error("rejected") end; return false end
            assert(AHT.Scanner:StartMarketDiscovery()); s:event({ row(14001) }, false, true)
            equal(AHT.DB.scan.status, "partial"); equal(AHT.DB.scan.reason, "browse_pagination_failed")
            equal(AHT.Store:GetPrice(14001), 42); equal(AHT.DB.lastCompletedMarketScanAt, 12345)
        end)
    end
end)

test("missing or failing completeness API cannot confirm a full scan", function()
    for _, throws in ipairs({ false, true }) do
        scenario(function(s)
            C_AuctionHouse.HasFullBrowseResults = throws and function() error("unavailable") end or nil
            assert(AHT.Scanner:StartMarketDiscovery()); s:event({ row(14002) }, false, true)
            equal(AHT.DB.scan.status, "partial"); equal(AHT.DB.scan.reason, "browse_completeness_unavailable")
            equal(AHT.DB.lastCompletedMarketScanAt, 12345)
        end)
    end
end)

test("missing pagination and unavailable result data finish safely", function()
    scenario(function(s)
        C_AuctionHouse.RequestMoreBrowseResults = nil
        assert(AHT.Scanner:StartMarketDiscovery()); s:event({ row(14003) }, false, true)
        equal(AHT.DB.scan.status, "partial"); equal(AHT.DB.scan.reason, "browse_pagination_unavailable")
    end)
    scenario(function(s)
        C_AuctionHouse.GetBrowseResults = function() error("unavailable") end
        assert(AHT.Scanner:StartMarketDiscovery()); s:event({}, false, true)
        equal(AHT.DB.scan.status, "failed"); equal(AHT.DB.scan.reason, "browse_results_unavailable")
    end)
end)

test("stalled initial query throttle and pagination time out with accurate status", function()
    for _, phase in ipairs({ "query", "throttle", "page" }) do
        scenario(function(s)
            s.ready = phase ~= "throttle"
            assert(AHT.Scanner:StartMarketDiscovery())
            if phase == "page" then s:event({ row(14004) }, false, true) end
            s:advance(29); assert(AHT.Scanner.marketDiscovery)
            s:advance(1); equal(AHT.Scanner.marketDiscovery, nil)
            equal(AHT.DB.scan.status, phase == "page" and "partial" or "failed")
            equal(AHT.DB.scan.reason, "browse_timeout"); equal(AHT.DB.lastCompletedMarketScanAt, 12345)
        end)
    end
end)

test("browse failures and dropped requests preserve already received prices", function()
    for _, event in ipairs({ "AUCTION_HOUSE_BROWSE_FAILURE", "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED" }) do
        scenario(function(s)
            assert(AHT.Scanner:StartMarketDiscovery()); s:event({ row(14005) }, false, true)
            AHT.Scanner:OnEvent(event)
            equal(AHT.DB.scan.status, "partial"); equal(AHT.DB.scan.reason, "browse_request_failed")
            equal(AHT.Store:GetPrice(14005), 42)
        end)
    end
end)

test("stopped scans ignore late pages and throttle events", function()
    for _, reason in ipairs({ "user", "auction_house_closed" }) do
        scenario(function(s)
            assert(AHT.Scanner:StartMarketDiscovery()); s:event({ row(14006) }, false, true)
            AHT.Scanner:Stop(reason)
            local pages = s.pages
            s:event({ row(14007) }, true)
            AHT.Scanner:OnEvent("AUCTION_HOUSE_THROTTLED_SYSTEM_READY"); s:advance(40)
            equal(s.pages, pages); equal(AHT.Store:GetPrice(14007), nil)
            equal(AHT.DB.scan.status, reason == "user" and "aborted" or "partial")
            equal(AHT.DB.lastCompletedMarketScanAt, 12345)
        end)
    end
end)

test("browse cannot overlap an experimental replication", function()
    scenario(function(s)
        AHT.Scanner.replication = {}
        equal(AHT.Scanner:StartMarketDiscovery(), false); equal(s.sent, 0)
        AHT.Scanner.replication = nil
    end)
end)

test("detail queue removes fixed per-item delay while keeping throttle backoff", function()
    scenario(function(s)
        C_AuctionHouse.SendSearchQuery = function() s.sent = s.sent + 1 end
        C_AuctionHouse.GetNumItemSearchResults = function() return 0 end
        C_AuctionHouse.GetItemSearchResultInfo = function() end
        local callbacks = 0
        AHT.AH:Search({ itemID = 15001 }, function() callbacks = callbacks + 1 end)
        equal(s.delays[1], 0); TEST.Flush(); equal(s.sent, 1)
        AHT.AH:OnEvent("ITEM_SEARCH_RESULTS_UPDATED", AHT:MakeItemKey(15001)); TEST.Flush()
        equal(callbacks, 1)
        s.ready = false
        AHT.AH:Search({ itemID = 15002 }, function() end)
        local pending = table.remove(TEST.timers, 1); pending()
        equal(s.delays[#s.delays], 0.1); equal(s.sent, 1)
        s.ready = true; TEST.Flush(); equal(s.sent, 2)
    end)
end)

test("manual candidate details remain reachable through slash and the menu", function()
    local originalDetails, originalDropdown = AHT.Scanner.StartCandidateDetails, AHT.UI.Dropdown
    local calls, options = 0
    AHT.Scanner.StartCandidateDetails = function() calls = calls + 1 end
    SlashCmdList.WOW4E_AHT("scan details"); equal(calls, 1)
    AHT.UI.Dropdown = function(_, _, items) options = items end
    TEST.Click(AHT.UI.moreButton)
    local found = false
    for _, item in ipairs(options) do
        if item.label == "Kandidaten detailliert prüfen" then item.action(); found = true end
    end
    assert(found); equal(calls, 2)
    AHT.Scanner.StartCandidateDetails, AHT.UI.Dropdown = originalDetails, originalDropdown
end)

test("replication also ends without an automatic detail phase", function()
    scenario(function(s)
        C_AuctionHouse.GetNumReplicateItems = function() return 1 end
        C_AuctionHouse.GetReplicateItemInfo = function()
            return "Replica item", nil, 2, nil, nil, nil, nil, nil, nil, 84,
                nil, nil, nil, nil, nil, nil, 15003
        end
        assert(AHT.Scanner:BeginScanRun("replicate"))
        AHT.Scanner.replication = { groups = {}, index = 0 }
        AHT.Scanner:ProcessReplication()
        equal(AHT.Scanner.replication, nil); equal(AHT.DB.scan.status, "completed")
        equal(AHT.Store:GetPrice(15003), 42); equal(s.details, 0)
    end)
end)

print(string.format("Scanning regression tests passed: %d (Lua 5.1, mocked WoW APIs)", passed))
