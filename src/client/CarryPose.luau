--!strict
-- Carry UI: while the local player carries a key (the server welds a
-- "CarriedKey" above their head and raises their arms), a big DÉPOSER button
-- sits at the bottom of the screen — pressing it puts the key down on the
-- ground (server-validated), where anyone can pick it back up.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Remotes = require(Shared:WaitForChild("Remotes"))

local localPlayer = Players.LocalPlayer

local CarryPose = {}

local function makeDropButton(): TextButton
    local playerGui = localPlayer:WaitForChild("PlayerGui")

    local screenGui = Instance.new("ScreenGui")
    screenGui.Name = "CarryPoseUI"
    screenGui.ResetOnSpawn = false
    screenGui.Parent = playerGui

    local button = Instance.new("TextButton")
    button.Size = UDim2.fromOffset(340, 64)
    button.Position = UDim2.new(0.5, 0, 1, -78)
    button.AnchorPoint = Vector2.new(0.5, 0)
    button.BackgroundColor3 = Color3.fromRGB(35, 120, 60)
    button.BackgroundTransparency = 0.1
    button.Text = ""
    button.Visible = false
    local corner = Instance.new("UICorner")
    corner.CornerRadius = UDim.new(0, 14)
    corner.Parent = button
    button.Parent = screenGui

    local title = Instance.new("TextLabel")
    title.Size = UDim2.fromScale(1, 0.55)
    title.BackgroundTransparency = 1
    title.TextScaled = true
    title.Font = Enum.Font.GothamBlack
    title.TextColor3 = Color3.fromRGB(255, 255, 255)
    title.Text = "⬇️ DÉPOSER"
    title.Parent = button

    local hint = Instance.new("TextLabel")
    hint.Size = UDim2.fromScale(1, 0.45)
    hint.Position = UDim2.fromScale(0, 0.55)
    hint.BackgroundTransparency = 1
    hint.TextScaled = true
    hint.Font = Enum.Font.Gotham
    hint.TextColor3 = Color3.fromRGB(220, 245, 225)
    hint.Text = "Poser la touche par terre"
    hint.Parent = button

    button.Activated:Connect(function()
        Remotes.DropKey:FireServer()
    end)

    return button
end

function CarryPose.Start()
    local dropButton = makeDropButton()

    RunService.Heartbeat:Connect(function()
        local character = localPlayer.Character
        dropButton.Visible = character ~= nil and character:FindFirstChild("CarriedKey") ~= nil
    end)
end

return CarryPose
