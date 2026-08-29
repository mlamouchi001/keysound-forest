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
local FLOOR_SIZE = Vector3.new(48, 1, 64)
local WALL_HEIGHT = 12
local WALL_THICKNESS = 2
local GATE_WIDTH = 14
local BARRIER_TICK_SECONDS = 0.25
local CLAIM_ZONE_SIZE = Config.BASES.ClaimZoneSize -- outlined claim hitbox in front of the gate
local CLAIM_TOUCH_DEBOUNCE = 0.5

local rng = Random.new()

export type BaseState = {
    model: Model,
    floor: Part,
    depositPad: Part,
    claimSensor: Part,
    claimOutline: { Part },
    barrierLever: Part,
    soundStation: Part,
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
    for wallIndex, spec in wallSpecs do
        local wall = Instance.new("Part")
        wall.Name = `Wall_{wallIndex}`
        wall.Size = spec.size
        wall.Color = Color3.fromRGB(96, 84, 66)
        wall.Material = Enum.Material.WoodPlanks
        wall.Anchored = true
        wall.CFrame = cframe * CFrame.new(spec.offset)
        wall.Parent = structure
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

    local depositPad = Instance.new("Part")
    depositPad.Name = "DepositPad"
    depositPad.Size = Vector3.new(8, 0.5, 8)
    depositPad.Color = Color3.fromRGB(90, 90, 90)
    depositPad.Material = Enum.Material.Neon
    depositPad.Anchored = true
    depositPad.CFrame = cframe * CFrame.new(0, floorTop + 0.25, halfZ - 8)
    depositPad.Parent = model

    -- Claim zone: an outlined square IN FRONT of the gate delimiting the
    -- deposit hitbox. Walking into it with a carried key banks the key
    -- automatically — no button.
    local zoneCenter = CFrame.new(0, 0, -halfZ - WALL_THICKNESS - CLAIM_ZONE_SIZE / 2 - 2)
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

    -- Jukebox: cycles the owner's equipped walking sound through their keys
    local soundStation = Instance.new("Part")
    soundStation.Name = "SoundStation"
    soundStation.Size = Vector3.new(3, 3, 3)
    soundStation.Color = Color3.fromRGB(80, 120, 220)
    soundStation.Material = Enum.Material.Neon
    soundStation.Anchored = true
    soundStation.CFrame = cframe * CFrame.new(-10, floorTop + 1.5, halfZ - 8)
    soundStation.Parent = model

    -- FUSE MACHINE: a detailed alchemy rig. The main pot keeps the name
    -- "Cauldron" for CauldronService's nearest-machine lookup; pulling the
    -- lever opens the fusion menu on the player's client (CauldronUI).
    local machineBase = cframe * CFrame.new(10, floorTop, halfZ - 8)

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

    -- Control panel with a glowing screen facing the walkway
    machinePart(
        "Panel",
        Enum.PartType.Block,
        Vector3.new(2.4, 3.4, 0.8),
        Color3.fromRGB(45, 42, 50),
        Enum.Material.Metal,
        CFrame.new(-3.4, 1.7, -2.4) * CFrame.Angles(0, math.rad(25), 0)
    )
    machinePart(
        "Screen",
        Enum.PartType.Block,
        Vector3.new(1.8, 1.2, 0.15),
        Color3.fromRGB(120, 255, 180),
        Enum.Material.Neon,
        CFrame.new(-3.4, 2.3, -2.85) * CFrame.Angles(0, math.rad(25), 0)
    )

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

    -- The pull lever, on its stand beside the panel
    local fuseLever = Instance.new("Part")
    fuseLever.Name = "Lever"
    fuseLever.Size = Vector3.new(0.4, 2.6, 0.4)
    fuseLever.Color = Color3.fromRGB(230, 60, 60)
    fuseLever.Material = Enum.Material.Neon
    fuseLever.Anchored = true
    fuseLever.CanCollide = false
    fuseLever.CFrame = machineBase * CFrame.new(-3.4, 3.9, -2.2) * CFrame.Angles(-0.5, 0, 0)
    fuseLever.Parent = fuseMachine
    local leverKnob = Instance.new("Part")
    leverKnob.Name = "Knob"
    leverKnob.Shape = Enum.PartType.Ball
    leverKnob.Size = Vector3.new(0.8, 0.8, 0.8)
    leverKnob.Color = Color3.fromRGB(255, 120, 120)
    leverKnob.Material = Enum.Material.SmoothPlastic
    leverKnob.Anchored = true
    leverKnob.CanCollide = false
    leverKnob.CFrame = machineBase * CFrame.new(-3.4, 5.1, -2.85)
    leverKnob.Parent = fuseLever

    makeSign(fuseMachine, "⚗️ FUSE", Color3.fromRGB(200, 140, 255))
    local fusePrompt = Instance.new("ProximityPrompt")
    fusePrompt.ActionText = "Pull lever"
    fusePrompt.ObjectText = "Cauldron" -- CauldronUI listens for this tag
    fusePrompt.MaxActivationDistance = Config.CARRY.PickupPromptRange
    fusePrompt.RequiresLineOfSight = false
    fusePrompt.Parent = fuseLever

    makeSign(depositPad, "💰 DEPOSIT", Color3.fromRGB(120, 230, 150))
    makeSign(barrierLever, "🔒 LOCK", Color3.fromRGB(255, 120, 120))
    makeSign(soundStation, "🎵 SOUND", Color3.fromRGB(140, 180, 255))

    local slotsFolder = Instance.new("Folder")
    slotsFolder.Name = "Slots"
    slotsFolder.Parent = model

    model.Parent = Workspace:FindFirstChild("Bases")

    return {
        model = model,
        floor = floor,
        depositPad = depositPad,
        claimSensor = claimSensor,
        claimOutline = claimOutline,
        barrierLever = barrierLever,
        soundStation = soundStation,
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
            total += Config.RarityByName[keyDef.rarity].basePrice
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
    local side = (slotIndex - 1) % 2
    local row = (slotIndex - 1) // 2
    local x = if side == 0 then -18 else 18
    local z = -18 + row * 7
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
    if not CarryService.Give(actor, keyInstance.keyId, instanceId, keyInstance.letter) then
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
    local part = Instance.new("Part")
    part.Name = keyInstance.keyId
    part.Size = Vector3.new(2, 0.8, 2)
    part.Color = rarity.color
    part.Material = if rarity.order >= 6 then Enum.Material.Neon else Enum.Material.SmoothPlastic
    part.Anchored = true
    part.CFrame = slotCFrame(base, slotIndex) * CFrame.new(0, 1.4, 0)
    part:SetAttribute("InstanceId", keyInstance.instanceId)
    part:SetAttribute("KeyId", keyInstance.keyId)
    part:SetAttribute("Rarity", keyDef.rarity)

    -- The copy's lifetime letter, stamped on top
    if keyInstance.letter ~= nil then
        local luminance = rarity.color.R * 0.3 + rarity.color.G * 0.6 + rarity.color.B * 0.1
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

    -- Label: name, rarity and income per second
    local incomePerSec = Config.ECONOMY.IncomePerSecBase * rarity.valueMultiplier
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
    label.TextColor3 = rarity.color
    label.TextStrokeTransparency = 0.3
    label.Text = `{keyDef.name}\n{keyDef.rarity} · 💰{incomePerSec}/s`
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

local function stealRandomKey(base: BaseState, actor: Player)
    local owner = base.owner
    if owner == nil then
        return
    end
    if BaseService.IsBarrierClosed(base) then
        notify(actor, "Error", "The barrier is closed!")
        return
    end
    if CarryService.IsCarrying(actor) then
        notify(actor, "Error", "Your hands are full!")
        return
    end
    local ownerData = DataService.GetData(owner)
    if ownerData == nil then
        return
    end
    local stored: { Types.KeyInstance } = {}
    for _, keyInstance in ownerData.Keys do
        table.insert(stored, keyInstance)
    end
    if #stored == 0 then
        notify(actor, "Info", "The bank is empty…")
        return
    end

    -- Commit: synchronous — the random key leaves the profile and reaches the
    -- thief's hand with no yield in between (no duplication window).
    local target = stored[rng:NextInteger(1, #stored)]
    ownerData.Keys[target.instanceId] = nil
    if ownerData.EquippedInstanceId == target.instanceId then
        ownerData.EquippedInstanceId = nil
    end
    if not CarryService.Give(actor, target.keyId, target.instanceId, target.letter) then
        ownerData.Keys[target.instanceId] = target -- defensive revert
        return
    end
    removeDisplay(base, target.instanceId)

    local keyDef = Config.SOUNDS[target.keyId]
    local keyName = if keyDef then keyDef.name else target.keyId
    ownerData.Stats.KeysLostToTheft += 1
    local actorData = DataService.GetData(actor)
    if actorData ~= nil then
        actorData.Stats.KeysStolen += 1
    end
    notify(owner, "Theft", `{actor.DisplayName} stole your {keyName} from the bank!`)
    notify(actor, "Success", `You grabbed {keyName}! Run to your base!`)
    updateBaseValue(base)
    DataService.Replicate(owner)
end

-- Bank vault prompt: theft only. The owner deposits by walking into the claim
-- zone in front of the gate.
local function onDepositTriggered(base: BaseState, player: Player)
    local root = getRoot(player)
    if root == nil then
        return
    end
    if (root.Position - base.depositPad.Position).Magnitude > Config.CARRY.PickupPromptRange * DISTANCE_TOLERANCE then
        return
    end

    if base.owner ~= player then
        stealRandomKey(base, player)
        return
    end
    notify(player, "Info", "Walk into the claim zone in front of your gate to bank a key.")
end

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
    }
    data.Keys[entry.instanceId] = keyInstance
    createDisplay(base, keyInstance)
    updateBaseValue(base)
    DataService.Replicate(player)
    notify(player, "Success", `{Config.SOUNDS[entry.keyId].name} is now safe in your bank!`)
end

--------------------------------------------------------------------------------
-- Sound station: cycle the equipped walking sound through the stored keys.
-- Owner only; SoundFloorService's reconcile loop replicates the change.
--------------------------------------------------------------------------------

local function onSoundStationTriggered(base: BaseState, player: Player)
    if base.owner ~= player then
        notify(player, "Error", "This is not your base!")
        return
    end
    local data = DataService.GetData(player)
    if data == nil then
        return
    end

    local keys: { Types.KeyInstance } = {}
    for _, keyInstance in data.Keys do
        table.insert(keys, keyInstance)
    end
    if #keys == 0 then
        notify(player, "Info", "Bank a key first to equip its sound!")
        return
    end
    table.sort(keys, function(a, b)
        return a.obtainedAt < b.obtainedAt
    end)

    local currentIndex = 0
    for index, keyInstance in keys do
        if keyInstance.instanceId == data.EquippedInstanceId then
            currentIndex = index
            break
        end
    end
    local nextKey = keys[currentIndex % #keys + 1]
    data.EquippedInstanceId = nextKey.instanceId
    DataService.Replicate(player)

    local keyDef = Config.SOUNDS[nextKey.keyId]
    local keyName = if keyDef then keyDef.name else nextKey.keyId
    notify(player, "Success", `Now walking on: {keyName} 🎵`)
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
    base.depositPad.Color = Color3.fromRGB(80, 200, 120)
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
    base.depositPad.Color = Color3.fromRGB(90, 90, 90)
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

    for _, base in bases do
        local depositPrompt = Instance.new("ProximityPrompt")
        depositPrompt.ActionText = "Steal key"
        depositPrompt.ObjectText = "Bank"
        depositPrompt.MaxActivationDistance = Config.CARRY.PickupPromptRange
        depositPrompt.RequiresLineOfSight = false
        depositPrompt.Parent = base.depositPad
        depositPrompt.Triggered:Connect(function(player: Player)
            onDepositTriggered(base, player)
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
        local lastTouch = 0
        base.barrierLever.Touched:Connect(function(hit: BasePart)
            local now = os.clock()
            if now - lastTouch < 1 then
                return
            end
            local character = hit.Parent
            local player = if character then Players:GetPlayerFromCharacter(character) else nil
            if player ~= nil and base.owner == player then
                lastTouch = now
                tryCloseBarrier(player)
            end
        end)

        local soundPrompt = Instance.new("ProximityPrompt")
        soundPrompt.ActionText = "Change sound"
        soundPrompt.ObjectText = "Jukebox"
        soundPrompt.MaxActivationDistance = Config.CARRY.PickupPromptRange
        soundPrompt.RequiresLineOfSight = false
        soundPrompt.Parent = base.soundStation
        soundPrompt.Triggered:Connect(function(player: Player)
            onSoundStationTriggered(base, player)
        end)
    end

    -- CloseBarrier(): no payload. Same validation path as the lever.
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
