--!strict
-- Owns the "key in hand" state. A carried key lives ONLY in this server-side
-- registry (never in the profile) until it is banked in a base — that is the
-- anti-duplication invariant. Milestone 4 adds hits, drops, pickups and theft.

local Players = game:GetService("Players")
local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Types = require(ReplicatedStorage.Shared.Types)

local TheRarestClaim = require(script.Parent.Parent.Lib.TheRarestClaim)

export type CarriedKey = {
    instanceId: string,
    keyId: string,
    tool: Tool,
}

local carried: { [Player]: CarriedKey } = {}

local CarryService = {}

--------------------------------------------------------------------------------
-- Tool building
--------------------------------------------------------------------------------

local function buildKeyTool(keyDef: Types.KeyDef, instanceId: string): Tool
    local rarity = Config.RarityByName[keyDef.rarity]

    local tool = Instance.new("Tool")
    tool.Name = keyDef.name
    tool.RequiresHandle = true
    tool.CanBeDropped = false -- dropping is server-decided only (on hit)
    tool:SetAttribute("InstanceId", instanceId)
    tool:SetAttribute("KeyId", keyDef.keyId)
    tool:SetAttribute("Rarity", keyDef.rarity)

    local handle = Instance.new("Part")
    handle.Name = "Handle"
    handle.Size = Vector3.new(2, 0.8, 2)
    handle.Color = rarity.color
    handle.Material = if rarity.order >= 6 then Enum.Material.Neon else Enum.Material.SmoothPlastic
    handle.Parent = tool

    return tool
end

--------------------------------------------------------------------------------
-- Public API
--------------------------------------------------------------------------------

function CarryService.IsCarrying(player: Player): boolean
    return carried[player] ~= nil
end

function CarryService.PeekCarried(player: Player): CarriedKey?
    return carried[player]
end

-- Put a key in the player's hand. instanceId is generated here for brand-new
-- keys (forest purchase) or passed through for keys taken out of a base (theft).
-- Returns false if the player's hands are full.
function CarryService.Give(player: Player, keyId: string, existingInstanceId: string?): boolean
    if carried[player] ~= nil then
        return false -- Config.CARRY.MaxCarried == 1
    end
    local keyDef = Config.SOUNDS[keyId]
    if keyDef == nil then
        return false
    end

    local instanceId = existingInstanceId or HttpService:GenerateGUID(false)
    local tool = buildKeyTool(keyDef, instanceId)
    carried[player] = { instanceId = instanceId, keyId = keyId, tool = tool }

    local character = player.Character
    local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
    if character ~= nil and humanoid ~= nil and humanoid.Health > 0 then
        tool.Parent = character
    else
        tool.Parent = player:FindFirstChildOfClass("Backpack")
    end
    return true
end

-- Remove the carried key from the player's hands and return it (bank deposit,
-- forced drop). The caller decides what the key becomes next.
function CarryService.TakeCarried(player: Player): CarriedKey?
    local entry = carried[player]
    if entry == nil then
        return nil
    end
    carried[player] = nil
    if entry.tool.Parent ~= nil then
        entry.tool:Destroy()
    end
    return entry
end

--------------------------------------------------------------------------------
-- Lifecycle
--------------------------------------------------------------------------------

function CarryService.Init()
    Players.PlayerRemoving:Connect(function(player)
        local entry = carried[player]
        if entry == nil then
            return
        end
        carried[player] = nil
        -- A carried key is not persisted: leaving the server destroys it.
        -- TheRarest is the exception — free the global claim so the single
        -- copy can respawn somewhere in the world.
        if entry.keyId == "key_therarest" then
            task.spawn(TheRarestClaim.Release)
        end
    end)
end

function CarryService.Start() end

return CarryService
