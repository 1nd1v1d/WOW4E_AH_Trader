local AHT = WOW4E_AHT

AHT.Sniper = {}
local DAY = 86400

local function Positive(value)
    value = tonumber(value)
    return value and value > 0 and value < math.huge and value or nil
end

local function Quantile(points, fraction)
    local sorted, weight = {}, 0
    for _, point in ipairs(points) do
        sorted[#sorted + 1] = point
        weight = weight + point.weight
    end
    table.sort(sorted, function(a, b) return a.price < b.price end)
    local accumulated = 0
    for _, point in ipairs(sorted) do
        accumulated = accumulated + point.weight
        if accumulated >= weight * fraction then return point.price end
    end
end

-- One vote per completed observation day, never one vote per scan/listing.
-- This is evidence for a price estimate, not a calibrated sale probability.
function AHT.Sniper:Analyze(key, currentPrice, now)
    local settings = AHT.DB.settings
    now = now or AHT:Now()
    local today = math.floor(now / DAY)
    local halfLife = math.max(1, tonumber(settings.averageHalfLifeSeconds) or 7 * DAY)
    local historyDays = math.max(2, tonumber(settings.marketDayLimit) or 30)
    local byDay = {}
    for _, entry in ipairs(AHT.DB.dailyHistory[key] or {}) do
        local timestamp, price = Positive(entry.t), Positive(entry.p)
        if timestamp and price then
            local day = math.floor(timestamp / DAY)
            if day < today and day >= today - historyDays then
                local prior = byDay[day]
                if not prior or timestamp > prior.t then
                    byDay[day] = { t = timestamp, price = price, day = day }
                end
            end
        end
    end

    local points, recent, weight, latest, earliest = {}, {}, 0, nil, nil
    local sx, sy, sxx, sxy = 0, 0, 0, 0
    for day, point in pairs(byDay) do
        point.weight = 2 ^ (-(now - point.t) / halfLife)
        points[#points + 1] = point
        weight = weight + point.weight
        if day >= today - 7 then recent[#recent + 1] = point end
        if not latest or day > latest.day then latest = point end
        if not earliest or day < earliest.day then earliest = point end
    end
    if #points < math.max(2, tonumber(settings.minMarketSamples) or 2) or weight <= 0 then return nil end

    local median = Quantile(points, 0.5)
    local recentMedian = #recent > 0 and Quantile(recent, 0.5) or median
    local reference = math.min(median, recentMedian, latest.price)
    -- Bound the influence of isolated historic spikes on a log-price trend.
    local lower, upper = Quantile(points, 0.1), Quantile(points, 0.9)
    for _, point in ipairs(points) do
        local x = point.day - today
        local y = math.log(math.max(lower, math.min(upper, point.price)))
        sx = sx + point.weight * x
        sy = sy + point.weight * y
        sxx = sxx + point.weight * x * x
        sxy = sxy + point.weight * x * y
    end
    local span = latest.day - earliest.day + 1
    local variance = sxx - sx * sx / weight
    local slope = #points >= 3 and span >= 3 and variance > 0.001
        and (sxy - sx * sy / weight) / variance or 0
    local weeklyTrend = (math.exp(math.max(-10, math.min(10, slope * 7))) - 1) * 100
    if slope < 0 then
        reference = math.min(reference, math.exp(sy / weight - slope * sx / weight))
    end
    reference = math.max(1, math.floor(reference + 0.5))
    local resale = math.max(1, reference - math.max(1, tonumber(settings.undercutCopper) or 1))
    local supportWeight = 0
    for _, point in ipairs(points) do
        if point.price - AHT.Calculator:AuctionCut(point.price) > currentPrice then
            supportWeight = supportWeight + point.weight
        end
    end
    local spread = (Quantile(points, 0.75) - Quantile(points, 0.25)) / median
    local coverage = math.min(1, weight / 7)
    local maturity = 0.5 + 0.5 * math.min(1, span / 14)
    local historyFreshness = 2 ^ (-math.max(0, today - latest.day - 1) / 7)
    local stability = 1 / (1 + 3 * spread)
    local trendConfidence = math.exp(-math.max(0, -weeklyTrend) / 50)
    return {
        marketValue = reference, resalePrice = resale,
        marketSamples = #points, effectiveDays = weight, historySpan = span,
        historyLatestAt = latest.t, historyTrendPercent = weeklyTrend,
        historySupport = supportWeight / weight * 100,
        historySpreadPercent = spread * 100,
        confidence = math.min(95, 100 * coverage * maturity * stability * trendConfidence
            * historyFreshness * supportWeight / weight),
    }
end

function AHT.Sniper:Build()
    local rows = {}
    local db = AHT.DB
    if not db then return rows, { total = 0, fresh = 0, history = 0 } end
    local settings, now = db.settings, AHT:Now()
    local maxAge = math.max(1, tonumber(settings.sniperMaxAgeSeconds) or 3600)
    local threshold = tonumber(settings.dealThresholdPercent) or 20
    local minimumProfit = math.max(1, tonumber(settings.minimumProfitCopper) or 1)
    local diag = { total = 0, fresh = 0, history = 0 }
    for key, record in pairs(db.market or {}) do
        local current, updated = Positive(record.minPrice), Positive(record.updatedAt)
        local age = updated and now - updated
        diag.total = diag.total + 1
        -- Cached/external prices and absent listings are never live snipes.
        if current and record.itemID and not record.notSeenInFullScan and age and age >= 0 and age <= maxAge
                and (record.source == "browse" or record.source == "detailed" or record.source == "replicate") then
            diag.fresh = diag.fresh + 1
            local model = self:Analyze(key, current, now)
            if model then
                diag.history = diag.history + 1
                local discount = (1 - current / model.marketValue) * 100
                local profit = model.resalePrice - AHT.Calculator:AuctionCut(model.resalePrice) - current
                if discount + 0.000001 >= threshold and profit >= minimumProfit then
                    model.kind, model.side, model.isSnipe = "opportunity", "buy", true
                    model.opportunityType, model.bestMethod = "Sniping", "AH"
                    model.itemID, model.itemKey = record.itemID, record.itemKey
                    model.name = record.name or AHT:GetItemInfo(record.itemID) or tostring(record.itemID)
                    model.currentPrice, model.discount, model.profit = current, discount, profit
                    model.roi = profit / current * 100
                    model.updatedAt, model.source = updated, record.source
                    model.availableSupply, model.listingCount = record.totalQuantity, record.listingCount
                    model.confidence = math.floor(model.confidence * 2 ^ (-age / maxAge) + 0.5)
                    rows[#rows + 1] = model
                end
            end
        end
    end
    table.sort(rows, function(a, b)
        if a.confidence ~= b.confidence then return a.confidence > b.confidence end
        if a.profit ~= b.profit then return a.profit > b.profit end
        return tostring(a.itemID) < tostring(b.itemID)
    end)
    return rows, diag
end
