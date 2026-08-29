--!strict
-- Melee client: input shortcuts + swing ANIMATION.
-- The real weapon is the "Batte" Tool (click/tap while equipped — ToolService);
-- the F key stays as a shortcut. The server stamps a replicated "KsSwing"
-- counter on every cooldown-valid swing, and every client animates that
-- character's right arm (whip up, slam down — the bat follows the hand) and
-- plays the whoosh at the swinger's position.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Remotes = require(Shared:WaitForChild("Remotes"))

local SWING_SECONDS = 0.3
local WINDUP_FRACTION = 0.3 -- first part of the swing whips the arm up
local WINDUP_ANGLE = math.rad(150)
local FOLLOW_THROUGH = math.rad(200) -- slams down past the rest pose
local WRIST_RATIO = 0.45 -- the wrist whips along, amplifying the arc
local GRIP_RATIO = 0.35 -- the bat itself rocks in the hand

local Melee = {}

--------------------------------------------------------------------------------
-- Swing animation (all characters)
--------------------------------------------------------------------------------

local function getRightShoulder(character: Model): (Motor6D?, boolean)
    local humanoid = character:FindFirstChildOfClass("Humanoid")
    if humanoid ~= nil and humanoid.RigType == Enum.HumanoidRigType.R15 then
        local upperArm = character:FindFirstChild("RightUpperArm")
        local motor = if upperArm then upperArm:FindFirstChild("RightShoulder") else nil
        if motor ~= nil and motor:IsA("Motor6D") then
            return motor, true
        end
        return nil, true
    end
    local torso = character:FindFirstChild("Torso")
    local motor = if torso then torso:FindFirstChild("Right Shoulder") else nil
    if motor ~= nil and motor:IsA("Motor6D") then
        return motor, false
    end
    return nil, false
end

local function playSwing(character: Model)
    if character:GetAttribute("KsSwinging") == true then
        return
    end
    character:SetAttribute("KsSwinging", true)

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

    local motor, isR15 = getRightShoulder(character)
    if motor == nil then
        character:SetAttribute("KsSwinging", nil)
        return
    end

    -- Wrist joint (R15 only) so the hand tips over during the swing
    local wrist: Motor6D? = nil
    if isR15 then
        local hand = character:FindFirstChild("RightHand")
        local wristMotor = if hand then hand:FindFirstChild("RightWrist") else nil
        if wristMotor ~= nil and wristMotor:IsA("Motor6D") then
            wrist = wristMotor
        end
    end

    -- Tool grip weld: rocking its C0 makes the BAT itself tip in the hand
    local gripParent = if isR15 then character:FindFirstChild("RightHand") else character:FindFirstChild("Right Arm")
    local gripWeld = if gripParent then gripParent:FindFirstChild("RightGrip") else nil
    local grip: Weld? = if gripWeld ~= nil and gripWeld:IsA("Weld") then gripWeld else nil
    local gripOriginalC0 = if grip then (grip :: Weld).C0 else nil

    local function restoreGrip()
        if grip ~= nil and gripOriginalC0 ~= nil and (grip :: Weld).Parent ~= nil then
            (grip :: Weld).C0 = gripOriginalC0 :: CFrame
        end
    end

    local startTime = os.clock()
    local connection: RBXScriptConnection
    connection = RunService.Stepped:Connect(function()
        local t = (os.clock() - startTime) / SWING_SECONDS
        if t >= 1 or motor.Parent == nil or character.Parent == nil then
            connection:Disconnect()
            restoreGrip()
            character:SetAttribute("KsSwinging", nil)
            return
        end
        local angle
        if t < WINDUP_FRACTION then
            angle = WINDUP_ANGLE * (t / WINDUP_FRACTION)
        else
            angle = WINDUP_ANGLE - FOLLOW_THROUGH * ((t - WINDUP_FRACTION) / (1 - WINDUP_FRACTION))
        end
        if isR15 then
            motor.Transform = CFrame.Angles(angle, 0, 0)
        else
            motor.Transform = CFrame.Angles(0, 0, angle)
        end
        -- Hand tips over along the same whip profile…
        if wrist ~= nil then
            (wrist :: Motor6D).Transform = CFrame.Angles(angle * WRIST_RATIO, 0, 0)
        end
        -- …and the bat rocks in the hand
        if grip ~= nil and gripOriginalC0 ~= nil then
            (grip :: Weld).C0 = (gripOriginalC0 :: CFrame) * CFrame.Angles(angle * GRIP_RATIO, 0, 0)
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
    end

    local function batEquipped(): boolean
        local character = Players.LocalPlayer.Character
        local tool = if character then character:FindFirstChildOfClass("Tool") else nil
        return tool ~= nil and tool.Name == "Batte"
    end

    UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessed: boolean)
        if gameProcessed then
            return
        end
        if input.KeyCode == Enum.KeyCode.F then
            sendHit()
            return
        end
        -- Tap/click ANYWHERE on the screen swings the bat while it is equipped
        -- (works on mobile; taps on UI are gameProcessed and ignored)
        local isTapOrClick = input.UserInputType == Enum.UserInputType.MouseButton1
            or input.UserInputType == Enum.UserInputType.Touch
        if isTapOrClick and batEquipped() then
            sendHit()
        end
    end)
end

return Melee
