--!strict
-- Robux coin shop. Buttons prompt a MarketplaceService purchase; granting is
-- entirely server-side (MonetizationService.ProcessReceipt, idempotent).
-- Products whose id is still the placeholder (0) show as "Soon" and stay
-- disabled until the real Developer Product ids are filled in (TODO.md).

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))

local ROW_HEIGHT = 52

local CoinShopUI = {}

function CoinShopUI.Start()
    local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")

    local screenGui = Instance.new("ScreenGui")
    screenGui.Name = "CoinShopUI"
    screenGui.ResetOnSpawn = false
    screenGui.Parent = playerGui

    local toggle = Instance.new("TextButton")
    toggle.Size = UDim2.fromOffset(100, 56)
    toggle.Position = UDim2.new(0, 12, 0.28, 128)
    toggle.Text = "💎 Coins"
    toggle.TextScaled = true
    toggle.Font = Enum.Font.GothamBold
    toggle.TextColor3 = Color3.fromRGB(255, 255, 255)
    toggle.BackgroundColor3 = Color3.fromRGB(50, 50, 60)
    local toggleCorner = Instance.new("UICorner")
    toggleCorner.CornerRadius = UDim.new(0, 12)
    toggleCorner.Parent = toggle
    toggle.Parent = screenGui

    local panel = Instance.new("Frame")
    panel.Size = UDim2.fromOffset(300, 240)
    panel.Position = UDim2.new(0, 120, 0.28, 128)
    panel.AnchorPoint = Vector2.new(0, 0)
    panel.BackgroundColor3 = Color3.fromRGB(30, 30, 38)
    panel.BackgroundTransparency = 0.1
    panel.Visible = false
    local panelCorner = Instance.new("UICorner")
    panelCorner.CornerRadius = UDim.new(0, 12)
    panelCorner.Parent = panel
    panel.Parent = screenGui

    local title = Instance.new("TextLabel")
    title.Size = UDim2.new(1, 0, 0, 40)
    title.BackgroundTransparency = 1
    title.Text = "Coin Shop"
    title.TextScaled = true
    title.Font = Enum.Font.GothamBold
    title.TextColor3 = Color3.fromRGB(255, 255, 255)
    title.Parent = panel

    local layout = Instance.new("UIListLayout")
    layout.Padding = UDim.new(0, 6)
    layout.SortOrder = Enum.SortOrder.LayoutOrder
    layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
    layout.Parent = panel
    -- Push rows under the title
    local padding = Instance.new("UIPadding")
    padding.PaddingTop = UDim.new(0, 44)
    padding.Parent = panel

    for order, productDef in Config.PRODUCTS do
        local available = productDef.productId ~= 0

        local row = Instance.new("TextButton")
        row.Size = UDim2.new(1, -16, 0, ROW_HEIGHT)
        row.LayoutOrder = order
        row.TextScaled = true
        row.Font = Enum.Font.GothamBold
        row.TextColor3 = Color3.fromRGB(255, 255, 255)
        row.Text = if available
            then `{productDef.name} — +{productDef.grantCoins} 💰`
            else `{productDef.name} — Soon`
        row.BackgroundColor3 = if available then Color3.fromRGB(80, 140, 220) else Color3.fromRGB(70, 70, 80)
        row.Active = available
        row.AutoButtonColor = available
        local rowCorner = Instance.new("UICorner")
        rowCorner.CornerRadius = UDim.new(0, 8)
        rowCorner.Parent = row

        if available then
            row.Activated:Connect(function()
                MarketplaceService:PromptProductPurchase(Players.LocalPlayer, productDef.productId)
            end)
        end
        row.Parent = panel
    end

    toggle.Activated:Connect(function()
        panel.Visible = not panel.Visible
    end)
end

return CoinShopUI
