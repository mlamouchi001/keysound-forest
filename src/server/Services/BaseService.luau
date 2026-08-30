--!strict
-- Assigns a base to every player, renders their stored keys on display slots,
-- and owns the two state transitions that persist keys:
--   deposit: hand -> profile (the ONLY place a key enters ProfileStore)
--   theft/withdraw: profile -> hand
-- Both transitions are synchronous (no yields), so a key can never exist in two
-- places at once. Milestone 5 adds the closable barrier.

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Types = require(ReplicatedStorage.Shared.Types)

local BaseLayout = require(script.Parent.Parent.Lib.BaseLayout)
local CarryService = require(script.Parent.CarryService)
local DataService = require(script.Parent.DataService)

local DISTANCE_TOLERANCE = 1.5
-- Steal-a-Brainrot-style base: a walled enclosure with ONE front gate covered
-- by the energy barrier, and key podiums lined along the side walls.
-- Floor top must clear the keyboard slab (Config.MAP.KEYFLOOR.SlabTopY = 1):
-- coplanar surfaces z-fight. 1.4 thick at y 0.5 -> top at 1.2, safely above.
local FLOOR_SIZE = Vector3.new(48, 1.4, 64)
local WALL_HEIGHT = 12
local WALL_THICKNESS = 2
local GATE_WIDTH = 14
local BARRIER_TICK_SECONDS = 0.25
local CLAIM_ZONE_SIZE = Config.BASES.ClaimZoneSize -- outlined claim hitbox in front of the gate
local CLAIM_TOUCH_DEBOUNCE = 0.5

export type BaseState = {
    model: Model,
    floor: BasePart,
    barrierLever: Part,
    claimSensor: Part,
    claimOutline: { Part },
    slotsFolder: Folder,
    walls: { Part },
    lasers: { Part },
    barrierApplied: boolean,
    owner: Player?,
    -- physical key displays along the side walls, keyed by instanceId
    displays: { [string]: Part },
    slotOf: { [string]: number },
    usedSlots: { [number]: boolean },
    -- owner's name carved on the wooden gate arch
    nameSign: TextLabel,
    -- per-base spawn pad: the owner's character loads HERE, never elsewhere
    spawnLocation: SpawnLocation,
    -- fuse machine physical state: keys waiting in the glass jar
    cauldron: Part,
    dome: Part,
    machineQueue: { string },
    machineParts: { [string]: BasePart },
}

local bases: { BaseState } = {}
local baseOf: { [Player]: BaseState } = {}
local machineRng = Random.new()

-- Wired to the machine prompts inside buildBase; defined in the machine section
local onMachineLoad: (base: BaseState, player: Player) -> ()
local onMachineFuse: (base: BaseState, player: Player) -> ()

local BaseService = {}

local function notify(player: Player, kind: string, message: string)
    Remotes.Notify:FireClient(player, { kind = kind, message = message })
end

local function getRoot(player: Player): BasePart?
    local character = player.Character
    local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
    if root ~= nil and root:IsA("BasePart") then
        return root
    end
    return nil
end

--------------------------------------------------------------------------------
-- Base geometry
--------------------------------------------------------------------------------

-- Floating in-world sign so base furniture is readable from afar
local function makeSign(part: Part, text: string, color: Color3)
    local billboard = Instance.new("BillboardGui")
    billboard.Name = "Sign"
    billboard.Size = UDim2.fromOffset(170, 40)
    billboard.StudsOffsetWorldSpace = Vector3.new(0, 3.5, 0)
    billboard.MaxDistance = 120

    local label = Instance.new("TextLabel")
    label.Size = UDim2.fromScale(1, 1)
    label.BackgroundTransparency = 1
    label.TextScaled = true
    label.Font = Enum.Font.GothamBold
    label.TextColor3 = color
    label.TextStrokeTransparency = 0.4
    label.Text = text
    label.Parent = billboard

    billboard.Parent = part
end

local function countKeys(data: Types.ProfileData): number
    local count = 0
    for _ in data.Keys do
        count += 1
    end
    return count
end

-- Key slot layout: two rows along the side walls, central walkway free.
-- Single source of truth for BOTH the floor pads and the display podiums.
local function slotOffset(slotIndex: number): (number, number)
    local side = (slotIndex - 1) % 2
    local row = (slotIndex - 1) // 2
    local x = if side == 0 then -18 else 18
    local z = -18 + row * 7
    return x, z
end

local function buildBase(index: number, cframe: CFrame): BaseState
    local model = Instance.new("Model")
    model.Name = `Base_{index}`

    -- Object space: -Z faces the forest center = the FRONT (gate side)
    local floorTop = FLOOR_SIZE.Y / 2
    local halfX = FLOOR_SIZE.X / 2
    local halfZ = FLOOR_SIZE.Z / 2

    local floor = Instance.new("Part")
    floor.Name = "Floor"
    floor.Size = FLOOR_SIZE
    floor.Color = Color3.fromRGB(120, 100, 80)
    floor.Material = Enum.Material.WoodPlanks
    floor.Anchored = true
    floor.CFrame = cframe
    floor.Parent = model

    -- The hatch hole is cut LATER, asynchronously (see Init): SubtractAsync
    -- yields on a web call, and cutting 12 floors inline here delays Init so
    -- much that players can load before base assignment is wired.
    local floorPart: BasePart = floor

    -- Solid enclosure walls (always CanCollide, for everyone): back, sides,
    -- and two front segments leaving a single central gate opening.
    local structure = Instance.new("Folder")
    structure.Name = "Structure"
    structure.Parent = model
    local segmentWidth = (FLOOR_SIZE.X - GATE_WIDTH) / 2
    local wallY = floorTop + WALL_HEIGHT / 2
    local wallSpecs = {
        {
            size = Vector3.new(FLOOR_SIZE.X + 2 * WALL_THICKNESS, WALL_HEIGHT, WALL_THICKNESS),
            offset = Vector3.new(0, wallY, halfZ + WALL_THICKNESS / 2),
        },
        {
            size = Vector3.new(WALL_THICKNESS, WALL_HEIGHT, FLOOR_SIZE.Z),
            offset = Vector3.new(-halfX - WALL_THICKNESS / 2, wallY, 0),
        },
        {
            size = Vector3.new(WALL_THICKNESS, WALL_HEIGHT, FLOOR_SIZE.Z),
            offset = Vector3.new(halfX + WALL_THICKNESS / 2, wallY, 0),
        },
        {
            size = Vector3.new(segmentWidth, WALL_HEIGHT, WALL_THICKNESS),
            offset = Vector3.new(-(GATE_WIDTH + segmentWidth) / 2, wallY, -halfZ - WALL_THICKNESS / 2),
        },
        {
            size = Vector3.new(segmentWidth, WALL_HEIGHT, WALL_THICKNESS),
            offset = Vector3.new((GATE_WIDTH + segmentWidth) / 2, wallY, -halfZ - WALL_THICKNESS / 2),
        },
        -- Gate arch above the opening
        {
            size = Vector3.new(GATE_WIDTH, 4, WALL_THICKNESS),
            offset = Vector3.new(0, floorTop + WALL_HEIGHT + 2, -halfZ - WALL_THICKNESS / 2),
        },
    }
    -- Full-height walls are split into three stacked bands: solid low band,
    -- LONG GLASS WINDOW ribbon running around the whole enclosure, solid top.
    -- (The gate arch keeps its single solid piece.)
    local WINDOW_BOTTOM = 5 -- band heights: 5 solid + 3 glass + 4 solid = 12
    local WINDOW_HEIGHT = 3
    local archNameLabel: TextLabel? = nil
    for wallIndex, spec in wallSpecs do
        if spec.size.Y == WALL_HEIGHT then
            local bands = {
                {
                    height = WINDOW_BOTTOM,
                    centerY = floorTop + WINDOW_BOTTOM / 2,
                    glass = false,
                },
                {
                    height = WINDOW_HEIGHT,
                    centerY = floorTop + WINDOW_BOTTOM + WINDOW_HEIGHT / 2,
                    glass = true,
                },
                {
                    height = WALL_HEIGHT - WINDOW_BOTTOM - WINDOW_HEIGHT,
                    centerY = floorTop + (WINDOW_BOTTOM + WINDOW_HEIGHT + WALL_HEIGHT) / 2,
                    glass = false,
                },
            }
            for bandIndex, band in bands do
                local piece = Instance.new("Part")
                piece.Name = `Wall_{wallIndex}_{bandIndex}`
                piece.Size = Vector3.new(spec.size.X, band.height, spec.size.Z)
                piece.Anchored = true
                piece.CFrame = cframe * CFrame.new(spec.offset.X, band.centerY, spec.offset.Z)
                if band.glass then
                    piece.Color = Color3.fromRGB(170, 215, 245)
                    piece.Material = Enum.Material.Glass
                    piece.Transparency = 0.45
                else
                    piece.Color = Color3.fromRGB(96, 84, 66)
                    piece.Material = Enum.Material.WoodPlanks
                end
                piece.Parent = structure
            end
        else
            -- Only the gate arch lands here: it doubles as the wooden NAME
            -- BOARD, the owner's name carved on its front face
            local wall = Instance.new("Part")
            wall.Name = `Wall_{wallIndex}`
            wall.Size = spec.size
            wall.Color = Color3.fromRGB(96, 84, 66)
            wall.Material = Enum.Material.WoodPlanks
            wall.Anchored = true
            local nameGui = Instance.new("SurfaceGui")
            nameGui.Name = "NameSign"
            nameGui.Face = Enum.NormalId.Front
            nameGui.CanvasSize = Vector2.new(420, 110)
            local ownerLabel = Instance.new("TextLabel")
            ownerLabel.Name = "OwnerLabel"
            ownerLabel.Size = UDim2.fromScale(0.9, 0.7)
            ownerLabel.Position = UDim2.fromScale(0.05, 0.15)
            ownerLabel.BackgroundTransparency = 1
            ownerLabel.Font = Enum.Font.GothamBlack
            ownerLabel.TextScaled = true
            ownerLabel.TextColor3 = Color3.fromRGB(58, 44, 30) -- carved into the wood
            ownerLabel.TextStrokeColor3 = Color3.fromRGB(140, 118, 90)
            ownerLabel.TextStrokeTransparency = 0.6
            ownerLabel.Text = ""
            ownerLabel.Parent = nameGui
            nameGui.Parent = wall
            archNameLabel = ownerLabel
            wall.CFrame = cframe * CFrame.new(spec.offset)
            wall.Parent = structure
        end
    end

    -- ROOF: two wooden slabs with a central GLASS SKYLIGHT strip (daylight
    -- keeps pouring in, matching the window ribbon). The gate arch pokes
    -- above it at the front. Walkable from outside.
    local roofY = floorTop + WALL_HEIGHT + 0.4
    local roofDepth = FLOOR_SIZE.Z + 2 * WALL_THICKNESS
    local roofSpecs = {
        { size = Vector3.new(21, 0.8, roofDepth), offset = Vector3.new(-15.5, roofY, 0), glass = false },
        { size = Vector3.new(21, 0.8, roofDepth), offset = Vector3.new(15.5, roofY, 0), glass = false },
        { size = Vector3.new(10, 0.8, roofDepth), offset = Vector3.new(0, roofY, 0), glass = true },
    }
    for roofIndex, spec in roofSpecs do
        local piece = Instance.new("Part")
        piece.Name = `Roof_{roofIndex}`
        piece.Size = spec.size
        piece.Anchored = true
        piece.CFrame = cframe * CFrame.new(spec.offset)
        if spec.glass then
            piece.Color = Color3.fromRGB(170, 215, 245)
            piece.Material = Enum.Material.Glass
            piece.Transparency = 0.45
            piece.CastShadow = false -- sunlight passes through the skylight
        else
            piece.Color = Color3.fromRGB(84, 72, 56)
            piece.Material = Enum.Material.WoodPlanks
        end
        piece.Parent = structure
    end
    -- Two warm ceiling lights so the covered interior never goes gloomy
    for _, lightZ in { -16, 16 } do
        local lightAnchor = Instance.new("Part")
        lightAnchor.Name = "CeilingLight"
        lightAnchor.Size = Vector3.new(1.4, 0.3, 1.4)
        lightAnchor.Color = Color3.fromRGB(255, 236, 190)
        lightAnchor.Material = Enum.Material.Neon
        lightAnchor.Anchored = true
        lightAnchor.CanCollide = false
        lightAnchor.CFrame = cframe * CFrame.new(0, floorTop + WALL_HEIGHT - 0.2, lightZ)
        local light = Instance.new("PointLight")
        light.Color = Color3.fromRGB(255, 236, 200)
        light.Brightness = 0.9
        light.Range = 26
        light.Parent = lightAnchor
        lightAnchor.Parent = structure
    end

    -- UNDERGROUND AQUARIUM: a GIANT transparent corridor (22 x 16 x 84
    -- interior, crystal-clear glass floor/walls/ceiling) tunnelled beneath
    -- the base, sunk in WATER on both sides and below (Terrain water filled
    -- in Init), sealed by a deep-blue shell. Client fish: src/client/Aquarium.
    do
        local function underPart(
            name: string,
            size: Vector3,
            offset: CFrame,
            color: Color3,
            material: Enum.Material,
            transparency: number?
        ): Part
            local part = Instance.new("Part")
            part.Name = name
            part.Size = size
            part.Color = color
            part.Material = material
            part.Transparency = transparency or 0
            part.Anchored = true
            part.CFrame = cframe * offset
            part.Parent = structure
            return part
        end
        local WOOD = Color3.fromRGB(110, 92, 72)
        local GLASS = Color3.fromRGB(205, 236, 246)
        local DEEP = Color3.fromRGB(16, 38, 66)

        -- Shaft under the hatch, down to the aquarium ceiling
        underPart("ShaftWall", Vector3.new(0.6, 4.2, 6.8), CFrame.new(-21.4, -2.7, 26), WOOD, Enum.Material.WoodPlanks)
        underPart("ShaftWall", Vector3.new(0.6, 4.2, 6.8), CFrame.new(-14.6, -2.7, 26), WOOD, Enum.Material.WoodPlanks)
        underPart("ShaftWall", Vector3.new(6.8, 4.2, 0.6), CFrame.new(-18, -2.7, 22.6), WOOD, Enum.Material.WoodPlanks)
        underPart("ShaftWall", Vector3.new(6.8, 4.2, 0.6), CFrame.new(-18, -2.7, 29.4), WOOD, Enum.Material.WoodPlanks)

        -- Truss ladder: natively climbable, aquarium floor up through the hatch
        local ladder = Instance.new("TrussPart")
        ladder.Name = "CorridorLadder"
        ladder.Size = Vector3.new(2, 24, 2)
        ladder.Color = Color3.fromRGB(140, 120, 92)
        ladder.Material = Enum.Material.Wood
        ladder.Anchored = true
        ladder.CFrame = cframe * CFrame.new(-18, -8.6, 27.2)
        ladder.Parent = structure

        -- The all-glass box, crystal clear (fish swim under your feet too)
        underPart(
            "CorridorFloor",
            Vector3.new(22.8, 0.6, 85),
            CFrame.new(-18, -20.9, 1),
            GLASS,
            Enum.Material.Glass,
            0.5
        )
        underPart(
            "CorridorGlass",
            Vector3.new(0.4, 16.6, 85),
            CFrame.new(-29.2, -12.6, 1),
            GLASS,
            Enum.Material.Glass,
            0.65
        )
        underPart(
            "CorridorGlass",
            Vector3.new(0.4, 16.6, 85),
            CFrame.new(-6.8, -12.6, 1),
            GLASS,
            Enum.Material.Glass,
            0.65
        )
        underPart(
            "CorridorGlass",
            Vector3.new(22.8, 0.4, 64.1),
            CFrame.new(-18, -4.4, -9.45),
            GLASS,
            Enum.Material.Glass,
            0.65
        )
        -- ceiling pieces around and behind the shaft opening
        underPart(
            "CorridorGlass",
            Vector3.new(7.8, 0.4, 6.8),
            CFrame.new(-25.3, -4.4, 26),
            GLASS,
            Enum.Material.Glass,
            0.65
        )
        underPart(
            "CorridorGlass",
            Vector3.new(7.8, 0.4, 6.8),
            CFrame.new(-10.7, -4.4, 26),
            GLASS,
            Enum.Material.Glass,
            0.65
        )
        underPart(
            "CorridorGlass",
            Vector3.new(22.8, 0.4, 14),
            CFrame.new(-18, -4.4, 36.4),
            GLASS,
            Enum.Material.Glass,
            0.65
        )
        underPart(
            "CorridorGlass",
            Vector3.new(22.8, 17, 0.4),
            CFrame.new(-18, -12.6, -41.2),
            GLASS,
            Enum.Material.Glass,
            0.65
        )
        underPart(
            "CorridorGlass",
            Vector3.new(22.8, 17, 0.4),
            CFrame.new(-18, -12.6, 43.2),
            GLASS,
            Enum.Material.Glass,
            0.65
        )

        -- Deep-blue backdrop shell sealing the underwater void
        underPart(
            "AquariumShell",
            Vector3.new(0.8, 26, 98),
            CFrame.new(-44.6, -12.5, 1),
            DEEP,
            Enum.Material.SmoothPlastic
        )
        underPart(
            "AquariumShell",
            Vector3.new(0.8, 26, 98),
            CFrame.new(8.6, -12.5, 1),
            DEEP,
            Enum.Material.SmoothPlastic
        )
        underPart(
            "AquariumShell",
            Vector3.new(54, 26, 0.8),
            CFrame.new(-18, -12.5, -47.6),
            DEEP,
            Enum.Material.SmoothPlastic
        )
        underPart(
            "AquariumShell",
            Vector3.new(54, 26, 0.8),
            CFrame.new(-18, -12.5, 49.6),
            DEEP,
            Enum.Material.SmoothPlastic
        )
        underPart(
            "AquariumShell",
            Vector3.new(53, 0.8, 97),
            CFrame.new(-18, -25.4, 1),
            DEEP,
            Enum.Material.SmoothPlastic
        )

        -- Soft lights along the gallery
        for _, lightZ in { -26, 0, 22 } do
            local lampAnchor = underPart(
                "AquariumLamp",
                Vector3.new(1.4, 0.25, 1.4),
                CFrame.new(-18, -4.9, lightZ),
                Color3.fromRGB(200, 235, 255),
                Enum.Material.Neon
            )
            local lamp = Instance.new("PointLight")
            lamp.Color = Color3.fromRGB(180, 225, 255)
            lamp.Brightness = 1
            lamp.Range = 26
            lamp.Parent = lampAnchor
        end
    end

    -- Square pads marking every key slot on the floor (visible even when the
    -- slot is empty): dark frame with a lighter wooden inlay
    for slotIndex = 1, Config.BASES.SlotCount do
        local slotX, slotZ = slotOffset(slotIndex)
        local pad = Instance.new("Part")
        pad.Name = "SlotPad"
        pad.Size = Vector3.new(4.4, 0.12, 4.4)
        pad.Color = Color3.fromRGB(56, 46, 38)
        pad.Material = Enum.Material.SmoothPlastic
        pad.Anchored = true
        pad.CFrame = cframe * CFrame.new(slotX, floorTop + 0.06, slotZ)
        pad.Parent = structure
        local inlay = Instance.new("Part")
        inlay.Name = "SlotPadInlay"
        inlay.Size = Vector3.new(3.5, 0.12, 3.5)
        inlay.Color = Color3.fromRGB(158, 132, 96)
        inlay.Material = Enum.Material.WoodPlanks
        inlay.Anchored = true
        inlay.CFrame = cframe * CFrame.new(slotX, floorTop + 0.14, slotZ)
        inlay.Parent = structure
    end

    -- Invisible anchor above the arch: the client hangs the big base sign
    -- (owner · value · barrier timer) on it — see src/client/Barrier.luau
    local signAnchor = Instance.new("Part")
    signAnchor.Name = "SignAnchor"
    signAnchor.Size = Vector3.new(1, 1, 1)
    signAnchor.Transparency = 1
    signAnchor.Anchored = true
    signAnchor.CanCollide = false
    signAnchor.CFrame = cframe * CFrame.new(0, floorTop + WALL_HEIGHT + 6, -halfZ)
    signAnchor.Parent = model

    -- Barrier DOOR covering the gate: an always-invisible collision panel plus
    -- a row of vertical red LASER bars (visible only while locked). Open =
    -- walk-through; closed = CanCollide for everyone server-side (the owner's
    -- client lets its own character through locally — see
    -- src/client/Barrier.luau; security never relies on physics, theft
    -- re-checks barrier state server-side).
    local barrierDoor = Instance.new("Part")
    barrierDoor.Name = "BarrierDoor"
    barrierDoor.Size = Vector3.new(GATE_WIDTH, WALL_HEIGHT, 1)
    barrierDoor.Anchored = true
    barrierDoor.CanCollide = false
    barrierDoor.Transparency = 1
    barrierDoor.CFrame = cframe * CFrame.new(0, wallY, -halfZ - WALL_THICKNESS / 2)
    barrierDoor.Parent = model

    local lasersFolder = Instance.new("Folder")
    lasersFolder.Name = "Lasers"
    lasersFolder.Parent = model
    local lasers: { Part } = {}
    local laserCount = 7
    for laserIndex = 1, laserCount do
        local x = -GATE_WIDTH / 2 + laserIndex * GATE_WIDTH / (laserCount + 1)
        local laser = Instance.new("Part")
        laser.Name = `Laser_{laserIndex}`
        laser.Size = Vector3.new(0.45, WALL_HEIGHT - 0.5, 0.45)
        laser.Color = Color3.fromRGB(255, 60, 60)
        laser.Material = Enum.Material.Neon
        laser.Anchored = true
        laser.CanCollide = false
        laser.Transparency = 1
        laser.CFrame = cframe * CFrame.new(x, wallY, -halfZ - WALL_THICKNESS / 2)
        laser.Parent = lasersFolder
        table.insert(lasers, laser)
    end

    -- Red LOCK disc on the floor of the central walkway: the owner steps on it
    -- (or presses E) to slam the barrier shut behind an intruder
    local barrierLever = Instance.new("Part")
    barrierLever.Name = "BarrierLever"
    barrierLever.Shape = Enum.PartType.Cylinder
    barrierLever.Size = Vector3.new(0.4, 7, 7)
    barrierLever.Color = Color3.fromRGB(230, 50, 50)
    barrierLever.Material = Enum.Material.Neon
    barrierLever.Anchored = true
    barrierLever.CanCollide = false
    barrierLever.CFrame = cframe * CFrame.new(0, floorTop + 0.2, -8) * CFrame.Angles(0, 0, math.pi / 2)
    barrierLever.Parent = model

    -- Claim zone: an outlined square IN FRONT of the gate delimiting the
    -- deposit hitbox. Walking into it with a carried key banks the key
    -- automatically — no button.
    local zoneCenter = CFrame.new(0, 0, -halfZ - WALL_THICKNESS - CLAIM_ZONE_SIZE / 2 - 2)

    -- Solid deck for the claim zone, flush with the keycap surface: the
    -- keyboard is cut out here, and without a deck the dark slab showed
    -- through as an ugly gray pit
    local floorCfg = Config.MAP.KEYFLOOR
    local padHeight = floorCfg.CapTopY - floorCfg.SlabTopY
    local claimPad = Instance.new("Part")
    claimPad.Name = "ClaimPad"
    claimPad.Size = Vector3.new(CLAIM_ZONE_SIZE + 1, padHeight, CLAIM_ZONE_SIZE + 1)
    claimPad.Color = Color3.fromRGB(120, 100, 80)
    claimPad.Material = Enum.Material.WoodPlanks
    claimPad.Anchored = true
    claimPad.CFrame = cframe * zoneCenter * CFrame.new(0, floorCfg.SlabTopY + padHeight / 2 - cframe.Position.Y, 0)
    claimPad.Parent = model

    -- RAMP through the gate: the claim deck sits at keycap height, above the
    -- base floor — a wooden ramp bridges the drop instead of a step
    local rampHigh = floorCfg.CapTopY - cframe.Position.Y -- claim deck top, base-relative
    local rampLow = floorTop
    local rampRun = 6.4
    local rampAngle = math.atan((rampHigh - rampLow) / rampRun)
    local rampStartZ = -(halfZ + WALL_THICKNESS + 2) -- claim deck's near edge
    local ramp = Instance.new("Part")
    ramp.Name = "GateRamp"
    ramp.Size = Vector3.new(GATE_WIDTH - 1, 0.3, rampRun + 0.8)
    ramp.Color = Color3.fromRGB(110, 92, 72)
    ramp.Material = Enum.Material.WoodPlanks
    ramp.Anchored = true
    ramp.CFrame = cframe
        * CFrame.new(0, (rampHigh + rampLow) / 2 - 0.1, rampStartZ + rampRun / 2)
        * CFrame.Angles(rampAngle, 0, 0)
    ramp.Parent = model

    local claimOutline: { Part } = {}
    local borderSpecs = {
        { size = Vector3.new(CLAIM_ZONE_SIZE + 0.8, 0.3, 0.8), offset = Vector3.new(0, 0, -CLAIM_ZONE_SIZE / 2) },
        { size = Vector3.new(CLAIM_ZONE_SIZE + 0.8, 0.3, 0.8), offset = Vector3.new(0, 0, CLAIM_ZONE_SIZE / 2) },
        { size = Vector3.new(0.8, 0.3, CLAIM_ZONE_SIZE + 0.8), offset = Vector3.new(-CLAIM_ZONE_SIZE / 2, 0, 0) },
        { size = Vector3.new(0.8, 0.3, CLAIM_ZONE_SIZE + 0.8), offset = Vector3.new(CLAIM_ZONE_SIZE / 2, 0, 0) },
    }
    for borderIndex, spec in borderSpecs do
        local border = Instance.new("Part")
        border.Name = `ClaimBorder_{borderIndex}`
        border.Size = spec.size
        border.Color = Color3.fromRGB(90, 90, 90)
        border.Material = Enum.Material.Neon
        border.Anchored = true
        border.CanCollide = false
        border.CFrame = cframe
            * zoneCenter
            * CFrame.new(spec.offset + Vector3.new(0, Config.MAP.KEYFLOOR.CapTopY + 0.15, 0))
        border.Parent = model
        table.insert(claimOutline, border)
    end

    local claimSensor = Instance.new("Part")
    claimSensor.Name = "ClaimSensor"
    claimSensor.Size = Vector3.new(CLAIM_ZONE_SIZE, 5, CLAIM_ZONE_SIZE)
    claimSensor.Transparency = 1
    claimSensor.Anchored = true
    claimSensor.CanCollide = false
    claimSensor.CFrame = cframe * zoneCenter * CFrame.new(0, Config.MAP.KEYFLOOR.CapTopY + 2.5, 0)
    claimSensor.Parent = model

    -- FUSE MACHINE, Steal-a-Brainrot style: a round metal pedestal carrying
    -- a BIG glass fusion chamber (the loaded keys orbit inside it — the part
    -- is named "Dome" for CauldronUI's preview), glowing green rings, a domed
    -- cap with an antenna, two side tanks fed by pipes, and a tilted console
    -- (screen + green load button + lever). The collidable core keeps the
    -- name "Cauldron" for CauldronService's nearest-machine lookup.
    local machineBase = cframe * CFrame.new(0, floorTop, halfZ - 5)
    local METAL_DARK = Color3.fromRGB(58, 52, 74)
    local METAL_MID = Color3.fromRGB(84, 76, 108)
    local NEON_GREEN = Color3.fromRGB(96, 255, 160)

    local fuseMachine = Instance.new("Part") -- chamber base drum (collidable anchor)
    fuseMachine.Name = "Cauldron"
    fuseMachine.Shape = Enum.PartType.Cylinder
    fuseMachine.Size = Vector3.new(1, 6.6, 6.6)
    fuseMachine.Color = METAL_MID
    fuseMachine.Material = Enum.Material.Metal
    fuseMachine.Anchored = true
    fuseMachine.CFrame = machineBase * CFrame.new(0, 2.6, 0) * CFrame.Angles(0, 0, math.pi / 2)
    fuseMachine.Parent = model

    local function machinePart(
        name: string,
        shape: Enum.PartType,
        size: Vector3,
        color: Color3,
        material: Enum.Material,
        offset: CFrame,
        transparency: number?
    ): Part
        local part = Instance.new("Part")
        part.Name = name
        part.Shape = shape
        part.Size = size
        part.Color = color
        part.Material = material
        part.Transparency = transparency or 0
        part.Anchored = true
        part.CanCollide = false
        part.CFrame = machineBase * offset
        part.Parent = fuseMachine
        return part
    end

    local upright = CFrame.Angles(0, 0, math.pi / 2) -- cylinder axis -> vertical

    -- Round stepped pedestal
    machinePart(
        "PedestalLow",
        Enum.PartType.Cylinder,
        Vector3.new(0.6, 9.4, 9.4),
        METAL_DARK,
        Enum.Material.Metal,
        CFrame.new(0, 0.3, 0) * upright
    )
    machinePart(
        "PedestalHigh",
        Enum.PartType.Cylinder,
        Vector3.new(1, 7.6, 7.6),
        METAL_MID,
        Enum.Material.DiamondPlate,
        CFrame.new(0, 1.1, 0) * upright
    )

    -- BIG glass fusion chamber (the loaded keys wait inside it)
    -- NOT Glass material: the engine culls SurfaceGuis (the keys' letters)
    -- behind Glass — transparent SmoothPlastic renders them fine
    local domePart = machinePart(
        "Dome",
        Enum.PartType.Cylinder,
        Vector3.new(5.2, 6, 6),
        Color3.fromRGB(168, 235, 225),
        Enum.Material.SmoothPlastic,
        CFrame.new(0, 5.7, 0) * upright,
        0.55
    )
    -- Energy core humming inside the chamber
    local core = machinePart(
        "EnergyCore",
        Enum.PartType.Cylinder,
        Vector3.new(5, 0.5, 0.5),
        NEON_GREEN,
        Enum.Material.Neon,
        CFrame.new(0, 5.7, 0) * upright,
        0.2
    )
    local coreLight = Instance.new("PointLight")
    coreLight.Color = NEON_GREEN
    coreLight.Brightness = 1.2
    coreLight.Range = 14
    coreLight.Parent = core

    -- Glowing rings sealing the chamber top and bottom
    machinePart(
        "RingLow",
        Enum.PartType.Cylinder,
        Vector3.new(0.3, 6.8, 6.8),
        NEON_GREEN,
        Enum.Material.Neon,
        CFrame.new(0, 3.05, 0) * upright
    )
    machinePart(
        "RingHigh",
        Enum.PartType.Cylinder,
        Vector3.new(0.3, 6.8, 6.8),
        NEON_GREEN,
        Enum.Material.Neon,
        CFrame.new(0, 8.35, 0) * upright
    )

    -- Domed cap with antenna
    machinePart(
        "Cap",
        Enum.PartType.Cylinder,
        Vector3.new(0.9, 7, 7),
        METAL_MID,
        Enum.Material.Metal,
        CFrame.new(0, 8.9, 0) * upright
    )
    machinePart(
        "CapDome",
        Enum.PartType.Ball,
        Vector3.new(4.6, 1.9, 4.6),
        METAL_DARK,
        Enum.Material.Metal,
        CFrame.new(0, 9.6, 0)
    )
    machinePart(
        "Antenna",
        Enum.PartType.Cylinder,
        Vector3.new(1.4, 0.28, 0.28),
        METAL_DARK,
        Enum.Material.Metal,
        CFrame.new(0, 10.3, 0) * upright
    )
    local orb = machinePart(
        "AntennaOrb",
        Enum.PartType.Ball,
        Vector3.new(0.8, 0.8, 0.8),
        NEON_GREEN,
        Enum.Material.Neon,
        CFrame.new(0, 11.1, 0)
    )
    local orbLight = Instance.new("PointLight")
    orbLight.Color = NEON_GREEN
    orbLight.Brightness = 0.8
    orbLight.Range = 10
    orbLight.Parent = orb

    -- Side tanks + pipes feeding the chamber
    for _, sideX in { -5.4, 5.4 } do
        machinePart(
            "Tank",
            Enum.PartType.Cylinder,
            Vector3.new(4.6, 2.5, 2.5),
            METAL_DARK,
            Enum.Material.Metal,
            CFrame.new(sideX, 3.1, 1) * upright
        )
        machinePart(
            "TankCap",
            Enum.PartType.Ball,
            Vector3.new(2.5, 1.4, 2.5),
            METAL_MID,
            Enum.Material.Metal,
            CFrame.new(sideX, 5.5, 1)
        )
        machinePart(
            "TankWindow",
            Enum.PartType.Cylinder,
            Vector3.new(0.25, 2.6, 2.6),
            NEON_GREEN,
            Enum.Material.Neon,
            CFrame.new(sideX, 2.2, 1) * upright,
            0.3
        )
        machinePart(
            "PipeVertical",
            Enum.PartType.Cylinder,
            Vector3.new(3.4, 0.8, 0.8),
            METAL_MID,
            Enum.Material.Metal,
            CFrame.new(sideX, 7.2, 1) * upright
        )
        machinePart(
            "PipeElbow",
            Enum.PartType.Ball,
            Vector3.new(0.9, 0.9, 0.9),
            METAL_MID,
            Enum.Material.Metal,
            CFrame.new(sideX, 8.9, 1)
        )
        machinePart(
            "PipeHorizontal",
            Enum.PartType.Cylinder,
            Vector3.new(math.abs(sideX) - 2.6, 0.8, 0.8),
            METAL_MID,
            Enum.Material.Metal,
            CFrame.new(sideX / 2 + (if sideX > 0 then 1.3 else -1.3), 8.9, 1)
        )
    end

    -- Tilted CONSOLE in front: screen, green load button, lever
    machinePart(
        "ConsoleStand",
        Enum.PartType.Block,
        Vector3.new(5.6, 2.2, 1.2),
        METAL_DARK,
        Enum.Material.Metal,
        CFrame.new(0, 1.1, -4.6)
    )
    machinePart(
        "ConsoleDesk",
        Enum.PartType.Block,
        Vector3.new(6, 0.4, 2),
        METAL_MID,
        Enum.Material.DiamondPlate,
        CFrame.new(0, 2.3, -4.6) * CFrame.Angles(math.rad(-12), 0, 0)
    )
    local screen = machinePart(
        "Screen",
        Enum.PartType.Block,
        Vector3.new(3.4, 2.4, 0.3),
        Color3.fromRGB(16, 24, 20),
        Enum.Material.Glass,
        CFrame.new(0, 3.6, -4.3) * CFrame.Angles(math.rad(-12), 0, 0)
    )

    local screenGui = Instance.new("SurfaceGui")
    screenGui.Face = Enum.NormalId.Front
    screenGui.CanvasSize = Vector2.new(190, 140)
    screenGui.LightInfluence = 0
    screenGui.Brightness = 2
    local screenTitle = Instance.new("TextLabel")
    screenTitle.Size = UDim2.new(1, 0, 0, 40)
    screenTitle.Position = UDim2.fromOffset(0, 8)
    screenTitle.BackgroundTransparency = 1
    screenTitle.Font = Enum.Font.Code
    screenTitle.TextScaled = true
    screenTitle.TextColor3 = Color3.fromRGB(120, 255, 180)
    screenTitle.Text = "⚗ FUSE MACHINE"
    screenTitle.Parent = screenGui
    local screenStatus = Instance.new("TextLabel")
    screenStatus.Size = UDim2.new(1, -12, 0, 70)
    screenStatus.Position = UDim2.fromOffset(6, 56)
    screenStatus.BackgroundTransparency = 1
    screenStatus.Font = Enum.Font.Code
    screenStatus.TextScaled = true
    screenStatus.TextWrapped = true
    screenStatus.TextColor3 = Color3.fromRGB(90, 220, 150)
    screenStatus.Text = "1. Choisis tes touches\n2. Bouton vert\n3. Tire le levier"
    screenStatus.Parent = screenGui
    screenGui.Parent = screen

    -- GREEN BUTTON on the desk (right side)
    machinePart(
        "LoadButtonBase",
        Enum.PartType.Cylinder,
        Vector3.new(0.3, 1.3, 1.3),
        METAL_DARK,
        Enum.Material.Metal,
        CFrame.new(2.1, 2.6, -4.5) * upright
    )
    local loadButton = machinePart(
        "LoadButton",
        Enum.PartType.Ball,
        Vector3.new(1, 0.55, 1),
        NEON_GREEN,
        Enum.Material.Neon,
        CFrame.new(2.1, 2.85, -4.5)
    )

    -- LEVER on the desk (left side)
    machinePart(
        "LeverBase",
        Enum.PartType.Block,
        Vector3.new(1.1, 0.5, 1.1),
        METAL_DARK,
        Enum.Material.Metal,
        CFrame.new(-2.1, 2.6, -4.5)
    )
    machinePart(
        "LeverStick",
        Enum.PartType.Cylinder,
        Vector3.new(1.7, 0.22, 0.22),
        Color3.fromRGB(180, 180, 188),
        Enum.Material.Metal,
        CFrame.new(-2.1, 3.3, -4.7) * upright * CFrame.Angles(0, 0, math.rad(20))
    )
    local fuseLever = machinePart(
        "LeverKnob",
        Enum.PartType.Ball,
        Vector3.new(0.66, 0.66, 0.66),
        Color3.fromRGB(220, 70, 70),
        Enum.Material.Neon,
        CFrame.new(-2.1, 4.1, -4.95)
    )

    -- The three interaction prompts CauldronUI listens for
    local loadPrompt = Instance.new("ProximityPrompt")
    loadPrompt.ActionText = "Mettre les touches"
    loadPrompt.ObjectText = "CauldronLoad" -- CauldronUI listens for this tag
    loadPrompt.MaxActivationDistance = Config.CARRY.PickupPromptRange
    loadPrompt.RequiresLineOfSight = false
    loadPrompt.Parent = loadButton

    local screenPrompt = Instance.new("ProximityPrompt")
    screenPrompt.ActionText = "Voir les recettes"
    screenPrompt.ObjectText = "Cauldron" -- CauldronUI listens for this tag
    screenPrompt.MaxActivationDistance = Config.CARRY.PickupPromptRange
    screenPrompt.RequiresLineOfSight = false
    screenPrompt.Parent = screen

    local runPrompt = Instance.new("ProximityPrompt")
    runPrompt.ActionText = "Lancer la fusion"
    runPrompt.ObjectText = "CauldronLever"
    runPrompt.MaxActivationDistance = Config.CARRY.PickupPromptRange
    runPrompt.RequiresLineOfSight = false
    runPrompt.Parent = fuseLever

    makeSign(barrierLever, "🔒 LOCK", Color3.fromRGB(255, 120, 120))

    local slotsFolder = Instance.new("Folder")
    slotsFolder.Name = "Slots"
    slotsFolder.Parent = model

    model.Parent = Workspace:FindFirstChild("Bases")

    -- Visible SPAWN PAD near the gate: a wooden disc with a glowing ring.
    -- MUST be Neutral: a non-neutral SpawnLocation invalidates
    -- Player.RespawnLocation and the engine falls back to the world origin.
    -- Safe anyway: CharacterAutoLoads is off, characters only load through
    -- assignBase, always with RespawnLocation already set.
    local baseSpawn = Instance.new("SpawnLocation")
    baseSpawn.Name = "BaseSpawn"
    baseSpawn.Size = Vector3.new(6, 0.3, 6)
    baseSpawn.Color = Color3.fromRGB(88, 74, 58)
    baseSpawn.Material = Enum.Material.WoodPlanks
    baseSpawn.CanCollide = false
    baseSpawn.Anchored = true
    baseSpawn.Enabled = true
    baseSpawn.Neutral = true
    baseSpawn.Duration = 0
    baseSpawn.CFrame = cframe * CFrame.new(0, floorTop + 0.15, -8)
    baseSpawn.Parent = model
    local spawnRing = Instance.new("Part")
    spawnRing.Name = "BaseSpawnRing"
    spawnRing.Shape = Enum.PartType.Cylinder
    spawnRing.Size = Vector3.new(0.12, 7, 7)
    spawnRing.Color = Color3.fromRGB(140, 220, 255)
    spawnRing.Material = Enum.Material.Neon
    spawnRing.Transparency = 0.25
    spawnRing.CanCollide = false
    spawnRing.Anchored = true
    spawnRing.CFrame = cframe * CFrame.new(0, floorTop + 0.08, -8) * CFrame.Angles(0, 0, math.rad(90))
    spawnRing.Parent = model

    local state: BaseState = {
        model = model,
        floor = floorPart,
        spawnLocation = baseSpawn,
        barrierLever = barrierLever,
        claimSensor = claimSensor,
        claimOutline = claimOutline,
        slotsFolder = slotsFolder,
        walls = { barrierDoor },
        lasers = lasers,
        barrierApplied = false,
        owner = nil,
        displays = {},
        slotOf = {},
        usedSlots = {},
        nameSign = archNameLabel :: TextLabel,
        cauldron = fuseMachine,
        dome = domePart,
        machineQueue = {},
        machineParts = {},
    }

    -- Physical machine interactions (server-authoritative)
    loadPrompt.Triggered:Connect(function(player: Player)
        onMachineLoad(state, player)
    end)
    runPrompt.Triggered:Connect(function(player: Player)
        onMachineFuse(state, player)
    end)

    return state
end

local function createBases()
    local container = Workspace:FindFirstChild("Bases")
    if container == nil then
        container = Instance.new("Folder")
        container.Name = "Bases"
        container.Parent = Workspace
    end

    -- Map-provided bases: any child model holding a "Floor" part
    local provided = 0
    for _, child in container:GetChildren() do
        if child:IsA("Model") then
            local floor = child:FindFirstChild("Floor")
            if floor ~= nil and floor:IsA("Part") then
                provided += 1
                local state = buildBase(provided, floor.CFrame)
                child:Destroy() -- replace with the generated structure at the same spot
                table.insert(bases, state)
            end
        end
    end

    if provided == 0 then
        -- Seeded random scatter (never symmetric) shared with MapService
        for index, cframe in BaseLayout.GetCFrames() do
            table.insert(bases, buildBase(index, cframe))
        end
    end
end

--------------------------------------------------------------------------------
-- Barrier: server-authoritative close/cooldown cycle.
-- Timestamps use Workspace:GetServerTimeNow() (synchronized clock) and live as
-- replicated attributes on the base model so every client can render the timer.
--------------------------------------------------------------------------------

function BaseService.IsBarrierClosed(base: BaseState): boolean
    local closedUntil = base.model:GetAttribute("BarrierClosedUntil")
    return typeof(closedUntil) == "number" and Workspace:GetServerTimeNow() < closedUntil
end

local function applyBarrierPhysics(base: BaseState, closed: boolean)
    if base.barrierApplied == closed then
        return
    end
    base.barrierApplied = closed
    for _, wall in base.walls do
        wall.CanCollide = closed -- invisible collision panel
    end
    for _, laser in base.lasers do
        laser.Transparency = if closed then 0.05 else 1
    end
end

-- Close the caller's barrier. Anti-abuse: refused while already closed and
-- during the whole cooldown window (Config.BARRIER.Cooldown after reopening).
local function tryCloseBarrier(player: Player)
    local base = baseOf[player]
    if base == nil then
        return
    end
    local now = Workspace:GetServerTimeNow()
    if BaseService.IsBarrierClosed(base) then
        return
    end
    local cooldownUntil = base.model:GetAttribute("BarrierCooldownUntil")
    if typeof(cooldownUntil) == "number" and now < cooldownUntil then
        notify(player, "Error", `Barrier on cooldown for {math.ceil(cooldownUntil - now)}s.`)
        return
    end

    local closedUntil = now + Config.BARRIER.CloseDuration
    base.model:SetAttribute("BarrierClosedUntil", closedUntil)
    base.model:SetAttribute("BarrierCooldownUntil", closedUntil + Config.BARRIER.Cooldown)
    applyBarrierPhysics(base, true)
    notify(player, "Success", `Barrier closed for {Config.BARRIER.CloseDuration}s!`)
end

--------------------------------------------------------------------------------
-- Base value (replicated attribute shown on the gate sign)
--------------------------------------------------------------------------------

-- Total shop value of the keys stored in a base, shown on the base billboard
local function updateBaseValue(base: BaseState)
    local owner = base.owner
    local data = if owner then DataService.GetData(owner) else nil
    if data == nil then
        base.model:SetAttribute("BaseValue", nil)
        return
    end
    local total = 0
    for _, keyInstance in data.Keys do
        local keyDef = Config.SOUNDS[keyInstance.keyId]
        if keyDef ~= nil then
            total += math.floor(
                Config.RarityByName[keyDef.rarity].basePrice * Config.GetMutationMultiplier(keyInstance.mutation)
            )
        end
    end
    base.model:SetAttribute("BaseValue", total)
end

--------------------------------------------------------------------------------
-- Key displays: stored keys sit on pedestals along BOTH side walls, each with
-- its lifetime letter and an income label. The owner withdraws freely; a thief
-- picks a specific key (barrier open) and must run it home.
--------------------------------------------------------------------------------

-- Two rows along the side walls, leaving the central walkway free
local function slotCFrame(base: BaseState, slotIndex: number): CFrame
    local x, z = slotOffset(slotIndex)
    return base.floor.CFrame * CFrame.new(x, base.floor.Size.Y / 2 + 1, z)
end

local removeDisplay: (base: BaseState, instanceId: string) -> ()

-- profile -> hand. Owner withdraws freely; a thief must get past the barrier.
local function onDisplayTriggered(base: BaseState, part: Part, actor: Player)
    if part:GetAttribute("Busy") == true or part.Parent == nil then
        return
    end
    local owner = base.owner
    if owner == nil then
        return
    end
    local instanceId = part:GetAttribute("InstanceId")
    if typeof(instanceId) ~= "string" then
        return
    end

    local root = getRoot(actor)
    if root == nil then
        return
    end
    if (root.Position - part.Position).Magnitude > Config.CARRY.PickupPromptRange * DISTANCE_TOLERANCE then
        return
    end
    if CarryService.IsCarrying(actor) then
        notify(actor, "Error", "Your hands are full!")
        return
    end

    local ownerData = DataService.GetData(owner)
    local keyInstance = if ownerData then ownerData.Keys[instanceId] else nil
    if ownerData == nil or keyInstance == nil then
        return
    end

    local isTheft = actor ~= owner
    if isTheft and BaseService.IsBarrierClosed(base) then
        notify(actor, "Error", "The barrier is closed!")
        return
    end

    -- Commit: everything below is synchronous — the key leaves the profile and
    -- reaches the actor's hand with no yield in between (no duplication window).
    part:SetAttribute("Busy", true)
    ownerData.Keys[instanceId] = nil
    if ownerData.EquippedInstanceId == instanceId then
        ownerData.EquippedInstanceId = nil
    end
    -- fromOwnBase: the owner's own withdrawal returns to its podium on drop
    if
        not CarryService.Give(
            actor,
            keyInstance.keyId,
            instanceId,
            keyInstance.letter,
            not isTheft,
            keyInstance.mutation
        )
    then
        ownerData.Keys[instanceId] = keyInstance -- defensive revert
        part:SetAttribute("Busy", nil)
        return
    end
    removeDisplay(base, instanceId)

    local keyDef = Config.SOUNDS[keyInstance.keyId]
    local keyName = if keyDef then keyDef.name else keyInstance.keyId
    if isTheft then
        ownerData.Stats.KeysLostToTheft += 1
        local actorData = DataService.GetData(actor)
        if actorData ~= nil then
            actorData.Stats.KeysStolen += 1
        end
        notify(owner, "Theft", `{actor.DisplayName} stole your {keyName}!`)
        notify(actor, "Success", `You stole {keyName}! Run to your base!`)
    else
        notify(actor, "Info", `You picked up your {keyName}.`)
    end
    updateBaseValue(base)
    DataService.Replicate(owner)
end

local function createDisplay(base: BaseState, keyInstance: Types.KeyInstance): boolean
    local keyDef = Config.SOUNDS[keyInstance.keyId]
    if keyDef == nil then
        return false
    end
    local slotIndex: number? = nil
    for index = 1, Config.BASES.SlotCount do
        if not base.usedSlots[index] then
            slotIndex = index
            break
        end
    end
    if slotIndex == nil then
        return false -- base full
    end

    local rarity = Config.RarityByName[keyDef.rarity]
    local mutationDef = if keyInstance.mutation ~= nil then Config.MutationById[keyInstance.mutation :: string] else nil
    local displayColor = if mutationDef ~= nil then mutationDef.color else rarity.color
    local part = Instance.new("Part")
    part.Name = keyInstance.keyId
    part.Size = Vector3.new(2, 0.8, 2)
    part.Color = displayColor
    part.Material = if keyInstance.mutation == "gold"
        then Enum.Material.Metal
        elseif keyInstance.mutation == "diamond" then Enum.Material.Glass
        elseif rarity.order >= 6 then Enum.Material.Neon
        else Enum.Material.SmoothPlastic
    part.Anchored = true
    part.CFrame = slotCFrame(base, slotIndex) * CFrame.new(0, 1.4, 0)
    part:SetAttribute("InstanceId", keyInstance.instanceId)
    part:SetAttribute("KeyId", keyInstance.keyId)
    part:SetAttribute("Rarity", keyDef.rarity)
    part:SetAttribute("Mutation", keyInstance.mutation)

    -- The copy's lifetime letter, stamped on top
    if keyInstance.letter ~= nil then
        local luminance = displayColor.R * 0.3 + displayColor.G * 0.6 + displayColor.B * 0.1
        local gui = Instance.new("SurfaceGui")
        gui.Face = Enum.NormalId.Top
        gui.CanvasSize = Vector2.new(100, 100)
        local letterLabel = Instance.new("TextLabel")
        letterLabel.Size = UDim2.fromScale(1, 1)
        letterLabel.BackgroundTransparency = 1
        letterLabel.Font = Enum.Font.GothamBlack
        letterLabel.TextScaled = true
        letterLabel.TextColor3 = if luminance < 0.4 then Color3.fromRGB(240, 240, 240) else Color3.fromRGB(40, 40, 45)
        letterLabel.Text = keyInstance.letter :: string
        letterLabel.Parent = gui
        gui.Parent = part
    end

    -- Podium under the key (destroyed together with the key part)
    local pedestal = Instance.new("Part")
    pedestal.Name = "Pedestal"
    pedestal.Size = Vector3.new(3, 2, 3)
    pedestal.Color = Color3.fromRGB(70, 70, 75)
    pedestal.Material = Enum.Material.SmoothPlastic
    pedestal.Anchored = true
    pedestal.CFrame = slotCFrame(base, slotIndex)
    pedestal.Parent = part

    -- Label: name, rarity (and mutation) and income per second
    local incomePerSec = Config.ECONOMY.IncomePerSecBase
        * rarity.valueMultiplier
        * Config.GetMutationMultiplier(keyInstance.mutation)
    local billboard = Instance.new("BillboardGui")
    billboard.Name = "KeyLabel"
    billboard.Size = UDim2.fromOffset(150, 46)
    billboard.StudsOffsetWorldSpace = Vector3.new(0, 2.5, 0)
    billboard.MaxDistance = 80
    local label = Instance.new("TextLabel")
    label.Size = UDim2.fromScale(1, 1)
    label.BackgroundTransparency = 1
    label.TextScaled = true
    label.Font = Enum.Font.GothamBold
    label.TextColor3 = displayColor
    label.TextStrokeTransparency = 0.3
    local mutationTag = if mutationDef ~= nil then `{mutationDef.icon}{mutationDef.name} ` else ""
    label.Text = `{mutationTag}{keyDef.name}\n{keyDef.rarity} · 💰{incomePerSec}/s`
    label.Parent = billboard
    billboard.Parent = part

    local prompt = Instance.new("ProximityPrompt")
    prompt.ActionText = "Take"
    prompt.ObjectText = `{keyDef.name} [{keyDef.rarity}]`
    prompt.MaxActivationDistance = Config.CARRY.PickupPromptRange
    prompt.RequiresLineOfSight = false
    prompt.Parent = part
    prompt.Triggered:Connect(function(actor: Player)
        onDisplayTriggered(base, part, actor)
    end)

    part.Parent = base.slotsFolder
    base.usedSlots[slotIndex] = true
    base.slotOf[keyInstance.instanceId] = slotIndex
    base.displays[keyInstance.instanceId] = part
    return true
end

removeDisplay = function(base: BaseState, instanceId: string)
    local part = base.displays[instanceId]
    if part ~= nil then
        part:Destroy()
    end
    base.displays[instanceId] = nil
    local slotIndex = base.slotOf[instanceId]
    if slotIndex ~= nil then
        base.usedSlots[slotIndex] = nil
    end
    base.slotOf[instanceId] = nil
end

-- Reconcile the physical displays with the profile after out-of-band inventory
-- changes (cauldron fusion, vault steals), and refresh the base value.
function BaseService.SyncDisplays(player: Player)
    local base = baseOf[player]
    if base == nil then
        return
    end
    local data = DataService.GetData(player)
    if data == nil then
        return
    end

    local stale: { string } = {}
    for instanceId in base.displays do
        if data.Keys[instanceId] == nil then
            table.insert(stale, instanceId)
        end
    end
    for _, instanceId in stale do
        removeDisplay(base, instanceId)
    end

    -- Keys waiting inside the fuse machine's jar keep NO podium display
    local queued: { [string]: boolean } = {}
    for _, instanceId in base.machineQueue do
        queued[instanceId] = true
    end
    for instanceId, keyInstance in data.Keys do
        if base.displays[instanceId] == nil and not queued[instanceId] then
            createDisplay(base, keyInstance)
        end
    end
    updateBaseValue(base)
end

--------------------------------------------------------------------------------
-- FUSE MACHINE, physical flow. The OWNER loads by pressing the green button
-- while CARRYING a key: the key leaves the hands, is banked in the profile
-- (no limbo — safe on disconnect) and queued in the jar, where a mini copy
-- flies in. The LEVER fuses the jar's contents into one better key.
--------------------------------------------------------------------------------

local function updateMachineAttributes(base: BaseState)
    local owner = base.owner
    local data = if owner then DataService.GetData(owner) else nil
    local total = 0
    if data ~= nil then
        for _, instanceId in base.machineQueue do
            local keyInstance = data.Keys[instanceId]
            local keyDef = if keyInstance then Config.SOUNDS[keyInstance.keyId] else nil
            if keyInstance ~= nil and keyDef ~= nil then
                total += math.floor(
                    Config.RarityByName[keyDef.rarity].basePrice * Config.GetMutationMultiplier(keyInstance.mutation)
                )
            end
        end
    end
    -- Read by CauldronUI: odds panel + lever prompt gating
    base.cauldron:SetAttribute("QueueCount", #base.machineQueue)
    base.cauldron:SetAttribute("QueueValue", total)
end

local function clearMachineJar(base: BaseState)
    for _, part in base.machineParts do
        part:Destroy()
    end
    base.machineParts = {}
end

-- Called when a base is released back to the pool
function BaseService.ResetMachine(base: BaseState)
    base.machineQueue = {}
    clearMachineJar(base)
    updateMachineAttributes(base)
end

-- Mini key flying from the owner's hands into the glass jar (replicated).
-- Built EXACTLY like the carried keycap (dark base, colored cap, lifetime
-- letter, mutation look), scaled to 75% so five fit inside the jar.
local function createJarKey(base: BaseState, keyInstance: Types.KeyInstance, fromPosition: Vector3)
    local keyDef = Config.SOUNDS[keyInstance.keyId]
    if keyDef == nil then
        return
    end
    local rarity = Config.RarityByName[keyDef.rarity]
    local mutationDef = if keyInstance.mutation ~= nil then Config.MutationById[keyInstance.mutation :: string] else nil
    local displayColor = if mutationDef ~= nil then mutationDef.color else rarity.color

    local mini = Instance.new("Part")
    mini.Name = "JarKey"
    mini.Size = Vector3.new(1.95, 0.45, 1.95)
    mini.Color = displayColor:Lerp(Color3.new(0, 0, 0), 0.35)
    mini.Material = Enum.Material.SmoothPlastic
    mini.Anchored = true
    mini.CanCollide = false
    mini.CFrame = CFrame.new(fromPosition)

    local cap = Instance.new("Part")
    cap.Name = "Cap"
    cap.Size = Vector3.new(1.6, 0.38, 1.6)
    cap.Color = displayColor
    cap.Material = if keyInstance.mutation == "gold"
        then Enum.Material.Metal
        elseif keyInstance.mutation == "diamond" then Enum.Material.Glass
        elseif rarity.order >= 6 then Enum.Material.Neon
        else Enum.Material.SmoothPlastic
    cap.CanCollide = false
    cap.Massless = true
    cap.CFrame = mini.CFrame * CFrame.new(0, 0.42, 0)
    local capWeld = Instance.new("Weld")
    capWeld.Part0 = mini
    capWeld.Part1 = cap
    capWeld.C0 = CFrame.new(0, 0.42, 0)
    capWeld.Parent = cap
    cap.Parent = mini

    if keyInstance.letter ~= nil then
        local luminance = displayColor.R * 0.3 + displayColor.G * 0.6 + displayColor.B * 0.1
        local gui = Instance.new("SurfaceGui")
        gui.Face = Enum.NormalId.Top
        gui.CanvasSize = Vector2.new(80, 80)
        local letter = Instance.new("TextLabel")
        letter.Size = UDim2.fromScale(1, 1)
        letter.BackgroundTransparency = 1
        letter.Font = Enum.Font.GothamBlack
        letter.TextScaled = true
        letter.TextColor3 = if luminance < 0.4 then Color3.fromRGB(240, 240, 240) else Color3.fromRGB(40, 40, 45)
        letter.Text = keyInstance.letter :: string
        letter.Parent = gui
        gui.Parent = cap
    end

    mini.Parent = base.cauldron
    base.machineParts[keyInstance.instanceId] = mini

    -- Lift off the hands, then dive to a ring spot inside the jar. The key
    -- lands STANDING, its top (and letter) facing outward so it reads from
    -- outside the jar — a display case, not a pile.
    local slot = #base.machineQueue
    local ringAngle = slot / Config.FUSION.MaxKeys * 2 * math.pi
    local outward = Vector3.new(math.cos(ringAngle), 0, math.sin(ringAngle))
    local target = base.dome.Position + outward * 1.5 + Vector3.new(0, (slot % 2) * 0.5 - 0.25, 0)
    TweenService:Create(mini, TweenInfo.new(0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
        CFrame = CFrame.new(fromPosition + Vector3.new(0, 2.5, 0)),
    }):Play()
    task.delay(0.3, function()
        if mini.Parent ~= nil then
            -- Local +Y (the lettered cap) ends up facing outward, leaning
            -- back 15° so the letter reads from outside the jar
            local restCFrame = CFrame.new(target, target + outward) * CFrame.Angles(math.rad(-75), 0, 0)
            TweenService:Create(mini, TweenInfo.new(0.5, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut), {
                CFrame = restCFrame,
            }):Play()
        end
    end)
end

onMachineLoad = function(base: BaseState, player: Player)
    if base.owner ~= player then
        notify(player, "Error", "C'est la machine du propriétaire de la base.")
        return
    end
    local data = DataService.GetData(player)
    if data == nil then
        return
    end
    if #base.machineQueue >= Config.FUSION.MaxKeys then
        notify(player, "Error", `Machine pleine ({Config.FUSION.MaxKeys} touches max) — tire le levier !`)
        return
    end
    if not CarryService.IsCarrying(player) then
        notify(player, "Info", "Prends une touche EN MAIN pour la mettre dans la machine.")
        return
    end
    local entry = CarryService.TakeCarried(player)
    if entry == nil then
        return
    end
    local keyInstance: Types.KeyInstance = {
        instanceId = entry.instanceId,
        keyId = entry.keyId,
        obtainedAt = os.time(),
        letter = entry.letter,
        mutation = entry.mutation,
    }
    -- Banked immediately: the queued key is never in limbo
    data.Keys[entry.instanceId] = keyInstance
    table.insert(base.machineQueue, entry.instanceId)
    local root = getRoot(player)
    createJarKey(base, keyInstance, if root then root.Position + Vector3.new(0, 3, 0) else base.dome.Position)
    updateMachineAttributes(base)
    DataService.Replicate(player)
    local keyDef = Config.SOUNDS[entry.keyId]
    notify(
        player,
        "Success",
        `{if keyDef then keyDef.name else entry.keyId} est dans la machine ({#base.machineQueue}/{Config.FUSION.MaxKeys}).`
    )
end

onMachineFuse = function(base: BaseState, player: Player)
    if base.owner ~= player then
        notify(player, "Error", "C'est la machine du propriétaire de la base.")
        return
    end
    local data = DataService.GetData(player)
    if data == nil then
        return
    end

    -- Drop stale queue entries (key sold, rebirth wipe…) before judging
    local validIds: { string } = {}
    for _, instanceId in base.machineQueue do
        if data.Keys[instanceId] ~= nil then
            table.insert(validIds, instanceId)
        else
            local ghost = base.machineParts[instanceId]
            if ghost ~= nil then
                ghost:Destroy()
            end
            base.machineParts[instanceId] = nil
        end
    end
    base.machineQueue = validIds

    if #validIds < Config.FUSION.MinKeys then
        updateMachineAttributes(base)
        notify(player, "Info", `Mets au moins {Config.FUSION.MinKeys} touches (en main) dans la machine.`)
        return
    end

    -- Combined value (mutations included) decides the output rarity
    local totalValue = 0
    for _, instanceId in validIds do
        local keyInstance = data.Keys[instanceId] :: Types.KeyInstance
        local keyDef = Config.SOUNDS[keyInstance.keyId]
        if keyDef ~= nil then
            totalValue += math.floor(
                Config.RarityByName[keyDef.rarity].basePrice * Config.GetMutationMultiplier(keyInstance.mutation)
            )
        end
    end
    local outputRarity = Config.GetFusionOutputRarity(totalValue, data.Rebirths)
    local candidates = Config.GetFusionOutputCandidates(outputRarity.name)
    if #candidates == 0 then
        return
    end
    local outputDef = candidates[machineRng:NextInteger(1, #candidates)]

    -- Commit: inputs leave the profile BEFORE the output exists
    for _, instanceId in validIds do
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
        letter = string.char(machineRng:NextInteger(65, 90)),
    }
    data.Stats.Fusions += 1

    base.machineQueue = {}
    clearMachineJar(base)
    updateMachineAttributes(base)
    BaseService.SyncDisplays(player)
    DataService.Replicate(player)
    notify(player, "Success", `La machine a forgé {outputDef.name} ({outputRarity.name}) !`)
end

--------------------------------------------------------------------------------
-- Bank pad. Owner: deposits the carried key (hand -> profile). Anyone else,
-- barrier open: steals a RANDOM stored key (profile -> hand). Stored keys are
-- invisible, so the thief doesn't get to choose.
--------------------------------------------------------------------------------

-- Claim zone: automatic deposit when the OWNER walks in carrying a key.
local function onClaimTouched(base: BaseState, player: Player)
    if base.owner ~= player then
        return -- silent for visitors
    end
    if not CarryService.IsCarrying(player) then
        return
    end
    local data = DataService.GetData(player)
    if data == nil then
        return
    end
    if countKeys(data) >= Config.BASES.SlotCount then
        notify(player, "Error", "Your bank is full!")
        return
    end

    -- Commit: hand -> profile, synchronous (anti-duplication).
    local entry = CarryService.TakeCarried(player)
    if entry == nil then
        return
    end
    local keyInstance: Types.KeyInstance = {
        instanceId = entry.instanceId,
        keyId = entry.keyId,
        obtainedAt = os.time(),
        letter = entry.letter,
        mutation = entry.mutation,
    }
    data.Keys[entry.instanceId] = keyInstance
    createDisplay(base, keyInstance)
    updateBaseValue(base)
    DataService.Replicate(player)
    notify(player, "Success", `{Config.SOUNDS[entry.keyId].name} is now safe in your bank!`)
end

--------------------------------------------------------------------------------
-- Assignment
--------------------------------------------------------------------------------

function BaseService.GetBaseOf(player: Player): BaseState?
    return baseOf[player]
end

local function assignBase(player: Player, data: Types.ProfileData)
    if baseOf[player] ~= nil then
        return
    end
    local base: BaseState? = nil
    for _, candidate in bases do
        if candidate.owner == nil then
            base = candidate
            break
        end
    end
    if base == nil then
        -- More players than bases: should not happen (size server accordingly)
        notify(player, "Error", "No free base available!")
        return
    end

    base.owner = player
    base.model:SetAttribute("OwnerUserId", player.UserId)
    base.model:SetAttribute("OwnerName", player.DisplayName)
    base.nameSign.Text = player.DisplayName
    for _, border in base.claimOutline do
        border.Color = Color3.fromRGB(80, 220, 120)
    end
    for _, keyInstance in data.Keys do
        createDisplay(base, keyInstance)
    end
    updateBaseValue(base)

    baseOf[player] = base
    -- ENGINE-guaranteed spawn in the base: the character only ever loads on
    -- this base's spawn pad (CharacterAutoLoads is off), no teleport race.
    player.RespawnLocation = base.spawnLocation
    task.spawn(function()
        pcall(function()
            player:LoadCharacter()
        end)
        -- Safety net: measure where the character actually landed and force
        -- it onto the pad if the engine put it anywhere else
        local character = player.Character or player.CharacterAdded:Wait()
        local root = character:WaitForChild("HumanoidRootPart", 5)
        if
            root ~= nil
            and root:IsA("BasePart")
            and baseOf[player] == base
            and (root.Position - base.spawnLocation.Position).Magnitude > 15
        then
            character:PivotTo(base.spawnLocation.CFrame + Vector3.new(0, 4, 0))
        end
    end)
end

local function releaseBase(player: Player)
    local base = baseOf[player]
    if base == nil then
        return
    end
    baseOf[player] = nil
    base.owner = nil
    base.model:SetAttribute("OwnerUserId", nil)
    base.model:SetAttribute("OwnerName", nil)
    base.nameSign.Text = ""
    base.model:SetAttribute("BarrierClosedUntil", nil)
    base.model:SetAttribute("BarrierCooldownUntil", nil)
    base.model:SetAttribute("BaseValue", nil)
    applyBarrierPhysics(base, false)
    for _, border in base.claimOutline do
        border.Color = Color3.fromRGB(90, 90, 90)
    end
    for instanceId in base.displays do
        local part = base.displays[instanceId]
        if part ~= nil then
            part:Destroy()
        end
    end
    base.displays = {}
    base.slotOf = {}
    base.usedSlots = {}
    -- The queued keys are already banked in the profile; just empty the jar
    BaseService.ResetMachine(base)
end

--------------------------------------------------------------------------------
-- Lifecycle
--------------------------------------------------------------------------------

function BaseService.Init()
    createBases()

    -- Hatch holes, cut in the BACKGROUND: one template floor is cut by CSG
    -- (a single yielding web call), then cloned into every base. Bases are
    -- fully usable with solid floors until the swap lands.
    task.spawn(function()
        local templateCFrame = CFrame.new(0, -120, 0)
        local template = Instance.new("Part")
        template.Size = FLOOR_SIZE
        template.CFrame = templateCFrame
        template.Anchored = true
        template.Parent = Workspace
        local cutter = Instance.new("Part")
        cutter.Size = Vector3.new(6.2, FLOOR_SIZE.Y + 2, 6.2)
        cutter.CFrame = template.CFrame * CFrame.new(-18, 0, 26)
        cutter.Anchored = true
        cutter.Parent = Workspace
        local ok, cutFloor = pcall(function()
            return template:SubtractAsync({ cutter }, Enum.CollisionFidelity.PreciseConvexDecomposition)
        end)
        cutter:Destroy()
        template:Destroy()
        if not ok or cutFloor == nil then
            warn("[BaseService] hatch CSG unavailable, floors stay solid")
            return
        end
        cutFloor.Name = "Floor"
        cutFloor.UsePartColor = true
        cutFloor.Color = Color3.fromRGB(120, 100, 80)
        cutFloor.Material = Enum.Material.WoodPlanks
        cutFloor.Anchored = true
        -- A CSG union picks its OWN origin (measured ~2.5 studs off the
        -- source part): carry the union's real offset into every clone so
        -- the geometry lands exactly where the original floor was
        local resultOffset = templateCFrame:ToObjectSpace(cutFloor.CFrame)
        for _, base in bases do
            local newFloor = cutFloor:Clone()
            newFloor.CFrame = base.floor.CFrame * resultOffset
            newFloor.Parent = base.model
            base.floor:Destroy()
            base.floor = newFloor
        end
        cutFloor:Destroy()

        -- Open the underground: REBUILD the baseplate as plain solid
        -- rectangles around each base's shaft+corridor footprint. NO CSG on
        -- the giant plate — measured: its collision decomposition creates
        -- phantom hulls ~2.5 studs above the ground that block everything.
        local baseplate = Workspace:FindFirstChild("Baseplate")
        if baseplate ~= nil and baseplate:IsA("BasePart") then
            type GroundRect = { minX: number, maxX: number, minZ: number, maxZ: number }
            local half = baseplate.Size.X / 2
            local pieces: { GroundRect } = { { minX = -half, maxX = half, minZ = -half, maxZ = half } }
            local holes: { GroundRect } = {}
            local function addHole(worldCFrame: CFrame, halfX: number, halfZ: number)
                -- bases are cardinal-aligned: swap extents for 90°/270° yaws
                local alignedZ = math.abs(worldCFrame.LookVector.Z) > 0.5
                local hx = if alignedZ then halfX else halfZ
                local hz = if alignedZ then halfZ else halfX
                local position = worldCFrame.Position
                table.insert(holes, {
                    minX = position.X - hx,
                    maxX = position.X + hx,
                    minZ = position.Z - hz,
                    maxZ = position.Z + hz,
                })
            end
            for _, base in bases do
                -- one big void per base: aquarium corridor + water + backdrop
                addHole(base.floor.CFrame * CFrame.new(-18, 0, 1), 27, 49)
            end
            for _, hole in holes do
                local remaining: { GroundRect } = {}
                for _, piece in pieces do
                    local ix1 = math.max(piece.minX, hole.minX)
                    local ix2 = math.min(piece.maxX, hole.maxX)
                    local iz1 = math.max(piece.minZ, hole.minZ)
                    local iz2 = math.min(piece.maxZ, hole.maxZ)
                    if ix1 >= ix2 or iz1 >= iz2 then
                        table.insert(remaining, piece)
                    else
                        if ix1 > piece.minX then
                            table.insert(
                                remaining,
                                { minX = piece.minX, maxX = ix1, minZ = piece.minZ, maxZ = piece.maxZ }
                            )
                        end
                        if ix2 < piece.maxX then
                            table.insert(
                                remaining,
                                { minX = ix2, maxX = piece.maxX, minZ = piece.minZ, maxZ = piece.maxZ }
                            )
                        end
                        if iz1 > piece.minZ then
                            table.insert(remaining, { minX = ix1, maxX = ix2, minZ = piece.minZ, maxZ = iz1 })
                        end
                        if iz2 < piece.maxZ then
                            table.insert(remaining, { minX = ix1, maxX = ix2, minZ = iz2, maxZ = piece.maxZ })
                        end
                    end
                end
                pieces = remaining
            end
            local groundFolder = Instance.new("Folder")
            groundFolder.Name = "Ground"
            for _, piece in pieces do
                local slab = Instance.new("Part")
                slab.Name = "Ground"
                slab.Anchored = true
                slab.Locked = true
                slab.Size = Vector3.new(piece.maxX - piece.minX, baseplate.Size.Y, piece.maxZ - piece.minZ)
                slab.CFrame =
                    CFrame.new((piece.minX + piece.maxX) / 2, baseplate.Position.Y, (piece.minZ + piece.maxZ) / 2)
                slab.Color = baseplate.Color
                slab.Material = baseplate.Material
                slab.Parent = groundFolder
            end
            groundFolder.Parent = Workspace
            baseplate:Destroy()

            -- WATER around each aquarium corridor (both sides + below). The
            -- glass box keeps a >2 stud air margin everywhere so the 4-stud
            -- terrain voxels can never bleed inside the tunnel.
            local terrain = Workspace.Terrain
            for _, base in bases do
                local baseCFrame = base.floor.CFrame
                local function fillWater(offset: CFrame, size: Vector3)
                    pcall(function()
                        terrain:FillBlock(baseCFrame * offset, size, Enum.Material.Water)
                    end)
                end
                fillWater(CFrame.new(-36.4, -13.5, 1), Vector3.new(10, 21, 94)) -- left of the tunnel
                fillWater(CFrame.new(0.4, -13.5, 1), Vector3.new(10, 21, 94)) -- right of the tunnel
                fillWater(CFrame.new(-18, -24, 1), Vector3.new(20, 2, 94)) -- under the glass floor
            end
        end
    end)

    -- A key withdrawn from one's OWN base and voluntarily dropped goes back
    -- onto its podium (CarryService calls this from the DropKey handler)
    CarryService.SetBankReturnHandler(function(player: Player, entry: CarryService.CarriedKey): boolean
        local base = baseOf[player]
        local data = DataService.GetData(player)
        if base == nil or data == nil then
            return false
        end
        if countKeys(data) >= Config.BASES.SlotCount then
            return false
        end
        local keyInstance: Types.KeyInstance = {
            instanceId = entry.instanceId,
            keyId = entry.keyId,
            obtainedAt = os.time(),
            letter = entry.letter,
            mutation = entry.mutation,
        }
        data.Keys[entry.instanceId] = keyInstance
        createDisplay(base, keyInstance)
        updateBaseValue(base)
        DataService.Replicate(player)
        local keyDef = Config.SOUNDS[entry.keyId]
        notify(player, "Info", `{if keyDef then keyDef.name else entry.keyId} est retournée sur son podium.`)
        return true
    end)

    for _, base in bases do
        local leverPrompt = Instance.new("ProximityPrompt")
        leverPrompt.ActionText = "Lock base"
        leverPrompt.ObjectText = "Lock"
        leverPrompt.MaxActivationDistance = Config.CARRY.PickupPromptRange
        leverPrompt.RequiresLineOfSight = false
        leverPrompt.Parent = base.barrierLever
        leverPrompt.Triggered:Connect(function(player: Player)
            -- Owner-only; full validation (cooldown, already closed) inside
            if base.owner == player then
                tryCloseBarrier(player)
            end
        end)
        -- Stepping on the red floor disc also locks (owner only, debounced)
        local lastLockTouch = 0
        base.barrierLever.Touched:Connect(function(hit: BasePart)
            local now = os.clock()
            if now - lastLockTouch < 1 then
                return
            end
            local character = hit.Parent
            local player = if character then Players:GetPlayerFromCharacter(character) else nil
            if player ~= nil and base.owner == player then
                lastLockTouch = now
                tryCloseBarrier(player)
            end
        end)

        -- Claim zone: automatic deposit on walk-in (debounced)
        local lastClaimTouch = 0
        base.claimSensor.Touched:Connect(function(hit: BasePart)
            local now = os.clock()
            if now - lastClaimTouch < CLAIM_TOUCH_DEBOUNCE then
                return
            end
            local character = hit.Parent
            local player = if character then Players:GetPlayerFromCharacter(character) else nil
            if player ~= nil then
                lastClaimTouch = now
                onClaimTouched(base, player)
            end
        end)
    end

    -- CloseBarrier(): no payload. Same validation path as the lock disc.
    Remotes.CloseBarrier.OnServerEvent:Connect(tryCloseBarrier)

    DataService.OnProfileLoaded(function(player, data)
        assignBase(player, data)
    end)
    DataService.OnProfileReleased(function(player)
        releaseBase(player)
    end)

    -- CharacterAutoLoads is OFF: the first character load happens in
    -- assignBase, straight onto the base's spawn pad. After a death we reload
    -- the character ourselves (same guaranteed spawn point), and every spawn
    -- gets a measured position safety net.
    Players.CharacterAutoLoads = false
    local function hookRespawns(player: Player)
        player.CharacterAdded:Connect(function(character)
            task.spawn(function()
                local root = character:WaitForChild("HumanoidRootPart", 5)
                task.wait(0.2)
                local base = baseOf[player]
                if
                    base ~= nil
                    and root ~= nil
                    and root:IsA("BasePart")
                    and root.Parent ~= nil
                    and (root.Position - base.spawnLocation.Position).Magnitude > 15
                then
                    character:PivotTo(base.spawnLocation.CFrame + Vector3.new(0, 4, 0))
                end
            end)
            local humanoid = character:WaitForChild("Humanoid", 10)
            if humanoid ~= nil and humanoid:IsA("Humanoid") then
                humanoid.Died:Connect(function()
                    task.wait(4)
                    if player.Parent ~= nil then
                        pcall(function()
                            player:LoadCharacter()
                        end)
                    end
                end)
            end
        end)
    end
    Players.PlayerAdded:Connect(hookRespawns)
    for _, player in Players:GetPlayers() do
        hookRespawns(player)
    end
end

function BaseService.Start()
    -- Reopen barriers whose closed window elapsed (attributes are pure
    -- timestamps; physics must follow them)
    while true do
        task.wait(BARRIER_TICK_SECONDS)
        for _, base in bases do
            if base.barrierApplied and not BaseService.IsBarrierClosed(base) then
                applyBarrierPhysics(base, false)
            end
        end
    end
end

return BaseService
