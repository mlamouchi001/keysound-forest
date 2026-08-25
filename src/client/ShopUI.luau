--!strict
-- Rebirth shop menu. Lists every rebirth item with price and tier; buying is a
-- request — the server re-validates tier, ownership and coins.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Remotes = require(Shared:WaitForChild("Remotes"))
local Types = require(Shared:WaitForChild("Types"))

local ClientState = require(script.Parent:WaitForChild("ClientState"))

local ROW_HEIGHT = 52

local ShopUI = {}

local function makeUi(): (Frame, ScrollingFrame)
    local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")

    local screenGui = Instance.new("ScreenGui")
    screenGui.Name = "ShopUI"
    screenGui.ResetOnSpawn = false
    screenGui.Parent = playerGui

    local toggle = Instance.new("TextButton")
    toggle.Size = UDim2.fromOffset(100, 56)
    toggle.Position = UDim2.new(0, 12, 0.28, 64)
    toggle.Text = "🛒 Boutique"
    toggle.TextScaled = true
    toggle.Font = Enum.Font.GothamBold
    toggle.TextColor3 = Color3.fromRGB(255, 255, 255)
    toggle.BackgroundColor3 = Color3.fromRGB(50, 50, 60)
    local toggleCorner = Instance.new("UICorner")
    toggleCorner.CornerRadius = UDim.new(0, 12)
    toggleCorner.Parent = toggle
    toggle.Parent = screenGui

    local panel = Instance.new("Frame")
    panel.Size = UDim2.new(0, 340, 0.6, 0)
    panel.Position = UDim2.new(0, 120, 0.22, 0)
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
    title.Text = "Rebirth Shop"
    title.TextScaled = true
    title.Font = Enum.Font.GothamBold
    title.TextColor3 = Color3.fromRGB(255, 255, 255)
    title.Parent = panel

    local list = Instance.new("ScrollingFrame")
    list.Size = UDim2.new(1, -8, 1, -48)
    list.Position = UDim2.fromOffset(4, 44)
    list.BackgroundTransparency = 1
    list.ScrollBarThickness = 6
    list.AutomaticCanvasSize = Enum.AutomaticSize.Y
    list.CanvasSize = UDim2.new()
    list.Parent = panel

    local layout = Instance.new("UIListLayout")
    layout.Padding = UDim.new(0, 6)
    layout.SortOrder = Enum.SortOrder.LayoutOrder
    layout.Parent = list

    toggle.Activated:Connect(function()
        panel.Visible = not panel.Visible
    end)

    return panel, list
end

local function rebuild(list: ScrollingFrame, snapshot: Types.ProfileSnapshot)
    for _, child in list:GetChildren() do
        if child:IsA("Frame") then
            child:Destroy()
        end
    end

    local owned: { [string]: boolean } = {}
    for _, itemId in snapshot.RebirthItems do
        owned[itemId] = true
    end

    -- Rebirth row first: reset coins, unlock the next tier of items/recipes
    local rebirthRow = Instance.new("Frame")
    rebirthRow.Size = UDim2.new(1, -8, 0, ROW_HEIGHT)
    rebirthRow.BackgroundColor3 = Color3.fromRGB(60, 45, 75)
    rebirthRow.LayoutOrder = 0
    local rebirthCorner = Instance.new("UICorner")
    rebirthCorner.CornerRadius = UDim.new(0, 8)
    rebirthCorner.Parent = rebirthRow

    local rebirthText = Instance.new("TextLabel")
    rebirthText.Size = UDim2.new(1, -110, 1, 0)
    rebirthText.Position = UDim2.fromOffset(10, 0)
    rebirthText.BackgroundTransparency = 1
    rebirthText.TextXAlignment = Enum.TextXAlignment.Left
    rebirthText.TextScaled = true
    rebirthText.Font = Enum.Font.GothamBold
    rebirthText.TextColor3 = Color3.fromRGB(235, 235, 235)
    rebirthText.Text = `♻ Renaissance {snapshot.Rebirths + 1}\n💰 {snapshot.RebirthCost}`
    rebirthText.Parent = rebirthRow

    local rebirthGo = Instance.new("TextButton")
    rebirthGo.Size = UDim2.fromOffset(84, ROW_HEIGHT - 12)
    rebirthGo.Position = UDim2.new(1, -92, 0, 6)
    rebirthGo.TextScaled = true
    rebirthGo.Font = Enum.Font.GothamBold
    rebirthGo.TextColor3 = Color3.fromRGB(255, 255, 255)
    rebirthGo.Text = "Go"
    rebirthGo.BackgroundColor3 = if snapshot.Coins >= snapshot.RebirthCost
        then Color3.fromRGB(80, 180, 100)
        else Color3.fromRGB(70, 70, 80)
    local rebirthGoCorner = Instance.new("UICorner")
    rebirthGoCorner.CornerRadius = UDim.new(0, 8)
    rebirthGoCorner.Parent = rebirthGo
    rebirthGo.Activated:Connect(function()
        Remotes.DoRebirth:FireServer()
    end)
    rebirthGo.Parent = rebirthRow
    rebirthRow.Parent = list

    for order, itemDef in Config.REBIRTH_ITEMS do
        local isOwned = owned[itemDef.id] == true
        local isLocked = snapshot.Rebirths < itemDef.requiredRebirth

        local row = Instance.new("Frame")
        row.Size = UDim2.new(1, -8, 0, ROW_HEIGHT)
        row.BackgroundColor3 = Color3.fromRGB(45, 45, 55)
        row.LayoutOrder = order
        local rowCorner = Instance.new("UICorner")
        rowCorner.CornerRadius = UDim.new(0, 8)
        rowCorner.Parent = row

        local label = Instance.new("TextLabel")
        label.Size = UDim2.new(1, -110, 1, 0)
        label.Position = UDim2.fromOffset(10, 0)
        label.BackgroundTransparency = 1
        label.TextXAlignment = Enum.TextXAlignment.Left
        label.TextScaled = true
        label.Font = Enum.Font.Gotham
        label.TextColor3 = if isLocked then Color3.fromRGB(140, 140, 150) else Color3.fromRGB(235, 235, 235)
        label.Text = `{itemDef.name}\n💰 {itemDef.price} · ♻ {itemDef.requiredRebirth}`
        label.Parent = row

        local buyButton = Instance.new("TextButton")
        buyButton.Size = UDim2.fromOffset(84, ROW_HEIGHT - 12)
        buyButton.Position = UDim2.new(1, -92, 0, 6)
        buyButton.TextScaled = true
        buyButton.Font = Enum.Font.GothamBold
        buyButton.TextColor3 = Color3.fromRGB(255, 255, 255)
        local buttonCorner = Instance.new("UICorner")
        buttonCorner.CornerRadius = UDim.new(0, 8)
        buttonCorner.Parent = buyButton

        if isOwned then
            buyButton.Text = "✓ Owned"
            buyButton.BackgroundColor3 = Color3.fromRGB(80, 180, 100)
            buyButton.Active = false
            buyButton.AutoButtonColor = false
        elseif isLocked then
            buyButton.Text = `♻ {itemDef.requiredRebirth}`
            buyButton.BackgroundColor3 = Color3.fromRGB(70, 70, 80)
            buyButton.Active = false
            buyButton.AutoButtonColor = false
        else
            buyButton.Text = "Buy"
            buyButton.BackgroundColor3 = if snapshot.Coins >= itemDef.price
                then Color3.fromRGB(80, 140, 220)
                else Color3.fromRGB(70, 70, 80)
            buyButton.Activated:Connect(function()
                Remotes.BuyRebirthItem:FireServer(itemDef.id)
            end)
        end
        buyButton.Parent = row

        row.Parent = list
    end
end

function ShopUI.Start()
    local _panel, list = makeUi()
    if ClientState.Snapshot ~= nil then
        rebuild(list, ClientState.Snapshot :: Types.ProfileSnapshot)
    end
    ClientState.Changed:Connect(function(snapshot: Types.ProfileSnapshot)
        rebuild(list, snapshot)
    end)
end

return ShopUI
