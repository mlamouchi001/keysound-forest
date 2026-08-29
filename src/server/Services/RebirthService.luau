--!strict
-- Rebirth: pay the current cost, coins reset, permanent income multiplier and
-- tier unlocks (shop items + cauldron recipes are gated by data.Rebirths).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Remotes = require(ReplicatedStorage.Shared.Remotes)

local DataService = require(script.Parent.DataService)

local RebirthService = {}

local function notify(player: Player, kind: string, message: string)
    Remotes.Notify:FireClient(player, { kind = kind, message = message })
end

-- DoRebirth(): no payload. Coins are the only thing spent and reset; keys and
-- rebirth items are kept (see DECISIONS.md).
local function onDoRebirth(player: Player)
    local data = DataService.GetData(player)
    if data == nil then
        return
    end
    local cost = DataService.GetRebirthCost(data)
    if data.Coins < cost then
        notify(player, "Error", `Rebirth costs {cost} coins.`)
        return
    end

    data.Coins = Config.ECONOMY.StartingCoins
    data.Rebirths += 1
    DataService.Replicate(player)
    notify(
        player,
        "Success",
        `Rebirth {data.Rebirths}! Income x{DataService.GetIncomeMultiplier(data)} — new recipes and shop items unlocked.`
    )
    -- Server-wide celebration: everyone benefits from the improved spawn luck
    Remotes.Notify:FireAllClients({
        kind = "Info",
        message = `🌟 {player.DisplayName} a atteint la Renaissance {data.Rebirths} — la chance du serveur augmente !`,
    })
end

function RebirthService.Init()
    Remotes.DoRebirth.OnServerEvent:Connect(onDoRebirth)
end

function RebirthService.Start() end

return RebirthService
