$ErrorActionPreference = "Stop"

$addonRoot = Split-Path -Parent $PSScriptRoot
$tocPath = Join-Path $addonRoot "WOW4E_AH_Trader.toc"
$luaFiles = @(Get-ChildItem $addonRoot -Filter "*.lua" -File)
$tocEntries = @(Get-Content $tocPath | Where-Object { $_ -and -not $_.StartsWith("#") })
$errors = [System.Collections.Generic.List[string]]::new()

foreach ($entry in $tocEntries) {
    if (-not (Test-Path (Join-Path $addonRoot $entry))) {
        $errors.Add("TOC-Datei fehlt: $entry")
    }
}

$source = ($luaFiles | ForEach-Object { Get-Content $_.FullName -Raw }) -join "`n"
$tocVersion = (Get-Content $tocPath | Where-Object { $_ -like "## Version:*" } | Select-Object -First 1) -replace '^## Version:\s*', ''
$coreSource = Get-Content (Join-Path $addonRoot "Core.lua") -Raw
$coreVersion = [regex]::Match($coreSource, 'AHT\.VERSION\s*=\s*"([^"]+)"').Groups[1].Value
if (-not $tocVersion -or $tocVersion -ne $coreVersion) {
    $errors.Add("Versionsabweichung: TOC=$tocVersion Core=$coreVersion")
}
$legacySymbols = @(
    "QueryAuctionItems",
    "GetNumAuctionItems",
    "GetAuctionItemInfo",
    "AuctionFrame",
    "AuctionSellItemButton"
)
foreach ($symbol in $legacySymbols) {
    if ($source.Contains($symbol)) {
        $errors.Add("Legacy-AH-Symbol gefunden: $symbol")
    }
}

$requiredSnippets = @(
    "C_AuctionHouse.SendSearchQuery",
    "C_AuctionHouse.GetItemSearchResultInfo",
    "C_AuctionHouse.GetCommoditySearchResultInfo",
    "C_AuctionHouse.StartCommoditiesPurchase",
    "C_AuctionHouse.ConfirmCommoditiesPurchase",
    "function AHT.Store:EnsureLoaded",
    "function AHT.Store:CreateNew",
    "canonicalDB = nil",
    "WOW4E_AHT_DB = self.canonicalDB",
    "function AHT.Buyer:StartPendingPurchase",
    'self.pending.state = "ready_to_buy"',
    'pending.state = "awaiting_completion"',
    "AHT.Inventory:GetCount",
    "BANKFRAME_OPENED",
    "AHT.Production:CreateOrder",
    "AHT.Production:GetReserved",
    "AHT.Production:PreviewOrder",
    "function AHT.Commerce:GetVendorInfo",
    "function AHT.Commerce:CaptureMerchantItems",
    '"MERCHANT_SHOW"',
    '"vendor_required"',
    '"vendor_purchase_required"',
    'order.status = "awaiting_purchase"',
    "AHT.Production:ConfirmCurrentCommodity",
    "ready_to_craft",
    "production.purchases",
    "GetBaseProfessionInfo",
    "GetTradeSkillLineForRecipe",
    "function AHT.UI:SetDetailHeight",
    "detailHeight = 152",
    "Detailbereich ziehen",
    "frame.barButtons = frame.barButtons or {}",
    "Scans an diesem Tag:",
    "CalculatePriceStats",
    "dailyHistory",
    "AHT.Opportunities:Build",
    "marketValue",
    "function AHT.UI:EnsureRows",
    "function AHT.UI:MatchesFilter",
    "self.moreMenu",
    "AHT.DB.ui.viewMode",
    'if type(WOW4E_AHT_DB) ~= "table"',
    "function AHT.UI:ShowDatabaseRecovery",
    "SetColorTexture(0, 0, 0, 1)",
    "function AHT.UI:RefreshDetail",
    "function AHT.UI:CycleProfessionFilter",
    "function AHT.UI:CycleOpportunityDirection",
    "function AHT.UI:CycleOpportunityMinimum",
    'self.watchButton = Button(self.frame, nil, "Beobachten", 112, 24)',
    'if sniping or (materials and self.marketFilter == "opportunities") then',
    'self.scanButton:SetText(recipes and "Rezepte scannen" or (materials or sniping) and "AH scannen" or "Items scannen")',
    "function AHT.Scanner:BuildSelectedWatchTargets",
    "watchScanSelection = {}",
    "function UI:SetVisibleWatchSelection(checked, clearAll)",
    'local source = (self.viewMode == "materials" or self.viewMode == "watched") and MATERIAL_COLUMNS',
    'local isWatched = self.viewMode == "watched" and result.itemID and result.isWatched',
    "function AHT.UI:GetRecipeMaterialScanSummary(result)",
    '{ key = "materialScanAt", label = "Zutaten-Scan", width = 120 }',
    "self.recipeSelectAllCheckbox = CreateFrame",
    "function UI:RefreshRecipeSelectionCheckbox()",
    "self:SetVisibleRecipeSelection(checked, not checked)",
    'elseif column.key == "materialScanAt" then',
    '"  AH zuletzt gescannt"',
    "function UI:SetVisibleRecipeSelection(checked, clearAll, allRecipes)",
    "elseif allRecipes then",
    'self.viewMode == "opportunities" and result.kind == "opportunity"',
    "result.side ~= self.opportunityDirection",
    "result.discount) or 0) < minimum",
    "function AHT.Scanner:BeginScanRun",
    "function AHT.Scanner:FinishScanRun",
    "GetAvailableItemSet",
    "marketFilter",
    "-- This is deliberately an upsert/delta sync.",
    "RememberProfession",
    "recipeIndex",
    "self:Save()",
    "database_missing",
    'Button(dialog, nil, "Erneut prüfen"',
    'function AHT.UI:ShowDatabaseRecovery(retryAttempted)',
    'WoW hat die SavedVariables-Tabelle weiterhin nicht geladen',
    'WoW lädt die Datei nur beim Start',
    "result.currentSalePrice = result.salePrice",
    "result.expectedSalePrice = result.currentSalePrice or result.marketSalePrice",
    "function AHT.UI:RequestItemName(itemID)",
    "function AHT.UI:OnItemInfoLoaded(itemID, success)",
    "C_Item.RequestLoadItemDataByID",
    '"GET_ITEM_INFO_RECEIVED"',
    '"ITEM_DATA_LOAD_RESULT"',
    'nameNeedsCache = name == nil',
    'label = "Marktwert"',
    "local function MakeDialogMovable(dialog)",
    "if self.actionDialog then self.actionDialog:Hide() end"
)
foreach ($snippet in $requiredSnippets) {
    if (-not $source.Contains($snippet)) {
        $errors.Add("Erforderlicher Vertrag fehlt: $snippet")
    }
}

if ($source.Contains("WOW4E_AHT_DB = AHT.DB")) {
    $errors.Add("Store darf die kanonische SavedVariables-Referenz nicht neu zuweisen")
}

if ($source.Contains("AHT.Capabilities = c")) {
    $errors.Add("Capabilities-Modul wird durch Probe-Ergebnis ersetzt")
}

$inventoryIndex = [Array]::IndexOf($tocEntries, "Inventory.lua")
$calculatorIndex = [Array]::IndexOf($tocEntries, "Calculator.lua")
$buyerIndex = [Array]::IndexOf($tocEntries, "Buyer.lua")
$productionIndex = [Array]::IndexOf($tocEntries, "Production.lua")
$uiIndex = [Array]::IndexOf($tocEntries, "UI.lua")
if ($inventoryIndex -lt 0 -or $inventoryIndex -gt $calculatorIndex) {
    $errors.Add("Inventory.lua muss vor Calculator.lua geladen werden")
}
if ($productionIndex -lt $buyerIndex -or $productionIndex -gt $uiIndex) {
    $errors.Add("Production.lua muss nach Buyer.lua und vor UI.lua geladen werden")
}

if ($errors.Count -gt 0) {
    $errors | ForEach-Object { Write-Error $_ }
    exit 1
}

Write-Output ("Source audit passed: {0} Lua-Dateien, {1} TOC-Einträge, Forever-AH- und Produktionsverträge vorhanden." -f $luaFiles.Count, $tocEntries.Count)
