--!strict
-- Rebirth shop: buys items with in-game coins. The items themselves live in
-- the player's BACKPACK as Tools (ToolService); effects are validated there.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Remotes = require(ReplicatedStorage.Shared.Remotes)

local TheRarestClaim = require(script.Parent.Parent.Lib.TheRarestClaim)
local BaseService = require(script.Parent.BaseService)
local DataService = require(script.Parent.DataService)
local ToolService = require(script.Parent.ToolService)

local MAX_ITEM_ID_LENGTH = 64
local SELL_COOLDOWN = 0.3

local sellLastUse: { [number]: number } = {}

local ShopService = {}

local function notify(player: Player, kind: string, message: string)
    Remotes.Notify:FireClient(player, { kind = kind, message = message })
end

-- BuyRebirthItem(itemId: string) — hostile payload.
local function onBuyRebirthItem(player: Player, itemId: unknown)
    if typeof(itemId) ~= "string" or #itemId > MAX_ITEM_ID_LENGTH then
        return
    end
    local itemDef = Config.RebirthItemById[itemId]
    if itemDef == nil then
        return
    end
    local data = DataService.GetData(player)
    if data == nil then
        return
    end
    if data.Rebirths < itemDef.requiredRebirth then
        notify(player, "Error", `{itemDef.name} unlocks at rebirth {itemDef.requiredRebirth}.`)
        return
    end
    if data.RebirthItems[itemId] == true then
        notify(player, "Info", "You already own this item.")
        return
    end
    if data.Coins < itemDef.price then
        notify(player, "Error", `Not enough coins ({itemDef.price} needed).`)
        return
    end

    -- Commit: synchronous deduction + grant, then the Tool appears instantly
    data.Coins -= itemDef.price
    data.RebirthItems[itemId] = true
    ToolService.Refresh(player)
    DataService.Replicate(player)
    notify(player, "Success", `You bought {itemDef.name}! Check your backpack.`)
end

-- SellKey(instanceId: string) — hostile payload. The key leaves the profile
-- BEFORE the coins are credited (no state where both exist).
local function onSellKey(player: Player, instanceId: unknown)
    if typeof(instanceId) ~= "string" or #instanceId > MAX_ITEM_ID_LENGTH then
        return
    end
    local now = os.clock()
    if now - (sellLastUse[player.UserId] or 0) < SELL_COOLDOWN then
        return
    end
    sellLastUse[player.UserId] = now

    local data = DataService.GetData(player)
    if data == nil then
        return
    end
    local keyInstance = data.Keys[instanceId]
    if keyInstance == nil then
        return -- not owned (hostile or stale request)
    end
    local keyDef = Config.SOUNDS[keyInstance.keyId]
    if keyDef == nil then
        return
    end
    local rarity = Config.RarityByName[keyDef.rarity]
    local price =
        math.floor(rarity.basePrice * Config.GetMutationMultiplier(keyInstance.mutation) * Config.ECONOMY.SellRatio)

    data.Keys[instanceId] = nil
    if data.EquippedInstanceId == instanceId then
        data.EquippedInstanceId = nil -- the attribute tick unequips the sound
    end
    data.Coins += price

    -- The unique copy is destroyed: any server may spawn it again
    if keyDef.rarity == "TheRarest" then
        task.spawn(TheRarestClaim.Release)
    end

    BaseService.SyncDisplays(player)
    DataService.Replicate(player)
    notify(player, "Success", `{keyDef.name} vendue pour 💰 {price}.`)
end

function ShopService.Init()
    Remotes.BuyRebirthItem.OnServerEvent:Connect(onBuyRebirthItem)
    Remotes.SellKey.OnServerEvent:Connect(onSellKey)
end

function ShopService.Start() end

return ShopService
