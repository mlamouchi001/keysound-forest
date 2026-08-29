--!strict
-- Overhead carry: while a character holds a key ("CarriedKey" welded above the
-- head by the server), every client raises that character's BOTH arms — the
-- Steal-a-Brainrot carry pose. Also shows a big "DÉPOSER" indicator at the
-- bottom of the LOCAL player's screen while they are carrying.
-- Motor6D.Transform is overridden on Stepped, after animations write theirs.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local localPlayer = Players.LocalPlayer

local R15_RIGHT = CFrame.Angles(math.rad(170), 0, math.rad(-12))
local R15_LEFT = CFrame.Angles(math.rad(170), 0, math.rad(12))
local R6_RIGHT = CFrame.Angles(0, 0, math.rad(-160))
local R6_LEFT = CFrame.Angles(0, 0, math.rad(160))

local CarryPose = {}

local function findMotor(parent: Instance?, motorName: string): Motor6D?
    if parent == nil then
        return nil
    end
    local motor = parent:FindFirstChild(motorName)
    if motor ~= nil and motor:IsA("Motor6D") then
        return motor
    end
    return nil
end

local function raiseArms(character: Model)
    local humanoid = character:FindFirstChildOfClass("Humanoid")
    if humanoid == nil then
        return
    end
    if humanoid.RigType == Enum.HumanoidRigType.R15 then
        local right = findMotor(character:FindFirstChild("RightUpperArm"), "RightShoulder")
        local left = findMotor(character:FindFirstChild("LeftUpperArm"), "LeftShoulder")
        if right ~= nil then
            right.Transform = R15_RIGHT
        end
        if left ~= nil then
            left.Transform = R15_LEFT
        end
    else
        local torso = character:FindFirstChild("Torso")
        local right = findMotor(torso, "Right Shoulder")
        local left = findMotor(torso, "Left Shoulder")
        if right ~= nil then
            right.Transform = R6_RIGHT
        end
        if left ~= nil then
            left.Transform = R6_LEFT
        end
    end
end

local function makeDepositLabel(): Frame
    local playerGui = localPlayer:WaitForChild("PlayerGui")

    local screenGui = Instance.new("ScreenGui")
    screenGui.Name = "CarryPoseUI"
    screenGui.ResetOnSpawn = false
    screenGui.Parent = playerGui

    local frame = Instance.new("Frame")
    frame.Size = UDim2.fromOffset(340, 64)
    frame.Position = UDim2.new(0.5, 0, 1, -78)
    frame.AnchorPoint = Vector2.new(0.5, 0)
    frame.BackgroundColor3 = Color3.fromRGB(35, 120, 60)
    frame.BackgroundTransparency = 0.15
    frame.Visible = false
    local corner = Instance.new("UICorner")
    corner.CornerRadius = UDim.new(0, 14)
    corner.Parent = frame
    frame.Parent = screenGui

    local title = Instance.new("TextLabel")
    title.Size = UDim2.fromScale(1, 0.55)
    title.BackgroundTransparency = 1
    title.TextScaled = true
    title.Font = Enum.Font.GothamBlack
    title.TextColor3 = Color3.fromRGB(255, 255, 255)
    title.Text = "💰 DÉPOSER"
    title.Parent = frame

    local hint = Instance.new("TextLabel")
    hint.Size = UDim2.fromScale(1, 0.45)
    hint.Position = UDim2.fromScale(0, 0.55)
    hint.BackgroundTransparency = 1
    hint.TextScaled = true
    hint.Font = Enum.Font.Gotham
    hint.TextColor3 = Color3.fromRGB(220, 245, 225)
    hint.Text = "Marche dans la zone devant ta base !"
    hint.Parent = frame

    return frame
end

function CarryPose.Start()
    local depositLabel = makeDepositLabel()

    RunService.Stepped:Connect(function()
        for _, player in Players:GetPlayers() do
            local character = player.Character
            if character ~= nil and character:FindFirstChild("CarriedKey") ~= nil then
                raiseArms(character)
            end
        end

        local myCharacter = localPlayer.Character
        depositLabel.Visible = myCharacter ~= nil and myCharacter:FindFirstChild("CarriedKey") ~= nil
    end)
end

return CarryPose
