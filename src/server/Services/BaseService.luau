--!strict
-- Assigns a base to every player and owns the two state transitions that
-- persist keys:
--   deposit: hand -> profile — walk into the claim zone with a carried key
--   theft:   profile -> hand — a thief opens a CABINET (barrier open) and
--            grabs a RANDOM stored key
-- Both transitions are synchronous (no yields), so a key can never exist in
-- two places at once. Stored keys are hidden inside wall cabinets (no physical
-- displays); the owner browses them through the inventory UI.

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
-- by the laser barrier, cabinets along both side walls, a flat outlined claim
-- zone at the back, a red lock disc, and the fuse machine.
local FLOOR_SIZE = Vector3.new(48, 1, 64)
local WALL_HEIGHT = 12
local WALL_THICKNESS = 2
local GATE_WIDTH = 14
local BARRIER_TICK_SECONDS = 0.25
local CABINETS_PER_SIDE = 3
local CLAIM_ZONE_SIZE = 12
local DEPOSIT_TOUCH_DEBOUNCE = 0.5

local rng = Random.new()

export type BaseState = {
    model: Model,
    floor: Part,
    claimSensor: Part,
    claimOutline: { Part },
    cabinets: { Part },
    barrierLever: Part,
    walls: { Part },
    lasers: { Part },
    barrierApplied: boolean,
    owner: Player?,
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

local function countKeys(data: Types.ProfileData): number
    local count = 0
    for _ in data.Keys do
        count += 1
    end
    return count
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

-- Wall cabinet holding the stored keys (invisible contents). Owner: opens the
-- inventory UI (client-side, tag "Cabinet"). Thief: steals a random key.
local function buildCabinet(cframe: CFrame, mirrored: boolean): Part
    local cabinet = Instance.new("Part")
    cabinet.Name = "Cabinet"
    cabinet.Size = Vector3.new(2.5, 8, 10)
    cabinet.Color = Color3.fromRGB(72, 54, 40)
    cabinet.Material = Enum.Material.Wood
    cabinet.Anchored = true
    cabinet.CFrame = cframe

    -- Door lines + handles for a furniture look
    local doorSplit = Instance.new("Part")
    doorSplit.Name = "DoorSplit"
    doorSplit.Size = Vector3.new(0.2, 7.4, 0.3)
    doorSplit.Color = Color3.fromRGB(50, 38, 28)
    doorSplit.Material = Enum.Material.Wood
    doorSplit.Anchored = true
    doorSplit.CanCollide = false
    doorSplit.CFrame = cframe * CFrame.new(if mirrored then -1.3 else 1.3, 0, 0)
    doorSplit.Parent = cabinet

    for _, handleZ in { -1, 1 } do
        local handle = Instance.new("Part")
        handle.Name = "Handle"
        handle.Size = Vector3.new(0.3, 1.6, 0.3)
        handle.Color = Color3.fromRGB(200, 180, 120)
        handle.Material = Enum.Material.Metal
        handle.Anchored = true
        handle.CanCollide = false
        handle.CFrame = cframe * CFrame.new(if mirrored then -1.35 else 1.35, 0, handleZ)
        handle.Parent = cabinet
    end

    return cabinet
end

-- Fuse machine: a proper 3D model built from parts — pot on legs, funnel,
-- glowing brew, wall pipe and the pull lever. The main part keeps the name
-- "Cauldron" for CauldronService's nearest-machine lookup.
local function buildFuseMachine(cframe: CFrame): (Part, Part)
    local pot = Instance.new("Part")
    pot.Name = "Cauldron"
    pot.Shape = Enum.PartType.Cylinder
    pot.Size = Vector3.new(5, 7, 7) -- height 5 (X axis), diameter 7
    pot.Color = Color3.fromRGB(45, 42, 50)
    pot.Material = Enum.Material.Metal
    pot.Anchored = true
    pot.CFrame = cframe * CFrame.new(0, 3.5, 0) * CFrame.Angles(0, 0, math.pi / 2)

    local rim = Instance.new("Part")
    rim.Name = "Rim"
    rim.Shape = Enum.PartType.Cylinder
    rim.Size = Vector3.new(0.8, 8, 8)
    rim.Color = Color3.fromRGB(70, 65, 78)
    rim.Material = Enum.Material.Metal
    rim.Anchored = true
    rim.CanCollide = false
    rim.CFrame = cframe * CFrame.new(0, 6, 0) * CFrame.Angles(0, 0, math.pi / 2)
    rim.Parent = pot

    local brew = Instance.new("Part")
    brew.Name = "Brew"
    brew.Shape = Enum.PartType.Cylinder
    brew.Size = Vector3.new(0.4, 6.4, 6.4)
    brew.Color = Color3.fromRGB(170, 90, 255)
    brew.Material = Enum.Material.Neon
    brew.Anchored = true
    brew.CanCollide = false
    brew.CFrame = cframe * CFrame.new(0, 6.1, 0) * CFrame.Angles(0, 0, math.pi / 2)
    brew.Parent = pot

    for legIndex = 1, 3 do
        local angle = legIndex / 3 * 2 * math.pi
        local leg = Instance.new("Part")
        leg.Name = "Leg"
        leg.Size = Vector3.new(0.8, 2.2, 0.8)
        leg.Color = Color3.fromRGB(30, 28, 34)
        leg.Material = Enum.Material.Metal
        leg.Anchored = true
        leg.CFrame = cframe * CFrame.new(math.cos(angle) * 2.8, 1.1, math.sin(angle) * 2.8) * CFrame.Angles(0.15, 0, 0)
        leg.Parent = pot
    end

    local funnel = Instance.new("Part")
    funnel.Name = "Funnel"
    funnel.Shape = Enum.PartType.Cylinder
    funnel.Size = Vector3.new(2.2, 3, 3)
    funnel.Color = Color3.fromRGB(70, 65, 78)
    funnel.Material = Enum.Material.Metal
    funnel.Anchored = true
    funnel.CanCollide = false
    funnel.CFrame = cframe * CFrame.new(0, 8, 0) * CFrame.Angles(0, 0, math.pi / 2)
    funnel.Parent = pot

    local pipe = Instance.new("Part")
    pipe.Name = "Pipe"
    pipe.Shape = Enum.PartType.Cylinder
    pipe.Size = Vector3.new(6, 1.2, 1.2)
    pipe.Color = Color3.fromRGB(60, 56, 66)
    pipe.Material = Enum.Material.Metal
    pipe.Anchored = true
    pipe.CanCollide = false
    pipe.CFrame = cframe * CFrame.new(3, 7.5, 1.5) * CFrame.Angles(0, 0.4, 0.5)
    pipe.Parent = pot

    local lever = Instance.new("Part")
    lever.Name = "Lever"
    lever.Size = Vector3.new(0.5, 3, 0.5)
    lever.Color = Color3.fromRGB(230, 60, 60)
    lever.Material = Enum.Material.Neon
    lever.Anchored = true
    lever.CanCollide = false
    lever.CFrame = cframe * CFrame.new(-3.8, 5, -1) * CFrame.Angles(-0.5, 0, 0)
    lever.Parent = pot

    return pot, lever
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

    -- Claim zone: a flat OUTLINED square on the floor at the back (like the
    -- reference "zone de collecte"). Walking into it with a carried key banks
    -- the key automatically — no button, no prompt.
    local zoneCenter = CFrame.new(0, 0, halfZ - 10)
    local claimOutline: { Part } = {}
    local borderSpecs = {
        { size = Vector3.new(CLAIM_ZONE_SIZE + 0.8, 0.25, 0.8), offset = Vector3.new(0, 0, -CLAIM_ZONE_SIZE / 2) },
        { size = Vector3.new(CLAIM_ZONE_SIZE + 0.8, 0.25, 0.8), offset = Vector3.new(0, 0, CLAIM_ZONE_SIZE / 2) },
        { size = Vector3.new(0.8, 0.25, CLAIM_ZONE_SIZE + 0.8), offset = Vector3.new(-CLAIM_ZONE_SIZE / 2, 0, 0) },
        { size = Vector3.new(0.8, 0.25, CLAIM_ZONE_SIZE + 0.8), offset = Vector3.new(CLAIM_ZONE_SIZE / 2, 0, 0) },
    }
    for borderIndex, spec in borderSpecs do
        local border = Instance.new("Part")
        border.Name = `ClaimBorder_{borderIndex}`
        border.Size = spec.size
        border.Color = Color3.fromRGB(90, 90, 90)
        border.Material = Enum.Material.Neon
        border.Anchored = true
        border.CanCollide = false
        border.CFrame = cframe * zoneCenter * CFrame.new(spec.offset + Vector3.new(0, floorTop + 0.13, 0))
        border.Parent = model
        table.insert(claimOutline, border)
    end

    local claimSensor = Instance.new("Part")
    claimSensor.Name = "ClaimSensor"
    claimSensor.Size = Vector3.new(CLAIM_ZONE_SIZE, 4, CLAIM_ZONE_SIZE)
    claimSensor.Transparency = 1
    claimSensor.Anchored = true
    claimSensor.CanCollide = false
    claimSensor.CFrame = cframe * zoneCenter * CFrame.new(0, floorTop + 2, 0)
    claimSensor.Parent = model
    makeSign(claimSensor, "💰 CLAIM", Color3.fromRGB(120, 230, 150))

    -- Cabinets along BOTH side walls: the stored keys live inside them
    local cabinets: { Part } = {}
    for side = 0, 1 do
        local x = if side == 0 then -halfX + 1.6 else halfX - 1.6
        for cabinetIndex = 1, CABINETS_PER_SIDE do
            local z = -16 + (cabinetIndex - 1) * 14
            local cabinet = buildCabinet(cframe * CFrame.new(x, floorTop + 4, z), side == 1)
            cabinet.Parent = model
            table.insert(cabinets, cabinet)
        end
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
    makeSign(barrierLever, "🔒 LOCK", Color3.fromRGB(255, 120, 120))

    -- Fuse machine in the back corner
    local fuseMachine, fuseLever = buildFuseMachine(cframe * CFrame.new(14, floorTop, halfZ - 10))
    fuseMachine.Parent = model
    makeSign(fuseMachine, "⚗️ FUSE", Color3.fromRGB(200, 140, 255))
    local fusePrompt = Instance.new("ProximityPrompt")
    fusePrompt.ActionText = "Pull lever"
    fusePrompt.ObjectText = "Cauldron" -- CauldronUI listens for this tag
    fusePrompt.MaxActivationDistance = Config.CARRY.PickupPromptRange
    fusePrompt.RequiresLineOfSight = false
    fusePrompt.Parent = fuseLever

    model.Parent = Workspace:FindFirstChild("Bases")

    return {
        model = model,
        floor = floor,
        claimSensor = claimSensor,
        claimOutline = claimOutline,
        cabinets = cabinets,
        barrierLever = barrierLever,
        walls = { barrierDoor },
        lasers = lasers,
        barrierApplied = false,
        owner = nil,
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

-- Kept for CauldronService: after a fusion mutates the stored keys, refresh
-- the replicated base value (there are no physical displays anymore).
function BaseService.SyncDisplays(player: Player)
    local base = baseOf[player]
    if base ~= nil then
        updateBaseValue(base)
    end
end

--------------------------------------------------------------------------------
-- Cabinet theft: profile -> hand, a RANDOM stored key
--------------------------------------------------------------------------------

local function onCabinetTriggered(base: BaseState, cabinet: Part, actor: Player)
    local owner = base.owner
    if owner == nil or actor == owner then
        return -- the owner's interaction opens the inventory UI client-side
    end

    -- Server-side validations: distance, barrier, hands, owner state
    local root = getRoot(actor)
    if root == nil then
        return
    end
    if (root.Position - cabinet.Position).Magnitude > Config.CARRY.PickupPromptRange * DISTANCE_TOLERANCE then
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
        notify(actor, "Info", "The cabinets are empty…")
        return
    end

    -- Commit: synchronous — the random key leaves the profile and reaches the
    -- thief's hand with no yield in between (no duplication window).
    local target = stored[rng:NextInteger(1, #stored)]
    ownerData.Keys[target.instanceId] = nil
    if ownerData.EquippedInstanceId == target.instanceId then
        ownerData.EquippedInstanceId = nil
    end
    if not CarryService.Give(actor, target.keyId, target.instanceId) then
        ownerData.Keys[target.instanceId] = target -- defensive revert
        return
    end

    local keyDef = Config.SOUNDS[target.keyId]
    local keyName = if keyDef then keyDef.name else target.keyId
    ownerData.Stats.KeysLostToTheft += 1
    local actorData = DataService.GetData(actor)
    if actorData ~= nil then
        actorData.Stats.KeysStolen += 1
    end
    notify(owner, "Theft", `{actor.DisplayName} stole your {keyName} from a cabinet!`)
    notify(actor, "Success", `You grabbed {keyName}! Run to your base!`)
    updateBaseValue(base)
    DataService.Replicate(owner)
end

--------------------------------------------------------------------------------
-- Claim zone: hand -> profile, automatic on walk-in
--------------------------------------------------------------------------------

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
        notify(player, "Error", "Your cabinets are full!")
        return
    end

    -- Commit: hand -> profile, synchronous (anti-duplication).
    local entry = CarryService.TakeCarried(player)
    if entry == nil then
        return
    end
    data.Keys[entry.instanceId] = {
        instanceId = entry.instanceId,
        keyId = entry.keyId,
        obtainedAt = os.time(),
    }
    updateBaseValue(base)
    DataService.Replicate(player)
    local keyDef = Config.SOUNDS[entry.keyId]
    local keyName = if keyDef then keyDef.name else entry.keyId
    notify(player, "Success", `{keyName} is safe in your cabinets!`)
end

--------------------------------------------------------------------------------
-- Assignment
--------------------------------------------------------------------------------

function BaseService.GetBaseOf(player: Player): BaseState?
    return baseOf[player]
end

local function setZoneColor(base: BaseState, color: Color3)
    for _, border in base.claimOutline do
        border.Color = color
    end
end

local function teleportToBase(player: Player, base: BaseState)
    local character = player.Character
    if character ~= nil then
        character:PivotTo(base.floor.CFrame * CFrame.new(0, 4, 0))
    end
end

local function assignBase(player: Player)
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
    setZoneColor(base, Color3.fromRGB(80, 220, 120))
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
    setZoneColor(base, Color3.fromRGB(90, 90, 90))
end

--------------------------------------------------------------------------------
-- Lifecycle
--------------------------------------------------------------------------------

function BaseService.Init()
    createBases()

    for _, base in bases do
        -- Claim zone: automatic deposit on walk-in (debounced)
        local lastClaimTouch = 0
        base.claimSensor.Touched:Connect(function(hit: BasePart)
            local now = os.clock()
            if now - lastClaimTouch < DEPOSIT_TOUCH_DEBOUNCE then
                return
            end
            local character = hit.Parent
            local player = if character then Players:GetPlayerFromCharacter(character) else nil
            if player ~= nil then
                lastClaimTouch = now
                onClaimTouched(base, player)
            end
        end)

        -- Cabinets: inventory for the owner (client UI), random-steal for thieves
        for _, cabinet in base.cabinets do
            local prompt = Instance.new("ProximityPrompt")
            prompt.ActionText = "Open cabinet"
            prompt.ObjectText = "Cabinet" -- InventoryUI listens for this tag
            prompt.MaxActivationDistance = Config.CARRY.PickupPromptRange
            prompt.RequiresLineOfSight = false
            prompt.Parent = cabinet
            prompt.Triggered:Connect(function(actor: Player)
                onCabinetTriggered(base, cabinet, actor)
            end)
        end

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
    end

    -- CloseBarrier(): no payload. Same validation path as the lock disc.
    Remotes.CloseBarrier.OnServerEvent:Connect(tryCloseBarrier)

    DataService.OnProfileLoaded(function(player, _data)
        assignBase(player)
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
