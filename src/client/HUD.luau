--!strict
-- HUD: coins, rebirth (with rebirth button), equipped key, barrier button and
-- timer for the player's own base. Pure rendering + requests.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Remotes = require(Shared:WaitForChild("Remotes"))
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

local function makeButton(parent: Instance, position: UDim2, size: UDim2, text: string): TextButton
    local button = Instance.new("TextButton")
    button.Size = size
    button.Position = position
    button.Text = text
    button.TextScaled = true
    button.Font = Enum.Font.GothamBold
    button.TextColor3 = Color3.fromRGB(255, 255, 255)
    button.BackgroundColor3 = Color3.fromRGB(60, 60, 75)
    local corner = Instance.new("UICorner")
    corner.CornerRadius = UDim.new(0, 10)
    corner.Parent = button
    button.Parent = parent
    return button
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

local function findMyBase(): Model?
    local basesFolder = Workspace:FindFirstChild("Bases")
    if basesFolder == nil then
        return nil
    end
    for _, child in basesFolder:GetChildren() do
        if child:IsA("Model") and child:GetAttribute("OwnerUserId") == localPlayer.UserId then
            return child
        end
    end
    return nil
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

    -- Action buttons (right column, above cape/snipe)
    local barrierButton =
        makeButton(screenGui, UDim2.new(1, -122, 0.5, -120), UDim2.fromOffset(110, 52), "🛡 Barrier")

    barrierButton.Activated:Connect(function()
        Remotes.CloseBarrier:FireServer()
    end)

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

    -- Barrier button state loop (reads replicated base attributes)
    task.spawn(function()
        while true do
            local base = findMyBase()
            if base == nil then
                barrierButton.Text = "🛡 Barrier"
                barrierButton.BackgroundColor3 = Color3.fromRGB(60, 60, 75)
            else
                local now = Workspace:GetServerTimeNow()
                local closedUntil = base:GetAttribute("BarrierClosedUntil")
                local cooldownUntil = base:GetAttribute("BarrierCooldownUntil")
                if typeof(closedUntil) == "number" and now < closedUntil then
                    barrierButton.Text = `🔒 {math.ceil(closedUntil - now)}s`
                    barrierButton.BackgroundColor3 = Color3.fromRGB(80, 140, 220)
                elseif typeof(cooldownUntil) == "number" and now < cooldownUntil then
                    barrierButton.Text = `⏳ {math.ceil(cooldownUntil - now)}s`
                    barrierButton.BackgroundColor3 = Color3.fromRGB(60, 60, 75)
                else
                    barrierButton.Text = "🛡 Close"
                    barrierButton.BackgroundColor3 = Color3.fromRGB(80, 180, 100)
                end
            end
            task.wait(0.5)
        end
    end)
end

return HUD
