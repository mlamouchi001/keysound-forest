--!strict
-- Puts every usable item in the Roblox BACKPACK as real Tools (no screen
-- buttons): the melee bat for everyone, plus the owned rebirth items.
--   Click-to-use: Bat (melee), Cape (invisibility), Sniper (long-range hit)
--   Active-while-equipped (client-rendered): X-Ray, Detectors
-- All activations are validated server-side (ownership, cooldowns, ranges).

local AssetService = game:GetService("AssetService")
local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Types = require(ReplicatedStorage.Shared.Types)

local CarryService = require(script.Parent.CarryService)
local DataService = require(script.Parent.DataService)
local MonetizationService = require(script.Parent.MonetizationService)

local capeLastUse: { [number]: number } = {}
local sniperLastUse: { [number]: number } = {}
local freezeLastUse: { [number]: number } = {}
local INVISIBLE_ATTRIBUTE = "InvisibleUntil" -- replicated character attribute

local ToolService = {}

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
-- Item effects (server-authoritative)
--------------------------------------------------------------------------------

local function tryUseCape(player: Player)
    local data = DataService.GetData(player)
    if data == nil or data.RebirthItems["cape"] ~= true then
        return
    end
    local now = os.clock()
    local last = capeLastUse[player.UserId]
    if last ~= nil and now - last < Config.CAPE.Cooldown then
        notify(player, "Error", `Cape on cooldown for {math.ceil(Config.CAPE.Cooldown - (now - last))}s.`)
        return
    end
    local character = player.Character
    if character == nil then
        return
    end
    capeLastUse[player.UserId] = now
    character:SetAttribute(INVISIBLE_ATTRIBUTE, Workspace:GetServerTimeNow() + Config.CAPE.Duration)
    notify(player, "Success", `Invisible for {Config.CAPE.Duration}s!`)
end

-- Long-range hit: the SERVER picks the nearest carrying player in range
local function trySniper(player: Player)
    local data = DataService.GetData(player)
    if data == nil or data.RebirthItems["sniper"] ~= true then
        return
    end
    local now = os.clock()
    local last = sniperLastUse[player.UserId]
    if last ~= nil and now - last < Config.SNIPER.Cooldown then
        return
    end

    local shooterRoot = getRoot(player)
    if shooterRoot == nil then
        return
    end
    local bestTarget: Player? = nil
    local bestDistance = Config.SNIPER.Range
    for _, other in Players:GetPlayers() do
        if other ~= player and CarryService.IsCarrying(other) then
            local otherRoot = getRoot(other)
            if otherRoot ~= nil then
                local distance = (otherRoot.Position - shooterRoot.Position).Magnitude
                if distance <= bestDistance then
                    bestDistance = distance
                    bestTarget = other
                end
            end
        end
    end
    if bestTarget == nil then
        notify(player, "Info", "No carrier in range.")
        return
    end

    sniperLastUse[player.UserId] = now
    if CarryService.ForceDrop(bestTarget) then
        notify(player, "Success", `Sniped {bestTarget.DisplayName}'s key!`)
    end
end

-- SLAP SWING: the right arm is raised horizontal and sweeps RIGHT -> LEFT.
-- Server-side C0 keyframes (like the bat swing): Animators never override C0,
-- so the motion is guaranteed visible, and it replicates to every client.
-- The swing debounce is also the slap's HIT cadence (knockback + key drop)
local slapSwingLast: { [number]: number } = {}
local SLAP_SWING_DEBOUNCE = 0.8

-- Returns true when the swing was accepted (not debounced)
local function slapSwingArm(player: Player): boolean
    local now = os.clock()
    if now - (slapSwingLast[player.UserId] or 0) < SLAP_SWING_DEBOUNCE then
        return false
    end
    slapSwingLast[player.UserId] = now

    local character = player.Character
    if character == nil then
        return false
    end
    local humanoid = character:FindFirstChildOfClass("Humanoid")
    local motor: Motor6D? = nil
    local isR6 = false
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
            isR6 = true
        end
    end
    if motor == nil then
        return true -- no rig to animate, but the hit itself still lands
    end
    local shoulder = motor :: Motor6D
    local original = shoulder.C0

    -- Arm raised horizontal, swept around the vertical axis. Formula verified
    -- EMPIRICALLY (run-in-roblox pose lab on an R15 rig): the yaw must be
    -- applied BEFORE the pitch — sweep -75° puts the hand at the RIGHT
    -- (rel x=+2.76) and +80° at the LEFT-FRONT (rel x=-0.63, z=-0.79).
    local function pose(sweep: number)
        if shoulder.Parent ~= nil then
            shoulder.C0 = if isR6
                then original * CFrame.Angles(0, sweep, 0) * CFrame.Angles(0, 0, math.rad(-90))
                else original * CFrame.Angles(0, sweep, 0) * CFrame.Angles(math.rad(90), 0, 0)
        end
    end

    task.spawn(function()
        -- Windup on the RIGHT, then the sweep crosses to the LEFT
        pose(math.rad(-75))
        task.wait(0.1)
        local root = character:FindFirstChild("HumanoidRootPart")
        if root ~= nil and root:IsA("BasePart") then
            local whoosh = Instance.new("Sound")
            whoosh.SoundId = "rbxasset://sounds/swordslash.wav"
            whoosh.PlaybackSpeed = 0.9
            whoosh.Volume = 0.6
            whoosh.Parent = root
            whoosh:Play()
            Debris:AddItem(whoosh, 2)
        end
        pose(math.rad(-20))
        task.wait(0.05)
        pose(math.rad(35))
        task.wait(0.05)
        pose(math.rad(80))
        task.wait(0.14)
        if shoulder.Parent ~= nil then
            shoulder.C0 = original
        end
    end)

    -- Marker for clients that want to layer extra local FX on the swing
    local swingCount = character:GetAttribute("KsSlapSwing")
    character:SetAttribute("KsSlapSwing", (if typeof(swingCount) == "number" then swingCount else 0) + 1)
    return true
end

-- Freeze Slap (game pass): freezes the nearest player in range for a few
-- seconds — WalkSpeed/Jump zeroed server-side, wrapped in an ice block.
local function tryFreezeSlap(player: Player)
    if not MonetizationService.OwnsPass(player, "freeze_slap") then
        return
    end
    -- The swing plays on every attempt and paces the HIT (its own debounce)
    if not slapSwingArm(player) then
        return
    end

    local attackerRoot = getRoot(player)
    if attackerRoot == nil then
        return
    end
    local bestTarget: Player? = nil
    local bestDistance = Config.FREEZE_SLAP.Range
    for _, other in Players:GetPlayers() do
        if other ~= player then
            local otherRoot = getRoot(other)
            if otherRoot ~= nil then
                local distance = (otherRoot.Position - attackerRoot.Position).Magnitude
                if distance <= bestDistance then
                    bestDistance = distance
                    bestTarget = other
                end
            end
        end
    end
    if bestTarget == nil then
        return
    end
    local character = bestTarget.Character
    local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
    local targetRoot = getRoot(bestTarget)
    if character == nil or humanoid == nil or targetRoot == nil then
        return
    end

    -- EVERY slap is a real HIT: the victim is shoved away and their carried
    -- key is knocked loose (same replicated knockback as the bat)
    local direction = targetRoot.Position - attackerRoot.Position
    local flat = Vector3.new(direction.X, 0, direction.Z)
    local away = if flat.Magnitude > 0.1 then flat.Unit else attackerRoot.CFrame.LookVector
    local launch = Instance.new("BodyVelocity")
    launch.Velocity = away * Config.MELEE.KnockbackHorizontal + Vector3.new(0, Config.MELEE.KnockbackUp, 0)
    launch.MaxForce = Vector3.new(1e5, 1e5, 1e5)
    launch.Parent = targetRoot
    task.delay(Config.MELEE.KnockbackSeconds, function()
        launch:Destroy()
    end)
    CarryService.ForceDrop(bestTarget)

    -- The FREEZE rides on top, gated by its own longer cooldown
    local now = os.clock()
    local last = freezeLastUse[player.UserId]
    if last ~= nil and now - last < Config.FREEZE_SLAP.Cooldown then
        return
    end
    if character:GetAttribute("KsFrozen") == true then
        return -- already frozen
    end

    freezeLastUse[player.UserId] = now
    character:SetAttribute("KsFrozen", true)
    local originalWalkSpeed = humanoid.WalkSpeed
    local originalJumpPower = humanoid.JumpPower
    humanoid.WalkSpeed = 0
    humanoid.JumpPower = 0

    local ice = Instance.new("Part")
    ice.Name = "KsIceBlock"
    ice.Size = Vector3.new(4.5, 6, 3)
    ice.Color = Color3.fromRGB(150, 210, 255)
    ice.Material = Enum.Material.Ice
    ice.Transparency = 0.45
    ice.CanCollide = false
    ice.Massless = true
    ice.CFrame = targetRoot.CFrame
    local weld = Instance.new("Weld")
    weld.Part0 = targetRoot
    weld.Part1 = ice
    weld.Parent = ice
    -- Frost overgrowth: tilted shards sprouting from the block's top corners
    for shardIndex = 1, 3 do
        local shard = Instance.new("Part")
        shard.Name = "IceShard"
        shard.Shape = Enum.PartType.Ball
        shard.Size = Vector3.new(0.5, 1.6 - shardIndex * 0.25, 0.5)
        shard.Color = Color3.fromRGB(190, 235, 255)
        shard.Material = Enum.Material.Ice
        shard.Transparency = 0.2
        shard.CanCollide = false
        shard.Massless = true
        local shardWeld = Instance.new("Weld")
        shardWeld.Part0 = ice
        shardWeld.Part1 = shard
        shardWeld.C0 = CFrame.new((shardIndex - 2) * 1.4, 3 + (shardIndex % 2) * 0.3, 0)
            * CFrame.Angles(0, 0, math.rad((shardIndex - 2) * 24))
        shardWeld.Parent = shard
        shard.Parent = ice
    end
    -- Icy "shing" + burst of frost at the moment of the freeze
    local freezeSound = Instance.new("Sound")
    freezeSound.SoundId = "rbxasset://sounds/unsheath.wav"
    freezeSound.PlaybackSpeed = 1.35
    freezeSound.Volume = 0.7
    freezeSound.Parent = ice
    local frost = Instance.new("ParticleEmitter")
    frost.Color = ColorSequence.new(Color3.fromRGB(200, 236, 255))
    frost.LightEmission = 0.7
    frost.Rate = 5 -- gentle ambient frost while frozen
    frost.Lifetime = NumberRange.new(0.7, 1.2)
    frost.Speed = NumberRange.new(1, 3)
    frost.Size = NumberSequence.new({
        NumberSequenceKeypoint.new(0, 0.3),
        NumberSequenceKeypoint.new(1, 0.05),
    })
    frost.Transparency = NumberSequence.new({
        NumberSequenceKeypoint.new(0, 0.3),
        NumberSequenceKeypoint.new(1, 1),
    })
    frost.Parent = ice
    ice.Parent = character
    freezeSound:Play()
    frost:Emit(20)

    notify(bestTarget, "Theft", `{player.DisplayName} t'a gelé ! ❄️`)
    notify(player, "Success", `{bestTarget.DisplayName} est gelé pendant {Config.FREEZE_SLAP.Duration}s !`)

    task.delay(Config.FREEZE_SLAP.Duration, function()
        -- The block SHATTERS: frost burst + crack where it stood
        if ice.Parent ~= nil then
            local burst = Instance.new("Part")
            burst.Anchored = true
            burst.CanCollide = false
            burst.Transparency = 1
            burst.Size = Vector3.new(1, 1, 1)
            burst.CFrame = ice.CFrame
            local shatter = frost:Clone()
            shatter.Rate = 0
            shatter.Speed = NumberRange.new(4, 9)
            shatter.Parent = burst
            local crack = Instance.new("Sound")
            crack.SoundId = "rbxasset://sounds/snap.wav"
            crack.PlaybackSpeed = 0.7
            crack.Volume = 0.8
            crack.Parent = burst
            burst.Parent = Workspace
            shatter:Emit(28)
            crack:Play()
            Debris:AddItem(burst, 2)
        end
        ice:Destroy()
        if character.Parent ~= nil then
            character:SetAttribute("KsFrozen", nil)
        end
        if humanoid.Parent ~= nil then
            humanoid.WalkSpeed = originalWalkSpeed
            humanoid.JumpPower = originalJumpPower
        end
    end)
end

--------------------------------------------------------------------------------
-- Tool building
--------------------------------------------------------------------------------

-- Real cartoon HAND mesh for the Freeze Slap (public MeshPart asset,
-- shape verified from its thumbnail: a flat open five-finger slap hand).
-- Fetched once at runtime and cloned per player; nil if the fetch fails.
-- (the marketplace ASSET is 430045991; CreateMeshPartAsync needs its raw mesh)
local HAND_MESH_ID = "rbxassetid://430045961"
local gloveTemplate: BasePart? = nil
local gloveTemplateTried = false
local function getGloveTemplate(): BasePart?
    if not gloveTemplateTried then
        gloveTemplateTried = true
        local ok, part = pcall(function()
            return AssetService:CreateMeshPartAsync(HAND_MESH_ID, {
                CollisionFidelity = Enum.CollisionFidelity.Box,
            })
        end)
        if ok and part ~= nil then
            gloveTemplate = part
        else
            warn("[ToolService] hand mesh unavailable, using the simple pad glove")
        end
    end
    return gloveTemplate
end

local function makeTool(name: string, handleSize: Vector3, color: Color3, material: Enum.Material): (Tool, Part)
    local tool = Instance.new("Tool")
    tool.Name = name
    tool.RequiresHandle = true
    tool.CanBeDropped = false

    local handle = Instance.new("Part")
    handle.Name = "Handle"
    handle.Size = handleSize
    handle.Color = color
    handle.Material = material
    handle.Parent = tool

    return tool, handle
end

-- Extra part welded onto the handle (multi-part 3D models)
local function attachPart(
    handle: BasePart,
    name: string,
    shape: Enum.PartType,
    size: Vector3,
    color: Color3,
    material: Enum.Material,
    offset: CFrame
): Part
    local part = Instance.new("Part")
    part.Name = name
    part.Shape = shape
    part.Size = size
    part.Color = color
    part.Material = material
    part.CanCollide = false
    part.Massless = true

    local weld = Instance.new("Weld")
    weld.Part0 = handle
    weld.Part1 = part
    weld.C0 = offset
    weld.Parent = part

    part.Parent = handle.Parent
    return part
end

local WOOD_DARK = Color3.fromRGB(110, 72, 40)
local WOOD_LIGHT = Color3.fromRGB(190, 140, 85)
local METAL_DARK = Color3.fromRGB(38, 38, 44)
local METAL_MID = Color3.fromRGB(70, 70, 80)

-- Build + wire one tool for one player. Connections are made per-clone.
local function buildToolFor(player: Player, itemId: string): Tool?
    if itemId == "bat" then
        -- Baseball bat: dark grip, tapered light barrel, rounded tip
        local tool, handle = makeTool("Batte", Vector3.new(0.35, 1.2, 0.35), WOOD_DARK, Enum.Material.Wood)
        attachPart(
            handle,
            "Pommel",
            Enum.PartType.Ball,
            Vector3.new(0.5, 0.5, 0.5),
            WOOD_DARK,
            Enum.Material.Wood,
            CFrame.new(0, -0.7, 0)
        )
        attachPart(
            handle,
            "BarrelLow",
            Enum.PartType.Cylinder,
            Vector3.new(1.4, 0.55, 0.55),
            WOOD_LIGHT,
            Enum.Material.Wood,
            CFrame.new(0, 1.2, 0) * CFrame.Angles(0, 0, math.pi / 2)
        )
        attachPart(
            handle,
            "BarrelHigh",
            Enum.PartType.Cylinder,
            Vector3.new(1.3, 0.75, 0.75),
            WOOD_LIGHT,
            Enum.Material.Wood,
            CFrame.new(0, 2.4, 0) * CFrame.Angles(0, 0, math.pi / 2)
        )
        attachPart(
            handle,
            "Tip",
            Enum.PartType.Ball,
            Vector3.new(0.75, 0.75, 0.75),
            WOOD_LIGHT,
            Enum.Material.Wood,
            CFrame.new(0, 3.1, 0)
        )
        tool.ToolTip = "Clique (ou tape l'écran) pour frapper un porteur"
        tool.Activated:Connect(function()
            CarryService.TryMelee(player)
        end)
        return tool
    end
    if itemId == "freeze_slap" then
        -- The slap is a REAL cartoon hand mesh (Slap-Battles silhouette),
        -- tinted icy blue, with the cold glow/frost aura. Fallback: a simple
        -- rounded pad if the mesh cannot be fetched.
        local BLUE = Color3.fromRGB(62, 132, 240)
        local tool = Instance.new("Tool")
        tool.Name = "Freeze Slap"
        tool.RequiresHandle = true
        tool.CanBeDropped = false
        -- Held by the STICK: shift the grip point down to the rod under the
        -- heel (the handle's local (0, -2.3, 0)), not the middle of the palm
        tool.Grip = CFrame.new(0, -2.3, 0)

        local handle: BasePart
        local template = getGloveTemplate()
        if template ~= nil then
            local mesh = template:Clone()
            mesh.Size = mesh.Size * (3.6 / math.max(mesh.Size.Y, 0.1)) -- slap-sized
            handle = mesh
        else
            local pad = Instance.new("Part")
            pad.Shape = Enum.PartType.Ball
            pad.Size = Vector3.new(2, 2.8, 0.5)
            handle = pad
        end
        handle.Name = "Handle"
        handle.Color = BLUE
        handle.Material = Enum.Material.SmoothPlastic
        handle.CanCollide = false
        handle.Massless = true
        handle.Anchored = false
        handle.Parent = tool

        -- Thin STICK HANDLE poking out of the heel of the hand (reference:
        -- the SaB slap paddle), in deep navy blue with a rounded end
        attachPart(
            handle,
            "Stick",
            Enum.PartType.Cylinder,
            Vector3.new(1.7, 0.32, 0.32),
            Color3.fromRGB(20, 20, 22),
            Enum.Material.SmoothPlastic,
            CFrame.new(0, -2.35, 0) * CFrame.Angles(0, 0, math.rad(90))
        )
        attachPart(
            handle,
            "StickEnd",
            Enum.PartType.Ball,
            Vector3.new(0.4, 0.4, 0.4),
            Color3.fromRGB(20, 20, 22),
            Enum.Material.SmoothPlastic,
            CFrame.new(0, -3.2, 0)
        )

        -- Cold aura: cyan glow + drifting frost mist + tiny twinkles
        local glow = Instance.new("PointLight")
        glow.Color = Color3.fromRGB(150, 220, 255)
        glow.Brightness = 1.4
        glow.Range = 9
        glow.Parent = handle
        local mist = Instance.new("ParticleEmitter")
        mist.Color = ColorSequence.new(Color3.fromRGB(190, 230, 255))
        mist.LightEmission = 0.6
        mist.Size = NumberSequence.new({
            NumberSequenceKeypoint.new(0, 0.15),
            NumberSequenceKeypoint.new(1, 0.7),
        })
        mist.Transparency = NumberSequence.new({
            NumberSequenceKeypoint.new(0, 0.4),
            NumberSequenceKeypoint.new(1, 1),
        })
        mist.Rate = 7
        mist.Lifetime = NumberRange.new(0.8, 1.4)
        mist.Speed = NumberRange.new(0.5, 1.2)
        mist.Acceleration = Vector3.new(0, 1.2, 0)
        mist.Parent = handle
        local sparkle = Instance.new("ParticleEmitter")
        sparkle.Color = ColorSequence.new(Color3.fromRGB(235, 250, 255))
        sparkle.LightEmission = 1
        sparkle.Rate = 3
        sparkle.Lifetime = NumberRange.new(0.3, 0.6)
        sparkle.Speed = NumberRange.new(0, 0.4)
        sparkle.Size = NumberSequence.new({
            NumberSequenceKeypoint.new(0, 0.16),
            NumberSequenceKeypoint.new(1, 0),
        })
        sparkle.Parent = handle

        tool.ToolTip = "Clique pour geler le joueur le plus proche ❄️"
        tool.Activated:Connect(function()
            tryFreezeSlap(player)
        end)
        return tool
    end
    local itemDef = Config.RebirthItemById[itemId]
    if itemDef == nil then
        return nil
    end
    if itemDef.kind == "Cape" then
        -- Folded cape: purple cloth roll, golden collar clasp
        local tool, handle =
            makeTool("Cape", Vector3.new(1.8, 2.6, 0.35), Color3.fromRGB(90, 60, 160), Enum.Material.Fabric)
        attachPart(
            handle,
            "Fold",
            Enum.PartType.Block,
            Vector3.new(1.4, 2.2, 0.2),
            Color3.fromRGB(70, 45, 130),
            Enum.Material.Fabric,
            CFrame.new(0, -0.1, -0.25)
        )
        attachPart(
            handle,
            "Collar",
            Enum.PartType.Block,
            Vector3.new(2, 0.35, 0.45),
            Color3.fromRGB(230, 190, 90),
            Enum.Material.Metal,
            CFrame.new(0, 1.35, 0)
        )
        attachPart(
            handle,
            "Clasp",
            Enum.PartType.Ball,
            Vector3.new(0.45, 0.45, 0.45),
            Color3.fromRGB(255, 220, 120),
            Enum.Material.Neon,
            CFrame.new(0, 1.35, -0.3)
        )
        tool.ToolTip = "Clique pour devenir invisible"
        tool.Activated:Connect(function()
            tryUseCape(player)
        end)
        return tool
    end
    if itemDef.kind == "Sniper" then
        -- Rifle: stock, body, long barrel, scope with glowing lens
        local tool, handle = makeTool("Sniper", Vector3.new(0.35, 0.7, 1.3), WOOD_DARK, Enum.Material.Wood)
        attachPart(
            handle,
            "Body",
            Enum.PartType.Block,
            Vector3.new(0.4, 0.5, 2),
            METAL_DARK,
            Enum.Material.Metal,
            CFrame.new(0, 0.2, -1.5)
        )
        attachPart(
            handle,
            "Barrel",
            Enum.PartType.Cylinder,
            Vector3.new(2.4, 0.18, 0.18),
            METAL_MID,
            Enum.Material.Metal,
            CFrame.new(0, 0.3, -3.6) * CFrame.Angles(0, math.pi / 2, 0)
        )
        attachPart(
            handle,
            "Scope",
            Enum.PartType.Cylinder,
            Vector3.new(1, 0.32, 0.32),
            METAL_DARK,
            Enum.Material.Metal,
            CFrame.new(0, 0.65, -1.6) * CFrame.Angles(0, math.pi / 2, 0)
        )
        attachPart(
            handle,
            "Lens",
            Enum.PartType.Cylinder,
            Vector3.new(0.06, 0.28, 0.28),
            Color3.fromRGB(120, 220, 255),
            Enum.Material.Neon,
            CFrame.new(0, 0.65, -1.05) * CFrame.Angles(0, math.pi / 2, 0)
        )
        tool.ToolTip = "Clique pour faire tomber la touche du porteur le plus proche"
        tool.Activated:Connect(function()
            trySniper(player)
        end)
        return tool
    end
    if itemDef.kind == "XRay" then
        -- Goggles: dark band with two glowing lenses
        local tool, handle = makeTool("X-Ray", Vector3.new(1.7, 0.5, 0.4), METAL_DARK, Enum.Material.SmoothPlastic)
        for _, side in { -0.45, 0.45 } do
            attachPart(
                handle,
                "Lens",
                Enum.PartType.Cylinder,
                Vector3.new(0.25, 0.55, 0.55),
                Color3.fromRGB(80, 220, 160),
                Enum.Material.Neon,
                CFrame.new(side, 0, -0.25) * CFrame.Angles(0, math.pi / 2, 0)
            )
        end
        tool.ToolTip = "Équipé : vois les intrus dans ta base"
        return tool -- passive while equipped (client-rendered)
    end
    if itemDef.kind == "Detector" and itemDef.detectorRarity ~= nil then
        -- Handheld radar: grip, dish, antenna and a blinking light in the rarity color
        local rarity = Config.RarityByName[itemDef.detectorRarity :: string]
        local tool, handle =
            makeTool(`Detector: {itemDef.detectorRarity}`, Vector3.new(0.35, 1.1, 0.35), METAL_MID, Enum.Material.Metal)
        attachPart(
            handle,
            "Dish",
            Enum.PartType.Cylinder,
            Vector3.new(0.25, 1.5, 1.5),
            METAL_DARK,
            Enum.Material.Metal,
            CFrame.new(0, 0.95, 0) * CFrame.Angles(0, math.pi / 2, 0)
        )
        attachPart(
            handle,
            "Antenna",
            Enum.PartType.Cylinder,
            Vector3.new(0.8, 0.08, 0.08),
            METAL_MID,
            Enum.Material.Metal,
            CFrame.new(0, 1.15, -0.3) * CFrame.Angles(0, math.pi / 2, 0)
        )
        attachPart(
            handle,
            "Light",
            Enum.PartType.Ball,
            Vector3.new(0.3, 0.3, 0.3),
            rarity.color,
            Enum.Material.Neon,
            CFrame.new(0, 1.15, -0.75)
        )
        tool.ToolTip = "Équipé : signale les touches de cette rareté"
        tool:SetAttribute("DetectorRarity", itemDef.detectorRarity)
        return tool -- passive while equipped (client-rendered)
    end
    return nil
end

--------------------------------------------------------------------------------
-- Giving
--------------------------------------------------------------------------------

local function hasTool(player: Player, name: string): boolean
    local backpack = player:FindFirstChildOfClass("Backpack")
    if backpack ~= nil and backpack:FindFirstChild(name) ~= nil then
        return true
    end
    local character = player.Character
    return character ~= nil and character:FindFirstChild(name) ~= nil
end

local function giveTools(player: Player)
    local backpack = player:FindFirstChildOfClass("Backpack")
    if backpack == nil then
        return
    end
    local data = DataService.GetData(player)

    if not hasTool(player, "Batte") then
        local bat = buildToolFor(player, "bat")
        if bat ~= nil then
            bat.Parent = backpack
        end
    end

    -- Robux game-pass items
    if MonetizationService.OwnsPass(player, "freeze_slap") and not hasTool(player, "Freeze Slap") then
        local freezeTool = buildToolFor(player, "freeze_slap")
        if freezeTool ~= nil then
            freezeTool.Parent = backpack
        end
    end
    if data == nil then
        return
    end
    for itemId in data.RebirthItems :: { [string]: boolean } do
        local itemDef = Config.RebirthItemById[itemId]
        if itemDef ~= nil then
            local toolName = if itemDef.kind == "Detector"
                then `Detector: {itemDef.detectorRarity}`
                elseif itemDef.kind == "Cape" then "Cape"
                elseif itemDef.kind == "Sniper" then "Sniper"
                else "X-Ray"
            if not hasTool(player, toolName) then
                local tool = buildToolFor(player, itemId)
                if tool ~= nil then
                    tool.Parent = backpack
                end
            end
        end
    end
end

-- Called by ShopService right after a purchase so the tool appears instantly
function ToolService.Refresh(player: Player)
    giveTools(player)
end

--------------------------------------------------------------------------------
-- Lifecycle
--------------------------------------------------------------------------------

function ToolService.Init()
    -- Tap-anywhere slap attack (client input relay). Hostile input: only
    -- honored while the slap Tool is actually EQUIPPED; everything else
    -- (pass ownership, debounce, cooldowns) re-validated in tryFreezeSlap.
    Remotes.FreezeSlapHit.OnServerEvent:Connect(function(player: Player)
        local character = player.Character
        local tool = if character then character:FindFirstChild("Freeze Slap") else nil
        if tool == nil or not tool:IsA("Tool") then
            return
        end
        tryFreezeSlap(player)
    end)

    DataService.OnProfileLoaded(function(player: Player, _data: Types.ProfileData)
        giveTools(player)
    end)

    Players.PlayerAdded:Connect(function(player)
        player.CharacterAdded:Connect(function()
            task.wait(0.2) -- let the fresh Backpack appear
            giveTools(player)
        end)
    end)

    MonetizationService.OnPassGranted(function(player)
        giveTools(player)
    end)

    Players.PlayerRemoving:Connect(function(player)
        capeLastUse[player.UserId] = nil
        sniperLastUse[player.UserId] = nil
        freezeLastUse[player.UserId] = nil
    end)
end

function ToolService.Start() end

return ToolService
