local AHT = WOW4E_AHT

AHT.Store = { canonicalDB = nil }

local DEFAULT_DB = {
    schemaVersion = 5,
    marketPools = {},
    shoppingLists = {},
    recentSearches = {},
    postingHistory = {},
    market = {},
    byItemID = {},
    history = {},
    dailyHistory = {},
    recipes = {},
    recipeIndex = {},
    professions = {},
    materials = {},
    inventory = {
        characters = {},
    },
    production = {
        serial = 0,
        orders = {},
        purchases = {},
    },
    scan = {
        status = "never",
        mode = "",
        itemCount = 0,
        rejectedCount = 0,
        pageCount = 0,
    },
    ui = {
        x = 0,
        y = 0,
        width = 780,
        height = 600,
        detailHeight = 152,
        viewMode = "recipes",
        sortColumn = "profit",
        sortAscending = false,
        marketFilter = "all",
        professionFilter = "all",
        opportunityDirection = "all",
        minimumOpportunityPercent = 0,
        recipeScanSelection = {},
        watchScanSelection = {},
        views = {},
        windows = {},
    },
    settings = {
        minMarginPercent = 10,
        dealThresholdPercent = 20,
        historyLimit = 100,
        auctionCutPercent = 5,
        productionSuggestionShare = 0.10,
        productionSuggestionCap = 20,
        productionPriceSlippagePercent = 25,
        marketDayLimit = 30,
        marketTrimPercent = 10,
        minMarketSamples = 2,
        -- Older market snapshots still matter, but their influence decays
        -- exponentially. Seven days is the default half-life.
        averageHalfLifeSeconds = 604800,
        -- Modern C_AuctionHouse APIs expect 1/2/3, not hours.
        defaultDuration = 2,
        budgetCopper = 0,
        minimumProfitCopper = 1,
        maxPriceAgeSeconds = 86400,
        sniperMaxAgeSeconds = 3600,
        sellStrategy = "match",
        sellFloorCopper = 0,
        protectOneFailedAuction = false,
        undercutCopper = 1,
        useAuctionator = false,
        detailedCandidateLimit = 50,
    },
}

local function CopyDefaults(target, defaults)
    for key, value in pairs(defaults) do
        if target[key] == nil then
            if type(value) == "table" then
                target[key] = {}
                CopyDefaults(target[key], value)
            else
                target[key] = value
            end
        elseif type(value) == "table" and type(target[key]) == "table" then
            CopyDefaults(target[key], value)
        end
    end
end

local function PoolKeyMatchesRealmSet(poolKey, realmKey)
    if type(poolKey) ~= "string" or type(realmKey) ~= "string" or realmKey == "" then return false end
    if poolKey == "forever:" .. realmKey then return false end
    local suffix = ":" .. realmKey
    return poolKey:sub(1, 8) == "forever:" and poolKey:sub(-#suffix) == suffix
end

local function PoolScore(pool)
    if type(pool) ~= "table" then return 0 end
    local score = 0
    for _, field in ipairs({ "market", "history", "dailyHistory" }) do
        local values = pool[field]
        if type(values) == "table" then
            for _ in pairs(values) do score = score + 1 end
        end
    end
    return score
end

function AHT.Store:Load()
    if self.canonicalDB then WOW4E_AHT_DB = self.canonicalDB end
    if type(WOW4E_AHT_DB) ~= "table" then
        return nil, "saved_variables_missing"
    end
    if not self.canonicalDB then self.canonicalDB = WOW4E_AHT_DB end
    local oldSchema = tonumber(WOW4E_AHT_DB.schemaVersion) or 0
    local tableKeys = {
        "market", "byItemID", "history", "dailyHistory", "recipes", "recipeIndex", "professions", "materials",
        "inventory", "production", "scan", "ui", "settings",
    }
    for _, key in ipairs(tableKeys) do
        if type(WOW4E_AHT_DB[key]) ~= "table" then
            if WOW4E_AHT_DB[key] ~= nil then
                WOW4E_AHT_DB.recoveryValues = WOW4E_AHT_DB.recoveryValues or {}
                WOW4E_AHT_DB.recoveryValues[key] = WOW4E_AHT_DB[key]
            end
            WOW4E_AHT_DB[key] = {}
        end
    end
    for _, key in ipairs({ "marketPools", "shoppingLists", "recentSearches", "postingHistory" }) do
        if type(WOW4E_AHT_DB[key]) ~= "table" then WOW4E_AHT_DB[key] = {} end
    end
    for _, pair in ipairs({ { "ui", "views" }, { "ui", "windows" }, { "ui", "recipeScanSelection" }, { "ui", "watchScanSelection" }, { "production", "orders" }, { "production", "purchases" }, { "inventory", "characters" } }) do
        if type(WOW4E_AHT_DB[pair[1]][pair[2]]) ~= "table" then WOW4E_AHT_DB[pair[1]][pair[2]] = {} end
    end
    CopyDefaults(WOW4E_AHT_DB, DEFAULT_DB)
    if oldSchema < 5 then
        local ui = WOW4E_AHT_DB.ui
        local view = ui.viewMode == "transmute" and "recipes" or ui.viewMode
        ui.views[view] = ui.views[view] or { sortColumn = ui.sortColumn, sortAscending = ui.sortAscending,
            marketFilter = ui.marketFilter, professionFilter = ui.professionFilter ~= "all" and ui.professionFilter or nil,
            opportunityDirection = ui.opportunityDirection, minimumOpportunityPercent = ui.minimumOpportunityPercent,
            showTransmutes = ui.viewMode == "transmute" }
    end
    -- Older beta builds kept only 20 snapshots. Move that implicit default
    -- to the larger history window so the weighted average can use more scans.
    if tonumber(WOW4E_AHT_DB.settings.historyLimit) == 20 then
        WOW4E_AHT_DB.settings.historyLimit = 100
    end
    local previousScan = WOW4E_AHT_DB.scan
    if previousScan.status == "running" then
        previousScan.status = (tonumber(previousScan.itemCount) or 0) > 0 and "partial" or "aborted"
        previousScan.finishedAt = AHT:Now() or time()
        previousScan.reason = "client_restarted_during_scan"
    end
    local filters = { all = true, watched = true, inventory = true, opportunities = true }
    if not filters[WOW4E_AHT_DB.ui.marketFilter] then WOW4E_AHT_DB.ui.marketFilter = "all" end
    if type(WOW4E_AHT_DB.ui.professionFilter) ~= "string" then WOW4E_AHT_DB.ui.professionFilter = "all" end
    if WOW4E_AHT_DB.ui.opportunityDirection ~= "buy" and WOW4E_AHT_DB.ui.opportunityDirection ~= "sell" then
        WOW4E_AHT_DB.ui.opportunityDirection = "all"
    end
    local minimum = tonumber(WOW4E_AHT_DB.ui.minimumOpportunityPercent) or 0
    WOW4E_AHT_DB.ui.minimumOpportunityPercent = math.max(0, math.min(100, minimum))
    AHT.DB = self.canonicalDB
    self:SelectMarketPool()
    local activeScan = AHT.DB.scan
    if activeScan.status == "running" then
        activeScan.status = (tonumber(activeScan.itemCount) or 0) > 0 and "partial" or "aborted"
        activeScan.finishedAt, activeScan.reason = AHT:Now(), "client_restarted_during_scan"
    end
    WOW4E_AHT_DB.schemaVersion = 5
    self:RebuildIndexes()
    return AHT.DB
end

function AHT.Store:CreateNew()
    if self.canonicalDB or type(AHT.DB) == "table" or type(WOW4E_AHT_DB) == "table" then
        return false, "saved_variables_already_exist"
    end
    WOW4E_AHT_DB = {}
    return self:Load() ~= nil
end

function AHT.Store:Save()
    if not self:EnsureLoaded() then return false, "database_not_loaded" end
    if AHT.DB ~= self.canonicalDB or WOW4E_AHT_DB ~= self.canonicalDB then return false, "database_reference_mismatch" end
    -- WoW serializes SavedVariables on reload/logout. Keep the table loaded at
    -- login canonical so an accidental empty replacement cannot be serialized.
    local pool = AHT.DB.marketPools and AHT.DB.marketPools[AHT.DB.marketPoolKey]
    if pool then
        for _, field in ipairs({ "market", "byItemID", "history", "dailyHistory", "scan" }) do pool[field] = AHT.DB[field] end
        pool.lastCompletedMarketScanAt = AHT.DB.lastCompletedMarketScanAt
    end
    return true
end

function AHT.Store:SelectMarketPool()
    local db = AHT.DB
    db.marketPools = type(db.marketPools) == "table" and db.marketPools or {}
    local realm = GetNormalizedRealmName and GetNormalizedRealmName() or (GetRealmName and GetRealmName())
    if not realm or realm == "" then realm = "unknown" end
    local realms = { realm }
    if GetAutoCompleteRealms then
        local ok, connections = pcall(GetAutoCompleteRealms)
        if ok and type(connections) == "table" and #connections > 0 then
            realms = {}
            for _, name in ipairs(connections) do table.insert(realms, name) end
        end
    end
    for i, name in ipairs(realms) do realms[i] = tostring(name):gsub("[%s%-]", "") end
    table.sort(realms)
    -- Forever has reported different numeric values from GetCurrentRegion()
    -- across client sessions/builds. The connected realm set is the stable
    -- market context available here, so do not make the region number part of
    -- the persistence key.
    local realmKey = table.concat(realms, "+")
    local key = "forever:" .. realmKey
    local pool = db.marketPools[key]
    if pool ~= nil and type(pool) ~= "table" then
        db.recoveryValues = type(db.recoveryValues) == "table" and db.recoveryValues or {}
        db.recoveryValues["marketPool:" .. key] = pool
        pool = nil
    end

    -- Migrate the pre-fix pools (for example forever:90:ClassicBetaPvE) to
    -- the stable key. Prefer the pool containing the most data so a newly
    -- created empty pool can never hide an existing history after restart.
    local selectedScore = PoolScore(pool)
    local migratedKey, migratedPool
    for candidateKey, candidate in pairs(db.marketPools) do
        if PoolKeyMatchesRealmSet(candidateKey, realmKey) and type(candidate) == "table" then
            local candidateScore = PoolScore(candidate)
            if candidateScore > selectedScore then
                selectedScore = candidateScore
                migratedKey, migratedPool = candidateKey, candidate
            end
        end
    end
    if migratedPool then
        pool = migratedPool
        db.marketPools[key] = pool
        pool.migratedFrom = migratedKey
    end

    -- Also preserve legacy root data from schema versions that had no
    -- marketPools table yet.
    if not pool and PoolKeyMatchesRealmSet(db.marketPoolKey, realmKey) and PoolScore(db) > 0 then
        pool = {
            origin = "legacy_root",
            market = db.market,
            byItemID = db.byItemID,
            history = db.history,
            dailyHistory = db.dailyHistory,
            scan = db.scan,
            lastCompletedMarketScanAt = db.lastCompletedMarketScanAt,
        }
        db.marketPools[key] = pool
    end
    if not pool then
        pool = { origin = db.marketPoolKey and "realm" or "legacy_origin_unknown" }
        for _, field in ipairs({ "market", "byItemID", "history", "dailyHistory", "scan" }) do pool[field] = (not db.marketPoolKey or db.marketPoolKey == key) and db[field] or {} end
        if not db.marketPoolKey or db.marketPoolKey == key then pool.lastCompletedMarketScanAt = db.lastCompletedMarketScanAt end
        db.marketPools[key] = pool
    end
    db.marketPoolKey = key
    db.lastCompletedMarketScanAt = pool.lastCompletedMarketScanAt
    for _, field in ipairs({ "market", "byItemID", "history", "dailyHistory", "scan" }) do
        pool[field] = type(pool[field]) == "table" and pool[field] or {}
        db[field] = pool[field]
    end
end

function AHT.Store:EnsureLoaded()
    local requiredTables = {
        "market", "byItemID", "history", "dailyHistory", "recipes", "recipeIndex", "professions",
        "materials", "inventory", "production", "scan", "ui", "settings",
    }
    if self.canonicalDB then
        -- Keep the table loaded at login as the single source of truth. This
        -- also repairs an accidental nil/empty global before WoW serializes it.
        WOW4E_AHT_DB = self.canonicalDB
        AHT.DB = self.canonicalDB
    elseif type(WOW4E_AHT_DB) == "table" then
        if not self:Load() then return false end
    else
        return false
    end
    for _, key in ipairs(requiredTables) do
        if type(AHT.DB[key]) ~= "table" then
            if not self:Load() then return false end
            break
        end
    end
    return type(AHT.DB) == "table"
end

function AHT.Store:RebuildIndexes()
    if not AHT.DB then return end
    AHT.DB.market = AHT.DB.market or {}
    local byItemID = {}
    local indexedAt = {}
    -- Rebuild from the canonical market table. This removes stale pointers and
    -- makes repeated migrations deterministic without deleting market data.
    for key, record in pairs(AHT.DB.market) do
        if type(record) == "table" and record.itemID then
            local itemID = tostring(tonumber(record.itemID) or record.itemID)
            local updatedAt = tonumber(record.updatedAt) or 0
            if not byItemID[itemID] or updatedAt > (indexedAt[itemID] or 0)
                    or (updatedAt == (indexedAt[itemID] or 0) and tostring(key) > tostring(byItemID[itemID])) then
                byItemID[itemID] = key
                indexedAt[itemID] = updatedAt
            end
        end
    end
    AHT.DB.byItemID = byItemID
end

function AHT.Store:ResetAll()
    if not self:EnsureLoaded() then return false end
    -- Keep the canonical table identity; remove all old and unknown Beta fields.
    for key in pairs(AHT.DB) do AHT.DB[key] = nil end
    CopyDefaults(AHT.DB, DEFAULT_DB)
    self:SelectMarketPool()
    return self:Save()
end

function AHT.Store:ResetMarket()
    if not self:EnsureLoaded() then return false end
    local db = AHT.DB
    -- Clear every pool, including legacy Beta aliases. Otherwise the migration
    -- can select a richer old pool and resurrect prices after the next login.
    db.marketPools = {}
    for _, field in ipairs({ "market", "byItemID", "history", "dailyHistory", "scan" }) do db[field] = {} end
    CopyDefaults(db.scan, DEFAULT_DB.scan)
    db.lastCompletedMarketScanAt = nil
    db.marketResetAt = AHT:Now()
    db.settings.useAuctionator = false
    self:SelectMarketPool()
    return self:Save()
end

function AHT.Store:MarketKey(itemID, itemKey)
    return AHT:ItemKeyString(itemKey or AHT:MakeItemKey(itemID))
end

function AHT.Store:Get(itemID, itemKey)
    local key = self:MarketKey(itemID, itemKey)
    if not key or not self:EnsureLoaded() or type(AHT.DB.market) ~= "table" then return nil, key end
    return key and AHT.DB.market[key], key
end

function AHT.Store:GetByItemID(itemID)
    if not self:EnsureLoaded() or type(AHT.DB.market) ~= "table" or type(AHT.DB.byItemID) ~= "table" then return nil end
    local key = AHT.DB.byItemID[tostring(itemID)]
    return key and AHT.DB.market[key], key
end

function AHT.Store:GetPrice(itemID, itemKey)
    local record = self:Get(itemID, itemKey)
    if record and record.minPrice then return record.minPrice end
    local fallback = self:GetByItemID(itemID)
    if fallback then return fallback.minPrice end
    local external = AHT.Commerce and AHT.Commerce:ExternalPrice(itemID)
    return external and external.currentPrice or nil
end

local function Percentile(values, fraction)
    if #values == 0 then return nil end
    local position = (#values - 1) * fraction + 1
    local lower = math.floor(position)
    local upper = math.ceil(position)
    if lower == upper then return values[lower] end
    return values[lower] + (values[upper] - values[lower]) * (position - lower)
end

function AHT.Store:CalculatePriceStats(prices)
    local values = {}
    for _, price in ipairs(prices or {}) do
        price = tonumber(price)
        if price and price > 0 then table.insert(values, price) end
    end
    if #values == 0 then return nil end
    table.sort(values)

    local trimPercent = tonumber(AHT.DB and AHT.DB.settings.marketTrimPercent) or 10
    local trim = math.floor(#values * math.max(0, math.min(40, trimPercent)) / 100)
    if trim * 2 >= #values then trim = 0 end
    local first, last = trim + 1, #values - trim
    local total = 0
    for index = first, last do total = total + values[index] end
    local count = math.max(1, last - first + 1)
    return {
        min = math.floor(values[1]),
        p25 = math.floor(Percentile(values, 0.25) + 0.5),
        median = math.floor(Percentile(values, 0.50) + 0.5),
        p75 = math.floor(Percentile(values, 0.75) + 0.5),
        trimmedMean = math.floor(total / count + 0.5),
        sampleCount = #values,
    }
end

function AHT.Store:RecordMarket(target, result)
    if not self:EnsureLoaded() then return nil end
    local key = self:MarketKey(target.itemID, target.itemKey)
    if not key then return nil end
    local now = AHT:Now()
    local record = AHT.DB.market[key] or {}
    if result.operationID and record.lastOperationID == result.operationID then return record end
    record.lastOperationID = result.operationID
    record.key = key
    record.itemID = target.itemID
    record.itemKey = target.itemKey or record.itemKey
    record.name = target.name or record.name or (AHT:GetItemInfo(target.itemID))
    record.kind = result.kind or target.kind or record.kind or "unknown"
    record.minPrice = result.minPrice
    record.notSeenInFullScan = nil
    record.totalQuantity = tonumber(result.totalQuantity)
    record.source = result.source or "detailed"
    record.listingCount = tonumber(result.listingCount)
    if record.source == "browse" then record.listingCount = nil end
    local stats = record.source ~= "browse" and (result.stats or self:CalculatePriceStats(result.prices)) or nil
    if stats then
        record.p25 = stats.p25
        record.medianPrice = stats.median
        record.p75 = stats.p75
        record.marketValue = stats.trimmedMean or stats.median
        record.priceSampleCount = stats.sampleCount
        record.distributionAt = now
        record.priceDepth = result.depth
    elseif result.minPrice and result.minPrice > 0 then
        record.marketValue = record.marketValue or result.minPrice
    end
    record.updatedAt = now
    record.build = AHT.Capabilities and AHT.Capabilities.build
    AHT.DB.market[key] = record
    AHT.DB.byItemID[tostring(target.itemID)] = key

    if result.minPrice and result.minPrice > 0 then
        local history = AHT.DB.history[key] or {}
        table.insert(history, {
            t = now,
            p = result.minPrice,
            q = result.totalQuantity or 0,
            m = stats and (stats.trimmedMean or stats.median) or result.minPrice,
            source = record.source,
            s = stats and stats.sampleCount or 0,
        })
        local limit = tonumber(AHT.DB.settings.historyLimit) or 20
        while #history > limit do table.remove(history, 1) end
        AHT.DB.history[key] = history

        local daily = AHT.DB.dailyHistory[key] or {}
        local day = math.floor(now / 86400)
        local dayRecord
        for _, entry in ipairs(daily) do
            if tonumber(entry.d) == day then dayRecord = entry break end
        end
        local dayPrice = tonumber(stats and (stats.median or stats.trimmedMean) or result.minPrice)
        if dayPrice and dayPrice > 0 then
            if dayRecord then
                local scans = tonumber(dayRecord.n) or 0
                dayRecord.p = math.floor(((tonumber(dayRecord.p) or dayPrice) * scans + dayPrice) / (scans + 1) + 0.5)
                dayRecord.q = math.max(tonumber(dayRecord.q) or 0, tonumber(result.totalQuantity) or 0)
                dayRecord.s = math.max(tonumber(dayRecord.s) or 0, stats and stats.sampleCount or 0)
                dayRecord.n = scans + 1
                dayRecord.t = now
            else
                table.insert(daily, {
                    d = day,
                    t = now,
                    p = dayPrice,
                    q = result.totalQuantity or 0,
                    s = stats and stats.sampleCount or 0,
                    n = 1,
                })
            end
            table.sort(daily, function(a, b) return (tonumber(a.d) or 0) < (tonumber(b.d) or 0) end)
            local dayLimit = tonumber(AHT.DB.settings.marketDayLimit) or 30
            while #daily > dayLimit do table.remove(daily, 1) end
            AHT.DB.dailyHistory[key] = daily
        end
    end
    self:Save()
    return record
end

function AHT.Store:Average(key)
    if not self:EnsureLoaded() then return nil end
    local history = AHT.DB.history[key]
    if not history or #history == 0 then return nil end
    local total = 0
    for _, entry in ipairs(history) do total = total + (entry.p or 0) end
    return math.floor(total / #history)
end

function AHT.Store:WeightedAverage(key)
    if not self:EnsureLoaded() then return nil end
    local history = AHT.DB.history[key]
    if not history or #history == 0 then return nil end
    local weightedTotal, weight = 0, 0
    local simpleTotal, samples = 0, 0
    for _, entry in ipairs(history) do
        local price = tonumber(entry.p)
        local quantity = tonumber(entry.q) or 0
        if price and price > 0 then
            simpleTotal = simpleTotal + price
            samples = samples + 1
            if quantity > 0 then
                weightedTotal = weightedTotal + price * quantity
                weight = weight + quantity
            end
        end
    end
    if weight > 0 then return math.floor(weightedTotal / weight) end
    if samples > 0 then return math.floor(simpleTotal / samples) end
    return nil
end

function AHT.Store:RecencyAverage(itemID, itemKey)
    if not self:EnsureLoaded() then return nil, 0 end
    local key = self:MarketKey(itemID, itemKey)
    local history = key and AHT.DB.history[key]
    if (not history or #history == 0) and itemID and AHT.DB.byItemID then
        local fallbackKey = AHT.DB.byItemID[tostring(itemID)]
        history = fallbackKey and AHT.DB.history[fallbackKey]
    end
    if not history or #history == 0 then return nil, 0 end

    local now = AHT:Now() or time()
    local halfLife = tonumber(AHT.DB.settings.averageHalfLifeSeconds) or 604800
    halfLife = math.max(1, halfLife)
    local weightedTotal, weight, samples = 0, 0, 0
    for _, entry in ipairs(history) do
        local price = tonumber(entry.p)
        if price and price > 0 then
            local timestamp = tonumber(entry.t) or now
            local age = math.max(0, now - timestamp)
            local influence = 2 ^ (-age / halfLife)
            weightedTotal = weightedTotal + price * influence
            weight = weight + influence
            samples = samples + 1
        end
    end
    if weight == 0 then return nil, 0 end
    return math.floor(weightedTotal / weight + 0.5), samples
end

function AHT.Store:GetPriceChange(itemID, itemKey)
    if not self:EnsureLoaded() then return nil, nil end
    local key = self:MarketKey(itemID, itemKey)
    local history = key and AHT.DB.history[key]
    if (not history or #history == 0) and itemID and AHT.DB.byItemID then
        local fallbackKey = AHT.DB.byItemID[tostring(itemID)]
        key = fallbackKey or key
        history = fallbackKey and AHT.DB.history[fallbackKey]
    end
    if not history or #history < 2 then return nil, nil end
    local latest = tonumber(history[#history].p)
    local previous = tonumber(history[#history - 1].p)
    if not latest or not previous or previous <= 0 then return nil, previous end
    return (latest / previous - 1) * 100, previous
end

function AHT.Store:RobustMarketValue(itemID, itemKey)
    if not self:EnsureLoaded() then return nil, 0 end
    local key = self:MarketKey(itemID, itemKey)
    local daily = key and AHT.DB.dailyHistory[key]
    if (not daily or #daily == 0) and itemID and AHT.DB.byItemID then
        local fallbackKey = AHT.DB.byItemID[tostring(itemID)]
        key = fallbackKey or key
        daily = fallbackKey and AHT.DB.dailyHistory[fallbackKey]
    end

    local now = AHT:Now() or time()
    local halfLife = tonumber(AHT.DB.settings.averageHalfLifeSeconds) or 604800
    halfLife = math.max(1, halfLife)
    local weightedTotal, totalWeight, days = 0, 0, 0
    for _, entry in ipairs(daily or {}) do
        local price = tonumber(entry.p)
        if price and price > 0 then
            local age = math.max(0, now - (tonumber(entry.t) or now))
            local freshness = 2 ^ (-age / halfLife)
            local sampleWeight = math.min(tonumber(entry.s) or 1, 10)
            local weight = freshness * (0.75 + sampleWeight * 0.25)
            weightedTotal = weightedTotal + price * weight
            totalWeight = totalWeight + weight
            days = days + 1
        end
    end
    if totalWeight > 0 then return math.floor(weightedTotal / totalWeight + 0.5), days end

    local record = key and AHT.DB.market[key]
    if record and record.marketValue then return record.marketValue, 1 end
    local fallback, samples = self:RecencyAverage(itemID, itemKey)
    return fallback, samples or 0
end

function AHT.Store:GetMarketSnapshot(itemID, itemKey)
    local record, key = self:Get(itemID, itemKey)
    if not record and itemID then record, key = self:GetByItemID(itemID) end
    if not record then return AHT.Commerce and AHT.Commerce:ExternalPrice(itemID) or nil end
    local marketValue, marketSamples = self:RobustMarketValue(itemID, itemKey)
    local averagePrice, scanSamples = self:RecencyAverage(itemID, itemKey)
    local currentPrice = tonumber(record.minPrice)
    local priceChangePercent, previousPrice = self:GetPriceChange(itemID, itemKey)
    local trendPercent
    if currentPrice and marketValue and marketValue > 0 then
        trendPercent = (currentPrice / marketValue - 1) * 100
    end
    return {
        key = key,
        itemID = record.itemID or itemID,
        itemKey = record.itemKey or itemKey,
        name = record.name,
        kind = record.kind,
        currentPrice = currentPrice,
        marketValue = marketValue,
        averagePrice = averagePrice,
        medianPrice = tonumber(record.medianPrice),
        p25 = tonumber(record.p25),
        p75 = tonumber(record.p75),
        trendPercent = trendPercent,
        priceChangePercent = priceChangePercent,
        previousPrice = previousPrice,
        totalQuantity = tonumber(record.totalQuantity) or 0,
        listingCount = tonumber(record.listingCount),
        source = record.source or "legacy",
        distributionAt = record.distributionAt,
        distributionAge = record.distributionAt and math.max(0, AHT:Now() - record.distributionAt),
        marketSamples = marketSamples or 0,
        scanSamples = scanSamples or 0,
        priceSampleCount = tonumber(record.priceSampleCount) or 0,
        updatedAt = tonumber(record.updatedAt),
    }
end

function AHT.Store:IsDeal(key, currentPrice)
    if not self:EnsureLoaded() then return false end
    local record = key and AHT.DB.market[key]
    local marketValue, samples = record and self:RobustMarketValue(record.itemID, record.itemKey)
    local _, scanSamples = record and self:RecencyAverage(record.itemID, record.itemKey)
    samples = math.max(samples or 0, scanSamples or 0)
    local threshold = (tonumber(AHT.DB.settings.dealThresholdPercent) or 20) / 100
    local minimum = tonumber(AHT.DB.settings.minMarketSamples) or 2
    return marketValue and currentPrice and samples >= minimum and currentPrice < marketValue * (1 - threshold)
end

function AHT.Store:AddMaterial(itemID, name)
    if not self:EnsureLoaded() then return false end
    AHT.DB.materials = AHT.DB.materials or {}
    AHT.DB.materials[tostring(itemID)] = {
        itemID = itemID,
        name = name or tostring(itemID),
        enabled = true,
    }
    self:Save()
    return true
end

function AHT.Store:RemoveMaterial(itemID)
    if not self:EnsureLoaded() then return false end
    AHT.DB.materials = AHT.DB.materials or {}
    AHT.DB.materials[tostring(itemID)] = nil
    if AHT.DB.ui and AHT.DB.ui.watchScanSelection then
        AHT.DB.ui.watchScanSelection[tostring(itemID)] = nil
    end
    self:Save()
    return true
end
