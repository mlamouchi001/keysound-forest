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

local CarryService = require(script.Parent.CarryService)
local DataService = require(script.Parent.DataService)

local DISTANCE_TOLERANCE = 1.5
local FLOOR_SIZE = Vector3.new(40, 1, 40)
local SLOT_COLUMNS = 4

export type BaseState = {
    model: Model,
    floor: Part,
    depositPad: Part,
    slotsFolder: Folder,
    owner: Player?,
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

local function slotCFrame(base: BaseState, slotIndex: number): CFrame
    local column = (slotIndex - 1) % SLOT_COLUMNS
    local row = (slotIndex - 1) // SLOT_COLUMNS
    local x = -12 + column * 8
    local z = -12 + row * 8
    return base.floor.CFrame * CFrame.new(x, base.floor.Size.Y / 2 + 1, z)
end

local function buildBase(index: number, cframe: CFrame): BaseState
    local model = Instance.new("Model")
    model.Name = `Base_{index}`

    local floor = Instance.new("Part")
    floor.Name = "Floor"
    floor.Size = FLOOR_SIZE
    floor.Color = Color3.fromRGB(120, 100, 80)
    floor.Material = Enum.Material.WoodPlanks
    floor.Anchored = true
    floor.CFrame = cframe
    floor.Parent = model

    local depositPad = Instance.new("Part")
    depositPad.Name = "DepositPad"
    depositPad.Size = Vector3.new(6, 0.5, 6)
    depositPad.Color = Color3.fromRGB(90, 90, 90)
    depositPad.Material = Enum.Material.Neon
    depositPad.Anchored = true
    depositPad.CFrame = cframe * CFrame.new(0, FLOOR_SIZE.Y / 2 + 0.25, 15)
    depositPad.Parent = model

    local slotsFolder = Instance.new("Folder")
    slotsFolder.Name = "Slots"
    slotsFolder.Parent = model

    model.Parent = Workspace:FindFirstChild("Bases")

    return {
        model = model,
        floor = floor,
        depositPad = depositPad,
        slotsFolder = slotsFolder,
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
        -- Procedural ring of bases around the forest
        for index = 1, Config.BASES.Count do
            local angle = (index - 1) / Config.BASES.Count * 2 * math.pi
            local position = Vector3.new(
                math.cos(angle) * Config.BASES.RingRadius,
                FLOOR_SIZE.Y / 2,
                math.sin(angle) * Config.BASES.RingRadius
            )
            -- Face the world origin so the deposit pad points toward the forest
            local cframe = CFrame.lookAt(position, Vector3.new(0, position.Y, 0))
            table.insert(bases, buildBase(index, cframe))
        end
    end
end

--------------------------------------------------------------------------------
-- Barrier state (implemented in Milestone 5; theft always checks this hook)
--------------------------------------------------------------------------------

function BaseService.IsBarrierClosed(base: BaseState): boolean
    local closedUntil = base.model:GetAttribute("BarrierClosedUntil")
    return typeof(closedUntil) == "number" and os.clock() < closedUntil
end

--------------------------------------------------------------------------------
-- Key displays (stored keys shown on slots, steal/withdraw prompts)
--------------------------------------------------------------------------------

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
    local keyId = part:GetAttribute("KeyId")
    if typeof(instanceId) ~= "string" or typeof(keyId) ~= "string" then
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
    if ownerData == nil or ownerData.Keys[instanceId] == nil then
        return
    end

    local isTheft = actor ~= owner
    if isTheft and BaseService.IsBarrierClosed(base) then
        notify(actor, "Error", "The barrier is closed!")
        return
    end

    -- Commit: everything below is synchronous — the key leaves the profile and
    -- reaches the thief's hand with no yield in between (no duplication window).
    part:SetAttribute("Busy", true)
    ownerData.Keys[instanceId] = nil
    if ownerData.EquippedInstanceId == instanceId then
        ownerData.EquippedInstanceId = nil
    end
    if not CarryService.Give(actor, keyId, instanceId) then
        -- Defensive revert; IsCarrying was checked above so this cannot happen.
        ownerData.Keys[instanceId] = { instanceId = instanceId, keyId = keyId, obtainedAt = os.time() }
        part:SetAttribute("Busy", nil)
        return
    end
    removeDisplay(base, instanceId)

    local keyName = Config.SOUNDS[keyId].name
    if isTheft then
        ownerData.Stats.KeysLostToTheft += 1
        local actorData = DataService.GetData(actor)
        if actorData ~= nil then
            actorData.Stats.KeysStolen += 1
        end
        notify(owner, "Theft", `{actor.DisplayName} stole your {keyName}!`)
        notify(actor, "Success", `You stole {keyName}! Bring it to your base.`)
    else
        notify(actor, "Info", `You picked up your {keyName}.`)
    end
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
    part.CFrame = slotCFrame(base, slotIndex)
    part:SetAttribute("InstanceId", keyInstance.instanceId)
    part:SetAttribute("KeyId", keyInstance.keyId)
    part:SetAttribute("Rarity", keyDef.rarity)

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

local function countDisplays(base: BaseState): number
    local count = 0
    for _ in base.displays do
        count += 1
    end
    return count
end

--------------------------------------------------------------------------------
-- Deposit: hand -> profile
--------------------------------------------------------------------------------

local function onDepositTriggered(base: BaseState, player: Player)
    if base.owner ~= player then
        notify(player, "Error", "This is not your base!")
        return
    end
    local data = DataService.GetData(player)
    if data == nil then
        return
    end
    local root = getRoot(player)
    if root == nil then
        return
    end
    if (root.Position - base.depositPad.Position).Magnitude > Config.CARRY.PickupPromptRange * DISTANCE_TOLERANCE then
        return
    end
    if not CarryService.IsCarrying(player) then
        notify(player, "Info", "You are not carrying any key.")
        return
    end
    if countDisplays(base) >= Config.BASES.SlotCount then
        notify(player, "Error", "Your base is full!")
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
    }
    data.Keys[entry.instanceId] = keyInstance
    createDisplay(base, keyInstance)
    DataService.Replicate(player)
    notify(player, "Success", `{Config.SOUNDS[entry.keyId].name} is now safe in your base!`)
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

    for _, keyInstance in data.Keys do
        createDisplay(base, keyInstance)
    end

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
    base.depositPad.Color = Color3.fromRGB(90, 90, 90)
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
        local prompt = Instance.new("ProximityPrompt")
        prompt.ActionText = "Deposit key"
        prompt.ObjectText = "Bank"
        prompt.MaxActivationDistance = Config.CARRY.PickupPromptRange
        prompt.RequiresLineOfSight = false
        prompt.Parent = base.depositPad
        prompt.Triggered:Connect(function(player: Player)
            onDepositTriggered(base, player)
        end)
    end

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

function BaseService.Start() end

return BaseService
