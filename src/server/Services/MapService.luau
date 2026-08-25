--!strict
-- Procedural forest decor: trees, rocks and giant half-buried decorative
-- keycaps scattered between the cauldron clearing and the base ring, plus a
-- central spawn point. Purely cosmetic and deterministic (Config.MAP.Seed).
-- Skipped entirely when the map already provides a Workspace/Forest folder.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)

local TRUNK_COLOR = Color3.fromRGB(105, 78, 52)
local LEAF_COLORS = {
    Color3.fromRGB(58, 125, 62),
    Color3.fromRGB(76, 145, 70),
    Color3.fromRGB(46, 105, 58),
}
local ROCK_COLOR = Color3.fromRGB(130, 130, 132)

local MapService = {}

local function makePart(props: { [string]: any }, parent: Instance): Part
    local part = Instance.new("Part")
    part.Anchored = true
    part.CastShadow = true
    for name, value in props do
        (part :: any)[name] = value
    end
    part.Parent = parent
    return part
end

-- Random point in the forest ring, away from every base
local function pickSpot(rng: Random): Vector3?
    for _ = 1, 20 do
        local angle = rng:NextNumber(0, 2 * math.pi)
        local radius = rng:NextNumber(Config.MAP.InnerRadius, Config.MAP.OuterRadius)
        local position = Vector3.new(math.cos(angle) * radius, 0, math.sin(angle) * radius)

        local nearBase = false
        for index = 1, Config.BASES.Count do
            local baseAngle = (index - 1) / Config.BASES.Count * 2 * math.pi
            local baseCenter = Vector3.new(
                math.cos(baseAngle) * Config.BASES.RingRadius,
                0,
                math.sin(baseAngle) * Config.BASES.RingRadius
            )
            if (position - baseCenter).Magnitude < Config.MAP.BaseClearance then
                nearBase = true
                break
            end
        end
        if not nearBase then
            return position
        end
    end
    return nil
end

-- Tall broadleaf tree: cylindrical trunk + an irregular canopy made of several
-- overlapping foliage balls (low-poly but organic-looking)
local function buildBroadleaf(rng: Random, position: Vector3, parent: Instance)
    local trunkHeight = rng:NextNumber(Config.MAP.TreeMinHeight, Config.MAP.TreeMaxHeight)
    local trunkWidth = trunkHeight * rng:NextNumber(0.09, 0.13)
    local lean = rng:NextNumber(-0.06, 0.06)

    makePart({
        Name = "Trunk",
        Shape = Enum.PartType.Cylinder,
        Size = Vector3.new(trunkHeight, trunkWidth, trunkWidth),
        -- Cylinders lie along X: stand the trunk up, with a slight lean
        CFrame = CFrame.new(position + Vector3.new(0, trunkHeight / 2, 0))
            * CFrame.Angles(lean, rng:NextNumber(0, math.pi), math.pi / 2 + lean),
        Color = TRUNK_COLOR,
        Material = Enum.Material.Wood,
    }, parent)

    local canopyCenter = position + Vector3.new(0, trunkHeight, 0)
    local canopySize = trunkHeight * rng:NextNumber(0.55, 0.75)
    local blobCount = rng:NextInteger(3, 5)
    for blob = 1, blobCount do
        local blobSize = canopySize * rng:NextNumber(0.6, if blob == 1 then 1 else 0.85)
        local offset = if blob == 1
            then Vector3.zero
            else Vector3.new(
                rng:NextNumber(-canopySize / 2, canopySize / 2),
                rng:NextNumber(-canopySize / 5, canopySize / 3),
                rng:NextNumber(-canopySize / 2, canopySize / 2)
            )
        makePart({
            Name = "Leaves",
            Shape = Enum.PartType.Ball,
            Size = Vector3.new(blobSize, blobSize * rng:NextNumber(0.8, 1), blobSize),
            CFrame = CFrame.new(canopyCenter + offset),
            Color = LEAF_COLORS[rng:NextInteger(1, #LEAF_COLORS)],
            Material = Enum.Material.Grass,
            CanCollide = false,
        }, parent)
    end
end

-- Conifer: taller thin trunk + 3-4 stacked, shrinking foliage layers
local function buildConifer(rng: Random, position: Vector3, parent: Instance)
    local trunkHeight = rng:NextNumber(Config.MAP.TreeMinHeight, Config.MAP.TreeMaxHeight) * 1.1
    local trunkWidth = trunkHeight * 0.07

    makePart({
        Name = "Trunk",
        Shape = Enum.PartType.Cylinder,
        Size = Vector3.new(trunkHeight, trunkWidth, trunkWidth),
        CFrame = CFrame.new(position + Vector3.new(0, trunkHeight / 2, 0)) * CFrame.Angles(0, 0, math.pi / 2),
        Color = TRUNK_COLOR,
        Material = Enum.Material.Wood,
    }, parent)

    local layers = rng:NextInteger(3, 4)
    local layerBottom = trunkHeight * 0.4
    local layerSpan = trunkHeight * 0.75
    local darkGreen = LEAF_COLORS[rng:NextInteger(1, #LEAF_COLORS)]
    for layer = 1, layers do
        local t = (layer - 1) / layers
        local width = trunkHeight * 0.5 * (1 - t * 0.65)
        makePart({
            Name = "Needles",
            Shape = Enum.PartType.Ball,
            Size = Vector3.new(width, width * 0.55, width),
            CFrame = CFrame.new(position + Vector3.new(0, layerBottom + layerSpan * t, 0)),
            Color = darkGreen,
            Material = Enum.Material.Grass,
            CanCollide = false,
        }, parent)
    end
end

local function buildTree(rng: Random, position: Vector3, parent: Instance)
    if rng:NextNumber() < 0.45 then
        buildConifer(rng, position, parent)
    else
        buildBroadleaf(rng, position, parent)
    end
end

local function buildRock(rng: Random, position: Vector3, parent: Instance)
    local size = rng:NextNumber(1.5, 4.5)
    makePart({
        Name = "Rock",
        Size = Vector3.new(size * rng:NextNumber(0.8, 1.4), size, size * rng:NextNumber(0.8, 1.4)),
        CFrame = CFrame.new(position + Vector3.new(0, size / 3, 0))
            * CFrame.Angles(rng:NextNumber(0, 0.4), rng:NextNumber(0, math.pi), rng:NextNumber(0, 0.4)),
        Color = ROCK_COLOR,
        Material = Enum.Material.Slate,
    }, parent)
end

-- Giant decorative keycap, half-buried and tilted, tinted like a random rarity
local function buildDecorKey(rng: Random, position: Vector3, parent: Instance)
    local rarity = Config.RARITIES[rng:NextInteger(1, 6)] -- Common..Legendary tints only
    local width = rng:NextNumber(6, 12)
    makePart({
        Name = "DecorKey",
        Size = Vector3.new(width, width * 0.4, width),
        CFrame = CFrame.new(position + Vector3.new(0, width * 0.1, 0))
            * CFrame.Angles(rng:NextNumber(-0.5, 0.5), rng:NextNumber(0, math.pi), rng:NextNumber(-0.5, 0.5)),
        Color = rarity.color,
        Material = Enum.Material.SmoothPlastic,
    }, parent)
end

function MapService.Init()
    if Workspace:FindFirstChild("Forest") ~= nil then
        return -- a hand-built map is present; leave it alone
    end

    local forest = Instance.new("Folder")
    forest.Name = "Forest"

    local rng = Random.new(Config.MAP.Seed)
    for _ = 1, Config.MAP.TreeCount do
        local spot = pickSpot(rng)
        if spot ~= nil then
            buildTree(rng, spot, forest)
        end
    end
    for _ = 1, Config.MAP.RockCount do
        local spot = pickSpot(rng)
        if spot ~= nil then
            buildRock(rng, spot, forest)
        end
    end
    for _ = 1, Config.MAP.DecorKeyCount do
        local spot = pickSpot(rng)
        if spot ~= nil then
            buildDecorKey(rng, spot, forest)
        end
    end

    -- Central spawn next to the cauldron clearing (players are teleported to
    -- their base once their profile loads)
    local spawnLocation = Instance.new("SpawnLocation")
    spawnLocation.Name = "ForestSpawn"
    spawnLocation.Size = Vector3.new(12, 1, 12)
    spawnLocation.Position = Vector3.new(0, 0.5, Config.MAP.InnerRadius)
    spawnLocation.Anchored = true
    spawnLocation.Color = Color3.fromRGB(150, 170, 120)
    spawnLocation.Material = Enum.Material.Grass
    spawnLocation.Duration = 0 -- no spawn forcefield
    spawnLocation.Parent = forest

    forest.Parent = Workspace
end

function MapService.Start() end

return MapService
