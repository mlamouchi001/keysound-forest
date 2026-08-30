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
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Types = require(ReplicatedStorage.Shared.Types)

local DataService = require(script.Parent.DataService)

local MonetizationService = {}

--------------------------------------------------------------------------------
-- Game passes (Robux shop): ownership cache + live purchase grants
--------------------------------------------------------------------------------

-- ownedPasses[userId][passId] = true
local ownedPasses: { [number]: { [string]: boolean } } = {}
local passGrantedCallbacks: { (player: Player) -> () } = {}

function MonetizationService.OnPassGranted(callback: (player: Player) -> ())
    table.insert(passGrantedCallbacks, callback)
end

-- Authoritative ownership check (cached). FreeForTesting passes are granted
-- to everyone until real gamePassIds are configured (see TODO.md).
function MonetizationService.OwnsPass(player: Player, passId: string): boolean
    local passDef = Config.GamePassById[passId]
    if passDef == nil then
        return false
    end
    -- STUDIO ONLY: every pass is granted so paid features stay testable
    -- (multi-client test players are fake accounts that can never own one).
    -- Production servers always run the real ownership check below.
    if RunService:IsStudio() then
        return true
    end
    if passDef.FreeForTesting or passDef.gamePassId == 0 then
        return passDef.FreeForTesting
    end
    local owned = ownedPasses[player.UserId]
    return owned ~= nil and owned[passId] == true
end

local function fetchPasses(player: Player)
    local owned: { [string]: boolean } = {}
    for _, passDef in Config.GAMEPASSES do
        if passDef.gamePassId ~= 0 then
            local ok, result = pcall(function()
                return MarketplaceService:UserOwnsGamePassAsync(player.UserId, passDef.gamePassId)
            end)
            owned[passDef.id] = ok and result == true
        end
    end
    ownedPasses[player.UserId] = owned
    for _, callback in passGrantedCallbacks do
        task.spawn(callback, player)
    end
end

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

    Players.PlayerAdded:Connect(function(player)
        task.spawn(fetchPasses, player)
    end)
    for _, player in Players:GetPlayers() do
        task.spawn(fetchPasses, player)
    end
    Players.PlayerRemoving:Connect(function(player)
        ownedPasses[player.UserId] = nil
    end)

    -- Live grant when a pass is bought in-game
    MarketplaceService.PromptGamePassPurchaseFinished:Connect(
        function(player: Player, gamePassId: number, purchased: boolean)
            if not purchased then
                return
            end
            for _, passDef in Config.GAMEPASSES do
                if passDef.gamePassId == gamePassId then
                    local owned = ownedPasses[player.UserId] or {}
                    owned[passDef.id] = true
                    ownedPasses[player.UserId] = owned
                    Remotes.Notify:FireClient(
                        player,
                        { kind = "Success", message = `Merci ! {passDef.name} débloqué 🎉` }
                    )
                    for _, callback in passGrantedCallbacks do
                        task.spawn(callback, player)
                    end
                end
            end
        end
    )
end

function MonetizationService.Start() end

return MonetizationService
