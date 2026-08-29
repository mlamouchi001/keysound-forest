--!strict
-- Procedural world: a giant KEYBOARD floor (the whole play area is paved with
-- keycap tiles, some stamped with a random letter), a spread-out forest of
-- realistic-ish trees, rocks, and the central spawn. Deterministic
-- (Config.MAP.Seed). Skipped entirely when the map provides Workspace/Forest.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)

local BaseLayout = require(script.Parent.Parent.Lib.BaseLayout)

local TRUNK_COLOR = Color3.fromRGB(105, 78, 52)
local TRUNK_COLOR_DARK = Color3.fromRGB(88, 64, 42)
local LEAF_COLORS = {
    Color3.fromRGB(58, 125, 62),
    Color3.fromRGB(76, 145, 70),
    Color3.fromRGB(46, 105, 58),
    Color3.fromRGB(92, 138, 62),
}
local ROCK_COLOR = Color3.fromRGB(130, 130, 132)
-- Colorful mechanical-keyboard look: pastel multicolor caps, dark letters
local KEYCAP_SHADES = {
    Color3.fromRGB(255, 182, 193), -- pink
    Color3.fromRGB(173, 216, 230), -- light blue
    Color3.fromRGB(191, 237, 204), -- mint
    Color3.fromRGB(255, 236, 170), -- butter yellow
    Color3.fromRGB(216, 191, 235), -- lavender
    Color3.fromRGB(255, 205, 178), -- peach
    Color3.fromRGB(240, 240, 242), -- off-white
}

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

--------------------------------------------------------------------------------
-- Keyboard floor: the whole play area is paved with keycap tiles
--------------------------------------------------------------------------------

-- No-tile areas: the base footprints and the claim squares (axis-aligned —
-- BaseLayout snaps base orientations to 90°). A keycap that overlaps one is
-- CUT: it keeps its grid cell but loses exactly the overlapping slice, so the
-- keyboard shows truncated keys hugging the edges — not clusters of mini caps.
type Aabb = { minX: number, maxX: number, minZ: number, maxZ: number }

local exclusions: { Aabb } = {}

local function addExclusion(cframe: CFrame, halfX: number, halfZ: number)
    -- Cardinal orientations only: swap the extents for 90°/270° bases
    local alignedZ = math.abs(cframe.LookVector.Z) > 0.5
    local hx = if alignedZ then halfX else halfZ
    local hz = if alignedZ then halfZ else halfX
    local position = cframe.Position
    table.insert(exclusions, {
        minX = position.X - hx,
        maxX = position.X + hx,
        minZ = position.Z - hz,
        maxZ = position.Z + hz,
    })
end

local function buildExclusions()
    for _, baseCFrame in BaseLayout.GetCFrames() do
        addExclusion(baseCFrame, Config.BASES.FootprintX / 2, Config.BASES.FootprintZ / 2)
        local zoneHalf = Config.BASES.ClaimZoneSize / 2 + 0.5
        addExclusion(BaseLayout.ClaimZoneCFrame(baseCFrame), zoneHalf, zoneHalf)
    end
end

-- Subtract `hole` from `piece`: up to four rectangles remain
local function subtractRect(piece: Aabb, hole: Aabb): { Aabb }
    local ix1 = math.max(piece.minX, hole.minX)
    local ix2 = math.min(piece.maxX, hole.maxX)
    local iz1 = math.max(piece.minZ, hole.minZ)
    local iz2 = math.min(piece.maxZ, hole.maxZ)
    if ix1 >= ix2 or iz1 >= iz2 then
        return { piece } -- no overlap
    end
    local remaining: { Aabb } = {}
    if ix1 > piece.minX then
        table.insert(remaining, { minX = piece.minX, maxX = ix1, minZ = piece.minZ, maxZ = piece.maxZ })
    end
    if ix2 < piece.maxX then
        table.insert(remaining, { minX = ix2, maxX = piece.maxX, minZ = piece.minZ, maxZ = piece.maxZ })
    end
    if iz1 > piece.minZ then
        table.insert(remaining, { minX = ix1, maxX = ix2, minZ = piece.minZ, maxZ = iz1 })
    end
    if iz2 < piece.maxZ then
        table.insert(remaining, { minX = ix1, maxX = ix2, minZ = iz2, maxZ = piece.maxZ })
    end
    return remaining
end

local MIN_PIECE_SIZE = 0.6 -- drop unnoticeable slivers

local function placeCap(rng: Random, folder: Instance, piece: Aabb, withLetter: boolean)
    local floorConfig = Config.MAP.KEYFLOOR
    local sizeX = piece.maxX - piece.minX
    local sizeZ = piece.maxZ - piece.minZ
    if sizeX < MIN_PIECE_SIZE or sizeZ < MIN_PIECE_SIZE then
        return
    end
    local shade = KEYCAP_SHADES[rng:NextInteger(1, #KEYCAP_SHADES)]
    local centerX = (piece.minX + piece.maxX) / 2
    local centerZ = (piece.minZ + piece.maxZ) / 2

    -- SCULPTED keycap: a tall darker body topped by a genuinely rounded dome
    -- (squashed ball) in the pastel shade — real geometry, not a drawn top.
    local bodyTop = floorConfig.CapTopY - floorConfig.DomeHeight / 2
    local body = makePart({
        Name = "FloorCap",
        Size = Vector3.new(sizeX, bodyTop, sizeZ),
        CFrame = CFrame.new(centerX, bodyTop / 2, centerZ),
        Color = shade:Lerp(Color3.new(0, 0, 0), 0.35),
        Material = Enum.Material.SmoothPlastic,
        CastShadow = false,
    }, folder)

    local dome = Instance.new("Part")
    dome.Name = "Dome"
    dome.Shape = Enum.PartType.Ball
    dome.Size = Vector3.new(sizeX * 0.98, floorConfig.DomeHeight, sizeZ * 0.98)
    dome.Color = shade
    dome.Material = Enum.Material.SmoothPlastic
    dome.Anchored = true
    dome.CastShadow = false
    dome.CFrame = CFrame.new(centerX, bodyTop, centerZ)
    dome.Parent = body

    -- Random cosmetic letter (whole caps only; cut pieces stay blank)
    if withLetter and rng:NextNumber() <= floorConfig.LetterChance then
        local gui = Instance.new("SurfaceGui")
        gui.Face = Enum.NormalId.Top
        gui.CanvasSize = Vector2.new(100, 100)
        local letter = Instance.new("TextLabel")
        letter.Size = UDim2.fromScale(0.6, 0.6)
        letter.Position = UDim2.fromScale(0.2, 0.2)
        letter.BackgroundTransparency = 1
        letter.Font = Enum.Font.GothamBold
        letter.TextScaled = true
        letter.TextTransparency = 0.15
        letter.TextColor3 = Color3.fromRGB(72, 72, 82)
        letter.Text = string.char(rng:NextInteger(65, 90))
        letter.Parent = gui
        gui.Parent = dome
    end
end

local function buildKeyFloor(rng: Random, parent: Instance)
    local floorConfig = Config.MAP.KEYFLOOR
    local pitch = floorConfig.TileSize
    local capHalf = (pitch - floorConfig.Gap) / 2
    local half = floorConfig.HalfExtent

    buildExclusions()

    local folder = Instance.new("Folder")
    folder.Name = "KeyFloor"
    folder.Parent = parent

    -- Dark slab under everything: it shows through the gaps between caps,
    -- reading as recessed grooves (the "creux" of the reference screenshot)
    makePart({
        Name = "KeySlab",
        Size = Vector3.new(half * 2, floorConfig.SlabTopY, half * 2),
        CFrame = CFrame.new(0, floorConfig.SlabTopY / 2, 0),
        Color = Color3.fromRGB(96, 96, 102),
        Material = Enum.Material.SmoothPlastic,
        CastShadow = false,
    }, folder)

    for x = -half + pitch / 2, half - pitch / 2, pitch do
        for z = -half + pitch / 2, half - pitch / 2, pitch do
            -- Clip this cap against every exclusion; what remains are the
            -- truncated pieces of the original key
            local pieces: { Aabb } = {
                { minX = x - capHalf, maxX = x + capHalf, minZ = z - capHalf, maxZ = z + capHalf },
            }
            for _, hole in exclusions do
                local next: { Aabb } = {}
                for _, piece in pieces do
                    for _, kept in subtractRect(piece, hole) do
                        table.insert(next, kept)
                    end
                end
                pieces = next
                if #pieces == 0 then
                    break
                end
            end

            local isWhole = #pieces == 1
                and (pieces[1].maxX - pieces[1].minX) >= capHalf * 2 - 0.01
                and (pieces[1].maxZ - pieces[1].minZ) >= capHalf * 2 - 0.01
            for _, piece in pieces do
                placeCap(rng, folder, piece, isWhole)
            end
        end
    end
end

--------------------------------------------------------------------------------
-- Decor spots: inside the play area, away from bases and other trees
--------------------------------------------------------------------------------

local treeSpots: { Vector3 } = {}

local function pickSpot(rng: Random, spacing: number?): Vector3?
    local baseCFrames = BaseLayout.GetCFrames()
    for _ = 1, 25 do
        local angle = rng:NextNumber(0, 2 * math.pi)
        local radius = rng:NextNumber(Config.MAP.InnerRadius, Config.MAP.OuterRadius)
        local position = Vector3.new(math.cos(angle) * radius, 0.6, math.sin(angle) * radius)

        local blocked = false
        for _, baseCFrame in baseCFrames do
            if (position - baseCFrame.Position).Magnitude < Config.MAP.BaseClearance then
                blocked = true
                break
            end
        end
        if not blocked and spacing ~= nil then
            for _, other in treeSpots do
                if (position - other).Magnitude < spacing then
                    blocked = true
                    break
                end
            end
        end
        if not blocked then
            return position
        end
    end
    return nil
end

--------------------------------------------------------------------------------
-- Trees: tapered trunks, layered organic canopies, two species
--------------------------------------------------------------------------------

local function jitterColor(rng: Random, color: Color3): Color3
    local amount = rng:NextNumber(-0.06, 0.06)
    return Color3.new(
        math.clamp(color.R + amount, 0, 1),
        math.clamp(color.G + amount, 0, 1),
        math.clamp(color.B + amount, 0, 1)
    )
end

local function buildTrunk(rng: Random, position: Vector3, height: number, width: number, parent: Instance)
    -- Two stacked cylinders, the lower one thicker: a simple taper
    local lowerHeight = height * 0.45
    makePart({
        Name = "TrunkLower",
        Shape = Enum.PartType.Cylinder,
        Size = Vector3.new(lowerHeight, width * 1.25, width * 1.25),
        CFrame = CFrame.new(position + Vector3.new(0, lowerHeight / 2, 0)) * CFrame.Angles(0, 0, math.pi / 2),
        Color = TRUNK_COLOR_DARK,
        Material = Enum.Material.Wood,
    }, parent)
    local upperHeight = height * 0.6
    local lean = rng:NextNumber(-0.05, 0.05)
    makePart({
        Name = "TrunkUpper",
        Shape = Enum.PartType.Cylinder,
        Size = Vector3.new(upperHeight, width, width),
        CFrame = CFrame.new(position + Vector3.new(0, lowerHeight + upperHeight / 2 - 0.5, 0))
            * CFrame.Angles(lean, 0, math.pi / 2 + lean),
        Color = TRUNK_COLOR,
        Material = Enum.Material.Wood,
    }, parent)
end

local function buildBroadleaf(rng: Random, position: Vector3, parent: Instance)
    local height = rng:NextNumber(Config.MAP.TreeMinHeight, Config.MAP.TreeMaxHeight)
    buildTrunk(rng, position, height, height * rng:NextNumber(0.08, 0.11), parent)

    local canopyCenter = position + Vector3.new(0, height, 0)
    local canopySize = height * rng:NextNumber(0.6, 0.8)
    local baseColor = LEAF_COLORS[rng:NextInteger(1, #LEAF_COLORS)]
    for blob = 1, rng:NextInteger(4, 6) do
        local blobSize = canopySize * rng:NextNumber(0.5, if blob == 1 then 1 else 0.8)
        local offset = if blob == 1
            then Vector3.zero
            else Vector3.new(
                rng:NextNumber(-canopySize / 2, canopySize / 2),
                rng:NextNumber(-canopySize / 6, canopySize / 4),
                rng:NextNumber(-canopySize / 2, canopySize / 2)
            )
        makePart({
            Name = "Leaves",
            Shape = Enum.PartType.Ball,
            Size = Vector3.new(blobSize, blobSize * rng:NextNumber(0.65, 0.85), blobSize),
            CFrame = CFrame.new(canopyCenter + offset),
            Color = jitterColor(rng, baseColor),
            Material = Enum.Material.Grass,
            CanCollide = false,
        }, parent)
    end
end

local function buildConifer(rng: Random, position: Vector3, parent: Instance)
    local height = rng:NextNumber(Config.MAP.TreeMinHeight, Config.MAP.TreeMaxHeight) * 1.15
    buildTrunk(rng, position, height, height * 0.06, parent)

    local layers = rng:NextInteger(4, 5)
    local layerBottom = height * 0.35
    local layerSpan = height * 0.8
    local baseColor = LEAF_COLORS[rng:NextInteger(1, #LEAF_COLORS)]
    for layer = 1, layers do
        local t = (layer - 1) / layers
        local width = height * 0.55 * (1 - t * 0.7)
        makePart({
            Name = "Needles",
            Shape = Enum.PartType.Ball,
            Size = Vector3.new(width, width * 0.45, width),
            CFrame = CFrame.new(position + Vector3.new(0, layerBottom + layerSpan * t, 0)),
            Color = jitterColor(rng, baseColor),
            Material = Enum.Material.Grass,
            CanCollide = false,
        }, parent)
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

--------------------------------------------------------------------------------
-- Lifecycle
--------------------------------------------------------------------------------

function MapService.Init()
    if Workspace:FindFirstChild("Forest") ~= nil then
        return -- a hand-built map is present; leave it alone
    end

    local forest = Instance.new("Folder")
    forest.Name = "Forest"

    local rng = Random.new(Config.MAP.Seed)
    buildKeyFloor(rng, forest)

    for _ = 1, Config.MAP.TreeCount do
        local spot = pickSpot(rng, Config.MAP.TreeSpacing)
        if spot ~= nil then
            table.insert(treeSpots, spot)
            if rng:NextNumber() < 0.4 then
                buildConifer(rng, spot, forest)
            else
                buildBroadleaf(rng, spot, forest)
            end
        end
    end
    for _ = 1, Config.MAP.RockCount do
        local spot = pickSpot(rng, nil)
        if spot ~= nil then
            buildRock(rng, spot, forest)
        end
    end

    -- Central spawn clearing (players are teleported to their base once their
    -- profile loads)
    local spawnLocation = Instance.new("SpawnLocation")
    spawnLocation.Name = "ForestSpawn"
    spawnLocation.Size = Vector3.new(12, 1, 12)
    spawnLocation.Position = Vector3.new(0, Config.MAP.KEYFLOOR.CapTopY + 0.5, 0)
    spawnLocation.Anchored = true
    spawnLocation.Color = Color3.fromRGB(150, 170, 120)
    spawnLocation.Material = Enum.Material.Grass
    spawnLocation.Duration = 0 -- no spawn forcefield
    spawnLocation.Parent = forest

    forest.Parent = Workspace
end

function MapService.Start() end

return MapService
