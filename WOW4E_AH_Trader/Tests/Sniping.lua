local AHT = WOW4E_AHT
local DAY, passed = 86400, 0
local today = math.floor(TEST.now / DAY)
TEST.now = today * DAY + 12 * 3600
local function test(name, fn) fn(); passed = passed + 1; print("PASS " .. name) end
local function equal(a, b) assert(a == b, tostring(a) .. " ~= " .. tostring(b)) end
local function fixture(id, prices, current, age)
    local key = AHT:ItemKeyString(AHT:MakeItemKey(id))
    local entries = {}
    for i, price in ipairs(prices) do
        entries[#entries + 1] = { d = today - #prices + i - 1, t = (today - #prices + i - 1) * DAY + 12 * 3600, p = price, n = 1 }
    end
    AHT.DB.market[key] = { itemID = id, itemKey = AHT:MakeItemKey(id), name = "Sniping " .. id,
        minPrice = current or 500, updatedAt = TEST.now - (age or 0), totalQuantity = 20, source = "browse" }
    AHT.DB.dailyHistory[key] = entries
    return key, AHT.DB.market[key], entries
end
local function stable(count, price)
    local prices = {}; for i = 1, count do prices[i] = price or 1000 end; return prices
end
local function find(id)
    for _, row in ipairs(AHT.Sniper:Build()) do if row.itemID == id then return row end end
end

test("sniping requires independent prior days and excludes today's bargain", function()
    local key, _, entries = fixture(9700, { 1000 })
    assert(not find(9700))
    for i = 1, 100 do entries[#entries + 1] = { t = TEST.now, p = 1000, n = 100 } end
    assert(not find(9700))
    entries[#entries + 1] = { t = (today - 2) * DAY, p = 1000 }
    assert(find(9700)); equal(AHT.Sniper:Analyze(key, 500).marketSamples, 2)
end)

test("stable weeks increase confidence without letting repeated scans inflate it", function()
    fixture(9701, stable(2)); local short = assert(find(9701))
    local key, _, entries = fixture(9701, stable(14)); local longer = assert(find(9701))
    assert(longer.confidence > short.confidence and longer.confidence <= 95)
    entries[#entries + 1] = { t = entries[1].t - 1, p = 1000, n = 10000 }
    entries[#entries + 1] = { t = TEST.now, p = 9999999, n = 10000 }
    local repeated = assert(find(9701))
    equal(repeated.confidence, longer.confidence); equal(repeated.marketSamples, 14)
    equal(repeated.marketValue, longer.marketValue)
    assert(AHT.Sniper:Analyze(key, 500).effectiveDays < 14)
end)

test("historic weight halves every configured half-life and old observations expire", function()
    local key, _, entries = fixture(9702, stable(2))
    entries[1].t = TEST.now - 8 * DAY; entries[2].t = TEST.now - DAY
    local model = assert(AHT.Sniper:Analyze(key, 500))
    assert(math.abs(model.effectiveDays - 1.5 * 2 ^ (-1 / 7)) < 0.00001)
    AHT.DB.settings.averageHalfLifeSeconds = DAY
    assert(AHT.Sniper:Analyze(key, 500).effectiveDays < model.effectiveDays)
    AHT.DB.settings.averageHalfLifeSeconds = 7 * DAY
    entries[1].t = TEST.now - 31 * DAY
    assert(not AHT.Sniper:Analyze(key, 500))
end)

test("a falling market is not priced against old highs", function()
    local prices = stable(14, 2000)
    for i = 1, 7 do prices[#prices + 1] = 600 end
    fixture(9703, prices, 550)
    assert(not find(9703))
    local _, record = fixture(9703, prices, 300)
    local falling = assert(find(9703)); assert(falling.resalePrice <= 599)
    assert(falling.historyTrendPercent < 0)
    local key = fixture(9704, stable(21, 600), 300)
    assert(find(9704).confidence > falling.confidence)
    record.minPrice = 1000; assert(not find(9703))
    assert(AHT.Sniper:Analyze(key, 300))
end)

test("a new completed-day drop and gradual declines lower the resale target", function()
    local prices = stable(20, 2000); prices[#prices + 1] = 600
    fixture(9705, prices, 550); assert(not find(9705))
    local declining = {}; for i = 1, 14 do declining[i] = math.floor(2000 * 0.9 ^ i) end
    fixture(9706, declining, 100)
    local row = assert(find(9706))
    assert(row.resalePrice < declining[#declining] and row.historyTrendPercent < 0)
end)

test("one historic spike cannot create a fictitious bargain", function()
    local prices = stable(14); prices[5] = 1000000
    fixture(9707, prices, 950); assert(not find(9707))
end)

test("volatile and sparse old evidence reduces confidence", function()
    fixture(9708, stable(14), 100); local stableScore = assert(find(9708)).confidence
    local prices = {}; for i = 1, 14 do prices[i] = i % 2 == 0 and 1500 or 500 end
    fixture(9709, prices, 100)
    assert(find(9709).confidence < stableScore)
    local _, _, entries = fixture(9710, stable(14), 100)
    for _, entry in ipairs(entries) do entry.t = entry.t - 12 * DAY end
    assert(find(9710).confidence < stableScore)
end)

test("live prices age out, external caches and future quotes never become snipes", function()
    local _, record = fixture(9711, stable(14))
    local fresh = assert(find(9711)).confidence
    record.updatedAt = TEST.now - 1800
    assert(find(9711).confidence < fresh)
    record.updatedAt = TEST.now - 3601; assert(not find(9711))
    record.updatedAt = TEST.now + 1; assert(not find(9711))
    record.updatedAt = TEST.now
    for _, source in ipairs({ "auctionator", "legacy", "unknown" }) do record.source = source; assert(not find(9711)) end
    record.source = "detailed"; assert(find(9711))
    record.source = "replicate"; assert(find(9711))
    record.minPrice = nil; assert(not find(9711))
end)

test("discount minimum and net profit include undercut and the AH fee", function()
    fixture(9712, stable(14), 800)
    local row = assert(find(9712)); assert(math.abs(row.discount - 20) < 0.00001)
    equal(row.resalePrice, 999); equal(row.profit, 150)
    local _, record = fixture(9713, stable(14), 801); assert(not find(9713))
    record.minPrice = 800
    AHT.DB.settings.minimumProfitCopper = 151; assert(not find(9713))
    AHT.DB.settings.minimumProfitCopper = 1
    AHT.DB.settings.auctionCutPercent = 50; assert(not find(9713))
    AHT.DB.settings.auctionCutPercent = 5
    AHT.DB.settings.dealThresholdPercent = 30; assert(not find(9713))
    AHT.DB.settings.dealThresholdPercent = 20
end)

test("invalid and future historical values do not create reference days", function()
    local key, _, entries = fixture(9714, { 1000 })
    for _, value in ipairs({ 0, -1, math.huge }) do entries[#entries + 1] = { t = TEST.now - 2 * DAY, p = value } end
    entries[#entries + 1] = { t = TEST.now + DAY, p = 1000 }
    entries[#entries + 1] = { p = 1000 }
    assert(not AHT.Sniper:Analyze(key, 500))
end)

test("all market items are eligible without recipes watchlists or a top-50 result cap", function()
    for id = 9800, 9859 do fixture(id, stable(14)) end
    local found = 0
    for _, row in ipairs(AHT.Sniper:Build()) do if row.itemID >= 9800 and row.itemID <= 9859 then found = found + 1 end end
    equal(found, 60)
end)

test("item variants use their own history and never borrow another variant's prices", function()
    local first = fixture(9715, stable(14), 500)
    local variant = AHT:MakeItemKey(9715); variant.itemLevel = 50
    local key = AHT:ItemKeyString(variant)
    assert(key ~= first)
    AHT.DB.market[key] = { itemID = 9715, itemKey = variant, minPrice = 50, updatedAt = TEST.now, source = "detailed" }
    assert(not AHT.Sniper:Analyze(key, 50))
    local count = 0
    for _, row in ipairs(AHT.Sniper:Build()) do if row.itemID == 9715 then count = count + 1; equal(AHT:ItemKeyString(row.itemKey), first) end end
    equal(count, 1)
end)

test("sniping tab renders, sorts, filters and restores its own view state", function()
    AHT.UI:SetView("sniping")
    equal(AHT.UI.viewMode, "sniping"); assert(AHT.UI.sniperButton:IsShown())
    assert(AHT.UI.scanButton:IsShown() and AHT.UI.searchInput:IsShown())
    assert(AHT.UI.tableHeader:IsShown(), "Sniping column headings are hidden")
    local columns = AHT.UI:GetActiveColumns()
    for i, column in ipairs(columns) do
        assert(AHT.UI.headers[i]:IsShown())
        equal(AHT.UI.headers[i].label:GetText():sub(1, #column.label), column.label)
    end
    for i = #columns + 1, #AHT.UI.headers do assert(not AHT.UI.headers[i]:IsShown()) end
    equal(AHT.UI:GetActiveColumns()[6].key, "confidence")
    equal(AHT.UI.sortColumn, "confidence")
    local row = AHT.UI.visibleResults[1]; assert(row.isSnipe)
    AHT.UI:SelectResult(row); assert(AHT.UI.detailAction:IsEnabled())
    AHT.UI:ShowOpportunityContext(row, AHT.UI.rows[1])
    AHT.UI.numericFilters = { columns = { confidence = { min = 101 } } }
    AHT.UI:Refresh(true); equal(AHT.UI.visibleResults[1].kind, "info")
    assert(AHT.UI.tableHeader:IsShown(), "Sniping headings must remain visible with no matches")
    AHT.UI:SetView("materials"); assert(not ((AHT.UI.numericFilters.columns or {}).confidence))
    AHT.UI:SetView("sniping"); equal(AHT.UI.numericFilters.columns.confidence.min, 101)
    assert(AHT.UI.tableHeader:IsShown())
    AHT.UI.numericFilters = {}; AHT.UI:Refresh(true)
    TEST.Click(AHT.UI.opportunityDirectionButton); assert(AHT.UI.dialogs.filters:IsShown())
end)

test("sniping uses the existing explicit purchase flow and whole-market scan", function()
    local originalPurchase, originalScan, originalStart = AHT.UI.ShowItemPurchase, AHT.Scanner.StartMarketDiscovery, AHT.Scanner.Start
    local originalAHOpen = AHT.AHOpen
    AHT.AHOpen = true
    local purchased, scanned, targets
    AHT.UI.ShowItemPurchase = function(_, row) purchased = row end
    local row = assert(find(9712)); AHT.UI:ShowOpportunityActions(row); equal(purchased, row)
    AHT.Scanner.StartMarketDiscovery = function() scanned = true end
    TEST.Click(AHT.UI.scanButton); assert(scanned)
    AHT.Scanner.Start = function(_, list) targets = list end
    AHT.Scanner:StartCandidateDetails(); assert(targets and #targets > 0)
    equal(targets[1].itemID, AHT.Sniper:Build()[1].itemID)
    AHT.UI.ShowItemPurchase, AHT.Scanner.StartMarketDiscovery, AHT.Scanner.Start = originalPurchase, originalScan, originalStart
    AHT.AHOpen = originalAHOpen
end)

test("a complete market scan suppresses missing listings without erasing history", function()
    local kept = fixture(9720, stable(14))
    local missing, record, history = fixture(9721, stable(14))
    local originalDetails = AHT.Scanner.StartCandidateDetails
    AHT.Scanner.StartCandidateDetails = function() end
    assert(AHT.Scanner:BeginScanRun("market"))
    AHT.Scanner.marketDiscovery = { seen = { [kept] = true }, pageCount = 1, itemCount = 1, rejectedCount = 0 }
    AHT.Scanner:FinishMarketDiscovery("completed")
    assert(find(9720) and not find(9721))
    equal(AHT.DB.dailyHistory[missing], history); assert(record.notSeenInFullScan)
    AHT.Store:RecordMarket({ itemID = 9721, itemKey = record.itemKey }, { minPrice = 500, totalQuantity = 20, source = "detailed", prices = { 500 } })
    assert(find(9721) and not record.notSeenInFullScan)
    assert(AHT.Scanner:BeginScanRun("market"))
    AHT.Scanner.marketDiscovery = { seen = {}, pageCount = 1, itemCount = 0, rejectedCount = 1 }
    AHT.Scanner:FinishMarketDiscovery("partial")
    assert(find(9721)) -- A partial scan cannot prove absence.
    AHT.Scanner.StartCandidateDetails = originalDetails
end)

print(string.format("Sniping regression tests passed: %d (Lua 5.1, mocked WoW APIs)", passed))
