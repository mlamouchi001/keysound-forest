--!strict
-- Rebirth shop: buys items with in-game coins. The items themselves live in
-- the player's BACKPACK as Tools (ToolService); effects are validated there.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Remotes = require(ReplicatedStorage.Shared.Remotes)

local DataService = require(script.Parent.DataService)
local ToolService = require(script.Parent.ToolService)

local MAX_ITEM_ID_LENGTH = 64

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

function ShopService.Init()
    Remotes.BuyRebirthItem.OnServerEvent:Connect(onBuyRebirthItem)
end

function ShopService.Start() end

return ShopService
