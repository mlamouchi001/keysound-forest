--!strict
-- Owns the "key in hand" state. A carried key lives ONLY in this server-side
-- registry (never in the profile) until it is banked in a base — that is the
-- anti-duplication invariant. While carried, a key is vulnerable: a valid melee
-- hit (or sniper shot, Milestone 7) makes it fall, and anyone can pick it up.

local Players = game:GetService("Players")
local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Types = require(ReplicatedStorage.Shared.Types)

local TheRarestClaim = require(script.Parent.Parent.Lib.TheRarestClaim)
local DataService = require(script.Parent.DataService)

type ArmJoint = { motor: Motor6D, originalC0: CFrame }

export type CarriedKey = {
    instanceId: string,
    keyId: string,
    -- cosmetic letter stamped on this copy, kept for its whole life
    letter: string,
    -- true when the key was withdrawn from the carrier's OWN base: a
    -- voluntary drop then returns it to its podium instead of the ground
    fromOwnBase: boolean?,
    -- value mutation rolled at spawn ("gold" | "diamond"), kept for life
    mutation: string?,
    -- keycap welded above the carrier's head ("CarriedKey")
    part: BasePart?,
    -- shoulder joints rotated into the arms-up carry pose (restored on release)
    armJoints: { ArmJoint },
}

local DISTANCE_TOLERANCE = 1.5 -- lag allowance over prompt/hit ranges

local carried: { [Player]: CarriedKey } = {}
local meleeLastUse: { [number]: number } = {}
local dropLastUse: { [number]: number } = {}
local DROP_COOLDOWN = 1

-- Installed by BaseService: puts a key withdrawn from the player's own base
-- back onto its podium. Returns false when it cannot (base gone, bank full).
local bankReturnHandler: ((player: Player, entry: CarriedKey) -> boolean)? = nil

local rng = Random.new()

-- Letter stamp on a keycap's top face, contrast-checked against the cap color
local function addLetterGui(cap: BasePart, letter: string, capColor: Color3)
    local luminance = capColor.R * 0.3 + capColor.G * 0.6 + capColor.B * 0.1
    local gui = Instance.new("SurfaceGui")
    gui.Name = "LetterGui"
    gui.Face = Enum.NormalId.Top
    gui.CanvasSize = Vector2.new(100, 100)
    local label = Instance.new("TextLabel")
    label.Size = UDim2.fromScale(1, 1)
    label.BackgroundTransparency = 1
    label.Font = Enum.Font.GothamBlack
    label.TextScaled = true
    label.TextColor3 = if luminance < 0.4 then Color3.fromRGB(240, 240, 240) else Color3.fromRGB(40, 40, 45)
    label.Text = letter
    label.Parent = gui
    gui.Parent = cap
end
local droppedFolder: Folder

local CarryService = {}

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

-- Rarity-based check (never a hardcoded key id) for the globally-unique key
local function isTheRarest(keyId: string): boolean
    local keyDef = Config.SOUNDS[keyId]
    return keyDef ~= nil and keyDef.rarity == "TheRarest"
end

--------------------------------------------------------------------------------
-- Tool building
--------------------------------------------------------------------------------

-- Keycap held OVERHEAD: welded to the carrier's root, arms raised client-side
local function buildCarriedPart(
    keyDef: Types.KeyDef,
    instanceId: string,
    root: BasePart,
    letter: string,
    mutation: string?
): BasePart
    local rarity = Config.RarityByName[keyDef.rarity]
    local mutationDef = if mutation ~= nil then Config.MutationById[mutation] else nil
    local displayColor = if mutationDef ~= nil then mutationDef.color else rarity.color

    local part = Instance.new("Part")
    part.Name = "CarriedKey"
    part.Size = Vector3.new(2.6, 0.6, 2.6)
    part.Color = displayColor:Lerp(Color3.new(0, 0, 0), 0.35)
    part.Material = Enum.Material.SmoothPlastic
    part.CanCollide = false
    part.Massless = true
    part:SetAttribute("InstanceId", instanceId)
    part:SetAttribute("KeyId", keyDef.keyId)
    part:SetAttribute("Rarity", keyDef.rarity)
    part:SetAttribute("Mutation", mutation)

    local cap = Instance.new("Part")
    cap.Name = "Cap"
    cap.Size = Vector3.new(2.1, 0.5, 2.1)
    cap.Color = displayColor
    cap.Material = if mutation == "gold"
        then Enum.Material.Metal
        elseif mutation == "diamond" then Enum.Material.Glass
        elseif rarity.order >= 6 then Enum.Material.Neon
        else Enum.Material.SmoothPlastic
    cap.CanCollide = false
    cap.Massless = true
    cap.Parent = part
    local capWeld = Instance.new("Weld")
    capWeld.Part0 = part
    capWeld.Part1 = cap
    capWeld.C0 = CFrame.new(0, 0.55, 0)
    capWeld.Parent = cap
    addLetterGui(cap, letter, displayColor)

    -- Rests right on the raised hands, just above the head (Brookhaven-style)
    part.CFrame = root.CFrame * CFrame.new(0, 3.6, 0)
    local weld = Instance.new("Weld")
    weld.Part0 = root
    weld.Part1 = part
    weld.C0 = CFrame.new(0, 3.6, 0)
    weld.Parent = part

    return part
end

-- Arms-up carry pose: rotate the shoulder joints' C0 (server-side, replicated
-- to everyone; animations layer on top so raised arms still wobble alive).
local function raiseArms(character: Model): { ArmJoint }
    local joints: { ArmJoint } = {}
    local humanoid = character:FindFirstChildOfClass("Humanoid")

    local specs: { { parent: Instance?, motorName: string, rotation: CFrame } }
    -- Straight-up vertical arms with a slight inward pinch, so the hands meet
    -- under the carried key (Brookhaven carry reference)
    if humanoid ~= nil and humanoid.RigType == Enum.HumanoidRigType.R15 then
        specs = {
            {
                parent = character:FindFirstChild("RightUpperArm"),
                motorName = "RightShoulder",
                rotation = CFrame.Angles(math.rad(176), 0, math.rad(-14)),
            },
            {
                parent = character:FindFirstChild("LeftUpperArm"),
                motorName = "LeftShoulder",
                rotation = CFrame.Angles(math.rad(176), 0, math.rad(14)),
            },
        }
    else
        local torso = character:FindFirstChild("Torso")
        specs = {
            { parent = torso, motorName = "Right Shoulder", rotation = CFrame.Angles(0, math.rad(-8), math.rad(176)) },
            { parent = torso, motorName = "Left Shoulder", rotation = CFrame.Angles(0, math.rad(8), math.rad(-176)) },
        }
    end

    for _, spec in specs do
        local motor = if spec.parent then spec.parent:FindFirstChild(spec.motorName) else nil
        if motor ~= nil and motor:IsA("Motor6D") then
            table.insert(joints, { motor = motor, originalC0 = motor.C0 })
            motor.C0 = motor.C0 * spec.rotation
        end
    end
    return joints
end

local function restoreArms(joints: { ArmJoint })
    for _, joint in joints do
        if joint.motor.Parent ~= nil then
            joint.motor.C0 = joint.originalC0
        end
    end
end

--------------------------------------------------------------------------------
-- Public API
--------------------------------------------------------------------------------

function CarryService.SetBankReturnHandler(handler: (player: Player, entry: CarriedKey) -> boolean)
    bankReturnHandler = handler
end

function CarryService.IsCarrying(player: Player): boolean
    return carried[player] ~= nil
end

function CarryService.PeekCarried(player: Player): CarriedKey?
    return carried[player]
end

-- Put a key in the player's hand. instanceId is generated here for brand-new
-- keys (forest purchase) or passed through for keys taken out of a base (theft)
-- and floor pickups; the copy's letter travels with it (random if unknown).
-- Returns false if the player's hands are full.
function CarryService.Give(
    player: Player,
    keyId: string,
    existingInstanceId: string?,
    letter: string?,
    fromOwnBase: boolean?,
    mutation: string?
): boolean
    if carried[player] ~= nil then
        return false -- Config.CARRY.MaxCarried == 1
    end
    local keyDef = Config.SOUNDS[keyId]
    if keyDef == nil then
        return false
    end

    local instanceId = existingInstanceId or HttpService:GenerateGUID(false)
    local keyLetter = letter or string.char(rng:NextInteger(65, 90))
    local part: BasePart? = nil
    local armJoints: { ArmJoint } = {}
    local root = getRoot(player)
    local character = player.Character
    if root ~= nil and character ~= nil then
        -- Hands go overhead: put any equipped Tool (bat, sniper…) away first
        local humanoid = character:FindFirstChildOfClass("Humanoid")
        if humanoid ~= nil then
            humanoid:UnequipTools()
        end
        local newPart = buildCarriedPart(keyDef, instanceId, root, keyLetter, mutation)
        newPart.Parent = character
        part = newPart
        armJoints = raiseArms(character)
    end
    carried[player] = {
        instanceId = instanceId,
        keyId = keyId,
        letter = keyLetter,
        fromOwnBase = fromOwnBase,
        mutation = mutation,
        part = part,
        armJoints = armJoints,
    }
    return true
end

-- Remove the carried key from the player's hands and return it (bank deposit,
-- forced drop). The caller decides what the key becomes next.
function CarryService.TakeCarried(player: Player): CarriedKey?
    local entry = carried[player]
    if entry == nil then
        return nil
    end
    carried[player] = nil
    restoreArms(entry.armJoints)
    if entry.part ~= nil and (entry.part :: BasePart).Parent ~= nil then
        (entry.part :: BasePart):Destroy()
    end
    return entry
end

--------------------------------------------------------------------------------
-- Dropped keys on the ground
--------------------------------------------------------------------------------

local function onPickupTriggered(part: Part, player: Player)
    -- Synchronous re-entry guard: two same-frame pickups cannot both pass.
    if part:GetAttribute("Claimed") == true or part.Parent == nil then
        return
    end
    local root = getRoot(player)
    if root == nil then
        return
    end
    if (root.Position - part.Position).Magnitude > Config.CARRY.PickupPromptRange * DISTANCE_TOLERANCE then
        return
    end
    if carried[player] ~= nil then
        notify(player, "Error", "Your hands are full!")
        return
    end

    local keyId = part:GetAttribute("KeyId")
    local instanceId = part:GetAttribute("InstanceId")
    if typeof(keyId) ~= "string" or typeof(instanceId) ~= "string" then
        return
    end
    local letterAttribute = part:GetAttribute("Letter")
    local letter = if typeof(letterAttribute) == "string" then letterAttribute else nil
    local mutationAttribute = part:GetAttribute("Mutation")
    local mutation = if typeof(mutationAttribute) == "string" then mutationAttribute else nil

    -- A voluntarily dropped key goes back on sale: pay its price to reclaim it
    local price = part:GetAttribute("Price")
    if typeof(price) == "number" and price > 0 then
        local data = DataService.GetData(player)
        if data == nil then
            return
        end
        if data.Coins < price then
            notify(player, "Error", `Not enough coins ({price} needed).`)
            return
        end
        part:SetAttribute("Claimed", true)
        data.Coins -= price
        if CarryService.Give(player, keyId, instanceId, letter, nil, mutation) then
            part:Destroy()
            DataService.Replicate(player)
            notify(player, "Success", `You bought back {Config.SOUNDS[keyId].name}!`)
        else
            data.Coins += price -- defensive revert
            part:SetAttribute("Claimed", nil)
        end
        return
    end

    part:SetAttribute("Claimed", true)
    if CarryService.Give(player, keyId, instanceId, letter, nil, mutation) then
        part:Destroy()
        notify(player, "Success", `You picked up {Config.SOUNDS[keyId].name}!`)
    else
        part:SetAttribute("Claimed", nil)
    end
end

local function spawnDroppedKey(entry: CarriedKey, position: Vector3, forSale: boolean)
    local keyDef = Config.SOUNDS[entry.keyId]
    local rarity = Config.RarityByName[keyDef.rarity]
    local mutationDef = if entry.mutation ~= nil then Config.MutationById[entry.mutation :: string] else nil
    local displayColor = if mutationDef ~= nil then mutationDef.color else rarity.color
    local price = math.floor(rarity.basePrice * Config.GetMutationMultiplier(entry.mutation))

    local part = Instance.new("Part")
    part.Name = entry.keyId
    part.Size = Vector3.new(2, 0.8, 2)
    part.Color = displayColor
    part.Material = if entry.mutation == "gold"
        then Enum.Material.Metal
        elseif entry.mutation == "diamond" then Enum.Material.Glass
        elseif rarity.order >= 6 then Enum.Material.Neon
        else Enum.Material.SmoothPlastic
    part.Anchored = true
    part.Position = position + Vector3.new(0, 1, 0)
    part:SetAttribute("KeyId", entry.keyId)
    part:SetAttribute("InstanceId", entry.instanceId)
    part:SetAttribute("Rarity", keyDef.rarity)
    part:SetAttribute("Letter", entry.letter)
    part:SetAttribute("Mutation", entry.mutation)
    -- A voluntarily dropped key must be bought back at its (mutated) price
    part:SetAttribute("Price", if forSale then price else 0)
    addLetterGui(part, entry.letter, displayColor)

    local prompt = Instance.new("ProximityPrompt")
    prompt.ActionText = if forSale then `Buy ({price})` else "Pick up"
    prompt.ObjectText = keyDef.name
    prompt.MaxActivationDistance = Config.CARRY.PickupPromptRange
    prompt.RequiresLineOfSight = false
    prompt.Enabled = false -- brief grace period so a hit is not instantly undone
    prompt.Parent = part
    prompt.Triggered:Connect(function(player: Player)
        onPickupTriggered(part, player)
    end)

    part.Parent = droppedFolder

    task.delay(Config.CARRY.DropPickupDelay, function()
        if prompt.Parent ~= nil then
            prompt.Enabled = true
        end
    end)

    -- Dropped keys evaporate; TheRarest frees its global claim when destroyed.
    task.delay(Config.CARRY.DroppedDespawnSeconds, function()
        if part.Parent ~= nil and part:GetAttribute("Claimed") ~= true then
            part:Destroy()
            if isTheRarest(entry.keyId) then
                TheRarestClaim.Release()
            end
        end
    end)
end

-- Force the player's carried key onto the ground (melee/sniper hit, death,
-- or a voluntary drop — voluntary drops go back ON SALE at the key's price).
-- The drop position is the SERVER-side character position, never client input.
function CarryService.ForceDrop(victim: Player, forSale: boolean?): boolean
    local entry = CarryService.TakeCarried(victim)
    if entry == nil then
        return false
    end
    local root = getRoot(victim)
    local position = if root then root.Position else Vector3.zero
    spawnDroppedKey(entry, position, forSale == true)
    if forSale == true then
        notify(victim, "Info", `{Config.SOUNDS[entry.keyId].name} is on the ground — buy it back to reclaim it.`)
    else
        notify(victim, "Theft", `You dropped {Config.SOUNDS[entry.keyId].name}!`)
    end
    return true
end

--------------------------------------------------------------------------------
-- Melee hits
--------------------------------------------------------------------------------

-- Server-side arm swing: 4 keyframed shoulder poses over ~0.35s, replicated
-- to every client. Same C0 channel as the (working) carry pose, so this is
-- guaranteed visible. The client layers the smooth bat/wrist/trail on top.
local function serverSwingArm(character: Model)
    local humanoid = character:FindFirstChildOfClass("Humanoid")
    local motor: Motor6D? = nil
    local axisZ = false
    if humanoid ~= nil and humanoid.RigType == Enum.HumanoidRigType.R15 then
        local upperArm = character:FindFirstChild("RightUpperArm")
        local found = if upperArm then upperArm:FindFirstChild("RightShoulder") else nil
        if found ~= nil and found:IsA("Motor6D") then
            motor = found
        end
    else
        local torso = character:FindFirstChild("Torso")
        local found = if torso then torso:FindFirstChild("Right Shoulder") else nil
        if found ~= nil and found:IsA("Motor6D") then
            motor = found
            axisZ = true
        end
    end
    if motor == nil then
        return
    end
    local shoulder = motor :: Motor6D
    local original = shoulder.C0

    local function pose(angle: number)
        if shoulder.Parent ~= nil then
            shoulder.C0 = if axisZ then original * CFrame.Angles(0, 0, angle) else original * CFrame.Angles(angle, 0, 0)
        end
    end

    task.spawn(function()
        pose(math.rad(100)) -- windup: 100° backward
        task.wait(0.12)
        pose(math.rad(-80)) -- 180° forward sweep
        task.wait(0.18)
        if shoulder.Parent ~= nil then
            shoulder.C0 = original
        end
    end)
end

-- The server picks the nearest carrying player within Config.MELEE.Range of
-- the attacker's SERVER position. Per-player cooldown. Reached from the bat
-- Tool (ToolService) and the MeleeHit remote (F key).
function CarryService.TryMelee(attacker: Player)
    local now = os.clock()
    local last = meleeLastUse[attacker.UserId]
    if last ~= nil and now - last < Config.MELEE.Cooldown then
        return
    end
    meleeLastUse[attacker.UserId] = now

    local attackerRoot = getRoot(attacker)
    if attackerRoot == nil then
        return
    end

    -- Replicated swing: the server keyframes the ARM (guaranteed visible),
    -- and the KsSwing marker lets every client layer bat spin/wrist/trail
    -- (src/client/Melee.luau). Fired only on cooldown-valid swings.
    local character = attacker.Character
    if character ~= nil then
        -- Skip the arm keyframes while carrying: the carry pose owns the
        -- shoulders' C0 (capturing mid-swing would corrupt the raised pose)
        if carried[attacker] == nil then
            serverSwingArm(character)
        end
        local swingCount = character:GetAttribute("KsSwing")
        character:SetAttribute("KsSwing", (if typeof(swingCount) == "number" then swingCount else 0) + 1)
    end

    -- ANY player in range can be hit (not just carriers): nearest one wins
    local bestVictim: Player? = nil
    local bestDistance = Config.MELEE.Range
    for _, victim in Players:GetPlayers() do
        if victim ~= attacker then
            local victimRoot = getRoot(victim)
            if victimRoot ~= nil then
                local distance = (victimRoot.Position - attackerRoot.Position).Magnitude
                if distance <= bestDistance then
                    bestDistance = distance
                    bestVictim = victim
                end
            end
        end
    end

    if bestVictim ~= nil then
        local victimRoot = getRoot(bestVictim)
        if victimRoot ~= nil then
            -- Launch the victim into the air, away from the attacker. The
            -- replicated BodyVelocity is simulated by the victim's own client,
            -- so the knockback works despite character network ownership.
            local direction = victimRoot.Position - attackerRoot.Position
            local flat = Vector3.new(direction.X, 0, direction.Z)
            local away = if flat.Magnitude > 0.1 then flat.Unit else attackerRoot.CFrame.LookVector
            local launch = Instance.new("BodyVelocity")
            launch.Velocity = away * Config.MELEE.KnockbackHorizontal + Vector3.new(0, Config.MELEE.KnockbackUp, 0)
            launch.MaxForce = Vector3.new(1e5, 1e5, 1e5)
            launch.Parent = victimRoot
            task.delay(Config.MELEE.KnockbackSeconds, function()
                launch:Destroy()
            end)
        end

        local droppedKey = CarryService.ForceDrop(bestVictim)
        if droppedKey then
            notify(attacker, "Success", `You knocked the key out of {bestVictim.DisplayName}'s hands!`)
        else
            notify(attacker, "Success", `{bestVictim.DisplayName} went flying!`)
        end
    end
end

--------------------------------------------------------------------------------
-- Lifecycle
--------------------------------------------------------------------------------

local function watchCharacter(player: Player, character: Model)
    local humanoid = character:WaitForChild("Humanoid", 10)
    if humanoid ~= nil and humanoid:IsA("Humanoid") then
        humanoid.Died:Connect(function()
            CarryService.ForceDrop(player)
        end)
    end
end

function CarryService.Init()
    droppedFolder = Instance.new("Folder")
    droppedFolder.Name = "DroppedKeys"
    droppedFolder.Parent = Workspace

    Remotes.MeleeHit.OnServerEvent:Connect(CarryService.TryMelee)

    -- DropKey(): voluntarily put the carried key down (server position).
    -- A key withdrawn from the player's OWN base returns to its podium.
    Remotes.DropKey.OnServerEvent:Connect(function(player: Player)
        local now = os.clock()
        local last = dropLastUse[player.UserId]
        if last ~= nil and now - last < DROP_COOLDOWN then
            return
        end
        dropLastUse[player.UserId] = now

        local entry = carried[player]
        if entry ~= nil and entry.fromOwnBase == true and bankReturnHandler ~= nil then
            local taken = CarryService.TakeCarried(player)
            if taken ~= nil then
                if (bankReturnHandler :: (Player, CarriedKey) -> boolean)(player, taken) then
                    return
                end
                -- Could not return (bank full…): regular ground drop, on sale
                local root = getRoot(player)
                spawnDroppedKey(taken, if root then root.Position else Vector3.zero, true)
                notify(
                    player,
                    "Info",
                    `{Config.SOUNDS[taken.keyId].name} est au sol — rachète-la pour la reprendre.`
                )
            end
            return
        end
        CarryService.ForceDrop(player, true) -- voluntary: goes back on sale
    end)

    Players.PlayerAdded:Connect(function(player)
        player.CharacterAdded:Connect(function(character)
            task.spawn(watchCharacter, player, character)
        end)
    end)

    -- Save on quit: the carried key is folded into the profile right before
    -- the final save, so leaving mid-transport never loses it (unless the
    -- bank is full).
    DataService.OnBeforeSave(function(player, data)
        local entry = carried[player]
        if entry == nil then
            return
        end
        carried[player] = nil

        local count = 0
        for _ in data.Keys do
            count += 1
        end
        if count < Config.BASES.SlotCount then
            data.Keys[entry.instanceId] = {
                instanceId = entry.instanceId,
                keyId = entry.keyId,
                obtainedAt = os.time(),
                letter = entry.letter,
                mutation = entry.mutation,
            }
        elseif isTheRarest(entry.keyId) then
            -- Could not be banked: the single copy is destroyed, free the
            -- global claim so it can respawn somewhere in the world.
            task.spawn(TheRarestClaim.Release)
        end
    end)

    Players.PlayerRemoving:Connect(function(player)
        meleeLastUse[player.UserId] = nil
        dropLastUse[player.UserId] = nil
        local entry = carried[player]
        if entry == nil then
            return
        end
        -- Session still active means the OnBeforeSave hook will bank the key
        -- (it runs from DataService's own PlayerRemoving handler).
        if DataService.IsSessionActive(player) then
            return
        end
        -- Profile never loaded: the carried key is destroyed with the player.
        carried[player] = nil
        if isTheRarest(entry.keyId) then
            task.spawn(TheRarestClaim.Release)
        end
    end)
end

function CarryService.Start() end

return CarryService
