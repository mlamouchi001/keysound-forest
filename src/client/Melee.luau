--!strict
-- Melee client: input shortcuts + a fully visible swing ANIMATION.
-- Animation technique: the joints' C0 are offset during the swing (the Roblox
-- Animator only writes Motor6D.Transform, never C0, so this can NOT be
-- overwritten — same guaranteed technique as the carry pose). The swing whips
-- the shoulder, the wrist, twists the torso, rocks the bat in the hand and
-- draws a light TRAIL behind the bat.
-- Your own swing plays instantly; everyone else sees it through the
-- server-stamped "KsSwing" attribute (only bumped on cooldown-valid swings).

local KeyframeSequenceProvider = game:GetService("KeyframeSequenceProvider")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Remotes = require(Shared:WaitForChild("Remotes"))

local SWING_SECONDS = 0.45
local WINDUP_FRACTION = 0.35 -- first part of the swing whips the arm up
local WINDUP_ANGLE = math.rad(170)
local FOLLOW_THROUGH = math.rad(230) -- slams down past the rest pose
local WRIST_RATIO = 0.45 -- the wrist whips along, amplifying the arc
local GRIP_RATIO = 0.35 -- the bat itself rocks in the hand

local Melee = {}

--------------------------------------------------------------------------------
-- Swing animation (all characters)
--------------------------------------------------------------------------------

type SwingJoint = { motor: Motor6D, original: CFrame, ratio: number, axis: string }

--------------------------------------------------------------------------------
-- Native animation track: a swing KeyframeSequence is built in code and
-- registered at runtime, then played through the Animator at Action priority —
-- the same pipeline as official animations, so the ARM must move.
--------------------------------------------------------------------------------

local function makePose(name: string, cframe: CFrame?, parent: Instance): Pose
    local pose = Instance.new("Pose")
    pose.Name = name
    pose.EasingStyle = Enum.PoseEasingStyle.Cubic
    pose.EasingDirection = Enum.PoseEasingDirection.Out
    if cframe ~= nil then
        pose.CFrame = cframe
    end
    pose.Parent = parent
    return pose
end

local function buildSwingSequence(isR15: boolean): KeyframeSequence
    local sequence = Instance.new("KeyframeSequence")
    sequence.Name = "KsMeleeSwing"
    sequence.Loop = false
    sequence.Priority = Enum.AnimationPriority.Action

    local function addKeyframe(time: number, armAngle: number, wristAngle: number)
        local keyframe = Instance.new("Keyframe")
        keyframe.Time = time
        local root = makePose("HumanoidRootPart", nil, keyframe)
        if isR15 then
            local lowerTorso = makePose("LowerTorso", nil, root)
            local upperTorso = makePose("UpperTorso", CFrame.Angles(0, -armAngle * 0.1, 0), lowerTorso)
            local upperArm = makePose("RightUpperArm", CFrame.Angles(armAngle, 0, 0), upperTorso)
            local lowerArm = makePose("RightLowerArm", CFrame.Angles(armAngle * 0.3, 0, 0), upperArm)
            makePose("RightHand", CFrame.Angles(wristAngle, 0, 0), lowerArm)
        else
            local torso = makePose("Torso", nil, root)
            makePose("Right Arm", CFrame.Angles(armAngle, 0, 0), torso)
        end
        keyframe.Parent = sequence
    end

    addKeyframe(0, 0, 0)
    addKeyframe(0.1, math.rad(-100), math.rad(-30)) -- windup: 100° backward
    addKeyframe(0.26, math.rad(80), math.rad(45)) -- 180° forward sweep (ends 80° in front)
    addKeyframe(0.42, 0, 0) -- settle back
    return sequence
end

-- Registered per rig type, once
local swingAnimIds: { [string]: string } = {}

local function getSwingAnimId(isR15: boolean): string?
    local rigKey = if isR15 then "R15" else "R6"
    if swingAnimIds[rigKey] ~= nil then
        return swingAnimIds[rigKey]
    end
    local ok, result = pcall(function()
        return KeyframeSequenceProvider:RegisterKeyframeSequence(buildSwingSequence(isR15))
    end)
    if ok and typeof(result) == "string" then
        swingAnimIds[rigKey] = result
        print(`[Melee] swing animation registered ({rigKey})`)
        return result
    end
    warn(`[Melee] RegisterKeyframeSequence failed: {result}`)
    return nil
end

local function playSwingTrack(character: Model): boolean
    local humanoid = character:FindFirstChildOfClass("Humanoid")
    if humanoid == nil then
        return false
    end
    local animator = humanoid:FindFirstChildOfClass("Animator")
    if animator == nil then
        return false
    end
    local isR15 = humanoid.RigType == Enum.HumanoidRigType.R15
    local animId = getSwingAnimId(isR15)
    if animId == nil then
        return false
    end
    local ok, err = pcall(function()
        local animation = Instance.new("Animation")
        animation.AnimationId = animId
        local track = animator:LoadAnimation(animation)
        track.Priority = Enum.AnimationPriority.Action
        track:Play(0.02)
        task.delay(1, function()
            track:Stop()
            track:Destroy()
            animation:Destroy()
        end)
    end)
    if not ok then
        warn(`[Melee] LoadAnimation failed: {err}`)
        return false
    end
    print("[Melee] swing track playing")
    return true
end

local function axisAngles(axis: string, angle: number): CFrame
    if axis == "X" then
        return CFrame.Angles(angle, 0, 0)
    elseif axis == "Y" then
        return CFrame.Angles(0, angle, 0)
    end
    return CFrame.Angles(0, 0, angle)
end

local function collectJoints(character: Model): { SwingJoint }
    local humanoid = character:FindFirstChildOfClass("Humanoid")
    local isR15 = humanoid ~= nil and humanoid.RigType == Enum.HumanoidRigType.R15
    local joints: { SwingJoint } = {}

    local function add(parent: Instance?, motorName: string, ratio: number, axis: string)
        local motor = if parent then parent:FindFirstChild(motorName) else nil
        if motor ~= nil and motor:IsA("Motor6D") then
            table.insert(joints, { motor = motor, original = motor.C0, ratio = ratio, axis = axis })
        end
    end

    -- The SHOULDER is keyframed by the server (guaranteed-visible channel,
    -- like the carry pose) — the client only layers the wrist whip on top.
    if isR15 then
        add(character:FindFirstChild("RightHand"), "RightWrist", WRIST_RATIO, "X")
    end
    return joints
end

-- Light trail spanning the bat while it swings; returns a cleanup function
local function makeBatTrail(character: Model): () -> ()
    local tool = character:FindFirstChildOfClass("Tool")
    local handle = if tool ~= nil and tool.Name == "Batte" then tool:FindFirstChild("Handle") else nil
    if handle == nil or not handle:IsA("BasePart") then
        return function() end
    end

    local attachment0 = Instance.new("Attachment")
    attachment0.Position = Vector3.new(0, 0.4, 0)
    attachment0.Parent = handle
    local attachment1 = Instance.new("Attachment")
    attachment1.Position = Vector3.new(0, 3.2, 0)
    attachment1.Parent = handle

    local trail = Instance.new("Trail")
    trail.Attachment0 = attachment0
    trail.Attachment1 = attachment1
    trail.Lifetime = 0.18
    trail.LightEmission = 0.6
    trail.WidthScale = NumberSequence.new(1, 0.2)
    trail.Transparency = NumberSequence.new(0.2, 1)
    trail.Color = ColorSequence.new(Color3.fromRGB(255, 240, 200))
    trail.Parent = handle

    return function()
        trail:Destroy()
        attachment0:Destroy()
        attachment1:Destroy()
    end
end

local function playSwing(character: Model)
    if character:GetAttribute("KsSwinging") == true then
        return
    end
    character:SetAttribute("KsSwinging", true)
    print(`[Melee] swing animation starting for {character.Name}`)

    -- Whoosh at the swinger (3D, distance-attenuated)
    local root = character:FindFirstChild("HumanoidRootPart")
    if root ~= nil and root:IsA("BasePart") then
        local swing = Instance.new("Sound")
        swing.SoundId = Config.MELEE.SwingSoundId
        swing.PlaybackSpeed = Config.MELEE.SwingPitch
        swing.Volume = 0.6
        swing.RollOffMaxDistance = 60
        swing.Parent = root
        swing:Play()
        swing.Ended:Once(function()
            swing:Destroy()
        end)
    end

    -- Primary path: native animation track (moves the whole arm reliably)
    playSwingTrack(character)

    local joints = collectJoints(character)
    print(`[Melee] joints found: {#joints}`)

    -- Tool grip weld: rocking its C0 makes the BAT itself tip in the hand
    local humanoid = character:FindFirstChildOfClass("Humanoid")
    local isR15 = humanoid ~= nil and humanoid.RigType == Enum.HumanoidRigType.R15
    local gripParent = if isR15 then character:FindFirstChild("RightHand") else character:FindFirstChild("Right Arm")
    local gripWeld = if gripParent then gripParent:FindFirstChild("RightGrip") else nil
    local grip: Weld? = if gripWeld ~= nil and gripWeld:IsA("Weld") then gripWeld else nil
    local gripOriginalC0 = if grip then (grip :: Weld).C0 else nil

    local cleanupTrail = makeBatTrail(character)

    -- Belt-and-braces layer: spinning the TOOL's Grip property swings the
    -- whole bat no matter what — nothing in the engine ever overwrites Grip.
    local swingTool = character:FindFirstChildOfClass("Tool")
    local toolOriginalGrip = if swingTool then swingTool.Grip else nil

    local function finish()
        for _, joint in joints do
            if joint.motor.Parent ~= nil then
                joint.motor.C0 = joint.original
            end
        end
        if grip ~= nil and gripOriginalC0 ~= nil and (grip :: Weld).Parent ~= nil then
            (grip :: Weld).C0 = gripOriginalC0 :: CFrame
        end
        if swingTool ~= nil and toolOriginalGrip ~= nil and swingTool.Parent ~= nil then
            swingTool.Grip = toolOriginalGrip :: CFrame
        end
        cleanupTrail()
        character:SetAttribute("KsSwinging", nil)
    end

    local startTime = os.clock()
    local connection: RBXScriptConnection
    connection = RunService.Stepped:Connect(function()
        local t = (os.clock() - startTime) / SWING_SECONDS
        if t >= 1 or character.Parent == nil then
            connection:Disconnect()
            finish()
            return
        end
        local angle
        if t < WINDUP_FRACTION then
            angle = WINDUP_ANGLE * (t / WINDUP_FRACTION)
        else
            angle = WINDUP_ANGLE - FOLLOW_THROUGH * ((t - WINDUP_FRACTION) / (1 - WINDUP_FRACTION))
        end
        for _, joint in joints do
            if joint.motor.Parent ~= nil then
                joint.motor.C0 = joint.original * axisAngles(joint.axis, angle * joint.ratio)
            end
        end
        if grip ~= nil and gripOriginalC0 ~= nil then
            (grip :: Weld).C0 = (gripOriginalC0 :: CFrame) * CFrame.Angles(angle * GRIP_RATIO, 0, 0)
        end
        if swingTool ~= nil and toolOriginalGrip ~= nil and swingTool.Parent ~= nil then
            swingTool.Grip = (toolOriginalGrip :: CFrame) * CFrame.Angles(angle * 0.9, 0, 0)
        end
    end)
end

local function watchCharacter(character: Model)
    character:GetAttributeChangedSignal("KsSwing"):Connect(function()
        playSwing(character)
    end)
end

local function watchPlayer(player: Player)
    if player.Character ~= nil then
        watchCharacter(player.Character :: Model)
    end
    player.CharacterAdded:Connect(watchCharacter)
end

--------------------------------------------------------------------------------
-- Input
--------------------------------------------------------------------------------

function Melee.Start()
    print("[Melee] module started — F / clic / tap avec la batte pour frapper")
    for _, player in Players:GetPlayers() do
        watchPlayer(player)
    end
    Players.PlayerAdded:Connect(watchPlayer)

    -- Local debounce for feel only; the server enforces the real cooldown
    local lastSent = 0
    local function sendHit()
        local now = os.clock()
        if now - lastSent < Config.MELEE.Cooldown then
            return
        end
        lastSent = now
        Remotes.MeleeHit:FireServer()
        -- Instant local feedback (no server round-trip); the KsSwing bump
        -- arriving right after is absorbed by the KsSwinging guard
        local character = Players.LocalPlayer.Character
        if character ~= nil then
            playSwing(character)
        end
    end

    local function batEquipped(): boolean
        local character = Players.LocalPlayer.Character
        local tool = if character then character:FindFirstChildOfClass("Tool") else nil
        return tool ~= nil and tool.Name == "Batte"
    end

    local function slapEquipped(): boolean
        local character = Players.LocalPlayer.Character
        local tool = if character then character:FindFirstChildOfClass("Tool") else nil
        return tool ~= nil and tool.Name == "Freeze Slap"
    end

    UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessed: boolean)
        if gameProcessed then
            return
        end
        if input.KeyCode == Enum.KeyCode.F then
            if slapEquipped() then
                Remotes.FreezeSlapHit:FireServer()
            else
                sendHit()
            end
            return
        end
        -- Tap/click ANYWHERE on the screen attacks with the equipped weapon —
        -- bat swing or Freeze Slap (works on mobile; taps on UI are
        -- gameProcessed and ignored)
        local isTapOrClick = input.UserInputType == Enum.UserInputType.MouseButton1
            or input.UserInputType == Enum.UserInputType.Touch
        if isTapOrClick then
            if batEquipped() then
                sendHit()
            elseif slapEquipped() then
                Remotes.FreezeSlapHit:FireServer()
            end
        end
    end)
end

return Melee
