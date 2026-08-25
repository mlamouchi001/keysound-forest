--!strict
-- Fusion cauldron. Recipes live in Config and are gated by rebirth tier.
-- Inputs are STORED keys (in the profile); they are consumed atomically BEFORE
-- the output is created, in one synchronous block — no duplication window.

local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)
local Remotes = require(ReplicatedStorage.Shared.Remotes)

local BaseService = require(script.Parent.BaseService)
local DataService = require(script.Parent.DataService)

local DISTANCE_TOLERANCE = 1.5
local MAX_INSTANCE_ID_LENGTH = 64

local cauldronPart: Part

local CauldronService = {}

local function notify(player: Player, kind: string, message: string)
    Remotes.Notify:FireClient(player, { kind = kind, message = message })
end

-- Every base also holds a "Cauldron" part (BaseService); fusing works next to
-- any of them
local function nearestCauldronDistance(position: Vector3): number
    local best = (position - cauldronPart.Position).Magnitude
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

-- FuseRecipe(recipeId: string, inputInstanceIds: {string}) — hostile payload.
local function onFuseRecipe(player: Player, recipeId: unknown, inputInstanceIds: unknown)
    -- 1. Types and bounds
    if typeof(recipeId) ~= "string" then
        return
    end
    local recipe = Config.RecipeById[recipeId]
    if recipe == nil then
        return
    end
    if typeof(inputInstanceIds) ~= "table" then
        return
    end
    local inputs = inputInstanceIds :: { unknown }
    if #inputs ~= #recipe.inputRarities then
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
    if data.Rebirths < recipe.requiredRebirth then
        notify(player, "Error", `This recipe unlocks at rebirth {recipe.requiredRebirth}.`)
        return
    end

    -- 3. Server-side distance to the NEAREST cauldron (central or in a base)
    local character = player.Character
    local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
    if root == nil or not root:IsA("BasePart") then
        return
    end
    if nearestCauldronDistance(root.Position) > Config.CAULDRON.InteractRange * DISTANCE_TOLERANCE then
        notify(player, "Error", "Get closer to a cauldron.")
        return
    end

    -- 4. Ownership + exact rarity multiset match
    local needed: { [string]: number } = {}
    for _, rarityName in recipe.inputRarities do
        needed[rarityName] = (needed[rarityName] or 0) + 1
    end
    for _, instanceId in instanceIds do
        local keyInstance = data.Keys[instanceId]
        if keyInstance == nil then
            return -- not owned
        end
        local keyDef = Config.SOUNDS[keyInstance.keyId]
        if keyDef == nil then
            return
        end
        local remaining = needed[keyDef.rarity]
        if remaining == nil or remaining <= 0 then
            notify(player, "Error", "Those keys don't match the recipe.")
            return
        end
        needed[keyDef.rarity] = remaining - 1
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
        keyId = recipe.outputKeyId,
        obtainedAt = os.time(),
    }
    data.DiscoveredRecipes[recipe.id] = true
    data.Stats.Fusions += 1

    BaseService.SyncDisplays(player)
    DataService.Replicate(player)
    notify(player, "Success", `The cauldron forged {Config.SOUNDS[recipe.outputKeyId].name}!`)
end

function CauldronService.Init()
    -- World anchor for the cauldron, at the heart of the forest
    cauldronPart = Instance.new("Part")
    cauldronPart.Name = "Cauldron"
    cauldronPart.Shape = Enum.PartType.Cylinder
    cauldronPart.Size = Vector3.new(6, 10, 10)
    cauldronPart.CFrame = CFrame.new(0, 3, 0) * CFrame.Angles(0, 0, math.pi / 2)
    cauldronPart.Color = Color3.fromRGB(40, 40, 45)
    cauldronPart.Material = Enum.Material.Metal
    cauldronPart.Anchored = true
    cauldronPart.Parent = Workspace

    -- Triggering the prompt opens the fusion menu client-side (CauldronUI)
    local prompt = Instance.new("ProximityPrompt")
    prompt.ActionText = "Fuse keys"
    prompt.ObjectText = "Cauldron"
    prompt.MaxActivationDistance = Config.CAULDRON.InteractRange
    prompt.RequiresLineOfSight = false
    prompt.Parent = cauldronPart

    Remotes.FuseRecipe.OnServerEvent:Connect(onFuseRecipe)
end

function CauldronService.Start() end

function CauldronService.GetCauldronPosition(): Vector3
    return cauldronPart.Position
end

return CauldronService
