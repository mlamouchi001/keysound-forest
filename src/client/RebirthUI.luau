--!strict
-- Dedicated Rebirth (Renaissance) panel: current multiplier, cost, a preview
-- of what the NEXT tier unlocks, and the big rebirth button. Pure rendering +
-- request; the server validates the cost and applies the reset.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Remotes = require(Shared:WaitForChild("Remotes"))
local Types = require(Shared:WaitForChild("Types"))

local ClientState = require(script.Parent:WaitForChild("ClientState"))

local RebirthUI = {}

local function makeLine(parent: Instance, order: number, height: number): TextLabel
    local label = Instance.new("TextLabel")
    label.Size = UDim2.new(1, -20, 0, height)
    label.BackgroundTransparency = 1
    label.TextXAlignment = Enum.TextXAlignment.Left
    label.TextWrapped = true
    label.TextScaled = true
    label.Font = Enum.Font.Gotham
    label.TextColor3 = Color3.fromRGB(230, 230, 235)
    label.LayoutOrder = order
    label.Parent = parent
    return label
end

-- What the next rebirth tier unlocks (recipes + shop items)
local function nextUnlocksText(nextRebirth: number): string
    local unlocks: { string } = {}
    -- The fusion output cap climbs one rarity tier per rebirth
    local fusionOrder = math.min(7, Config.FUSION.BaseMaxOrder + nextRebirth)
    for _, rarity in Config.RARITIES do
        if rarity.order == fusionOrder then
            table.insert(unlocks, `⚗️ Fusion max : {rarity.name}`)
        end
    end
    for _, itemDef in Config.REBIRTH_ITEMS do
        if itemDef.requiredRebirth == nextRebirth then
            table.insert(unlocks, `🛒 {itemDef.name}`)
        end
    end
    if #unlocks == 0 then
        return "Bonus de revenus et de chance uniquement."
    end
    return table.concat(unlocks, "\n")
end

function RebirthUI.Start()
    local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")

    local screenGui = Instance.new("ScreenGui")
    screenGui.Name = "RebirthUI"
    screenGui.ResetOnSpawn = false
    screenGui.Parent = playerGui

    local toggle = Instance.new("TextButton")
    toggle.Size = UDim2.fromOffset(100, 56)
    toggle.Position = UDim2.new(0, 12, 0.28, 192)
    toggle.Text = "♻ Rebirth"
    toggle.TextScaled = true
    toggle.Font = Enum.Font.GothamBold
    toggle.TextColor3 = Color3.fromRGB(255, 255, 255)
    toggle.BackgroundColor3 = Color3.fromRGB(90, 60, 120)
    local toggleCorner = Instance.new("UICorner")
    toggleCorner.CornerRadius = UDim.new(0, 12)
    toggleCorner.Parent = toggle
    toggle.Parent = screenGui

    local panel = Instance.new("Frame")
    panel.Size = UDim2.fromOffset(320, 360)
    panel.Position = UDim2.new(0, 120, 0.22, 0)
    panel.BackgroundColor3 = Color3.fromRGB(38, 28, 48)
    panel.BackgroundTransparency = 0.05
    panel.Visible = false
    local panelCorner = Instance.new("UICorner")
    panelCorner.CornerRadius = UDim.new(0, 12)
    panelCorner.Parent = panel
    panel.Parent = screenGui

    local layout = Instance.new("UIListLayout")
    layout.Padding = UDim.new(0, 8)
    layout.SortOrder = Enum.SortOrder.LayoutOrder
    layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
    layout.Parent = panel
    local padding = Instance.new("UIPadding")
    padding.PaddingTop = UDim.new(0, 10)
    padding.Parent = panel

    local title = Instance.new("TextLabel")
    title.Size = UDim2.new(1, 0, 0, 36)
    title.BackgroundTransparency = 1
    title.Text = "♻ RENAISSANCE"
    title.TextScaled = true
    title.Font = Enum.Font.GothamBlack
    title.TextColor3 = Color3.fromRGB(220, 170, 255)
    title.LayoutOrder = 0
    title.Parent = panel

    local statsLine = makeLine(panel, 1, 48)
    local costLine = makeLine(panel, 2, 30)
    local warningLine = makeLine(panel, 3, 30)
    warningLine.TextColor3 = Color3.fromRGB(255, 170, 120)
    warningLine.Text = "⚠️ Tes coins ET toutes tes touches sont effacés !"

    local unlocksTitle = makeLine(panel, 4, 26)
    unlocksTitle.Font = Enum.Font.GothamBold
    unlocksTitle.Text = "Prochain palier débloque :"
    local unlocksLine = makeLine(panel, 5, 88)

    local goButton = Instance.new("TextButton")
    goButton.Size = UDim2.new(1, -20, 0, 56)
    goButton.Text = "RENAISSANCE"
    goButton.TextScaled = true
    goButton.Font = Enum.Font.GothamBlack
    goButton.TextColor3 = Color3.fromRGB(255, 255, 255)
    goButton.BackgroundColor3 = Color3.fromRGB(70, 70, 80)
    goButton.LayoutOrder = 6
    local goCorner = Instance.new("UICorner")
    goCorner.CornerRadius = UDim.new(0, 12)
    goCorner.Parent = goButton
    goButton.Parent = panel

    goButton.Activated:Connect(function()
        Remotes.DoRebirth:FireServer()
    end)
    toggle.Activated:Connect(function()
        panel.Visible = not panel.Visible
    end)

    local function refresh(snapshot: Types.ProfileSnapshot)
        statsLine.Text =
            `Renaissance actuelle : {snapshot.Rebirths}\nRevenus x{snapshot.IncomeMultiplier} · Chance +{snapshot.Rebirths * Config.ECONOMY.LuckPerRebirth * 100}%`
        costLine.Text = `Coût : 💰 {snapshot.RebirthCost}`
        unlocksLine.Text = nextUnlocksText(snapshot.Rebirths + 1)
        goButton.BackgroundColor3 = if snapshot.Coins >= snapshot.RebirthCost
            then Color3.fromRGB(150, 80, 220)
            else Color3.fromRGB(70, 70, 80)
    end

    if ClientState.Snapshot ~= nil then
        refresh(ClientState.Snapshot :: Types.ProfileSnapshot)
    end
    ClientState.Changed:Connect(refresh)
end

return RebirthUI
