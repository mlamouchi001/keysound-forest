--!strict
-- Spawns giant keyboard keys in the forest and sells them through
-- ProximityPrompts. All purchase validation is server-side; the prompt's
-- distance limit is a convenience, never the authority.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Types = require(ReplicatedStorage.Shared.Types)

local BaseLayout = require(script.Parent.Parent.Lib.BaseLayout)
local TheRarestClaim = require(script.Parent.Parent.Lib.TheRarestClaim)
local CarryService = require(script.Parent.CarryService)
local DataService = require(script.Parent.DataService)

local DISTANCE_TOLERANCE = 1.5 -- lag allowance multiplier over the prompt range

local rng = Random.new()
local keysFolder: Folder
local spawnPoints: { Vector3 } = {}

local KeySpawnService = {}

--------------------------------------------------------------------------------
-- Spawn points: Workspace/KeySpawns parts if present, procedural ring otherwise
--------------------------------------------------------------------------------

local function collectSpawnPoints()
    local container = Workspace:FindFirstChild("KeySpawns")
    if container ~= nil then
        for _, child in container:GetDescendants() do
            if child:IsA("BasePart") then
                table.insert(spawnPoints, child.Position + Vector3.new(0, child.Size.Y / 2 + 1, 0))
            end
        end
    end
    if #spawnPoints == 0 then
        -- No map yet: scatter points on the keyboard floor, never inside a base
        local spawnY = Config.MAP.KEYFLOOR.CapTopY + 0.5
        while #spawnPoints < Config.SPAWN.ProceduralPointCount do
            local angle = rng:NextNumber(0, 2 * math.pi)
            local radius = rng:NextNumber(20, Config.SPAWN.ProceduralRadius)
            local position = Vector3.new(math.cos(angle) * radius, spawnY, math.sin(angle) * radius)

            local insideBase = false
            for _, baseCFrame in BaseLayout.GetCFrames() do
                local offset = baseCFrame:PointToObjectSpace(position)
                if
                    math.abs(offset.X) <= Config.BASES.FootprintX / 2
                    and math.abs(offset.Z) <= Config.BASES.FootprintZ / 2
                then
                    insideBase = true
                    break
                end
            end
            if not insideBase and not BaseLayout.IsInAnyClaimZone(position, 3) then
                table.insert(spawnPoints, position)
            end
        end
    end
end

--------------------------------------------------------------------------------
-- Rarity roll
--------------------------------------------------------------------------------

-- Rebirth luck: Rare and above get heavier the more the server's best player
-- has rebirthed (the luck applies to world spawns, so everyone benefits)
local function effectiveWeight(rarity: Types.RarityDef): number
    if rarity.order >= 3 then
        return rarity.dropWeight * (1 + DataService.GetMaxRebirths() * Config.ECONOMY.LuckPerRebirth)
    end
    return rarity.dropWeight
end

local function totalDropWeight(): number
    local total = 0
    for _, rarity in Config.RARITIES do
        total += effectiveWeight(rarity)
    end
    return total
end

-- Spawn chance of a rarity as a display percentage (e.g. 57.9, 0.21),
-- luck-adjusted so labels reflect the live odds
local function rarityPercent(rarityName: Types.RarityName): string
    local percent = effectiveWeight(Config.RarityByName[rarityName]) / totalDropWeight() * 100
    if percent >= 1 then
        return string.format("%.1f%%", percent)
    end
    return string.format("%.2f%%", percent)
end

local function rollRarity(): Types.RarityName
    local total = totalDropWeight()
    local roll = rng:NextNumber(0, total)
    local cursor = 0
    for _, rarity in Config.RARITIES do
        cursor += effectiveWeight(rarity)
        if roll <= cursor then
            return rarity.name
        end
    end
    return "Common"
end

local function pickKeyDef(rarityName: Types.RarityName): Types.KeyDef?
    local candidates: { Types.KeyDef } = {}
    for _, keyDef in Config.SOUNDS do
        if keyDef.rarity == rarityName and keyDef.fusionOnly ~= true and keyDef.soundOnly ~= true then
            table.insert(candidates, keyDef)
        end
    end
    if #candidates == 0 then
        return nil
    end
    return candidates[rng:NextInteger(1, #candidates)]
end

--------------------------------------------------------------------------------
-- Purchase (ProximityPrompt.Triggered runs on the server)
--------------------------------------------------------------------------------

local function notify(player: Player, kind: string, message: string)
    Remotes.Notify:FireClient(player, { kind = kind, message = message })
end

local function onBuyTriggered(part: Part, player: Player)
    -- Re-entry guard: the handler is synchronous (no yields before Sold is set),
    -- so two prompts in the same frame cannot both pass this line.
    if part:GetAttribute("Sold") == true or part.Parent == nil then
        return
    end

    local data = DataService.GetData(player)
    if data == nil then
        notify(player, "Error", "Your data is still loading, try again in a moment.")
        return
    end

    -- Server-side distance check with real server positions
    local character = player.Character
    local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
    if root == nil or not root:IsA("BasePart") then
        return
    end
    if (root.Position - part.Position).Magnitude > Config.SPAWN.BuyPromptRange * DISTANCE_TOLERANCE then
        return
    end

    if CarryService.IsCarrying(player) then
        notify(player, "Error", "Your hands are full! Bank your key first.")
        return
    end

    local keyId = part:GetAttribute("KeyId")
    local price = part:GetAttribute("Price")
    if typeof(keyId) ~= "string" or typeof(price) ~= "number" then
        return
    end

    if data.Coins < price then
        notify(player, "Error", `Not enough coins ({price} needed).`)
        return
    end

    -- Commit: mark sold, deduct, hand over — all synchronous, no yields between.
    part:SetAttribute("Sold", true)
    data.Coins -= price
    data.Stats.KeysBought += 1
    local letter = part:GetAttribute("Letter")
    local mutation = part:GetAttribute("Mutation")
    if
        not CarryService.Give(
            player,
            keyId,
            nil,
            if typeof(letter) == "string" then letter else nil,
            nil,
            if typeof(mutation) == "string" then mutation else nil
        )
    then
        -- Should not happen (checked above); refund defensively.
        data.Coins += price
        data.Stats.KeysBought -= 1
        part:SetAttribute("Sold", nil)
        return
    end
    part:Destroy()
    DataService.Replicate(player)
    notify(player, "Success", `You bought {Config.SOUNDS[keyId].name}! Bring it to your base.`)
end

--------------------------------------------------------------------------------
-- World key creation
--------------------------------------------------------------------------------

local function spawnKey()
    if #keysFolder:GetChildren() >= Config.SPAWN.MaxKeysInWorld then
        return
    end

    local rarityName = rollRarity()
    if rarityName == "TheRarest" then
        -- Global uniqueness gate: only spawn if the atomic cross-server claim
        -- succeeds; otherwise downgrade the roll.
        if not TheRarestClaim.TryClaim() then
            rarityName = "Secret"
        end
    end

    local keyDef = pickKeyDef(rarityName)
    if keyDef == nil then
        return
    end
    local rarity = Config.RarityByName[rarityName]

    -- Value mutation, rolled once here and kept for the copy's whole life
    local mutation = Config.RollMutation(rng)
    local mutationDef = if mutation ~= nil then Config.MutationById[mutation] else nil
    local price = math.floor(rarity.basePrice * Config.GetMutationMultiplier(mutation))
    local displayColor = if mutationDef ~= nil then mutationDef.color else rarity.color

    -- Realistic keycap: a wider dark base plus a beveled top cap stamped with
    -- a RANDOM letter (purely cosmetic — keys are named after their sound)
    local part = Instance.new("Part")
    part.Name = keyDef.keyId
    part.Size = Vector3.new(3.4, 0.8, 3.4)
    part.Color = displayColor:Lerp(Color3.new(0, 0, 0), 0.35)
    part.Material = Enum.Material.SmoothPlastic
    part.Anchored = true
    part.Position = spawnPoints[rng:NextInteger(1, #spawnPoints)]
    part:SetAttribute("KeyId", keyDef.keyId)
    part:SetAttribute("Rarity", rarityName)
    part:SetAttribute("Price", price)
    part:SetAttribute("Mutation", mutation)

    local cap = Instance.new("Part")
    cap.Name = "Cap"
    cap.Size = Vector3.new(2.7, 0.7, 2.7)
    cap.Color = displayColor:Lerp(Color3.new(0, 0, 0), 0.3) -- darker sides = bevel
    cap.Material = if mutation == "gold"
        then Enum.Material.Metal
        elseif mutation == "diamond" then Enum.Material.Glass
        elseif rarity.order >= 6 then Enum.Material.Neon
        else Enum.Material.SmoothPlastic
    cap.Anchored = true
    cap.CanCollide = false
    cap.CFrame = part.CFrame * CFrame.new(0, 0.75, 0)
    cap.Parent = part

    -- Rounded colored top with the copy's lifetime random letter
    local letter = string.char(rng:NextInteger(65, 90))
    part:SetAttribute("Letter", letter)
    local luminance = displayColor.R * 0.3 + displayColor.G * 0.6 + displayColor.B * 0.1
    local letterGui = Instance.new("SurfaceGui")
    letterGui.Face = Enum.NormalId.Top
    letterGui.CanvasSize = Vector2.new(100, 100)
    local topFrame = Instance.new("Frame")
    topFrame.Size = UDim2.fromScale(1, 1)
    topFrame.BackgroundColor3 = displayColor
    topFrame.BorderSizePixel = 0
    local topCorner = Instance.new("UICorner")
    topCorner.CornerRadius = UDim.new(0.18, 0)
    topCorner.Parent = topFrame
    topFrame.Parent = letterGui
    local letterLabel = Instance.new("TextLabel")
    letterLabel.Size = UDim2.fromScale(1, 1)
    letterLabel.BackgroundTransparency = 1
    letterLabel.Font = Enum.Font.GothamBlack
    letterLabel.TextScaled = true
    letterLabel.TextColor3 = if luminance < 0.4 then Color3.fromRGB(240, 240, 240) else Color3.fromRGB(40, 40, 45)
    letterLabel.Text = letter
    letterLabel.Parent = topFrame
    letterGui.Parent = cap

    local prompt = Instance.new("ProximityPrompt")
    prompt.ActionText = `Buy ({price})`
    prompt.ObjectText = `{keyDef.name} [{rarityName}]`
        .. (if mutationDef ~= nil then ` {mutationDef.icon}{mutationDef.name}` else "")
    prompt.MaxActivationDistance = Config.SPAWN.BuyPromptRange
    prompt.RequiresLineOfSight = false
    prompt.Parent = part

    -- Floating label: name, rarity with its spawn chance, and price
    local billboard = Instance.new("BillboardGui")
    billboard.Name = "KeyLabel"
    billboard.Size = UDim2.fromOffset(190, 52)
    billboard.StudsOffsetWorldSpace = Vector3.new(0, 3.5, 0)
    billboard.MaxDistance = 90
    local label = Instance.new("TextLabel")
    label.Size = UDim2.fromScale(1, 1)
    label.BackgroundTransparency = 1
    label.TextScaled = true
    label.Font = Enum.Font.GothamBold
    label.TextColor3 = displayColor
    label.TextStrokeTransparency = 0.3
    local mutationTag = if mutationDef ~= nil then `{mutationDef.icon}{mutationDef.name} ` else ""
    label.Text = `{mutationTag}{keyDef.name}\n{rarityName} · {rarityPercent(rarityName)} · 💰{price}`
    label.Parent = billboard
    billboard.Parent = part

    prompt.Triggered:Connect(function(player: Player)
        onBuyTriggered(part, player)
    end)

    part.Parent = keysFolder

    -- Unsold keys evaporate to keep the forest fresh. TheRarest frees its
    -- global claim when it evaporates so it can spawn again elsewhere.
    task.delay(Config.SPAWN.UnsoldDespawnSeconds, function()
        if part.Parent ~= nil and part:GetAttribute("Sold") ~= true then
            part:Destroy()
            if rarityName == "TheRarest" then
                TheRarestClaim.Release()
            end
        end
    end)
end

--------------------------------------------------------------------------------
-- Lifecycle
--------------------------------------------------------------------------------

function KeySpawnService.Init()
    keysFolder = Instance.new("Folder")
    keysFolder.Name = "KeysoundKeys"
    keysFolder.Parent = Workspace
    collectSpawnPoints()
end

function KeySpawnService.Start()
    while true do
        task.wait(Config.SPAWN.IntervalSeconds)
        if #Players:GetPlayers() > 0 then
            spawnKey()
        end
    end
end

return KeySpawnService
