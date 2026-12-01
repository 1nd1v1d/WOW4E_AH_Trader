local AHT = WOW4E_AHT
local passed = 0
local function equal(a, b) assert(a == b, tostring(a) .. " ~= " .. tostring(b)) end
local originalAPI = {}
for k, v in pairs(C_AuctionHouse) do originalAPI[k] = v end
local function test(name, fn)
    C_AuctionHouse = {}
    for k, v in pairs(originalAPI) do C_AuctionHouse[k] = v end
    TEST.containers = { [0] = { { itemID = 100, stackCount = 1 } } }
    TEST.money = 1000000; TEST.calls.post = nil
    AHT.AHOpen = true; AHT.Poster.pending = nil
    AHT.Poster.priceChecked = { ["100"] = TEST.now }
    AHT.DB.settings.auctionCutPercent = 5
    AHT.DB.settings.sellFloorCopper = 0
    AHT.DB.settings.protectOneFailedAuction = false
    AHT.AH.lastResults = {}
    fn(); passed = passed + 1; print("PASS " .. name)
end
local result = { name = "Fee example", output = { itemID = 100 }, costPerOutput = 300, expectedSalePrice = 500 }

test("refunded deposit is separate from profit and failed-auction scenarios", function()
    C_AuctionHouse.CalculateItemDeposit = function() return 100 end
    local plan = assert(AHT.Poster:BuildPlan(result, 1, 2, 500))
    equal(plan.saleRisk.gross, 500); equal(plan.saleRisk.auctionCut, 25)
    equal(plan.netIncome, 475); equal(plan.saleRisk.profit, 175)
    equal(plan.saleRisk.afterOneFailure, 75); equal(plan.saleRisk.afterTwoFailures, -25)
    local getPrice = AHT.Store.GetPrice
    AHT.Store.GetPrice = function(_, id) return id == 100 and 500 or 300 end
    local recipe = AHT.Calculator:CalculateRecipe({ output = { itemID = 100, quantity = 1 }, reagents = { { itemID = 200, quantity = 1 } } })
    equal(recipe.profit, 175); equal(recipe.deposit, 100)
    AHT.Store.GetPrice = getPrice
end)

test("client quote controls silver copper and genuinely zero deposits", function()
    for _, amount in ipairs({ 100, 1, 0 }) do
        C_AuctionHouse.CalculateItemDeposit = function(_, duration, quantity)
            equal(duration, 3); equal(quantity, 1); return amount
        end
        local plan = assert(AHT.Poster:BuildPlan(result, 1, 24, 500))
        equal(plan.deposit, amount); equal(plan.totalDeposit, amount)
        equal(plan.saleRisk.profit, 175)
    end
end)

test("invalid or unavailable deposit never becomes a free auction", function()
    local bad = { function() error("unavailable") end, function() return nil end,
        function() return false end, function() return "100" end, function() return -1 end,
        function() return 0/0 end, function() return math.huge end, function() return 1.5 end }
    for _, quote in ipairs(bad) do
        C_AuctionHouse.CalculateItemDeposit = quote
        local plan = assert(AHT.Poster:BuildPlan(result, 1, 2, 500))
        equal(plan.deposit, nil); equal(plan.totalDeposit, nil)
        equal(plan.saleRisk.afterOneFailure, nil)
        local ok, reason = AHT.Poster:Post(plan)
        equal(ok, false); equal(reason, "deposit_unknown"); equal(TEST.calls.post, nil)
    end
    C_AuctionHouse.CalculateItemDeposit = nil
    equal(assert(AHT.Poster:BuildPlan(result, 1, 2, 500)).deposit, nil)
    AHT.AHOpen = false; equal(AHT.Calculator:Deposit(100, 1, 2), nil)
end)

test("all partial posts are quoted at their own quantity and summed", function()
    TEST.containers[0] = { { itemID = 100, stackCount = 3 }, { itemID = 100, stackCount = 5 } }
    C_AuctionHouse.CalculateItemDeposit = function(location, duration, quantity)
        equal(duration, 3)
        return location.slotIndex == 1 and quantity * 40 or quantity * 50
    end
    local plan = assert(AHT.Poster:BuildPlan(result, 7, 3, 500))
    equal(plan.quantity, 3); equal(plan.remainingQuantity, 4); equal(plan.posts, 2)
    equal(plan.parts[1].deposit, 120); equal(plan.parts[2].deposit, 200); equal(plan.totalDeposit, 320)
    equal(plan.parts[2].quantity, 4); equal(plan.parts[2].profit, 700)
    C_AuctionHouse.CalculateItemDeposit = function(location) if location.slotIndex == 1 then return 100 end end
    plan = assert(AHT.Poster:BuildPlan(result, 7, 3, 500))
    equal(plan.deposit, 100); equal(plan.totalDeposit, nil)
    equal(plan.parts[2].deposit, nil)
end)

test("commodity API receives full requested quantity without per-unit minimum", function()
    TEST.containers[0] = { { itemID = 100, stackCount = 3 }, { itemID = 100, stackCount = 5 } }
    C_AuctionHouse.GetItemCommodityStatus = function() return Enum.ItemCommodityStatus.Commodity end
    C_AuctionHouse.CalculateItemDeposit = function() error("wrong API") end
    C_AuctionHouse.CalculateCommodityDeposit = function(id, duration, quantity)
        equal(id, 100); equal(duration, 2); equal(quantity, 7); return 100
    end
    local plan = assert(AHT.Poster:BuildPlan(result, 7, 8, 500))
    equal(plan.quantity, 7); equal(plan.posts, 1); equal(plan.totalDeposit, 100)
    C_AuctionHouse.PostCommodity = function(...) TEST.calls.post = {...}; return true end
    assert(AHT.Poster:Post(plan)); equal(TEST.calls.post[3], 7)
end)

test("risk for unowned items remains unknown unless commodity type is observed", function()
    TEST.containers = {}
    local risk = AHT.Calculator:SaleRisk(100, 1, 500, 300)
    equal(risk.profit, 175); equal(risk.deposit, nil); equal(risk.afterTwoFailures, nil)
    AHT.AH.lastResults["100"] = { { kind = "commodity" } }
    C_AuctionHouse.CalculateCommodityDeposit = function() return 1 end
    equal(AHT.Calculator:SaleRisk(100, 1, 500, 300).afterOneFailure, 174)
end)

test("one-failure reserve is optional and covers every partial post", function()
    C_AuctionHouse.CalculateItemDeposit = function() return 100 end
    local base = AHT.Poster:RecommendPrice(result).floor
    AHT.DB.settings.protectOneFailedAuction = true
    local protected = AHT.Poster:RecommendPrice(result).floor
    assert(protected > base)
    local plan, reason = AHT.Poster:BuildPlan(result, 1, 2, base)
    equal(plan, nil); equal(reason, "price_below_floor")
    plan = assert(AHT.Poster:BuildPlan(result, 1, 2, protected))
    assert(plan.saleRisk.afterOneFailure >= 0)
    TEST.containers[0] = { { itemID = 100, stackCount = 3 }, { itemID = 100, stackCount = 5 } }
    plan, reason = AHT.Poster:BuildPlan(result, 4, 2, 360)
    equal(plan, nil); equal(reason, "price_below_floor") -- second post has only one item
end)

test("post rechecks raised lowered unknown deposits and available gold", function()
    C_AuctionHouse.CalculateItemDeposit = function() return 100 end
    local plan = assert(AHT.Poster:BuildPlan(result, 1, 2, 500))
    C_AuctionHouse.CalculateItemDeposit = function() return 101 end
    local ok, reason = AHT.Poster:Post(plan)
    equal(ok, false); equal(reason, "deposit_changed"); equal(TEST.calls.post, nil)
    C_AuctionHouse.CalculateItemDeposit = function() return 1 end
    TEST.money = 0; equal(AHT.Poster:Post(plan), false); equal(TEST.calls.post, nil)
    TEST.money = 1; assert(AHT.Poster:Post(plan)); equal(AHT.Poster.pending.deposit, 1)
end)

test("unknown auction type never selects a posting API", function()
    C_AuctionHouse.GetItemCommodityStatus = function() error("uncached") end
    local plan, reason = AHT.Poster:BuildPlan(result, 1, 2, 500)
    equal(plan, nil); equal(reason, "commodity_status_unknown"); equal(TEST.calls.post, nil)
end)

test("unknown costs are labeled as net proceeds and settings save explicitly", function()
    local risk = AHT.Calculator:SaleRisk(100, 1, 500, nil)
    equal(risk.profit, nil)
    local text = table.concat(AHT.UI:SaleRiskLines(risk), "\n")
    assert(text:find("Kosten unbekannt")); assert(text:find("1 Stück")); assert(text:find("8 Stunden"))
    risk.deposit, risk.afterOneFailure, risk.afterTwoFailures = nil, nil, nil
    assert(table.concat(AHT.UI:SaleRiskLines(risk), "\n"):find("Kaution vorab: unbekannt"))
    AHT.UI:ShowSettings()
    local frame = AHT.UI.dialogs.settings
    equal(frame.protect:GetChecked(), false)
    frame.protect:SetChecked(true); TEST.Click(frame.save)
    equal(AHT.DB.settings.protectOneFailedAuction, true)
    AHT.UI:ShowSettings(); equal(frame.protect:GetChecked(), true)
end)

test("partial ingredient costs cannot be displayed as a known sale profit", function()
    local incomplete = { name = "Incomplete", output = { itemID = 100 }, complete = false, costPerOutput = 10 }
    local plan = assert(AHT.Poster:BuildPlan(incomplete, 1, 2, 500))
    equal(plan.saleRisk.profit, nil); equal(plan.netIncome, 475)
    equal(AHT.Poster:RecommendPrice(incomplete).floor, 0)
end)

test("optional reserve and changed quantities are rechecked before posting", function()
    C_AuctionHouse.CalculateItemDeposit = function() return 100 end
    local plan = assert(AHT.Poster:BuildPlan(result, 1, 2, 350))
    AHT.DB.settings.protectOneFailedAuction = true
    local ok, reason = AHT.Poster:Post(plan)
    equal(ok, false); equal(reason, "price_below_floor"); equal(TEST.calls.post, nil)
    AHT.DB.settings.protectOneFailedAuction = false
    TEST.containers[0][1].stackCount = 3
    plan = assert(AHT.Poster:BuildPlan(result, 3, 2, 500))
    TEST.containers[0][1].stackCount = 2
    ok, reason = AHT.Poster:Post(plan)
    equal(ok, false); equal(reason, "quantity_missing"); equal(TEST.calls.post, nil)
end)

test("commodity quotes span bag stacks and costs use consistent copper rounding", function()
    TEST.containers[0] = { { itemID = 100, stackCount = 3 }, { itemID = 100, stackCount = 5 } }
    C_AuctionHouse.GetItemCommodityStatus = function() return Enum.ItemCommodityStatus.Commodity end
    C_AuctionHouse.CalculateCommodityDeposit = function(_, _, quantity) equal(quantity, 7); return 100 end
    local risk = AHT.Calculator:SaleRisk(100, 7, 99, 40)
    equal(risk.deposit, 100); equal(risk.gross, 693); equal(risk.auctionCut, 34)
    equal(risk.netIncome, 659); equal(risk.profit, 379); equal(risk.afterOneFailure, 279)
    AHT.DB.settings.auctionCutPercent = 15
    equal(AHT.Calculator:AuctionCut(99), 14)
end)

test("sale preview shows each partial risk and disables unknown deposits", function()
    AHT.DB.settings.protectOneFailedAuction = false
    TEST.containers[0] = { { itemID = 100, stackCount = 1 }, { itemID = 100, stackCount = 2 } }
    AHT.UI:ShowPostDialog(result)
    local frame = AHT.UI.postDialog
    frame.plan = assert(AHT.Poster:BuildPlan(result, 3, 2, 500))
    AHT.UI:RenderSellDetails()
    assert(frame.details:GetText():find("Teilauktion 2"))
    assert(frame.details:GetText():find("Fehlversuchen"))
    frame.quantity:SetText("1"); equal(frame.plan, nil)
    assert(not frame.details:GetText():find("Teilauktion"))
    C_AuctionHouse.CalculateItemDeposit = function() return nil end
    local refresh = AHT.Poster.RefreshPrice
    AHT.Poster.RefreshPrice = function(_, _, callback) callback({}) end
    AHT.UI:RefreshSellPreview()
    equal(frame.confirm:IsEnabled(), false)
    assert(frame.status:GetText():find("unbekannt"))
    AHT.Poster.RefreshPrice = refresh
end)

print(string.format("Fee regression tests passed: %d (Lua 5.1, mocked WoW APIs)", passed))
