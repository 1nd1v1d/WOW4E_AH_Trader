local AHT = WOW4E_AHT
local passed = 0
local function equal(actual, expected)
    assert(actual == expected, tostring(actual) .. " ~= " .. tostring(expected))
end
local function test(name, fn)
    fn(); passed = passed + 1; print("PASS " .. name)
end
local database = AHT.DB
local recipes = database.recipes

test("slash and settings now default to complete addon reset", function()
    SlashCmdList.WOW4E_AHT("reset")
    local frame = AHT.UI.dialogs.resetMarket
    assert(frame:IsShown()); equal(frame.fullReset, true)
    assert(frame.message:GetText():find("Berufs")); assert(frame.confirm:GetText():find("Alles"))
    equal(AHT.DB.recipes, recipes); equal(#AHT.DB.recipes, 1)
    TEST.Click(frame.cancel); equal(#AHT.DB.recipes, 1)
    AHT.UI:ShowSettings(); TEST.Click(AHT.UI.dialogs.settings.resetMarket)
    equal(frame.fullReset, true); TEST.Click(frame.cancel)
end)

test("complete reset requires reload capability before changing data", function()
    ReloadUI = nil
    local ok, reason = AHT:ResetAll()
    equal(ok, false); equal(reason, "reload_unavailable"); equal(#database.recipes, 1)
    ReloadUI = function() TEST.calls.reload = (TEST.calls.reload or 0) + 1 end
end)

test("complete reset is blocked by an unfinished purchase or post", function()
    AHT.Buyer.pending = { state = "awaiting_completion" }
    local ok, reason = AHT:ResetAll()
    equal(ok, false); equal(reason, "market_reset_busy"); equal(#database.recipes, 1)
    AHT.Buyer.pending = nil; AHT.Poster.pending = {}
    ok, reason = AHT:ResetAll()
    equal(ok, false); equal(reason, "market_reset_busy"); equal(TEST.calls.reload, nil)
    AHT.Poster.pending = nil
end)

test("complete reset removes professions recipes purchases settings and unknown Beta fields", function()
    database.professions.beta = { recipeIDs = { 999 } }
    database.materials.beta = { itemID = 999 }
    database.shoppingLists.beta = { { itemID = 999 } }
    database.recentSearches = { "beta" }; database.postingHistory = { { price = 999 } }
    database.inventory.characters.beta = { bags = { ["999"] = 99 }, bank = { ["999"] = 99 } }
    database.settings.budgetCopper = 999; database.settings.minMarginPercent = 99
    database.settings.useAuctionator = true; database.ui.views.beta = { query = "beta" }
    database.unknownBetaData = { price = 999 }; database.recoveryValues = { professions = { beta = 999 } }
    AHT.UI:ShowResetAddon(); TEST.Click(AHT.UI.dialogs.resetMarket.confirm)
    equal(TEST.calls.reload, 1); equal(AHT.State.resetPending, true)
    equal(AHT.DB, database); equal(WOW4E_AHT_DB, database); equal(AHT.Store.canonicalDB, database)
    for _, key in ipairs({ "market", "byItemID", "history", "dailyHistory", "recipes", "recipeIndex", "professions",
            "materials", "shoppingLists", "recentSearches", "postingHistory" }) do
        equal(next(database[key]), nil)
    end
    equal(next(database.inventory.characters), nil)
    equal(next(database.production.orders), nil); equal(next(database.production.purchases), nil)
    equal(database.production.serial, 0); equal(database.unknownBetaData, nil); equal(database.recoveryValues, nil)
    equal(database.settings.budgetCopper, 0); equal(database.settings.minMarginPercent, 10)
    equal(database.settings.useAuctionator, false); equal(next(database.ui.views), nil)
    equal(next(AHT.Recipes.list), nil); equal(next(AHT.Calculator.results), nil)
end)

test("logout and late profession events cannot repopulate the empty database", function()
    local refresh, inventoryEvents = AHT.Recipes.Refresh, AHT.Inventory.OnEvent
    AHT.Recipes.Refresh = function() error("old profession callback must be blocked") end
    AHT.Inventory.OnEvent = function() error("old inventory callback must be blocked") end
    AHT:OnEvent("TRADE_SKILL_LIST_UPDATE"); AHT:OnEvent("BAG_UPDATE_DELAYED"); AHT:OnEvent("PLAYER_LOGOUT")
    AHT.EventFrame:GetScript("OnUpdate")(AHT.EventFrame, 1)
    equal(next(database.recipes), nil); equal(next(database.inventory.characters), nil)
    assert(AHT.Store:Save())
    AHT.Recipes.Refresh, AHT.Inventory.OnEvent = refresh, inventoryEvents
end)

print(string.format("Complete reset tests passed: %d (Lua 5.1, mocked WoW APIs)", passed))
