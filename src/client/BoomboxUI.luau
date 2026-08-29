--!strict
-- Boombox sound picker: appears WHILE the Boombox tool is equipped. One big
-- button per meme track; the server validates ownership + cooldown and plays
-- the sound at the player so everyone nearby hears it.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Remotes = require(Shared:WaitForChild("Remotes"))

local localPlayer = Players.LocalPlayer

local BoomboxUI = {}

function BoomboxUI.Start()
    local playerGui = localPlayer:WaitForChild("PlayerGui")

    local screenGui = Instance.new("ScreenGui")
    screenGui.Name = "BoomboxUI"
    screenGui.ResetOnSpawn = false
    screenGui.Parent = playerGui

    local panel = Instance.new("Frame")
    panel.Size = UDim2.fromOffset(190, 46 + #Config.BOOMBOX.Tracks * 46)
    panel.Position = UDim2.new(1, -204, 0.5, -140)
    panel.BackgroundColor3 = Color3.fromRGB(30, 30, 40)
    panel.BackgroundTransparency = 0.1
    panel.Visible = false
    local corner = Instance.new("UICorner")
    corner.CornerRadius = UDim.new(0, 12)
    corner.Parent = panel
    panel.Parent = screenGui

    local title = Instance.new("TextLabel")
    title.Size = UDim2.new(1, 0, 0, 36)
    title.BackgroundTransparency = 1
    title.Text = "📻 Sons"
    title.TextScaled = true
    title.Font = Enum.Font.GothamBlack
    title.TextColor3 = Color3.fromRGB(255, 255, 255)
    title.Parent = panel

    local layout = Instance.new("UIListLayout")
    layout.Padding = UDim.new(0, 6)
    layout.SortOrder = Enum.SortOrder.LayoutOrder
    layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
    layout.Parent = panel
    local padding = Instance.new("UIPadding")
    padding.PaddingTop = UDim.new(0, 40)
    padding.Parent = panel

    for order, track in Config.BOOMBOX.Tracks do
        local button = Instance.new("TextButton")
        button.Size = UDim2.new(1, -16, 0, 40)
        button.LayoutOrder = order
        button.Text = track.name
        button.TextScaled = true
        button.Font = Enum.Font.GothamBold
        button.TextColor3 = Color3.fromRGB(255, 255, 255)
        button.BackgroundColor3 = Color3.fromRGB(70, 70, 95)
        local buttonCorner = Instance.new("UICorner")
        buttonCorner.CornerRadius = UDim.new(0, 8)
        buttonCorner.Parent = button
        button.Activated:Connect(function()
            Remotes.PlayBoombox:FireServer(track.trackId)
        end)
        button.Parent = panel
    end

    -- Show the picker only while the Boombox is equipped
    RunService.Heartbeat:Connect(function()
        local character = localPlayer.Character
        local tool = if character then character:FindFirstChildOfClass("Tool") else nil
        panel.Visible = tool ~= nil and tool.Name == "Boombox"
    end)
end

return BoomboxUI
