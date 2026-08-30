--!strict
-- Fuse machine UI, PHYSICAL flow. Carry a key in your HANDS and press the
-- machine's GREEN BUTTON to drop it into the glass jar; pull the LEVER to
-- fuse the jar's contents (all server-authoritative — see BaseService).
-- The SCREEN opens this read-only panel: jar contents + EXACT output odds,
-- computed from the "QueueCount"/"QueueValue" attributes the server keeps on
-- the Cauldron part, with the same rules the server draws with.

local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Types = require(Shared:WaitForChild("Types"))

local ClientState = require(script.Parent:WaitForChild("ClientState"))

local CauldronUI = {}

local function findMyCauldron(): BasePart?
    local basesFolder = Workspace:FindFirstChild("Bases")
    if basesFolder == nil then
        return nil
    end
    for _, child in basesFolder:GetChildren() do
        if child:IsA("Model") and child:GetAttribute("OwnerUserId") == Players.LocalPlayer.UserId then
            local machine = child:FindFirstChild("Cauldron")
            if machine ~= nil and machine:IsA("BasePart") then
                return machine
            end
        end
    end
    return nil
end

-- Lever prompts light up only when THEIR machine holds a fusable mix; the
-- green button shows only while the local player carries a key. Display-only
-- (the server re-validates everything).
local function updateMachinePrompts()
    local character = Players.LocalPlayer.Character
    local carrying = character ~= nil and character:FindFirstChild("CarriedKey") ~= nil
    local basesFolder = Workspace:FindFirstChild("Bases")
    if basesFolder == nil then
        return
    end
    for _, descendant in basesFolder:GetDescendants() do
        if descendant:IsA("ProximityPrompt") then
            if descendant.ObjectText == "CauldronLoad" then
                descendant.Enabled = carrying
            elseif descendant.ObjectText == "CauldronLever" then
                local machine = if descendant.Parent then descendant.Parent.Parent else nil
                local count = if machine then machine:GetAttribute("QueueCount") else nil
                descendant.Enabled = typeof(count) == "number" and count >= Config.FUSION.MinKeys
            end
        end
    end
end

--------------------------------------------------------------------------------
-- Screen panel
--------------------------------------------------------------------------------

local function addLine(parent: Instance, order: number, text: string, color: Color3, bold: boolean)
    local line = Instance.new("TextLabel")
    line.Size = UDim2.new(1, -16, 0, if bold then 26 else 20)
    line.BackgroundTransparency = 1
    line.TextXAlignment = Enum.TextXAlignment.Left
    line.TextScaled = true
    line.Font = if bold then Enum.Font.GothamBold else Enum.Font.Gotham
    line.TextColor3 = color
    line.Text = text
    line.LayoutOrder = order
    line.Parent = parent
end

local function makeUi(): (Frame, ScrollingFrame)
    local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")

    local screenGui = Instance.new("ScreenGui")
    screenGui.Name = "CauldronUI"
    screenGui.ResetOnSpawn = false
    screenGui.Parent = playerGui

    local panel = Instance.new("Frame")
    panel.Size = UDim2.fromOffset(340, 330)
    panel.Position = UDim2.fromScale(0.5, 0.5)
    panel.AnchorPoint = Vector2.new(0.5, 0.5)
    panel.BackgroundColor3 = Color3.fromRGB(30, 30, 38)
    panel.BackgroundTransparency = 0.1
    panel.Visible = false
    local panelCorner = Instance.new("UICorner")
    panelCorner.CornerRadius = UDim.new(0, 12)
    panelCorner.Parent = panel
    panel.Parent = screenGui

    local title = Instance.new("TextLabel")
    title.Size = UDim2.new(1, -48, 0, 36)
    title.BackgroundTransparency = 1
    title.Text = "⚗️ FUSE MACHINE"
    title.TextScaled = true
    title.Font = Enum.Font.GothamBold
    title.TextColor3 = Color3.fromRGB(120, 255, 180)
    title.Parent = panel

    local closeButton = Instance.new("TextButton")
    closeButton.Size = UDim2.fromOffset(36, 36)
    closeButton.Position = UDim2.new(1, -42, 0, 4)
    closeButton.Text = "✕"
    closeButton.TextScaled = true
    closeButton.Font = Enum.Font.GothamBold
    closeButton.TextColor3 = Color3.fromRGB(255, 255, 255)
    closeButton.BackgroundColor3 = Color3.fromRGB(200, 70, 70)
    local closeCorner = Instance.new("UICorner")
    closeCorner.CornerRadius = UDim.new(0, 10)
    closeCorner.Parent = closeButton
    closeButton.Activated:Connect(function()
        panel.Visible = false
    end)
    closeButton.Parent = panel

    local content = Instance.new("ScrollingFrame")
    content.Size = UDim2.new(1, -16, 1, -52)
    content.Position = UDim2.fromOffset(8, 44)
    content.BackgroundTransparency = 1
    content.ScrollBarThickness = 4
    content.AutomaticCanvasSize = Enum.AutomaticSize.Y
    content.CanvasSize = UDim2.new()
    local layout = Instance.new("UIListLayout")
    layout.Padding = UDim.new(0, 3)
    layout.SortOrder = Enum.SortOrder.LayoutOrder
    layout.Parent = content
    content.Parent = panel

    return panel, content
end

local function rebuild(content: ScrollingFrame, snapshot: Types.ProfileSnapshot?)
    for _, child in content:GetChildren() do
        if child:IsA("TextLabel") then
            child:Destroy()
        end
    end

    addLine(content, 1, "1. Prends une touche EN MAIN", Color3.fromRGB(225, 225, 230), false)
    addLine(content, 2, "2. Appuie sur le BOUTON VERT", Color3.fromRGB(225, 225, 230), false)
    addLine(content, 3, "3. Tire le LEVIER pour fusionner", Color3.fromRGB(225, 225, 230), false)

    local machine = findMyCauldron()
    local countValue = if machine then machine:GetAttribute("QueueCount") else nil
    local queueValue = if machine then machine:GetAttribute("QueueValue") else nil
    local count = if typeof(countValue) == "number" then countValue else 0
    local total = if typeof(queueValue) == "number" then queueValue else 0

    addLine(
        content,
        4,
        `🫙 Bocal : {count}/{Config.FUSION.MaxKeys} touche(s) · valeur 💰 {total}`,
        Color3.fromRGB(150, 230, 200),
        true
    )

    if count < Config.FUSION.MinKeys or snapshot == nil then
        addLine(
            content,
            5,
            `🎲 Mets au moins {Config.FUSION.MinKeys} touches pour voir les chances.`,
            Color3.fromRGB(170, 170, 180),
            false
        )
        return
    end

    -- Same rules as the server's draw: guaranteed rarity from the combined
    -- value, then a uniform pick among that tier's catalog
    local outputRarity = Config.GetFusionOutputRarity(total, snapshot.Rebirths)
    local candidates = Config.GetFusionOutputCandidates(outputRarity.name)
    if #candidates == 0 then
        return
    end
    addLine(content, 5, `🎲 Sortie garantie : {outputRarity.name} (100%)`, outputRarity.color, true)
    local percent = 100 / #candidates
    local percentText = if percent % 1 == 0 then `{percent}%` else string.format("%.1f%%", percent)
    for index, keyDef in candidates do
        addLine(content, 5 + index, `• {keyDef.name} — {percentText}`, Color3.fromRGB(215, 215, 225), false)
    end
end

function CauldronUI.Start()
    local panel, content = makeUi()

    local function refresh()
        if panel.Visible then
            rebuild(content, ClientState.Snapshot)
        end
        updateMachinePrompts()
    end

    ClientState.Changed:Connect(refresh)

    -- Attributes replicate outside snapshot updates (another player loading,
    -- respawn timing…): a light poll keeps prompts and the panel honest
    task.spawn(function()
        while true do
            task.wait(1)
            refresh()
        end
    end)

    ProximityPromptService.PromptTriggered:Connect(function(prompt: ProximityPrompt, player: Player)
        if player ~= Players.LocalPlayer then
            return
        end
        -- SCREEN: toggle the info/odds panel
        if prompt.ObjectText == "Cauldron" then
            panel.Visible = not panel.Visible
            rebuild(content, ClientState.Snapshot)
        end
    end)
end

return CauldronUI
