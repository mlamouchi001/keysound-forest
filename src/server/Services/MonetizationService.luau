--!strict
-- MarketplaceService skeleton. Products are defined in Config.PRODUCTS with
-- PLACEHOLDER_PRODUCT_ID until they exist on the Creator Dashboard (TODO.md).
--
-- ProcessReceipt is IDEMPOTENT: Roblox may call it several times for the same
-- purchase (retry after crash/timeout). The ledger is profile.Data
-- .ProcessedReceipts[PurchaseId]; grant + ledger write happen in one
-- synchronous block, a save is scheduled, and only then is PurchaseGranted
-- returned. Never grant before the profile can persist the receipt.

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Types = require(ReplicatedStorage.Shared.Types)

local DataService = require(script.Parent.DataService)

local MonetizationService = {}

local function findProduct(productId: number): Types.ProductDef?
    for _, productDef in Config.PRODUCTS do
        if productDef.productId == productId and productDef.productId ~= 0 then
            return productDef
        end
    end
    return nil
end

local function processReceipt(receiptInfo: { [string]: any }): Enum.ProductPurchaseDecision
    local player = Players:GetPlayerByUserId(receiptInfo.PlayerId)
    if player == nil then
        -- Player left: Roblox will call again next time they join
        return Enum.ProductPurchaseDecision.NotProcessedYet
    end

    local data = DataService.GetData(player)
    if data == nil then
        -- Profile session not active yet: retry later, never grant blind
        return Enum.ProductPurchaseDecision.NotProcessedYet
    end

    local purchaseId = tostring(receiptInfo.PurchaseId)
    if data.ProcessedReceipts[purchaseId] == true then
        -- Already granted on a previous call: acknowledge, do NOT re-grant
        return Enum.ProductPurchaseDecision.PurchaseGranted
    end

    local productDef = findProduct(receiptInfo.ProductId)
    if productDef == nil then
        -- Unknown/placeholder product: keep retrying so nothing is lost once
        -- the real product ids are filled in (see TODO.md)
        warn(`[MonetizationService] Unknown ProductId {receiptInfo.ProductId} — fill Config.PRODUCTS`)
        return Enum.ProductPurchaseDecision.NotProcessedYet
    end

    -- Grant + ledger in one synchronous block (idempotency), then persist
    data.Coins += productDef.grantCoins
    data.ProcessedReceipts[purchaseId] = true
    DataService.ForceSave(player)
    DataService.Replicate(player)
    Remotes.Notify:FireClient(player, { kind = "Success", message = `+{productDef.grantCoins} coins — thank you!` })

    return Enum.ProductPurchaseDecision.PurchaseGranted
end

function MonetizationService.Init()
    MarketplaceService.ProcessReceipt = processReceipt
end

function MonetizationService.Start() end

return MonetizationService
