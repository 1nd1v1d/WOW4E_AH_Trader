local AHT = WOW4E_AHT
local passed = 0
local function equal(actual, expected)
    assert(actual == expected, tostring(actual) .. " ~= " .. tostring(expected))
end
local function test(name, fn)
    fn(); passed = passed + 1; print("PASS " .. name)
end
local db = AHT.DB
local recipes, inventory, lists, materials = db.recipes, db.inventory, db.shoppingLists, db.materials
local settings, production, posting = db.settings, db.production, db.postingHistory
local margin = settings.minMarginPercent
db.settings.useAuctionator = true
db.lastCompletedMarketScanAt = TEST.now - 1
db.marketPools["forever:90:Forever"] = {
    market = { beta = { minPrice = 999 } }, byItemID = { ["800"] = "beta" },
    history = { beta = { { p = 999 } } }, dailyHistory = { beta = { { p = 999 } } },
}
db.marketPools["forever:ClassicBetaPvE"] = {
    market = { beta = { minPrice = 999 } }, history = { beta = { { p = 999 } } },
}
local order = {
    id = "reset-test", status = "ready", preview = { salePrice = 999, complete = true },
    requirements = { { itemID = 200, bought = 2, spent = 84, unitPrice = 999, previewCost = 999, maxUnitPrice = 999 } },
}
db.production.orders[order.id] = order
db.production.purchases.resetTest = { quantity = 2, total = 84 }

test("slash reset only opens confirmation and cancel preserves prices", function()
    local market, pools = db.market, db.marketPools
    SlashCmdList.WOW4E_AHT("reset")
    local frame = AHT.UI.dialogs.resetMarket
    assert(frame:IsShown()); equal(db.market, market); equal(db.marketPools, pools)
    TEST.Click(frame.cancel); assert(not frame:IsShown()); equal(db.market, market)
    TEST.Click(frame.confirm); equal(db.market, market) -- hidden dialog cannot confirm
end)

test("settings provide the same explicit reset confirmation", function()
    AHT.UI:ShowSettings()
    TEST.Click(AHT.UI.dialogs.settings.resetMarket)
    assert(AHT.UI.dialogs.resetMarket:IsShown())
    equal(db.settings.useAuctionator, true)
    TEST.Click(AHT.UI.dialogs.resetMarket.cancel)
end)

test("reset is blocked during purchases and posts without changing data", function()
    local market = db.market
    AHT.Buyer.pending = { state = "awaiting_completion" }
    AHT.UI:ShowResetMarket(); TEST.Click(AHT.UI.dialogs.resetMarket.confirm)
    equal(db.market, market); assert(AHT.UI.dialogs.resetMarket:IsShown())
    assert(AHT.UI.dialogs.resetMarket.status:GetText():find("Kauf"))
    AHT.Buyer.pending = nil; AHT.Poster.pending = {}
    local ok, reason = AHT:ResetMarket()
    equal(ok, false); equal(reason, "market_reset_busy"); equal(db.market, market)
    AHT.Poster.pending = nil
end)

test("confirmed reset stops scans and removes every Beta pool", function()
    AHT.AHOpen = true
    C_AuctionHouse.SendSearchQuery = function() end
    AHT.Scanner:BeginScanRun("known", 1); AHT.Scanner.running = true
    AHT.Production.previewTokens = { [order.id] = 5 }
    AHT.Production.runtimePlans = { [order.id] = { ["200"] = { total = 999 } } }
    AHT.Production.active = { orderID = order.id }
    AHT.Poster.priceChecked = { ["800"] = TEST.now }
    AHT.AH.lastResults = { ["800"] = { { unitPrice = 999 } } }
    local cancelled = false
    AHT.AH:Search({ itemID = 800 }, function(_, meta) cancelled = meta.error == "market_reset" end)
    TEST.Flush(); assert(AHT.AH.active)
    AHT.UI:ShowResetMarket(); TEST.Click(AHT.UI.dialogs.resetMarket.confirm)
    TEST.Flush()
    assert(cancelled); equal(AHT.Scanner.running, false); equal(AHT.AH.active, nil); equal(#AHT.AH.queue, 0)
    equal(AHT.Production.previewTokens[order.id], 6); equal(next(AHT.Production.runtimePlans), nil)
    equal(AHT.Production.active, nil); equal(AHT.AH.lastResults, nil); equal(next(AHT.Poster.priceChecked), nil)
    equal(next(db.market), nil); equal(next(db.byItemID), nil)
    equal(next(db.history), nil); equal(next(db.dailyHistory), nil)
    equal(db.marketPools["forever:90:Forever"], nil); equal(db.marketPools["forever:ClassicBetaPvE"], nil)
    equal(db.scan.status, "never"); equal(db.lastCompletedMarketScanAt, nil)
    equal(db.marketResetAt, TEST.now); equal(db.settings.useAuctionator, false)
    assert(not AHT.UI.dialogs.resetMarket:IsShown())
    AHT.AH:OnEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 800)
    equal(next(db.market), nil)
end)

test("reset preserves canonical identity recipes inventory lists and paid purchases", function()
    equal(AHT.DB, db); equal(WOW4E_AHT_DB, db); equal(AHT.Store.canonicalDB, db)
    equal(db.recipes, recipes); equal(db.inventory, inventory); equal(db.shoppingLists, lists)
    equal(db.materials, materials); equal(db.settings, settings); equal(db.settings.minMarginPercent, margin)
    equal(db.production, production); equal(db.postingHistory, posting)
    equal(db.production.orders[order.id], order); equal(order.status, "paused")
    equal(order.preview, nil); equal(order.lastError, "market_reset")
    equal(order.requirements[1].unitPrice, nil); equal(order.requirements[1].previewCost, nil)
    equal(order.requirements[1].bought, 2); equal(order.requirements[1].spent, 84)
    equal(db.production.purchases.resetTest.total, 84)
end)

test("realm reselection cannot resurrect reset Beta values", function()
    AHT.Store:SelectMarketPool(); equal(AHT.Store:GetPrice(800), nil)
    TEST.realm = "ClassicBetaPvE"; AHT.Store:SelectMarketPool()
    equal(next(db.market), nil); equal(next(db.history), nil)
    TEST.realm = "Forever"; AHT.Store:SelectMarketPool()
    equal(AHT.Store:GetPrice(800), nil)
end)

test("new prices can be scanned after reset and a second reset remains safe", function()
    AHT.Store:RecordMarket({ itemID = 800 }, { minPrice = 55, prices = { 55 }, totalQuantity = 1, listingCount = 1, source = "detailed" })
    equal(AHT.Store:GetPrice(800), 55)
    assert(AHT:ResetMarket()); equal(AHT.Store:GetPrice(800), nil)
    equal(db.production.purchases.resetTest.total, 84); equal(order.requirements[1].spent, 84)
end)

print(string.format("Market reset tests passed: %d (Lua 5.1, mocked WoW APIs)", passed))
