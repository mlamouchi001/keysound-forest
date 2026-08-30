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
local MOSS_COLOR = Color3.fromRGB(96, 128, 70)
local CUT_WOOD_COLOR = Color3.fromRGB(198, 168, 120)
local BARK_BAND_COLOR = Color3.fromRGB(58, 54, 48)
local MUSHROOM_CAP_COLORS = {
    Color3.fromRGB(188, 62, 54), -- fly-agaric red
    Color3.fromRGB(168, 124, 84), -- cep brown
    Color3.fromRGB(222, 206, 178), -- pale button
}
local MUSHROOM_STEM_COLOR = Color3.fromRGB(232, 224, 208)
-- Warm woody keyboard look: light/dark browns and light/deep yellows
local KEYCAP_SHADES = {
    Color3.fromRGB(184, 144, 102), -- light brown
    Color3.fromRGB(122, 87, 56), -- dark brown
    Color3.fromRGB(242, 216, 140), -- light yellow
    Color3.fromRGB(214, 176, 88), -- deeper yellow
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

-- One SMOOTH frustum built once by CSG (a block minus four tilted planes):
-- real sloped sides from top to bottom, cloned and rescaled for every key.
-- Returns nil when runtime CSG is unavailable (the caller falls back to steps).
local function buildFrustumTemplate(): BasePart?
    local block = Instance.new("Part")
    block.Size = Vector3.new(5, 2.2, 5)
    block.CFrame = CFrame.new(0, -80, 0) -- assembled out of sight
    block.Anchored = true
    block.Parent = Workspace

    -- Each cutter's inner face runs from the block's bottom edge (±2.5) up to
    -- an inset top edge (±1.95): slope ratio 0.25 over the full height
    local cutters: { BasePart } = {}
    local tilt = -math.atan(0.25)
    for side = 0, 3 do
        local cutter = Instance.new("Part")
        cutter.Size = Vector3.new(7.5, 4, 2)
        cutter.Anchored = true
        cutter.CFrame = block.CFrame
            * CFrame.Angles(0, side * math.pi / 2, 0)
            * CFrame.new(0, 0, 2.225)
            * CFrame.Angles(tilt, 0, 0)
            * CFrame.new(0, 0, 1)
        cutter.Parent = Workspace
        table.insert(cutters, cutter)
    end

    local ok, result = pcall(function()
        return block:SubtractAsync(cutters, Enum.CollisionFidelity.Box)
    end)
    for _, cutter in cutters do
        cutter:Destroy()
    end
    block:Destroy()
    if not ok or result == nil then
        warn("[MapService] frustum CSG unavailable, falling back to stepped keycaps")
        return nil
    end
    result.UsePartColor = true
    result.Anchored = true
    result.CanCollide = true
    result.CastShadow = false
    result.Material = Enum.Material.SmoothPlastic
    return result
end

local function placeCap(rng: Random, folder: Instance, piece: Aabb, withLetter: boolean, template: BasePart?)
    local floorConfig = Config.MAP.KEYFLOOR
    local sizeX = piece.maxX - piece.minX
    local sizeZ = piece.maxZ - piece.minZ
    if sizeX < MIN_PIECE_SIZE or sizeZ < MIN_PIECE_SIZE then
        return
    end
    local centerX = (piece.minX + piece.maxX) / 2
    local centerZ = (piece.minZ + piece.maxZ) / 2
    -- TWO big territories instead of a per-key mix: the west half of the map
    -- is CHOCOLATE (browns), the east half is HONEY (yellows), split by a
    -- gentle deterministic wave so the border doesn't read as a ruler line.
    local border = 40 * math.sin(centerZ / 60)
    local shadeFamily = if centerX < border then "brown" else "yellow"
    -- Shades 1-2 are the browns, 3-4 the yellows (light/dark within a family)
    local shadeIndex = if shadeFamily == "brown" then rng:NextInteger(1, 2) else rng:NextInteger(3, 4)
    local shade = KEYCAP_SHADES[shadeIndex]
    local darkShade = shade:Lerp(Color3.new(0, 0, 0), 0.35)

    local cap: BasePart
    if template ~= nil then
        -- Smooth pyramid: full grid cell at the bottom (glued to neighbours),
        -- tapering continuously to the top — no stair steps
        cap = template:Clone()
        cap.Name = "FloorCap"
        cap.Size =
            Vector3.new(sizeX + floorConfig.Gap, floorConfig.CapTopY - floorConfig.SlabTopY, sizeZ + floorConfig.Gap)
        cap.CFrame = CFrame.new(centerX, (floorConfig.CapTopY + floorConfig.SlabTopY) / 2, centerZ)
        cap.Color = darkShade
        cap.Parent = folder
    else
        -- Fallback (no runtime CSG): dark block with stepped pyramid tiers
        cap = makePart({
            Name = "FloorCap",
            Size = Vector3.new(sizeX, floorConfig.CapHeight, sizeZ),
            CFrame = CFrame.new(centerX, floorConfig.CapTopY - floorConfig.CapHeight / 2, centerZ),
            Color = darkShade,
            Material = Enum.Material.SmoothPlastic,
            CastShadow = false,
        }, folder)
        local skirtHeight = 0.75
        makePart({
            Name = "FloorSkirt",
            Size = Vector3.new(sizeX + floorConfig.Gap, skirtHeight, sizeZ + floorConfig.Gap),
            CFrame = CFrame.new(centerX, floorConfig.SlabTopY + skirtHeight / 2, centerZ),
            Color = darkShade:Lerp(Color3.new(0, 0, 0), 0.25),
            Material = Enum.Material.SmoothPlastic,
            CastShadow = false,
        }, cap)
        local midHeight = 0.7
        makePart({
            Name = "FloorMid",
            Size = Vector3.new(sizeX + floorConfig.Gap / 2, midHeight, sizeZ + floorConfig.Gap / 2),
            CFrame = CFrame.new(centerX, floorConfig.SlabTopY + skirtHeight + midHeight / 2, centerZ),
            Color = darkShade:Lerp(Color3.new(0, 0, 0), 0.12),
            Material = Enum.Material.SmoothPlastic,
            CastShadow = false,
        }, cap)
    end
    -- Read by SoundFloor: the default footstep sound depends on the color
    cap:SetAttribute("ShadeFamily", shadeFamily)

    -- Raised, inset top plate: real 3D relief. Its own top face is painted
    -- with a rounded pastel Frame, so the plate's corners show the dark base
    -- through — the top corners read ROUNDED without any dome
    local plateSizeX = sizeX - 0.55
    local plateSizeZ = sizeZ - 0.55
    local host: BasePart = cap
    if plateSizeX >= 0.8 and plateSizeZ >= 0.8 then
        host = makePart({
            Name = "FloorTop",
            Size = Vector3.new(plateSizeX, 0.5, plateSizeZ),
            CFrame = CFrame.new(centerX, floorConfig.CapTopY + 0.25, centerZ),
            Color = darkShade,
            Material = Enum.Material.SmoothPlastic,
            CastShadow = false,
        }, cap)
    end

    local gui = Instance.new("SurfaceGui")
    gui.Face = Enum.NormalId.Top
    gui.CanvasSize = Vector2.new(100, 100)
    local top = Instance.new("Frame")
    top.Size = UDim2.fromScale(1, 1)
    top.BackgroundColor3 = shade
    top.BorderSizePixel = 0
    local topCorner = Instance.new("UICorner")
    topCorner.CornerRadius = UDim.new(0.22, 0)
    topCorner.Parent = top
    top.Parent = gui
    gui.Parent = host

    -- Random cosmetic letter (whole caps only; cut pieces stay blank),
    -- contrast-checked against the cap shade (dark browns get pale letters)
    if withLetter and rng:NextNumber() <= floorConfig.LetterChance then
        local luminance = shade.R * 0.3 + shade.G * 0.6 + shade.B * 0.1
        local letter = Instance.new("TextLabel")
        letter.Size = UDim2.fromScale(0.6, 0.6)
        letter.Position = UDim2.fromScale(0.2, 0.2)
        letter.BackgroundTransparency = 1
        letter.Font = Enum.Font.GothamBold
        letter.TextScaled = true
        letter.TextTransparency = 0.15
        letter.TextColor3 = if luminance < 0.45 then Color3.fromRGB(235, 226, 210) else Color3.fromRGB(74, 58, 40)
        letter.Text = string.char(rng:NextInteger(65, 90))
        letter.Parent = top
    end
end

local function buildKeyFloor(rng: Random, parent: Instance)
    local floorConfig = Config.MAP.KEYFLOOR
    local pitch = floorConfig.TileSize
    local capHalf = (pitch - floorConfig.Gap) / 2
    local half = floorConfig.HalfExtent

    -- Smooth pyramid template shared by every key (nil -> stepped fallback)
    local frustumTemplate = buildFrustumTemplate()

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
        Color = Color3.fromRGB(70, 54, 40), -- warm dark base, part of the keyboard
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
                placeCap(rng, folder, piece, isWhole, frustumTemplate)
            end
        end
    end
end

--------------------------------------------------------------------------------
-- Decor spots: inside the play area, away from bases and other trees
--------------------------------------------------------------------------------

local treeSpots: { Vector3 } = {}

-- Keep decor out of the no-build rectangles (base footprints AND claim zones
-- — the claim square sits in front of the base, beyond the radial clearance)
local DECOR_EXCLUSION_MARGIN = 5

local function isSpotBlocked(position: Vector3, spacing: number?): boolean
    for _, baseCFrame in BaseLayout.GetCFrames() do
        if (position - baseCFrame.Position).Magnitude < Config.MAP.BaseClearance then
            return true
        end
    end
    for _, hole in exclusions do
        if
            position.X > hole.minX - DECOR_EXCLUSION_MARGIN
            and position.X < hole.maxX + DECOR_EXCLUSION_MARGIN
            and position.Z > hole.minZ - DECOR_EXCLUSION_MARGIN
            and position.Z < hole.maxZ + DECOR_EXCLUSION_MARGIN
        then
            return true
        end
    end
    if spacing ~= nil then
        for _, other in treeSpots do
            if (position - other).Magnitude < spacing then
                return true
            end
        end
    end
    return false
end

local function pickSpot(rng: Random, spacing: number?): Vector3?
    for _ = 1, 25 do
        local angle = rng:NextNumber(0, 2 * math.pi)
        local radius = rng:NextNumber(Config.MAP.InnerRadius, Config.MAP.OuterRadius)
        local position = Vector3.new(math.cos(angle) * radius, 0.6, math.sin(angle) * radius)
        if not isSpotBlocked(position, spacing) then
            return position
        end
    end
    return nil
end

-- A spot hugging a random tree: undergrowth naturally clusters at trunks
local function pickSpotNearTree(rng: Random): Vector3?
    if #treeSpots == 0 then
        return nil
    end
    for _ = 1, 10 do
        local anchor = treeSpots[rng:NextInteger(1, #treeSpots)]
        local angle = rng:NextNumber(0, 2 * math.pi)
        local distance = rng:NextNumber(4.5, 9)
        local position = anchor + Vector3.new(math.cos(angle) * distance, 0, math.sin(angle) * distance)
        if not isSpotBlocked(position, nil) then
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
-- of surface roots. `bands` adds the birch's dark bark rings. Returns the top
-- position (canopies follow the lean).
local function buildTrunk(
    rng: Random,
    position: Vector3,
    height: number,
    width: number,
    color: Color3,
    darkColor: Color3,
    parent: Instance,
    bands: boolean?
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
        if bands == true then
            -- Thin dark rings hugging the segment: birch bark scars
            for _ = 1, rng:NextInteger(1, 2) do
                local at = bottom:Lerp(top, rng:NextNumber(0.2, 0.8))
                makeLimb("Bark", at - up * 0.22, at + up * 0.22, segmentWidth * 1.06, BARK_BAND_COLOR, parent)
            end
        end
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

-- Small flattened pads half-sunk into a tuft's surface, each oriented along
-- its own outward direction: the silhouette turns lumpy and leaf-clustered
-- instead of a smooth ball. Shadowless — they are pure silhouette detail.
local function makeLeafPads(rng: Random, center: Vector3, size: number, color: Color3, parent: Instance)
    for _ = 1, rng:NextInteger(3, 4) do
        -- Upper hemisphere only, and close enough to stay half-buried in the
        -- tuft — pads must never read as detached, floating leaves
        local direction = Vector3.new(rng:NextNumber(-1, 1), rng:NextNumber(0.35, 1), rng:NextNumber(-1, 1)).Unit
        local padSize = size * rng:NextNumber(0.34, 0.48)
        local at = center + direction * size * rng:NextNumber(0.22, 0.3)
        makePart({
            Name = "LeafPad",
            Shape = Enum.PartType.Ball,
            Size = Vector3.new(padSize, padSize * 0.45, padSize),
            -- Flat side facing outward (local Y aligned with `direction`)
            CFrame = CFrame.new(at, at + direction) * CFrame.Angles(-math.pi / 2, 0, 0),
            Color = jitterColor(rng, color:Lerp(Color3.new(1, 1, 1), 0.1)),
            Material = Enum.Material.LeafyGrass,
            CanCollide = false,
            CastShadow = false,
        }, parent)
    end
end

local function makeLeafBlob(rng: Random, center: Vector3, size: number, color: Color3, parent: Instance, pads: boolean?)
    makePart({
        Name = "Leaves",
        Shape = Enum.PartType.Ball,
        Size = Vector3.new(
            size * rng:NextNumber(0.9, 1.1),
            size * rng:NextNumber(0.65, 0.85),
            size * rng:NextNumber(0.9, 1.1)
        ),
        -- Random yaw + a slight tumble so tufts never read as axis-aligned balls
        CFrame = CFrame.new(center)
            * CFrame.Angles(rng:NextNumber(-0.2, 0.2), rng:NextNumber(0, math.pi), rng:NextNumber(-0.2, 0.2)),
        Color = color,
        Material = Enum.Material.LeafyGrass,
        CanCollide = false,
    }, parent)
    if pads == true then
        makeLeafPads(rng, center, size, color, parent)
    end
end

local function buildBroadleaf(rng: Random, position: Vector3, parent: Instance, giant: boolean?)
    local height = rng:NextNumber(Config.MAP.TreeMinHeight, Config.MAP.TreeMaxHeight)
    if giant == true then
        -- Rare ancient tree: towers over the forest, landmark material
        height = Config.MAP.TreeMaxHeight * rng:NextNumber(1.45, 1.7)
    end
    local trunkWidth = height * rng:NextNumber(0.08, 0.11)
    local crownBase = buildTrunk(rng, position, height * 0.85, trunkWidth, TRUNK_COLOR, TRUNK_COLOR_DARK, parent)

    local canopySize = height * rng:NextNumber(0.6, 0.75)
    local baseColor = BROADLEAF_COLORS[rng:NextInteger(1, #BROADLEAF_COLORS)]
    local crownCenter = crownBase + Vector3.new(0, canopySize * 0.3, 0)

    -- OVERLAP GUARANTEE: a tuft's center may sit at most 90% of the summed
    -- worst-case minor semi-axes (0.325 × size, the flattest Y a blob can get)
    -- away from the heart's center — every tuft is therefore geometrically
    -- forced to sink into the heart. Nothing can float.
    local MINOR_SEMI = 0.325

    -- Central mass: a big darker heart every tuft plugs into
    makeLeafBlob(rng, crownCenter, canopySize, baseColor:Lerp(Color3.new(0, 0, 0), 0.18), parent)
    -- Drooping shade skirt closing the canopy's underside
    makeLeafBlob(
        rng,
        crownCenter - Vector3.new(0, canopySize * 0.26, 0),
        canopySize * 0.8,
        baseColor:Lerp(Color3.new(0, 0, 0), 0.3),
        parent
    )

    -- Branches run from inside the trunk to the CENTER of their tuft, so the
    -- wood always plugs into the foliage
    local branchCount = if giant == true then rng:NextInteger(4, 5) else rng:NextInteger(3, 4)
    local branchPhase = rng:NextNumber(0, 2 * math.pi)
    for branch = 1, branchCount do
        local angle = branchPhase + (branch / branchCount) * 2 * math.pi + rng:NextNumber(-0.4, 0.4)
        local out = Vector3.new(math.cos(angle), rng:NextNumber(0.15, 0.55), math.sin(angle)).Unit
        local tuftSize = canopySize * rng:NextNumber(0.55, 0.7)
        local tuftCenter = crownCenter + out * ((canopySize + tuftSize) * MINOR_SEMI * rng:NextNumber(0.75, 0.9))
        makeLimb(
            "Branch",
            crownBase - Vector3.new(0, height * 0.12, 0),
            tuftCenter,
            trunkWidth * rng:NextNumber(0.32, 0.45),
            TRUNK_COLOR,
            parent
        )
        makeLeafBlob(rng, tuftCenter, tuftSize, jitterColor(rng, baseColor), parent, true)
    end

    -- Sunlit top tuft, one shade lighter, sunk into the heart's crown
    local topSize = canopySize * rng:NextNumber(0.5, 0.62)
    makeLeafBlob(
        rng,
        crownCenter + Vector3.new(0, (canopySize + topSize) * MINOR_SEMI * 0.85, 0),
        topSize,
        baseColor:Lerp(Color3.new(1, 1, 1), 0.12),
        parent,
        true
    )
end

local function buildConifer(rng: Random, position: Vector3, parent: Instance)
    local height = rng:NextNumber(Config.MAP.TreeMinHeight, Config.MAP.TreeMaxHeight) * 1.2
    local trunkWidth = height * 0.055
    buildTrunk(rng, position, height * 0.92, trunkWidth, TRUNK_COLOR, TRUNK_COLOR_DARK, parent)

    -- Dense stack of tilted, slightly offset discs tapering to a spire: each
    -- tier gets its own tumble and sway so the fir reads windswept, not stamped
    local layers = rng:NextInteger(8, 9)
    local layerBottom = height * 0.26
    local layerSpan = height * 0.8
    -- Tier thickness NEVER drops below 1.7× the vertical gap between tiers:
    -- every tier is forced to overlap its neighbours, none can detach
    local tierGap = layerSpan / (layers - 1)
    local baseColor = CONIFER_COLORS[rng:NextInteger(1, #CONIFER_COLORS)]
    for layer = 1, layers do
        local t = (layer - 1) / (layers - 1)
        local width = height * 0.52 * (1 - t * 0.85)
        local thickness = math.max(width * (if layer == 1 then 0.5 else 0.38), tierGap * 1.7)
        local sway = Vector3.new(rng:NextNumber(-1, 1), 0, rng:NextNumber(-1, 1)) * width * 0.05
        makePart({
            Name = "Needles",
            Shape = Enum.PartType.Ball,
            -- The bottom skirt droops: thicker and wider than the upper tiers
            Size = Vector3.new(width, thickness, width),
            CFrame = CFrame.new(position + sway + Vector3.new(0, layerBottom + layerSpan * t, 0))
                * CFrame.Angles(rng:NextNumber(-0.04, 0.04), rng:NextNumber(0, math.pi), rng:NextNumber(-0.04, 0.04)),
            -- Lower tiers darker (shade), upper tiers lighter (sun)
            Color = jitterColor(rng, baseColor:Lerp(Color3.new(1, 1, 1), t * 0.14)),
            Material = Enum.Material.LeafyGrass,
            CanCollide = false,
        }, parent)
    end
    -- Spire tip
    makePart({
        Name = "Needles",
        Shape = Enum.PartType.Ball,
        Size = Vector3.new(height * 0.08, height * 0.16, height * 0.08),
        CFrame = CFrame.new(position + Vector3.new(0, layerBottom + layerSpan + height * 0.05, 0)),
        Color = baseColor:Lerp(Color3.new(1, 1, 1), 0.16),
        Material = Enum.Material.LeafyGrass,
        CanCollide = false,
    }, parent)
end

local function buildBirch(rng: Random, position: Vector3, parent: Instance)
    local height = rng:NextNumber(Config.MAP.TreeMinHeight, Config.MAP.TreeMaxHeight) * 0.85
    local trunkWidth = height * rng:NextNumber(0.05, 0.065)
    local crownBase = buildTrunk(rng, position, height, trunkWidth, BIRCH_TRUNK, BIRCH_TRUNK_DARK, parent, true)

    local baseColor = BIRCH_LEAF_COLORS[rng:NextInteger(1, #BIRCH_LEAF_COLORS)]
    local canopySize = height * rng:NextNumber(0.42, 0.55)
    -- The crown forks into two slender pale limbs, birch-style
    for _ = 1, 2 do
        local out = Vector3.new(rng:NextNumber(-1, 1), rng:NextNumber(1.6, 2.4), rng:NextNumber(-1, 1)).Unit
        makeLimb(
            "Branch",
            crownBase - Vector3.new(0, height * 0.06, 0),
            crownBase + out * height * 0.16,
            trunkWidth * 0.55,
            BIRCH_TRUNK,
            parent
        )
    end
    -- Airy, small paired tufts high on the trunk. Side tufts obey the same
    -- overlap rule as broadleaves: centers close enough that they must sink
    -- into the main tuft
    local mainCenter = crownBase + Vector3.new(0, canopySize * 0.2, 0)
    makeLeafBlob(rng, mainCenter, canopySize, baseColor, parent, true)
    for _ = 1, 2 do
        local out = Vector3.new(rng:NextNumber(-1, 1), rng:NextNumber(0.3, 0.8), rng:NextNumber(-1, 1)).Unit
        local tuftSize = canopySize * rng:NextNumber(0.5, 0.7)
        makeLeafBlob(
            rng,
            mainCenter + out * ((canopySize + tuftSize) * 0.325 * rng:NextNumber(0.7, 0.85)),
            tuftSize,
            jitterColor(rng, baseColor),
            parent
        )
    end
end

local function buildRock(rng: Random, position: Vector3, parent: Instance)
    -- Boulder cluster: one main rock plus 0-2 satellites, mossy top
    local size = rng:NextNumber(1.8, 4.5)
    for index = 1, rng:NextInteger(1, 3) do
        local pieceSize = if index == 1 then size else size * rng:NextNumber(0.35, 0.6)
        local offset = if index == 1
            then Vector3.zero
            else Vector3.new(rng:NextNumber(-1, 1), 0, rng:NextNumber(-1, 1)).Unit * (size * 0.8 + pieceSize * 0.4)
        makePart({
            Name = "Rock",
            Size = Vector3.new(pieceSize * rng:NextNumber(0.8, 1.4), pieceSize, pieceSize * rng:NextNumber(0.8, 1.4)),
            CFrame = CFrame.new(position + offset + Vector3.new(0, pieceSize / 3, 0))
                * CFrame.Angles(rng:NextNumber(0, 0.4), rng:NextNumber(0, math.pi), rng:NextNumber(0, 0.4)),
            Color = jitterColor(rng, ROCK_COLOR),
            Material = Enum.Material.Slate,
        }, parent)
    end
    if rng:NextNumber() < 0.6 then
        makePart({
            Name = "Moss",
            Shape = Enum.PartType.Ball,
            Size = Vector3.new(size * 0.9, size * 0.35, size * 0.9),
            CFrame = CFrame.new(position + Vector3.new(0, size * 0.75, 0)),
            Color = jitterColor(rng, MOSS_COLOR),
            Material = Enum.Material.Grass,
            CanCollide = false,
        }, parent)
    end
end

--------------------------------------------------------------------------------
-- Undergrowth: fallen mossy logs, cut stumps, mushroom clusters —
-- the small clutter that makes the forest floor feel lived-in
--------------------------------------------------------------------------------

local function buildLog(rng: Random, position: Vector3, parent: Instance)
    local length = rng:NextNumber(6, 11)
    local width = rng:NextNumber(1.3, 1.9)
    local yaw = rng:NextNumber(0, 2 * math.pi)
    local axis = Vector3.new(math.cos(yaw), rng:NextNumber(-0.04, 0.04), math.sin(yaw)).Unit
    local center = position + Vector3.new(0, width * 0.34, 0) -- slightly sunk into the ground
    makeLimb("Log", center - axis * length / 2, center + axis * length / 2, width, TRUNK_COLOR_DARK, parent)
    -- Moss saddle on top, weathered look
    makePart({
        Name = "Moss",
        Shape = Enum.PartType.Ball,
        Size = Vector3.new(length * rng:NextNumber(0.4, 0.6), width * 0.4, width * 1.05),
        CFrame = CFrame.new(
            center + Vector3.new(0, width * 0.42, 0) + axis * rng:NextNumber(-length / 5, length / 5),
            center + Vector3.new(0, width * 0.42, 0) + axis
        ) * CFrame.Angles(0, math.pi / 2, 0),
        Color = jitterColor(rng, MOSS_COLOR),
        Material = Enum.Material.Grass,
        CanCollide = false,
    }, parent)
    -- A snapped-off branch stub
    local stubDir = Vector3.new(-axis.Z, rng:NextNumber(0.6, 1.2), axis.X).Unit
    local stubBase = center + axis * rng:NextNumber(-length / 4, length / 4)
    makeLimb(
        "Stub",
        stubBase,
        stubBase + stubDir * width * rng:NextNumber(1.2, 1.8),
        width * 0.35,
        TRUNK_COLOR_DARK,
        parent
    )
end

local function buildStump(rng: Random, position: Vector3, parent: Instance)
    local width = rng:NextNumber(2.2, 3.2)
    local stumpHeight = rng:NextNumber(1.4, 2.4)
    makeLimb("Stump", position, position + Vector3.new(0, stumpHeight, 0), width, TRUNK_COLOR_DARK, parent)
    -- Pale sawn top face
    makeLimb(
        "StumpTop",
        position + Vector3.new(0, stumpHeight, 0),
        position + Vector3.new(0, stumpHeight + 0.15, 0),
        width * 0.88,
        CUT_WOOD_COLOR,
        parent
    )
    -- One exposed root
    local angle = rng:NextNumber(0, 2 * math.pi)
    local out = Vector3.new(math.cos(angle), 0, math.sin(angle))
    makeLimb(
        "Root",
        position + Vector3.new(0, width * 0.3, 0),
        position + out * width * rng:NextNumber(0.9, 1.3) - Vector3.new(0, width * 0.15, 0),
        width * 0.4,
        TRUNK_COLOR_DARK,
        parent
    )
end

local function buildMushrooms(rng: Random, position: Vector3, parent: Instance)
    local capColor = MUSHROOM_CAP_COLORS[rng:NextInteger(1, #MUSHROOM_CAP_COLORS)]
    for _ = 1, rng:NextInteger(1, 3) do
        local scale = rng:NextNumber(0.7, 1.3)
        local at = position + Vector3.new(rng:NextNumber(-1.6, 1.6), 0, rng:NextNumber(-1.6, 1.6))
        makeLimb("MushroomStem", at, at + Vector3.new(0, 0.9 * scale, 0), 0.4 * scale, MUSHROOM_STEM_COLOR, parent)
        makePart({
            Name = "MushroomCap",
            Shape = Enum.PartType.Ball,
            Size = Vector3.new(1.3 * scale, 0.7 * scale, 1.3 * scale),
            CFrame = CFrame.new(at + Vector3.new(0, 1 * scale, 0)),
            Color = jitterColor(rng, capColor),
            Material = Enum.Material.SmoothPlastic,
            CanCollide = false,
        }, parent)
    end
end

--------------------------------------------------------------------------------
-- Template trees: when the user drops realistic Toolbox tree models into
-- assets/trees/ (synced to ReplicatedStorage.TreeTemplates), the forest is
-- built by cloning THEM — the procedural species above become the fallback.
--------------------------------------------------------------------------------

-- Accepts either individual tree Models or a whole pack Model (a Model whose
-- direct children are themselves several Models): packs are unwrapped.
-- Sources, in priority order:
--   1. a "TreeTemplates" folder dropped in Workspace from Studio (quick test:
--      paste a Toolbox tree there and hit Play) — pulled out of the map so
--      the raw template never shows;
--   2. ReplicatedStorage.TreeTemplates (synced from assets/trees/, durable).
local function collectTreeTemplates(): { Model }
    local folder: Instance? = Workspace:FindFirstChild("TreeTemplates")
    if folder ~= nil then
        -- Hide the raw templates; clones are parented into the Forest folder
        folder.Parent = game:GetService("ServerStorage")
    else
        folder = ReplicatedStorage:FindFirstChild("TreeTemplates")
    end
    if folder == nil then
        return {}
    end
    local templates: { Model } = {}
    for _, child in folder:GetChildren() do
        if not child:IsA("Model") then
            continue
        end
        local subModels: { Model } = {}
        local hasDirectParts = false
        for _, grandChild in child:GetChildren() do
            if grandChild:IsA("Model") then
                table.insert(subModels, grandChild)
            elseif grandChild:IsA("BasePart") then
                hasDirectParts = true
            end
        end
        if #subModels >= 2 and not hasDirectParts then
            for _, subModel in subModels do
                if subModel:FindFirstChildWhichIsA("BasePart", true) ~= nil then
                    table.insert(templates, subModel)
                end
            end
        elseif child:FindFirstChildWhichIsA("BasePart", true) ~= nil then
            table.insert(templates, child)
        end
    end
    return templates
end

local function placeTemplateTree(rng: Random, template: Model, position: Vector3, parent: Instance)
    local clone = template:Clone()
    for _, descendant in clone:GetDescendants() do
        if descendant:IsA("BasePart") then
            descendant.Anchored = true
        elseif descendant:IsA("BaseScript") or descendant:IsA("ModuleScript") then
            descendant:Destroy() -- NEVER run code smuggled inside Toolbox models
        end
    end

    -- Normalize to the forest's height range regardless of authored scale
    local _, boxSize = clone:GetBoundingBox()
    local targetHeight = rng:NextNumber(Config.MAP.TreeMinHeight * 1.2, Config.MAP.TreeMaxHeight * 1.15)
    clone:ScaleTo(clone:GetScale() * targetHeight / math.max(boxSize.Y, 0.1))

    -- Random yaw, then drop the bounding box's underside onto the ground
    local pivot = clone:GetPivot()
    clone:PivotTo(CFrame.new(pivot.Position) * CFrame.Angles(0, rng:NextNumber(0, 2 * math.pi), 0) * pivot.Rotation)
    local boxCFrame, scaledSize = clone:GetBoundingBox()
    clone:PivotTo(clone:GetPivot() + (position + Vector3.new(0, scaledSize.Y / 2, 0)) - boxCFrame.Position)
    clone.Parent = parent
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

    -- Trees are planted just below the CAP surface (not the slab): burying
    -- them 1.2 studs deep was hiding the root flare inside the keycaps
    local treeGroundY = Config.MAP.KEYFLOOR.CapTopY - 0.3
    local templates = collectTreeTemplates()
    for _ = 1, Config.MAP.TreeCount do
        local spot = pickSpot(rng, Config.MAP.TreeSpacing)
        if spot ~= nil then
            table.insert(treeSpots, spot)
            local plantAt = Vector3.new(spot.X, treeGroundY, spot.Z)
            if #templates > 0 then
                placeTemplateTree(rng, templates[rng:NextInteger(1, #templates)], plantAt, forest)
            else
                local species = rng:NextNumber()
                if species < 0.35 then
                    buildConifer(rng, plantAt, forest)
                elseif species < 0.5 then
                    buildBirch(rng, plantAt, forest)
                else
                    -- ~8% of broadleaves are ancient giants: forest landmarks
                    buildBroadleaf(rng, plantAt, forest, rng:NextNumber() < 0.08)
                end
            end
        end
    end
    for _ = 1, Config.MAP.RockCount do
        local spot = pickSpot(rng, nil)
        if spot ~= nil then
            buildRock(rng, spot, forest)
        end
    end

    -- Undergrowth sits ON the keycap surface (trees are sunk into it, but a
    -- mushroom planted at slab height would vanish inside a cap)
    local groundY = Config.MAP.KEYFLOOR.CapTopY
    -- Mushrooms mostly cluster at tree trunks; logs and stumps scatter
    -- anywhere (a felled tree lies where it fell)
    local undergrowth: { { count: number, nearTrees: number, build: (Random, Vector3, Instance) -> () } } = {
        { count = Config.MAP.LogCount, nearTrees = 0, build = buildLog },
        { count = Config.MAP.StumpCount, nearTrees = 0, build = buildStump },
        { count = Config.MAP.MushroomCount, nearTrees = 0.7, build = buildMushrooms },
    }
    for _, kind in undergrowth do
        for _ = 1, kind.count do
            local spot = if rng:NextNumber() < kind.nearTrees then pickSpotNearTree(rng) else pickSpot(rng, nil)
            if spot ~= nil then
                kind.build(rng, Vector3.new(spot.X, groundY, spot.Z), forest)
            end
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
