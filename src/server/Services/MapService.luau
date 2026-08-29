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
local BIRCH_TRUNK = Color3.fromRGB(214, 208, 196)
local BIRCH_TRUNK_DARK = Color3.fromRGB(168, 162, 150)
-- Broadleaf canopies: lively greens plus the odd warm autumn accent
local BROADLEAF_COLORS = {
    Color3.fromRGB(64, 132, 66),
    Color3.fromRGB(82, 150, 72),
    Color3.fromRGB(52, 112, 60),
    Color3.fromRGB(104, 148, 62),
    Color3.fromRGB(150, 128, 52), -- autumn accent
}
-- Conifers read darker and bluer than broadleaves
local CONIFER_COLORS = {
    Color3.fromRGB(38, 84, 56),
    Color3.fromRGB(30, 92, 62),
    Color3.fromRGB(44, 98, 70),
}
local BIRCH_LEAF_COLORS = {
    Color3.fromRGB(118, 164, 78),
    Color3.fromRGB(132, 172, 84),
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
    local capCenterY = floorConfig.CapTopY - floorConfig.CapHeight / 2
    local shade = KEYCAP_SHADES[rng:NextInteger(1, #KEYCAP_SHADES)]
    -- Darker sides read as the bevel; the rounded pastel top is drawn on the
    -- top face (Parts have no corner radius, so the rounding is a SurfaceGui)
    local cap = makePart({
        Name = "FloorCap",
        Size = Vector3.new(sizeX, floorConfig.CapHeight, sizeZ),
        CFrame = CFrame.new((piece.minX + piece.maxX) / 2, capCenterY, (piece.minZ + piece.maxZ) / 2),
        Color = shade:Lerp(Color3.new(0, 0, 0), 0.35),
        Material = Enum.Material.SmoothPlastic,
        CastShadow = false,
    }, folder)

    local gui = Instance.new("SurfaceGui")
    gui.Face = Enum.NormalId.Top
    gui.CanvasSize = Vector2.new(100, 100)
    local top = Instance.new("Frame")
    top.Size = UDim2.fromScale(1, 1)
    top.BackgroundColor3 = shade
    top.BorderSizePixel = 0
    local topCorner = Instance.new("UICorner")
    topCorner.CornerRadius = UDim.new(0.18, 0)
    topCorner.Parent = top
    top.Parent = gui
    gui.Parent = cap

    -- Random cosmetic letter (whole caps only; cut pieces stay blank)
    if withLetter and rng:NextNumber() <= floorConfig.LetterChance then
        local letter = Instance.new("TextLabel")
        letter.Size = UDim2.fromScale(0.6, 0.6)
        letter.Position = UDim2.fromScale(0.2, 0.2)
        letter.BackgroundTransparency = 1
        letter.Font = Enum.Font.GothamBold
        letter.TextScaled = true
        letter.TextTransparency = 0.15
        letter.TextColor3 = Color3.fromRGB(72, 72, 82)
        letter.Text = string.char(rng:NextInteger(65, 90))
        letter.Parent = top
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
-- Trees: curved tapered trunks with root flare, real branches carrying the
-- foliage, three species (broadleaf / conifer / birch)
--------------------------------------------------------------------------------

local function jitterColor(rng: Random, color: Color3): Color3
    local amount = rng:NextNumber(-0.06, 0.06)
    return Color3.new(
        math.clamp(color.R + amount, 0, 1),
        math.clamp(color.G + amount, 0, 1),
        math.clamp(color.B + amount, 0, 1)
    )
end

-- Cylinder whose length (local X) runs from `from` to `to`
local function makeLimb(name: string, from: Vector3, to: Vector3, width: number, color: Color3, parent: Instance)
    local length = (to - from).Magnitude
    makePart({
        Name = name,
        Shape = Enum.PartType.Cylinder,
        Size = Vector3.new(length, width, width),
        CFrame = CFrame.new(from:Lerp(to, 0.5), to) * CFrame.Angles(0, math.pi / 2, 0),
        Color = color,
        Material = Enum.Material.Wood,
    }, parent)
end

-- Tapered trunk in 3 segments with an accumulating natural lean, plus a flare
-- of surface roots. Returns the top position (canopies follow the lean).
local function buildTrunk(
    rng: Random,
    position: Vector3,
    height: number,
    width: number,
    color: Color3,
    darkColor: Color3,
    parent: Instance
): Vector3
    local leanX = rng:NextNumber(-0.09, 0.09)
    local leanZ = rng:NextNumber(-0.09, 0.09)
    local bottom = position
    for segment = 1, 3 do
        local segmentHeight = height * (if segment == 1 then 0.4 else 0.33)
        -- The lean bends more with every segment, like a windswept trunk
        local up = Vector3.new(leanX * segment, 1, leanZ * segment).Unit
        local top = bottom + up * segmentHeight
        local segmentWidth = width * (1.3 - (segment - 1) * 0.33)
        makeLimb(
            "Trunk",
            bottom - up * 0.4, -- slight overlap hides the seams
            top,
            segmentWidth,
            if segment == 1 then darkColor else jitterColor(rng, color),
            parent
        )
        bottom = top
    end

    -- Root flare: short thick limbs half-buried around the base
    local rootCount = 3
    local rootPhase = rng:NextNumber(0, 2 * math.pi)
    for root = 1, rootCount do
        local angle = rootPhase + (root / rootCount) * 2 * math.pi + rng:NextNumber(-0.3, 0.3)
        local out = Vector3.new(math.cos(angle), 0, math.sin(angle))
        local from = position + Vector3.new(0, width * 0.9, 0)
        local to = position + out * width * rng:NextNumber(1.4, 2) - Vector3.new(0, width * 0.5, 0)
        makeLimb("Root", from, to, width * rng:NextNumber(0.5, 0.7), darkColor, parent)
    end

    return bottom
end

local function makeLeafBlob(rng: Random, center: Vector3, size: number, color: Color3, parent: Instance)
    makePart({
        Name = "Leaves",
        Shape = Enum.PartType.Ball,
        Size = Vector3.new(
            size * rng:NextNumber(0.9, 1.1),
            size * rng:NextNumber(0.6, 0.8),
            size * rng:NextNumber(0.9, 1.1)
        ),
        CFrame = CFrame.new(center) * CFrame.Angles(0, rng:NextNumber(0, math.pi), 0),
        Color = color,
        Material = Enum.Material.Grass,
        CanCollide = false,
    }, parent)
end

local function buildBroadleaf(rng: Random, position: Vector3, parent: Instance)
    local height = rng:NextNumber(Config.MAP.TreeMinHeight, Config.MAP.TreeMaxHeight)
    local trunkWidth = height * rng:NextNumber(0.08, 0.11)
    local crownBase = buildTrunk(rng, position, height * 0.85, trunkWidth, TRUNK_COLOR, TRUNK_COLOR_DARK, parent)

    local canopySize = height * rng:NextNumber(0.62, 0.8)
    local baseColor = BROADLEAF_COLORS[rng:NextInteger(1, #BROADLEAF_COLORS)]

    -- Central mass: a big darker heart the branch tufts sit around, so the
    -- canopy has depth instead of being a wall of one green
    makeLeafBlob(
        rng,
        crownBase + Vector3.new(0, canopySize * 0.28, 0),
        canopySize,
        baseColor:Lerp(Color3.new(0, 0, 0), 0.18),
        parent
    )

    -- Branches fork from just below the crown; each carries a lighter tuft
    local branchCount = rng:NextInteger(3, 4)
    local branchPhase = rng:NextNumber(0, 2 * math.pi)
    for branch = 1, branchCount do
        local angle = branchPhase + (branch / branchCount) * 2 * math.pi + rng:NextNumber(-0.4, 0.4)
        local out = Vector3.new(math.cos(angle), rng:NextNumber(0.7, 1.2), math.sin(angle)).Unit
        local from = crownBase - Vector3.new(0, height * 0.12, 0)
        local to = from + out * canopySize * rng:NextNumber(0.45, 0.62)
        makeLimb("Branch", from, to, trunkWidth * rng:NextNumber(0.32, 0.45), TRUNK_COLOR, parent)
        makeLeafBlob(
            rng,
            to + out * canopySize * 0.12,
            canopySize * rng:NextNumber(0.5, 0.68),
            jitterColor(rng, baseColor),
            parent
        )
    end

    -- Sunlit top tuft, one shade lighter
    makeLeafBlob(
        rng,
        crownBase + Vector3.new(0, canopySize * 0.62, 0),
        canopySize * rng:NextNumber(0.5, 0.62),
        baseColor:Lerp(Color3.new(1, 1, 1), 0.12),
        parent
    )
end

local function buildConifer(rng: Random, position: Vector3, parent: Instance)
    local height = rng:NextNumber(Config.MAP.TreeMinHeight, Config.MAP.TreeMaxHeight) * 1.2
    local trunkWidth = height * 0.055
    buildTrunk(rng, position, height * 0.92, trunkWidth, TRUNK_COLOR, TRUNK_COLOR_DARK, parent)

    -- Dense stack of flattened, slightly offset discs tapering to a spire:
    -- reads as fir tiers rather than a blobby totem
    local layers = rng:NextInteger(6, 7)
    local layerBottom = height * 0.28
    local layerSpan = height * 0.78
    local baseColor = CONIFER_COLORS[rng:NextInteger(1, #CONIFER_COLORS)]
    for layer = 1, layers do
        local t = (layer - 1) / (layers - 1)
        local width = height * 0.5 * (1 - t * 0.82)
        local sway = Vector3.new(rng:NextNumber(-1, 1), 0, rng:NextNumber(-1, 1)) * width * 0.08
        makePart({
            Name = "Needles",
            Shape = Enum.PartType.Ball,
            Size = Vector3.new(width, width * 0.42, width),
            CFrame = CFrame.new(position + sway + Vector3.new(0, layerBottom + layerSpan * t, 0)),
            -- Lower tiers darker (shade), upper tiers lighter (sun)
            Color = jitterColor(rng, baseColor:Lerp(Color3.new(1, 1, 1), t * 0.14)),
            Material = Enum.Material.Grass,
            CanCollide = false,
        }, parent)
    end
    -- Spire tip
    makePart({
        Name = "Needles",
        Shape = Enum.PartType.Ball,
        Size = Vector3.new(height * 0.08, height * 0.14, height * 0.08),
        CFrame = CFrame.new(position + Vector3.new(0, layerBottom + layerSpan + height * 0.05, 0)),
        Color = baseColor:Lerp(Color3.new(1, 1, 1), 0.16),
        Material = Enum.Material.Grass,
        CanCollide = false,
    }, parent)
end

local function buildBirch(rng: Random, position: Vector3, parent: Instance)
    local height = rng:NextNumber(Config.MAP.TreeMinHeight, Config.MAP.TreeMaxHeight) * 0.85
    local trunkWidth = height * rng:NextNumber(0.05, 0.065)
    local crownBase = buildTrunk(rng, position, height, trunkWidth, BIRCH_TRUNK, BIRCH_TRUNK_DARK, parent)

    local baseColor = BIRCH_LEAF_COLORS[rng:NextInteger(1, #BIRCH_LEAF_COLORS)]
    local canopySize = height * rng:NextNumber(0.42, 0.55)
    -- Airy, small paired tufts high on the trunk
    makeLeafBlob(rng, crownBase + Vector3.new(0, canopySize * 0.2, 0), canopySize, baseColor, parent)
    for _ = 1, 2 do
        local out = Vector3.new(rng:NextNumber(-1, 1), rng:NextNumber(0.3, 0.8), rng:NextNumber(-1, 1)).Unit
        makeLeafBlob(
            rng,
            crownBase + out * canopySize * 0.45,
            canopySize * rng:NextNumber(0.5, 0.7),
            jitterColor(rng, baseColor),
            parent
        )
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
            local species = rng:NextNumber()
            if species < 0.35 then
                buildConifer(rng, spot, forest)
            elseif species < 0.5 then
                buildBirch(rng, spot, forest)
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
    -- Invisible: players appear here then land on the keyboard tiles below
    spawnLocation.Transparency = 1
    spawnLocation.CanCollide = false
    spawnLocation.Duration = 0 -- no spawn forcefield
    spawnLocation.Parent = forest

    forest.Parent = Workspace
end

function MapService.Start() end

return MapService
