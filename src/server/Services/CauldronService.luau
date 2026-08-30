--!strict
-- FREE-FORM fusion machine. The player loads ANY 2-5 stored keys; their
-- combined value decides the output rarity (Config.GetFusionOutputRarity),
-- and a random key of that tier comes out. Inputs are consumed atomically
-- BEFORE the output is created, in one synchronous block — no duplication
-- window. TheRarest can never be produced (globally unique).

local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Types = require(ReplicatedStorage.Shared.Types)

local BaseService = require(script.Parent.BaseService)
local DataService = require(script.Parent.DataService)

local DISTANCE_TOLERANCE = 1.5
local MAX_INSTANCE_ID_LENGTH = 64

local rng = Random.new()

local CauldronService = {}

local function notify(player: Player, kind: string, message: string)
    Remotes.Notify:FireClient(player, { kind = kind, message = message })
end

-- Every base holds a fuse machine part named "Cauldron" (BaseService); fusing
-- works next to any of them.
local function nearestCauldronDistance(position: Vector3): number
    local best = math.huge
    local basesFolder = Workspace:FindFirstChild("Bases")
    if basesFolder ~= nil then
        for _, descendant in basesFolder:GetDescendants() do
            if descendant.Name == "Cauldron" and descendant:IsA("BasePart") then
                best = math.min(best, (position - descendant.Position).Magnitude)
            end
        end
    end
    return best
end

-- A random catalog key of the given rarity (TheRarest is unreachable by the
-- rarity cap, so it can never come out of the machine)
local function pickOutputKey(rarityName: Types.RarityName): Types.KeyDef?
    local candidates: { Types.KeyDef } = {}
    for _, keyDef in Config.SOUNDS do
        if keyDef.rarity == rarityName and keyDef.soundOnly ~= true then
            table.insert(candidates, keyDef)
        end
    end
    if #candidates == 0 then
        return nil
    end
    return candidates[rng:NextInteger(1, #candidates)]
end

-- FuseRecipe(inputInstanceIds: {string}) — hostile payload.
local function onFuseRecipe(player: Player, inputInstanceIds: unknown)
    -- 1. Types and bounds
    if typeof(inputInstanceIds) ~= "table" then
        return
    end
    local inputs = inputInstanceIds :: { unknown }
    if #inputs < Config.FUSION.MinKeys or #inputs > Config.FUSION.MaxKeys then
        return
    end
    local seen: { [string]: boolean } = {}
    local instanceIds: { string } = {}
    for _, value in inputs do
        if typeof(value) ~= "string" or #value > MAX_INSTANCE_ID_LENGTH or seen[value] then
            return -- wrong type or duplicated instanceId (hostile)
        end
        seen[value] = true
        table.insert(instanceIds, value)
    end

    -- 2. Player state
    local data = DataService.GetData(player)
    if data == nil then
        return
    end

    -- 3. Server-side distance to the nearest machine
    local character = player.Character
    local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
    if root == nil or not root:IsA("BasePart") then
        return
    end
    if nearestCauldronDistance(root.Position) > Config.CAULDRON.InteractRange * DISTANCE_TOLERANCE then
        notify(player, "Error", "Approche-toi de ta machine de fusion.")
        return
    end

    -- 4. Ownership + combined value (server-computed, never client input)
    local totalValue = 0
    for _, instanceId in instanceIds do
        local keyInstance = data.Keys[instanceId]
        if keyInstance == nil then
            return -- not owned (hostile or stale request)
        end
        local keyDef = Config.SOUNDS[keyInstance.keyId]
        if keyDef == nil then
            return
        end
        totalValue += math.floor(
            Config.RarityByName[keyDef.rarity].basePrice * Config.GetMutationMultiplier(keyInstance.mutation)
        )
    end

    local outputRarity = Config.GetFusionOutputRarity(totalValue, data.Rebirths)
    local outputDef = pickOutputKey(outputRarity.name)
    if outputDef == nil then
        return
    end

    -- 5. Commit — synchronous, inputs removed BEFORE the output exists.
    for _, instanceId in instanceIds do
        data.Keys[instanceId] = nil
        if data.EquippedInstanceId == instanceId then
            data.EquippedInstanceId = nil
        end
    end
    local outputInstanceId = HttpService:GenerateGUID(false)
    data.Keys[outputInstanceId] = {
        instanceId = outputInstanceId,
        keyId = outputDef.keyId,
        obtainedAt = os.time(),
        letter = string.char(rng:NextInteger(65, 90)),
    }
    data.Stats.Fusions += 1

    BaseService.SyncDisplays(player)
    DataService.Replicate(player)
    notify(player, "Success", `La machine a forgé {outputDef.name} ({outputRarity.name}) !`)
end

function CauldronService.Init()
    Remotes.FuseRecipe.OnServerEvent:Connect(onFuseRecipe)
end

function CauldronService.Start() end

return CauldronService
