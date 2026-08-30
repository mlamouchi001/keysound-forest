--!strict
-- Robux shop: lists the game passes (Freeze Slap, Boombox) and prompts the
-- native purchase. While gamePassId is a placeholder + FreeForTesting, items
-- show as "Test gratuit" (granted to everyone for playtesting).

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))

local ROW_HEIGHT = 64

local RobuxShopUI = {}

function RobuxShopUI.Start()
    local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")

    local screenGui = Instance.new("ScreenGui")
    screenGui.Name = "RobuxShopUI"
    screenGui.ResetOnSpawn = false
    screenGui.Parent = playerGui

    local toggle = Instance.new("TextButton")
    toggle.Size = UDim2.fromOffset(100, 56)
    toggle.Position = UDim2.new(0, 12, 0.28, 256)
    toggle.Text = "💎 R$"
    toggle.TextScaled = true
    toggle.Font = Enum.Font.GothamBold
    toggle.TextColor3 = Color3.fromRGB(255, 255, 255)
    toggle.BackgroundColor3 = Color3.fromRGB(40, 120, 90)
    local toggleCorner = Instance.new("UICorner")
    toggleCorner.CornerRadius = UDim.new(0, 12)
    toggleCorner.Parent = toggle
    toggle.Parent = screenGui

    local panel = Instance.new("Frame")
    panel.Size = UDim2.fromOffset(340, 220)
    panel.Position = UDim2.new(0, 120, 0.3, 0)
    panel.BackgroundColor3 = Color3.fromRGB(25, 40, 35)
    panel.BackgroundTransparency = 0.05
    panel.Visible = false
    local panelCorner = Instance.new("UICorner")
    panelCorner.CornerRadius = UDim.new(0, 12)
    panelCorner.Parent = panel
    panel.Parent = screenGui

    local title = Instance.new("TextLabel")
    title.Size = UDim2.new(1, 0, 0, 38)
    title.BackgroundTransparency = 1
    title.Text = "💎 Boutique Robux"
    title.TextScaled = true
    title.Font = Enum.Font.GothamBlack
    title.TextColor3 = Color3.fromRGB(140, 230, 190)
    title.Parent = panel

    local layout = Instance.new("UIListLayout")
    layout.Padding = UDim.new(0, 8)
    layout.SortOrder = Enum.SortOrder.LayoutOrder
    layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
    layout.Parent = panel
    local padding = Instance.new("UIPadding")
    padding.PaddingTop = UDim.new(0, 44)
    padding.Parent = panel

    for order, passDef in Config.GAMEPASSES do
        local row = Instance.new("Frame")
        row.Size = UDim2.new(1, -16, 0, ROW_HEIGHT)
        row.BackgroundColor3 = Color3.fromRGB(40, 60, 52)
        row.LayoutOrder = order
        local rowCorner = Instance.new("UICorner")
        rowCorner.CornerRadius = UDim.new(0, 10)
        rowCorner.Parent = row

        local label = Instance.new("TextLabel")
        label.Size = UDim2.new(1, -110, 1, 0)
        label.Position = UDim2.fromOffset(10, 0)
        label.BackgroundTransparency = 1
        label.TextXAlignment = Enum.TextXAlignment.Left
        label.TextScaled = true
        label.TextWrapped = true
        label.Font = Enum.Font.Gotham
        label.TextColor3 = Color3.fromRGB(235, 235, 235)
        label.Text = `{passDef.name}\n{passDef.description}`
        label.Parent = row

        local buyButton = Instance.new("TextButton")
        buyButton.Size = UDim2.fromOffset(88, ROW_HEIGHT - 14)
        buyButton.Position = UDim2.new(1, -96, 0, 7)
        buyButton.TextScaled = true
        buyButton.Font = Enum.Font.GothamBold
        buyButton.TextColor3 = Color3.fromRGB(255, 255, 255)
        local buttonCorner = Instance.new("UICorner")
        buttonCorner.CornerRadius = UDim.new(0, 8)
        buttonCorner.Parent = buyButton

        local priceText = if passDef.price ~= nil then `{passDef.price} R$` else "R$"
        if passDef.gamePassId == 0 then
            -- Pass not created on the Dashboard yet: show the intended price,
            -- unbuyable until the real gamePassId is configured
            buyButton.Text = if passDef.FreeForTesting then "Test\ngratuit" else `Bientôt\n{priceText}`
            buyButton.BackgroundColor3 = Color3.fromRGB(70, 90, 80)
            buyButton.Active = false
            buyButton.AutoButtonColor = false
        else
            buyButton.Text = `Acheter\n{priceText}`
            buyButton.BackgroundColor3 = Color3.fromRGB(60, 170, 120)
            buyButton.Activated:Connect(function()
                MarketplaceService:PromptGamePassPurchase(Players.LocalPlayer, passDef.gamePassId)
            end)
        end
        buyButton.Parent = row

        row.Parent = panel
    end

    toggle.Activated:Connect(function()
        panel.Visible = not panel.Visible
    end)
end

return RobuxShopUI
