--!strict
-- Rebirth shop: buys items with in-game coins and implements the server-side
-- effects (cape invisibility state, sniper long-range hit). X-ray and detectors
-- are pure client rendering gated by ownership (no server advantage involved).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)
local Remotes = require(ReplicatedStorage.Shared.Remotes)

local CarryService = require(script.Parent.CarryService)
local DataService = require(script.Parent.DataService)

local MAX_ITEM_ID_LENGTH = 64
local INVISIBLE_ATTRIBUTE = "InvisibleUntil" -- replicated character attribute

local capeLastUse: { [number]: number } = {}
local sniperLastUse: { [number]: number } = {}

local ShopService = {}

local function notify(player: Player, kind: string, message: string)
    Remotes.Notify:FireClient(player, { kind = kind, message = message })
end

local function ownsItem(player: Player, itemId: string): boolean
    local data = DataService.GetData(player)
    return data ~= nil and data.RebirthItems[itemId] == true
end

--------------------------------------------------------------------------------
-- Purchases
--------------------------------------------------------------------------------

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

    -- Commit: synchronous deduction + grant
    data.Coins -= itemDef.price
    data.RebirthItems[itemId] = true
    DataService.Replicate(player)
    notify(player, "Success", `You bought {itemDef.name}!`)
end

--------------------------------------------------------------------------------
-- Cape: temporary invisibility, replicated as a character attribute.
-- Other clients render the transparency locally (src/client/RebirthEffects.luau).
--------------------------------------------------------------------------------

-- UseCape(): no payload.
local function onUseCape(player: Player)
    if not ownsItem(player, "cape") then
        return
    end
    local now = os.clock()
    local last = capeLastUse[player.UserId]
    if last ~= nil and now - last < Config.CAPE.Cooldown then
        notify(player, "Error", `Cape on cooldown for {math.ceil(Config.CAPE.Cooldown - (now - last))}s.`)
        return
    end
    local character = player.Character
    if character == nil then
        return
    end
    capeLastUse[player.UserId] = now
    character:SetAttribute(INVISIBLE_ATTRIBUTE, Workspace:GetServerTimeNow() + Config.CAPE.Duration)
    notify(player, "Success", `Invisible for {Config.CAPE.Duration}s!`)
end

--------------------------------------------------------------------------------
-- Sniper: long-range hit that makes a carrier drop their key.
--------------------------------------------------------------------------------

-- SniperShot(targetUserId: number) — hostile payload.
local function onSniperShot(player: Player, targetUserId: unknown)
    if typeof(targetUserId) ~= "number" or targetUserId ~= targetUserId or targetUserId % 1 ~= 0 then
        return
    end
    if not ownsItem(player, "sniper") then
        return
    end
    local now = os.clock()
    local last = sniperLastUse[player.UserId]
    if last ~= nil and now - last < Config.SNIPER.Cooldown then
        return
    end

    local target = Players:GetPlayerByUserId(targetUserId)
    if target == nil or target == player then
        return
    end
    if not CarryService.IsCarrying(target) then
        return
    end

    -- Server-side range check with server positions
    local shooterCharacter = player.Character
    local targetCharacter = target.Character
    local shooterRoot = if shooterCharacter then shooterCharacter:FindFirstChild("HumanoidRootPart") else nil
    local targetRoot = if targetCharacter then targetCharacter:FindFirstChild("HumanoidRootPart") else nil
    if shooterRoot == nil or targetRoot == nil then
        return
    end
    if not shooterRoot:IsA("BasePart") or not targetRoot:IsA("BasePart") then
        return
    end
    if (shooterRoot.Position - targetRoot.Position).Magnitude > Config.SNIPER.Range then
        return
    end

    sniperLastUse[player.UserId] = now
    if CarryService.ForceDrop(target) then
        notify(player, "Success", `Sniped {target.DisplayName}'s key!`)
    end
end

--------------------------------------------------------------------------------
-- Lifecycle
--------------------------------------------------------------------------------

function ShopService.Init()
    Remotes.BuyRebirthItem.OnServerEvent:Connect(onBuyRebirthItem)
    Remotes.UseCape.OnServerEvent:Connect(onUseCape)
    Remotes.SniperShot.OnServerEvent:Connect(onSniperShot)

    Players.PlayerRemoving:Connect(function(player)
        capeLastUse[player.UserId] = nil
        sniperLastUse[player.UserId] = nil
    end)
end

function ShopService.Start() end

return ShopService
