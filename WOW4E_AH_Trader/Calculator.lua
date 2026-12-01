local AHT = WOW4E_AHT

AHT.Calculator = { results = {} }

function AHT.Calculator:AuctionCut(gross)
    local percent = tonumber(AHT.DB and AHT.DB.settings.auctionCutPercent) or 5
    return math.floor(gross * math.max(0, math.min(99, percent)) / 100)
end

-- A quote describes one actual post, never a guessed minimum per item.
-- Items without a usable bag location remain unknown until posting is possible.
function AHT.Calculator:Deposit(itemID, quantity, duration, location, isCommodity)
    if not AHT.AHOpen or not C_AuctionHouse then return nil end
    duration = AHT:NormalizeAuctionDuration(duration or AHT.DB.settings.defaultDuration)
    local insufficientStack = false
    if not location and AHT.Poster then
        local stacks = AHT.Poster:GetStock(itemID)
        for _, stack in ipairs(stacks) do
            if stack.quantity >= quantity then location = stack.location; break end
        end
        if not location and stacks[1] then
            location = stacks[1].location
            insufficientStack = true
        end
    end
    if isCommodity == nil and location and C_AuctionHouse.GetItemCommodityStatus and Enum and Enum.ItemCommodityStatus then
        local ok, status = pcall(C_AuctionHouse.GetItemCommodityStatus, location)
        if ok and type(status) == "number" and status ~= Enum.ItemCommodityStatus.Unknown then
            isCommodity = status == Enum.ItemCommodityStatus.Commodity
        end
    end
    if isCommodity == nil then
        local offers = AHT.AH and AHT.AH.lastResults and AHT.AH.lastResults[tostring(itemID)]
        if offers and offers[1] and offers[1].kind == "commodity" then isCommodity = true end
    end
    local ok, value
    if isCommodity == true and C_AuctionHouse.CalculateCommodityDeposit then
        ok, value = pcall(C_AuctionHouse.CalculateCommodityDeposit, itemID, duration, quantity)
    elseif isCommodity == false and location and not insufficientStack and C_AuctionHouse.CalculateItemDeposit then
        ok, value = pcall(C_AuctionHouse.CalculateItemDeposit, location, duration, quantity)
    end
    if ok and type(value) == "number" and value >= 0 and value < math.huge and value == math.floor(value) then return value end
    return nil
end

function AHT.Calculator:SaleRisk(itemID, quantity, unitPrice, unitCost, duration, location, isCommodity)
    local risk = { quantity = quantity, duration = AHT:NormalizeAuctionDuration(duration or AHT.DB.settings.defaultDuration) }
    risk.deposit = self:Deposit(itemID, quantity, risk.duration, location, isCommodity)
    if unitPrice then
        risk.gross = unitPrice * quantity
        risk.auctionCut = self:AuctionCut(risk.gross)
        risk.netIncome = risk.gross - risk.auctionCut
        if unitCost ~= nil then risk.profit = risk.netIncome - unitCost * quantity end
        local basis = risk.profit or risk.netIncome
        if risk.deposit ~= nil then
            risk.afterOneFailure = basis - risk.deposit
            risk.afterTwoFailures = basis - 2 * risk.deposit
        end
    end
    return risk
end

local function PriceFor(itemID)
    if not itemID or not AHT.Store then return nil end
    return AHT.Store:GetPrice(itemID)
end

local function MarketPriceFor(itemID)
    if not itemID or not AHT.Store then return nil, nil end
    local snapshot = AHT.Store:GetMarketSnapshot(itemID)
    return snapshot and snapshot.marketValue, snapshot
end

function AHT.Calculator:CalculateRecipe(recipe)
    local salePrice = PriceFor(recipe.output.itemID)
    local marketSalePrice, marketSnapshot = MarketPriceFor(recipe.output.itemID)
    local result = {
        recipeID = recipe.recipeID,
        name = recipe.name,
        professionName = recipe.professionName,
        professionID = recipe.professionID,
        output = recipe.output,
        reagents = recipe.reagents,
        missing = {},
        costDetails = {},
        ingredientCost = 0,
        salePrice = salePrice,
        marketSalePrice = marketSalePrice,
        marketSnapshot = marketSnapshot,
        listingCount = 0,
    }
    result.currentSalePrice = result.salePrice
    -- The latest AH scan is the primary sale reference because it reflects
    -- the current market. The robust value is a comparison/orientation and
    -- remains available separately for the UI and opportunity analysis.
    result.expectedSalePrice = result.currentSalePrice or result.marketSalePrice
    result.saleEstimateOnly = result.currentSalePrice == nil
    local complete = true

    for _, reagent in ipairs(recipe.reagents or {}) do
        local price = PriceFor(reagent.itemID)
        local quantity = reagent.quantity or 1
        if not price then
            complete = false
            table.insert(result.missing, reagent.name or tostring(reagent.itemID))
        else
            local total = price * quantity
            result.ingredientCost = result.ingredientCost + total
            table.insert(result.costDetails, { itemID = reagent.itemID, name = reagent.name, quantity = quantity, unitPrice = price, total = total })
        end
    end

    local outputQuantity = recipe.output.quantity or 1
    result.costPerOutput = result.ingredientCost / outputQuantity
    result.complete = complete and result.currentSalePrice ~= nil and result.ingredientCost > 0
    if result.salePrice then
        local record = AHT.Store:GetByItemID(recipe.output.itemID)
        result.listingCount = record and record.listingCount or 0
    end

    if result.complete then
        local gross = result.expectedSalePrice * outputQuantity
        local risk = self:SaleRisk(recipe.output.itemID, outputQuantity, result.expectedSalePrice, result.costPerOutput)
        result.gross = gross
        result.auctionCut = risk.auctionCut
        result.saleRisk = risk
        result.deposit = risk.deposit
        result.profit = risk.profit
        result.profitPerOutput = result.profit / outputQuantity
        result.margin = result.profit / result.ingredientCost * 100
        result.isDeal = AHT.Store:IsDeal(AHT.Store:MarketKey(recipe.output.itemID), result.currentSalePrice)
    else
        result.profit = nil
        result.margin = nil
        result.isDeal = false
    end
    local suggestion = AHT.Production and AHT.Production:Suggest(result) or nil
    result.craftableFromStock = suggestion and suggestion.craftableFromStock or 0
    result.suggestedCrafts = suggestion and suggestion.suggestedCrafts or 0
    return result
end

function AHT.Calculator:Refresh()
    self.results = {}
    for _, recipe in ipairs(AHT.Recipes:GetList()) do
        table.insert(self.results, self:CalculateRecipe(recipe))
    end
    table.sort(self.results, function(a, b)
        return (a.profit or -math.huge) > (b.profit or -math.huge)
    end)
    AHT.results = self.results
    return self.results
end

function AHT.Calculator:CalculateTransmutes()
    local results = {}
    for _, recipe in ipairs(AHT.Recipes:GetList()) do
        if recipe.isTransmute then table.insert(results, self:CalculateRecipe(recipe)) end
    end
    table.sort(results, function(a, b) return (a.profit or -math.huge) > (b.profit or -math.huge) end)
    return results
end

function AHT:Refresh()
    if self.Calculator then self.Calculator:Refresh() end
    if self.UI then self.UI:Refresh(true) end
end
