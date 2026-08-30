--!strict
-- Assigns a base to every player, renders their stored keys on display slots,
-- and owns the two state transitions that persist keys:
--   deposit: hand -> profile (the ONLY place a key enters ProfileStore)
--   theft/withdraw: profile -> hand
-- Both transitions are synchronous (no yields), so a key can never exist in two
-- places at once. Milestone 5 adds the closable barrier.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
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
    floor: Part,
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
}

local bases: { BaseState } = {}
local baseOf: { [Player]: BaseState } = {}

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
            local wall = Instance.new("Part")
            wall.Name = `Wall_{wallIndex}`
            wall.Size = spec.size
            wall.Color = Color3.fromRGB(96, 84, 66)
            wall.Material = Enum.Material.WoodPlanks
            wall.Anchored = true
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

    -- FUSE MACHINE: a detailed alchemy rig. The main pot keeps the name
    -- "Cauldron" for CauldronService's nearest-machine lookup; pulling the
    -- lever opens the fusion menu on the player's client (CauldronUI).
    local machineBase = cframe * CFrame.new(0, floorTop, halfZ - 5)

    local fuseMachine = Instance.new("Part") -- the pot (collidable anchor)
    fuseMachine.Name = "Cauldron"
    fuseMachine.Shape = Enum.PartType.Cylinder
    fuseMachine.Size = Vector3.new(4.5, 6.5, 6.5)
    fuseMachine.Color = Color3.fromRGB(52, 48, 58)
    fuseMachine.Material = Enum.Material.DiamondPlate
    fuseMachine.Anchored = true
    fuseMachine.CFrame = machineBase * CFrame.new(0, 3.2, 0) * CFrame.Angles(0, 0, math.pi / 2)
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

    -- Rim, glowing brew and glass dome on top of the pot
    machinePart(
        "Rim",
        Enum.PartType.Cylinder,
        Vector3.new(0.7, 7.2, 7.2),
        Color3.fromRGB(80, 74, 90),
        Enum.Material.Metal,
        CFrame.new(0, 6.3, 0) * CFrame.Angles(0, 0, math.pi / 2)
    )
    local brew = machinePart(
        "Brew",
        Enum.PartType.Cylinder,
        Vector3.new(0.35, 5.9, 5.9),
        Color3.fromRGB(180, 95, 255),
        Enum.Material.Neon,
        CFrame.new(0, 6.45, 0) * CFrame.Angles(0, 0, math.pi / 2)
    )
    machinePart(
        "Dome",
        Enum.PartType.Ball,
        Vector3.new(5.4, 4.2, 5.4),
        Color3.fromRGB(200, 225, 255),
        Enum.Material.Glass,
        CFrame.new(0, 7.6, 0),
        0.55
    )

    -- Three angled legs and the ember bed glowing underneath
    for legIndex = 1, 3 do
        local legAngle = legIndex / 3 * 2 * math.pi
        machinePart(
            "Leg",
            Enum.PartType.Block,
            Vector3.new(0.7, 2.4, 0.7),
            Color3.fromRGB(35, 32, 40),
            Enum.Material.Metal,
            CFrame.new(math.cos(legAngle) * 2.6, 1, math.sin(legAngle) * 2.6) * CFrame.Angles(0.12, 0, 0)
        )
    end
    local embers = machinePart(
        "Embers",
        Enum.PartType.Cylinder,
        Vector3.new(0.5, 4.6, 4.6),
        Color3.fromRGB(255, 120, 40),
        Enum.Material.Neon,
        CFrame.new(0, 0.35, 0) * CFrame.Angles(0, 0, math.pi / 2)
    )
    local emberLight = Instance.new("PointLight")
    emberLight.Color = Color3.fromRGB(255, 140, 60)
    emberLight.Range = 10
    emberLight.Brightness = 1.4
    emberLight.Parent = embers

    -- Side boiler tank connected by an elbow pipe, plus the intake funnel
    machinePart(
        "Boiler",
        Enum.PartType.Cylinder,
        Vector3.new(4.2, 2.6, 2.6),
        Color3.fromRGB(120, 90, 70),
        Enum.Material.CorrodedMetal,
        CFrame.new(4.2, 2.1, 0.6) * CFrame.Angles(0, 0, math.pi / 2)
    )
    machinePart(
        "Pipe",
        Enum.PartType.Cylinder,
        Vector3.new(3.4, 0.7, 0.7),
        Color3.fromRGB(85, 80, 95),
        Enum.Material.Metal,
        CFrame.new(2.5, 5.2, 0.6) * CFrame.Angles(0, 0, math.rad(35))
    )
    machinePart(
        "Funnel",
        Enum.PartType.Cylinder,
        Vector3.new(1.6, 3.4, 3.4),
        Color3.fromRGB(80, 74, 90),
        Enum.Material.Metal,
        CFrame.new(0, 9.6, 0) * CFrame.Angles(0, 0, math.pi / 2)
    )

    -- Riveted bands around the pot, a pouring spigot, and a smaller second
    -- funnel stage (fakes a cone)
    for _, bandY in { 2.1, 4.6 } do
        machinePart(
            "Band",
            Enum.PartType.Cylinder,
            Vector3.new(0.5, 6.9, 6.9),
            Color3.fromRGB(70, 62, 55),
            Enum.Material.CorrodedMetal,
            CFrame.new(0, bandY, 0) * CFrame.Angles(0, 0, math.pi / 2)
        )
    end
    machinePart(
        "Spigot",
        Enum.PartType.Cylinder,
        Vector3.new(1.4, 0.5, 0.5),
        Color3.fromRGB(160, 130, 70),
        Enum.Material.Metal,
        CFrame.new(0, 2.4, -3.4) * CFrame.Angles(0, math.pi / 2, 0)
    )
    machinePart(
        "FunnelTop",
        Enum.PartType.Cylinder,
        Vector3.new(1.2, 2.2, 2.2),
        Color3.fromRGB(90, 84, 100),
        Enum.Material.Metal,
        CFrame.new(0, 10.7, 0) * CFrame.Angles(0, 0, math.pi / 2)
    )

    -- Chimney on the boiler, with rising smoke
    local chimney = machinePart(
        "Chimney",
        Enum.PartType.Cylinder,
        Vector3.new(5, 0.9, 0.9),
        Color3.fromRGB(60, 56, 60),
        Enum.Material.CorrodedMetal,
        CFrame.new(4.2, 5.6, 0.6) * CFrame.Angles(0, 0, math.pi / 2)
    )
    local smokeAttachment = Instance.new("Attachment")
    smokeAttachment.Position = Vector3.new(2.6, 0, 0) -- top of the chimney (cylinder axis X)
    smokeAttachment.Parent = chimney
    local smoke = Instance.new("ParticleEmitter")
    smoke.Color = ColorSequence.new(Color3.fromRGB(120, 120, 125), Color3.fromRGB(60, 60, 65))
    smoke.Size = NumberSequence.new(0.8, 3)
    smoke.Transparency = NumberSequence.new(0.45, 1)
    smoke.Lifetime = NumberRange.new(2, 3.5)
    smoke.Rate = 4
    smoke.Speed = NumberRange.new(2, 3)
    smoke.Acceleration = Vector3.new(0.6, 2.5, 0)
    smoke.Parent = smokeAttachment

    -- Pressure gauge on the boiler (dial + needle)
    machinePart(
        "GaugeDial",
        Enum.PartType.Cylinder,
        Vector3.new(0.2, 1.1, 1.1),
        Color3.fromRGB(235, 230, 215),
        Enum.Material.SmoothPlastic,
        CFrame.new(4.2, 2.6, -0.8) * CFrame.Angles(0, math.pi / 2, 0)
    )
    machinePart(
        "GaugeNeedle",
        Enum.PartType.Block,
        Vector3.new(0.08, 0.45, 0.06),
        Color3.fromRGB(200, 50, 50),
        Enum.Material.SmoothPlastic,
        CFrame.new(4.2, 2.75, -0.93) * CFrame.Angles(0, 0, math.rad(35))
    )

    -- Firewood and scattered coals under the pot, licking flames
    for logIndex = 1, 3 do
        local logAngle = logIndex / 3 * math.pi
        machinePart(
            "FireLog",
            Enum.PartType.Cylinder,
            Vector3.new(4.4, 0.75, 0.75),
            Color3.fromRGB(84, 60, 40),
            Enum.Material.Wood,
            CFrame.new(0, 0.45, 0) * CFrame.Angles(0, logAngle, 0)
        )
    end
    for coalIndex = 1, 5 do
        local coalAngle = coalIndex / 5 * 2 * math.pi
        machinePart(
            "Coal",
            Enum.PartType.Ball,
            Vector3.new(0.7, 0.5, 0.7),
            Color3.fromRGB(28, 26, 30),
            Enum.Material.Slate,
            CFrame.new(math.cos(coalAngle) * 2, 0.25, math.sin(coalAngle) * 2)
        )
    end
    local flameAttachment = Instance.new("Attachment")
    flameAttachment.Parent = embers
    local flames = Instance.new("ParticleEmitter")
    flames.Color = ColorSequence.new(Color3.fromRGB(255, 170, 60), Color3.fromRGB(255, 80, 30))
    flames.Size = NumberSequence.new(0.9, 0.2)
    flames.Transparency = NumberSequence.new(0.25, 1)
    flames.Lifetime = NumberRange.new(0.4, 0.8)
    flames.Rate = 14
    flames.Speed = NumberRange.new(2, 3.5)
    flames.Acceleration = Vector3.new(0, 4, 0)
    flames.LightEmission = 0.8
    flames.Parent = flameAttachment

    -- Control console facing the walkway: metal cabinet, dark bezel, a real
    -- rendered screen (title, gauges, status) and indicator lights
    local panelRotation = CFrame.Angles(0, math.rad(25), 0)
    machinePart(
        "Panel",
        Enum.PartType.Block,
        Vector3.new(2.6, 3.6, 0.8),
        Color3.fromRGB(45, 42, 50),
        Enum.Material.Metal,
        CFrame.new(-3.4, 1.8, -2.4) * panelRotation
    )
    machinePart(
        "ScreenBezel",
        Enum.PartType.Block,
        Vector3.new(2.2, 1.7, 0.18),
        Color3.fromRGB(22, 22, 26),
        Enum.Material.SmoothPlastic,
        CFrame.new(-3.4, 2.5, -2.83) * panelRotation
    )
    local screen = machinePart(
        "Screen",
        Enum.PartType.Block,
        Vector3.new(1.9, 1.4, 0.1),
        Color3.fromRGB(10, 24, 16),
        Enum.Material.Glass,
        CFrame.new(-3.4, 2.5, -2.92) * panelRotation
    )

    -- Screen contents (drawn on the front face)
    local screenGui = Instance.new("SurfaceGui")
    screenGui.Face = Enum.NormalId.Front
    screenGui.CanvasSize = Vector2.new(190, 140)
    screenGui.LightInfluence = 0
    screenGui.Brightness = 2
    local screenTitle = Instance.new("TextLabel")
    screenTitle.Size = UDim2.new(1, 0, 0, 34)
    screenTitle.BackgroundTransparency = 1
    screenTitle.Font = Enum.Font.Code
    screenTitle.TextScaled = true
    screenTitle.TextColor3 = Color3.fromRGB(120, 255, 180)
    screenTitle.Text = "⚗ FUSION v2.1"
    screenTitle.Parent = screenGui
    for barIndex, barData in
        {
            { 0.85, Color3.fromRGB(120, 255, 180) },
            { 0.55, Color3.fromRGB(255, 210, 90) },
            { 0.3, Color3.fromRGB(255, 110, 90) },
        }
    do
        local track = Instance.new("Frame")
        track.Size = UDim2.new(0.8, 0, 0, 12)
        track.Position = UDim2.new(0.1, 0, 0, 30 + barIndex * 22)
        track.BackgroundColor3 = Color3.fromRGB(30, 50, 40)
        track.BorderSizePixel = 0
        local fill = Instance.new("Frame")
        fill.Size = UDim2.fromScale(barData[1] :: number, 1)
        fill.BackgroundColor3 = barData[2] :: Color3
        fill.BorderSizePixel = 0
        fill.Parent = track
        track.Parent = screenGui
    end
    local screenStatus = Instance.new("TextLabel")
    screenStatus.Size = UDim2.new(1, 0, 0, 24)
    screenStatus.Position = UDim2.new(0, 0, 1, -26)
    screenStatus.BackgroundTransparency = 1
    screenStatus.Font = Enum.Font.Code
    screenStatus.TextScaled = true
    screenStatus.TextColor3 = Color3.fromRGB(120, 255, 180)
    screenStatus.Text = "> READY_"
    screenStatus.Parent = screenGui
    screenGui.Parent = screen

    -- Indicator lights under the screen
    for lightIndex, lightColor in
        { Color3.fromRGB(90, 255, 120), Color3.fromRGB(255, 200, 80), Color3.fromRGB(255, 80, 80) }
    do
        machinePart(
            "IndicatorLight",
            Enum.PartType.Ball,
            Vector3.new(0.25, 0.25, 0.25),
            lightColor,
            Enum.Material.Neon,
            CFrame.new(-3.9 + lightIndex * 0.35, 1.35, -2.85) * panelRotation
        )
    end

    -- Purple wisps rising from the brew
    local brewAttachment = Instance.new("Attachment")
    brewAttachment.Parent = brew
    local wisps = Instance.new("ParticleEmitter")
    wisps.Color = ColorSequence.new(Color3.fromRGB(200, 130, 255))
    wisps.Size = NumberSequence.new(0.6, 1.6)
    wisps.Transparency = NumberSequence.new(0.4, 1)
    wisps.Lifetime = NumberRange.new(1.2, 2)
    wisps.Rate = 6
    wisps.Speed = NumberRange.new(1.5, 2.5)
    wisps.Acceleration = Vector3.new(0, 1.5, 0)
    wisps.LightEmission = 0.6
    wisps.Parent = brewAttachment

    -- The pull lever: a real mechanism on its own console — pedestal column,
    -- slotted top housing, pivot axle, cocked-back steel shaft, red ball grip
    machinePart(
        "LeverColumn",
        Enum.PartType.Block,
        Vector3.new(1, 2.6, 1),
        Color3.fromRGB(50, 46, 54),
        Enum.Material.DiamondPlate,
        CFrame.new(-5.4, 1.3, -1.6)
    )
    machinePart(
        "LeverHousing",
        Enum.PartType.Block,
        Vector3.new(1.3, 0.45, 2.4),
        Color3.fromRGB(70, 66, 76),
        Enum.Material.Metal,
        CFrame.new(-5.4, 2.8, -1.6)
    )
    machinePart(
        "LeverSlot",
        Enum.PartType.Block,
        Vector3.new(0.35, 0.1, 1.9),
        Color3.fromRGB(15, 15, 18),
        Enum.Material.SmoothPlastic,
        CFrame.new(-5.4, 3.05, -1.6)
    )
    machinePart(
        "LeverPivot",
        Enum.PartType.Cylinder,
        Vector3.new(1.5, 0.35, 0.35),
        Color3.fromRGB(160, 150, 130),
        Enum.Material.Metal,
        CFrame.new(-5.4, 2.85, -1.6)
    )
    local fuseLever = Instance.new("Part")
    fuseLever.Name = "Lever"
    fuseLever.Size = Vector3.new(0.22, 2.4, 0.22)
    fuseLever.Color = Color3.fromRGB(185, 185, 195)
    fuseLever.Material = Enum.Material.Metal
    fuseLever.Anchored = true
    fuseLever.CanCollide = false
    -- Cocked back toward the player, pivoting from the housing
    fuseLever.CFrame = machineBase * CFrame.new(-5.4, 3.9, -2.15) * CFrame.Angles(-0.45, 0, 0)
    fuseLever.Parent = fuseMachine
    local leverKnob = Instance.new("Part")
    leverKnob.Name = "Knob"
    leverKnob.Shape = Enum.PartType.Ball
    leverKnob.Size = Vector3.new(0.75, 0.75, 0.75)
    leverKnob.Color = Color3.fromRGB(230, 50, 50)
    leverKnob.Material = Enum.Material.Neon
    leverKnob.Anchored = true
    leverKnob.CanCollide = false
    leverKnob.CFrame = machineBase * CFrame.new(-5.4, 4.95, -2.68)
    leverKnob.Parent = fuseLever

    makeSign(fuseMachine, "⚗️ FUSE", Color3.fromRGB(200, 140, 255))

    -- LOAD button: green mushroom button on its own pedestal — pressing it
    -- drops the chosen recipe's keys into the glass dome (client preview)
    machinePart(
        "LoadPedestal",
        Enum.PartType.Block,
        Vector3.new(0.8, 1.6, 0.8),
        Color3.fromRGB(50, 46, 54),
        Enum.Material.DiamondPlate,
        CFrame.new(-1.4, 0.8, -3)
    )
    local loadButton = machinePart(
        "LoadButton",
        Enum.PartType.Ball,
        Vector3.new(0.9, 0.5, 0.9),
        Color3.fromRGB(70, 220, 110),
        Enum.Material.Neon,
        CFrame.new(-1.4, 1.75, -3)
    )
    local loadPrompt = Instance.new("ProximityPrompt")
    loadPrompt.ActionText = "Mettre les touches"
    loadPrompt.ObjectText = "CauldronLoad" -- CauldronUI listens for this tag
    loadPrompt.MaxActivationDistance = Config.CARRY.PickupPromptRange
    loadPrompt.RequiresLineOfSight = false
    loadPrompt.Parent = loadButton

    -- SCREEN: browse & pick a recipe (opens the fusion menu client-side)
    local screenPrompt = Instance.new("ProximityPrompt")
    screenPrompt.ActionText = "Voir les recettes"
    screenPrompt.ObjectText = "Cauldron" -- CauldronUI listens for this tag
    screenPrompt.MaxActivationDistance = Config.CARRY.PickupPromptRange
    screenPrompt.RequiresLineOfSight = false
    screenPrompt.Parent = screen

    -- LEVER: pull to RUN the selected recipe (CauldronUI listens for this tag
    -- and fires FuseRecipe with the chosen inputs; server re-validates all)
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

    return {
        model = model,
        floor = floor,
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
    }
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

    for instanceId, keyInstance in data.Keys do
        if base.displays[instanceId] == nil then
            createDisplay(base, keyInstance)
        end
    end
    updateBaseValue(base)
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

local function teleportToBase(player: Player, base: BaseState)
    local character = player.Character
    if character ~= nil then
        character:PivotTo(base.floor.CFrame * CFrame.new(0, 4, 0))
    end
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
    for _, border in base.claimOutline do
        border.Color = Color3.fromRGB(80, 220, 120)
    end
    for _, keyInstance in data.Keys do
        createDisplay(base, keyInstance)
    end
    updateBaseValue(base)

    baseOf[player] = base
    teleportToBase(player, base)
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
end

--------------------------------------------------------------------------------
-- Lifecycle
--------------------------------------------------------------------------------

function BaseService.Init()
    createBases()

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

    Players.PlayerAdded:Connect(function(player)
        player.CharacterAdded:Connect(function()
            task.wait(0.1) -- let the character finish streaming in
            local base = baseOf[player]
            if base ~= nil then
                teleportToBase(player, base)
            end
        end)
    end)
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
