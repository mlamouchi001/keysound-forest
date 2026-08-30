--!strict
-- Inventory panel: lists stored keys, equips one as the walking sound.
-- Mobile-first: large touch targets. Pure rendering + requests; the server
-- validates every equip.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Remotes = require(Shared:WaitForChild("Remotes"))
local Types = require(Shared:WaitForChild("Types"))

local ClientState = require(script.Parent:WaitForChild("ClientState"))

local ROW_HEIGHT = 48
local PANEL_WIDTH = 300

local InventoryUI = {}

local function makeUi(): (Frame, ScrollingFrame, TextButton)
    local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")

    local screenGui = Instance.new("ScreenGui")
    screenGui.Name = "InventoryUI"
    screenGui.ResetOnSpawn = false
    screenGui.Parent = playerGui

    local toggle = Instance.new("TextButton")
    toggle.Name = "Toggle"
    toggle.Size = UDim2.fromOffset(100, 56)
    toggle.Position = UDim2.new(0, 12, 0.28, 0)
    toggle.Text = "🎵 Son"
    toggle.TextScaled = true
    toggle.Font = Enum.Font.GothamBold
    toggle.TextColor3 = Color3.fromRGB(255, 255, 255)
    toggle.BackgroundColor3 = Color3.fromRGB(50, 50, 60)
    toggle.Parent = screenGui
    local toggleCorner = Instance.new("UICorner")
    toggleCorner.CornerRadius = UDim.new(0, 12)
    toggleCorner.Parent = toggle

    local panel = Instance.new("Frame")
    panel.Name = "Panel"
    panel.Size = UDim2.new(0, PANEL_WIDTH, 0.55, 0)
    panel.Position = UDim2.new(0, 120, 0.25, 0)
    panel.AnchorPoint = Vector2.new(0, 0)
    panel.BackgroundColor3 = Color3.fromRGB(30, 30, 38)
    panel.BackgroundTransparency = 0.1
    panel.Visible = false
    panel.Parent = screenGui
    local panelCorner = Instance.new("UICorner")
    panelCorner.CornerRadius = UDim.new(0, 12)
    panelCorner.Parent = panel

    local title = Instance.new("TextLabel")
    title.Size = UDim2.new(1, 0, 0, 40)
    title.BackgroundTransparency = 1
    title.Text = "My Keys"
    title.TextScaled = true
    title.Font = Enum.Font.GothamBold
    title.TextColor3 = Color3.fromRGB(255, 255, 255)
    title.Parent = panel

    local list = Instance.new("ScrollingFrame")
    list.Name = "List"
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

    return panel, list, toggle
end

local function rebuild(list: ScrollingFrame, toggle: TextButton, snapshot: Types.ProfileSnapshot)
    for _, child in list:GetChildren() do
        if child:IsA("Frame") then
            child:Destroy()
        end
    end
    -- +1: the permanent base sound always counts as an available sound
    toggle.Text = `🎵 Son ({#snapshot.Keys + 1})`

    -- Permanent first row: the BASE SOUND of the floor (honey on yellow keys,
    -- chocolate on brown keys). Selecting it just unequips the current key.
    local baseActive = snapshot.EquippedInstanceId == nil
    local baseRow = Instance.new("Frame")
    baseRow.Size = UDim2.new(1, -8, 0, ROW_HEIGHT)
    baseRow.BackgroundColor3 = if baseActive then Color3.fromRGB(60, 70, 50) else Color3.fromRGB(45, 45, 55)
    baseRow.LayoutOrder = -2
    local baseCorner = Instance.new("UICorner")
    baseCorner.CornerRadius = UDim.new(0, 8)
    baseCorner.Parent = baseRow

    local baseLabel = Instance.new("TextLabel")
    baseLabel.Size = UDim2.new(1, -110, 1, 0)
    baseLabel.Position = UDim2.fromOffset(10, 0)
    baseLabel.BackgroundTransparency = 1
    baseLabel.TextXAlignment = Enum.TextXAlignment.Left
    baseLabel.TextScaled = true
    baseLabel.Font = Enum.Font.Gotham
    baseLabel.TextColor3 = Color3.fromRGB(235, 235, 235)
    baseLabel.Text = "🍯🍫 Son de base (sol)"
    baseLabel.Parent = baseRow

    local baseButton = Instance.new("TextButton")
    baseButton.Size = UDim2.fromOffset(76, ROW_HEIGHT - 12)
    baseButton.Position = UDim2.new(1, -82, 0, 6)
    baseButton.TextScaled = true
    baseButton.Font = Enum.Font.GothamBold
    baseButton.TextColor3 = Color3.fromRGB(255, 255, 255)
    baseButton.BackgroundColor3 = if baseActive then Color3.fromRGB(80, 180, 100) else Color3.fromRGB(70, 70, 90)
    baseButton.Text = if baseActive then "✓ On" else "Equip"
    local baseButtonCorner = Instance.new("UICorner")
    baseButtonCorner.CornerRadius = UDim.new(0, 8)
    baseButtonCorner.Parent = baseButton
    baseButton.Activated:Connect(function()
        Remotes.EquipKey:FireServer(nil)
    end)
    baseButton.Parent = baseRow
    baseRow.Parent = list

    -- "No sound" option: deliberate silence. NOT counted as a sound in the
    -- toggle counter — it is the absence of one.
    local mutedActive = snapshot.EquippedInstanceId == Config.MutedEquipId
    local mutedRow = Instance.new("Frame")
    mutedRow.Size = UDim2.new(1, -8, 0, ROW_HEIGHT)
    mutedRow.BackgroundColor3 = if mutedActive then Color3.fromRGB(70, 55, 55) else Color3.fromRGB(45, 45, 55)
    mutedRow.LayoutOrder = -1
    local mutedCorner = Instance.new("UICorner")
    mutedCorner.CornerRadius = UDim.new(0, 8)
    mutedCorner.Parent = mutedRow

    local mutedLabel = Instance.new("TextLabel")
    mutedLabel.Size = UDim2.new(1, -110, 1, 0)
    mutedLabel.Position = UDim2.fromOffset(10, 0)
    mutedLabel.BackgroundTransparency = 1
    mutedLabel.TextXAlignment = Enum.TextXAlignment.Left
    mutedLabel.TextScaled = true
    mutedLabel.Font = Enum.Font.Gotham
    mutedLabel.TextColor3 = Color3.fromRGB(200, 200, 205)
    mutedLabel.Text = "🔇 Aucun son"
    mutedLabel.Parent = mutedRow

    local mutedButton = Instance.new("TextButton")
    mutedButton.Size = UDim2.fromOffset(76, ROW_HEIGHT - 12)
    mutedButton.Position = UDim2.new(1, -82, 0, 6)
    mutedButton.TextScaled = true
    mutedButton.Font = Enum.Font.GothamBold
    mutedButton.TextColor3 = Color3.fromRGB(255, 255, 255)
    mutedButton.BackgroundColor3 = if mutedActive then Color3.fromRGB(80, 180, 100) else Color3.fromRGB(70, 70, 90)
    mutedButton.Text = if mutedActive then "✓ On" else "Equip"
    local mutedButtonCorner = Instance.new("UICorner")
    mutedButtonCorner.CornerRadius = UDim.new(0, 8)
    mutedButtonCorner.Parent = mutedButton
    mutedButton.Activated:Connect(function()
        Remotes.EquipKey:FireServer(Config.MutedEquipId)
    end)
    mutedButton.Parent = mutedRow
    mutedRow.Parent = list

    for order, keyInstance in snapshot.Keys do
        local keyDef = Config.SOUNDS[keyInstance.keyId]
        if keyDef == nil then
            continue
        end
        local rarity = Config.RarityByName[keyDef.rarity]
        local mutationDef = if keyInstance.mutation ~= nil
            then Config.MutationById[keyInstance.mutation :: string]
            else nil
        local isEquipped = snapshot.EquippedInstanceId == keyInstance.instanceId

        local row = Instance.new("Frame")
        row.Size = UDim2.new(1, -8, 0, ROW_HEIGHT)
        row.BackgroundColor3 = Color3.fromRGB(45, 45, 55)
        row.LayoutOrder = order
        local rowCorner = Instance.new("UICorner")
        rowCorner.CornerRadius = UDim.new(0, 8)
        rowCorner.Parent = row

        local swatch = Instance.new("Frame")
        swatch.Size = UDim2.fromOffset(10, ROW_HEIGHT - 12)
        swatch.Position = UDim2.fromOffset(6, 6)
        swatch.BackgroundColor3 = if mutationDef ~= nil then mutationDef.color else rarity.color
        swatch.BorderSizePixel = 0
        swatch.Parent = row

        local label = Instance.new("TextLabel")
        label.Size = UDim2.new(1, -170, 1, 0)
        label.Position = UDim2.fromOffset(24, 0)
        label.BackgroundTransparency = 1
        label.TextXAlignment = Enum.TextXAlignment.Left
        label.TextScaled = true
        label.Font = Enum.Font.Gotham
        label.TextColor3 = if mutationDef ~= nil then mutationDef.color else Color3.fromRGB(235, 235, 235)
        label.Text = (if mutationDef ~= nil then `{mutationDef.icon} ` else "") .. `{keyDef.name}  [{keyDef.rarity}]`
        label.Parent = row

        local equipButton = Instance.new("TextButton")
        equipButton.Size = UDim2.fromOffset(64, ROW_HEIGHT - 12)
        equipButton.Position = UDim2.new(1, -140, 0, 6)
        equipButton.TextScaled = true
        equipButton.Font = Enum.Font.GothamBold
        equipButton.TextColor3 = Color3.fromRGB(255, 255, 255)
        equipButton.BackgroundColor3 = if isEquipped then Color3.fromRGB(80, 180, 100) else Color3.fromRGB(70, 70, 90)
        equipButton.Text = if isEquipped then "✓ On" else "Equip"
        local buttonCorner = Instance.new("UICorner")
        buttonCorner.CornerRadius = UDim.new(0, 8)
        buttonCorner.Parent = equipButton
        equipButton.Parent = row

        equipButton.Activated:Connect(function()
            if isEquipped then
                Remotes.EquipKey:FireServer(nil)
            else
                Remotes.EquipKey:FireServer(keyInstance.instanceId)
            end
        end)

        -- Sell for coins: two taps (the first arms a red "Sûr ?" confirm so a
        -- stray tap can't wipe a Legendary). The server re-validates anyway.
        local sellPrice =
            math.floor(rarity.basePrice * Config.GetMutationMultiplier(keyInstance.mutation) * Config.ECONOMY.SellRatio)
        local sellButton = Instance.new("TextButton")
        sellButton.Size = UDim2.fromOffset(66, ROW_HEIGHT - 12)
        sellButton.Position = UDim2.new(1, -72, 0, 6)
        sellButton.TextScaled = true
        sellButton.Font = Enum.Font.GothamBold
        sellButton.TextColor3 = Color3.fromRGB(255, 255, 255)
        sellButton.BackgroundColor3 = Color3.fromRGB(160, 120, 40)
        sellButton.Text = `💰 {sellPrice}`
        local sellCorner = Instance.new("UICorner")
        sellCorner.CornerRadius = UDim.new(0, 8)
        sellCorner.Parent = sellButton
        sellButton.Parent = row

        local armed = false
        sellButton.Activated:Connect(function()
            if not armed then
                armed = true
                sellButton.Text = "Sûr ?"
                sellButton.BackgroundColor3 = Color3.fromRGB(190, 60, 50)
                task.delay(2, function()
                    if armed and sellButton.Parent ~= nil then
                        armed = false
                        sellButton.Text = `💰 {sellPrice}`
                        sellButton.BackgroundColor3 = Color3.fromRGB(160, 120, 40)
                    end
                end)
                return
            end
            armed = false
            Remotes.SellKey:FireServer(keyInstance.instanceId)
        end)

        row.Parent = list
    end
end

function InventoryUI.Start()
    local _panel, list, toggle = makeUi()
    if ClientState.Snapshot ~= nil then
        rebuild(list, toggle, ClientState.Snapshot :: Types.ProfileSnapshot)
    end
    ClientState.Changed:Connect(function(snapshot: Types.ProfileSnapshot)
        rebuild(list, toggle, snapshot)
    end)
end

return InventoryUI
