--!strict
-- "Pas TikTok" picker: choose the meme sound your FOOTSTEPS play (heard by
-- everyone) — requires the "tiktok_steps" game pass, validated server-side.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Remotes = require(Shared:WaitForChild("Remotes"))

local MemeSoundsUI = {}

function MemeSoundsUI.Start()
    local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")

    local screenGui = Instance.new("ScreenGui")
    screenGui.Name = "MemeSoundsUI"
    screenGui.ResetOnSpawn = false
    screenGui.Parent = playerGui

    local toggle = Instance.new("TextButton")
    toggle.Size = UDim2.fromOffset(100, 56)
    toggle.Position = UDim2.new(0, 12, 0.28, 128)
    toggle.Text = "📱 TikTok"
    toggle.TextScaled = true
    toggle.Font = Enum.Font.GothamBold
    toggle.TextColor3 = Color3.fromRGB(255, 255, 255)
    toggle.BackgroundColor3 = Color3.fromRGB(120, 45, 90)
    local toggleCorner = Instance.new("UICorner")
    toggleCorner.CornerRadius = UDim.new(0, 12)
    toggleCorner.Parent = toggle
    toggle.Parent = screenGui

    local panel = Instance.new("Frame")
    panel.Size = UDim2.fromOffset(210, 96 + #Config.MEMESOUNDS.Tracks * 46)
    panel.Position = UDim2.new(0, 120, 0.22, 0)
    panel.BackgroundColor3 = Color3.fromRGB(40, 25, 38)
    panel.BackgroundTransparency = 0.05
    panel.Visible = false
    local panelCorner = Instance.new("UICorner")
    panelCorner.CornerRadius = UDim.new(0, 12)
    panelCorner.Parent = panel
    panel.Parent = screenGui

    local title = Instance.new("TextLabel")
    title.Size = UDim2.new(1, 0, 0, 40)
    title.BackgroundTransparency = 1
    title.Text = "📱 Sons de pas TikTok"
    title.TextScaled = true
    title.TextWrapped = true
    title.Font = Enum.Font.GothamBlack
    title.TextColor3 = Color3.fromRGB(255, 160, 220)
    title.Parent = panel

    local layout = Instance.new("UIListLayout")
    layout.Padding = UDim.new(0, 6)
    layout.SortOrder = Enum.SortOrder.LayoutOrder
    layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
    layout.Parent = panel
    local padding = Instance.new("UIPadding")
    padding.PaddingTop = UDim.new(0, 44)
    padding.Parent = panel

    local function makeButton(order: number, text: string, color: Color3, onClick: () -> ())
        local button = Instance.new("TextButton")
        button.Size = UDim2.new(1, -16, 0, 40)
        button.LayoutOrder = order
        button.Text = text
        button.TextScaled = true
        button.Font = Enum.Font.GothamBold
        button.TextColor3 = Color3.fromRGB(255, 255, 255)
        button.BackgroundColor3 = color
        local corner = Instance.new("UICorner")
        corner.CornerRadius = UDim.new(0, 8)
        corner.Parent = button
        button.Activated:Connect(onClick)
        button.Parent = panel
    end

    for order, track in Config.MEMESOUNDS.Tracks do
        makeButton(order, track.name, Color3.fromRGB(95, 55, 110), function()
            Remotes.EquipMemeSound:FireServer(track.trackId)
        end)
    end
    makeButton(#Config.MEMESOUNDS.Tracks + 1, "❌ Désactiver", Color3.fromRGB(80, 60, 65), function()
        Remotes.EquipMemeSound:FireServer(nil)
    end)

    toggle.Activated:Connect(function()
        panel.Visible = not panel.Visible
    end)
end

return MemeSoundsUI
