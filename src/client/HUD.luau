--!strict
-- HUD: big $ counter bottom-left, rebirth multiplier and equipped sound on the
-- top bar. Pure rendering. The barrier is closed in-world (red floor disc in
-- the base), not from the HUD.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Types = require(Shared:WaitForChild("Types"))

local ClientState = require(script.Parent:WaitForChild("ClientState"))

local localPlayer = Players.LocalPlayer

local HUD = {}

local function makeLabel(parent: Instance, position: UDim2, size: UDim2): TextLabel
    local label = Instance.new("TextLabel")
    label.Size = size
    label.Position = position
    label.BackgroundColor3 = Color3.fromRGB(30, 30, 38)
    label.BackgroundTransparency = 0.25
    label.TextScaled = true
    label.Font = Enum.Font.GothamBold
    label.TextColor3 = Color3.fromRGB(255, 255, 255)
    label.Text = ""
    local corner = Instance.new("UICorner")
    corner.CornerRadius = UDim.new(0, 10)
    corner.Parent = label
    label.Parent = parent
    return label
end

-- 1234567 -> "1,234,567"
local function formatMoney(amount: number): string
    local formatted = tostring(math.floor(amount))
    while true do
        local replacements
        formatted, replacements = formatted:gsub("^(%d+)(%d%d%d)", "%1,%2")
        if replacements == 0 then
            break
        end
    end
    return formatted
end

function HUD.Start()
    local playerGui = localPlayer:WaitForChild("PlayerGui")

    local screenGui = Instance.new("ScreenGui")
    screenGui.Name = "HUD"
    screenGui.ResetOnSpawn = false
    screenGui.Parent = playerGui

    -- Top bar
    local rebirthLabel = makeLabel(screenGui, UDim2.new(0.5, -170, 0, 8), UDim2.fromOffset(140, 40))
    local equippedLabel = makeLabel(screenGui, UDim2.new(0.5, -20, 0, 8), UDim2.fromOffset(180, 40))

    -- Big money counter, bottom-left (Steal-a-Brainrot style)
    local moneyLabel = Instance.new("TextLabel")
    moneyLabel.Size = UDim2.fromOffset(260, 52)
    moneyLabel.Position = UDim2.new(0, 14, 1, -66)
    moneyLabel.BackgroundTransparency = 1
    moneyLabel.TextXAlignment = Enum.TextXAlignment.Left
    moneyLabel.TextScaled = true
    moneyLabel.Font = Enum.Font.GothamBlack
    moneyLabel.TextColor3 = Color3.fromRGB(90, 230, 100)
    moneyLabel.TextStrokeTransparency = 0.3
    moneyLabel.Text = "$0"
    moneyLabel.Parent = screenGui

    local function refresh(snapshot: Types.ProfileSnapshot)
        moneyLabel.Text = `${formatMoney(snapshot.Coins)}`
        rebirthLabel.Text = `♻ {snapshot.Rebirths} (x{snapshot.IncomeMultiplier})`

        local equippedText = "🎵 —"
        if snapshot.EquippedInstanceId ~= nil then
            for _, keyInstance in snapshot.Keys do
                if keyInstance.instanceId == snapshot.EquippedInstanceId then
                    local keyDef = Config.SOUNDS[keyInstance.keyId]
                    if keyDef ~= nil then
                        equippedText = `🎵 {keyDef.name}`
                    end
                    break
                end
            end
        end
        equippedLabel.Text = equippedText
    end

    if ClientState.Snapshot ~= nil then
        refresh(ClientState.Snapshot :: Types.ProfileSnapshot)
    end
    ClientState.Changed:Connect(refresh)
end

return HUD
