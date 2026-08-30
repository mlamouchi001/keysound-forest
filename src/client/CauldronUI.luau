--!strict
-- FREE-FORM fusion UI. The SCREEN opens this picker: choose ANY 2-5 stored
-- keys; a live estimate shows what rarity will come out (shared rule in
-- Config.GetFusionOutputRarity). The GREEN BUTTON loads the picks into the
-- machine's glass dome, the LEVER runs the fusion. The server re-validates
-- everything (ownership, count, value, distance).

local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Remotes = require(Shared:WaitForChild("Remotes"))
local Types = require(Shared:WaitForChild("Types"))

local ClientState = require(script.Parent:WaitForChild("ClientState"))

local ROW_HEIGHT = 48

local CauldronUI = {}

-- Keys picked on the SCREEN, loaded with the GREEN BUTTON, fused with the LEVER
local selectedIds: { [string]: boolean } = {}
local ingredientsLoaded = false

local function selectedList(): { string }
    local list: { string } = {}
    for instanceId in selectedIds do
        table.insert(list, instanceId)
    end
    return list
end

local function selectedCount(): number
    return #selectedList()
end

-- Drop selections that no longer exist in the profile (fused, stolen…)
local function pruneSelection(snapshot: Types.ProfileSnapshot)
    local ownedIds: { [string]: boolean } = {}
    for _, keyInstance in snapshot.Keys do
        ownedIds[keyInstance.instanceId] = true
    end
    for instanceId in selectedIds do
        if not ownedIds[instanceId] then
            selectedIds[instanceId] = nil
            ingredientsLoaded = false
        end
    end
end

-- With no valid mix picked on the screen, the machine's green button and
-- lever are inert: their prompts are disabled LOCALLY (display-only — the
-- server re-validates every fusion anyway). Only the screen stays usable.
local function updateMachinePrompts()
    local enabled = selectedCount() >= Config.FUSION.MinKeys
    local basesFolder = Workspace:FindFirstChild("Bases")
    if basesFolder == nil then
        return
    end
    for _, descendant in basesFolder:GetDescendants() do
        if
            descendant:IsA("ProximityPrompt")
            and (descendant.ObjectText == "CauldronLever" or descendant.ObjectText == "CauldronLoad")
        then
            descendant.Enabled = enabled
        end
    end
end

local function selectionValue(snapshot: Types.ProfileSnapshot): number
    local total = 0
    for _, keyInstance in snapshot.Keys do
        if selectedIds[keyInstance.instanceId] then
            local keyDef = Config.SOUNDS[keyInstance.keyId]
            if keyDef ~= nil then
                total += math.floor(
                    Config.RarityByName[keyDef.rarity].basePrice * Config.GetMutationMultiplier(keyInstance.mutation)
                )
            end
        end
    end
    return total
end

--------------------------------------------------------------------------------
-- Dome preview: the loaded keys float inside the glass dome on top of MY
-- base's fuse machine, slowly orbiting. Purely client-local rendering.
--------------------------------------------------------------------------------

local domeKeys: { BasePart } = {}
local domeSpin: RBXScriptConnection? = nil

local function clearDome()
    if domeSpin ~= nil then
        (domeSpin :: RBXScriptConnection):Disconnect()
        domeSpin = nil
    end
    for _, part in domeKeys do
        part:Destroy()
    end
    domeKeys = {}
end

local function findMyBase(): Model?
    local basesFolder = Workspace:FindFirstChild("Bases")
    if basesFolder == nil then
        return nil
    end
    for _, child in basesFolder:GetChildren() do
        if child:IsA("Model") and child:GetAttribute("OwnerUserId") == Players.LocalPlayer.UserId then
            return child
        end
    end
    return nil
end

local function findMyDome(): BasePart?
    local base = findMyBase()
    local machine = if base then base:FindFirstChild("Cauldron") else nil
    local dome = if machine then machine:FindFirstChild("Dome") else nil
    if dome ~= nil and dome:IsA("BasePart") then
        return dome
    end
    return nil
end

-- The key's podium display part (start point of the fly-to-jar animation)
local function findDisplayPart(instanceId: string): BasePart?
    local base = findMyBase()
    local slots = if base then base:FindFirstChild("Slots") else nil
    if slots == nil then
        return nil
    end
    for _, child in slots:GetChildren() do
        if child:IsA("BasePart") and child:GetAttribute("InstanceId") == instanceId then
            return child
        end
    end
    return nil
end

local function updateDome(snapshot: Types.ProfileSnapshot)
    clearDome()
    if not ingredientsLoaded then
        return
    end
    local dome = findMyDome()
    if dome == nil then
        return
    end

    for _, keyInstance in snapshot.Keys do
        if not selectedIds[keyInstance.instanceId] then
            continue
        end
        local keyDef = Config.SOUNDS[keyInstance.keyId]
        if keyDef == nil then
            continue
        end
        local rarity = Config.RarityByName[keyDef.rarity]

        local mini = Instance.new("Part")
        mini.Name = "KsDomeKey"
        mini.Size = Vector3.new(1.2, 0.35, 1.2)
        mini.Color = rarity.color
        mini.Material = Enum.Material.SmoothPlastic
        mini.Anchored = true
        mini.CanCollide = false
        mini.CFrame = CFrame.new(dome.Position)

        if keyInstance.letter ~= nil then
            local gui = Instance.new("SurfaceGui")
            gui.Face = Enum.NormalId.Top
            gui.CanvasSize = Vector2.new(60, 60)
            local letter = Instance.new("TextLabel")
            letter.Size = UDim2.fromScale(1, 1)
            letter.BackgroundTransparency = 1
            letter.Font = Enum.Font.GothamBlack
            letter.TextScaled = true
            letter.TextColor3 = Color3.fromRGB(40, 40, 45)
            letter.Text = keyInstance.letter :: string
            letter.Parent = gui
            gui.Parent = mini
        end

        -- FLY-TO-JAR: the mini key departs from ITS podium, lifts off, then
        -- dives into the glass chamber; only then does it join the orbit.
        -- Staggered departures so the keys stream in one after another.
        local display = findDisplayPart(keyInstance.instanceId)
        local startPosition = if display then display.Position + Vector3.new(0, 0.8, 0) else dome.Position
        mini.CFrame = CFrame.new(startPosition)
        mini.Parent = Workspace
        table.insert(domeKeys, mini)

        local flyIndex = #domeKeys
        task.delay((flyIndex - 1) * 0.15, function()
            if mini.Parent == nil then
                return
            end
            local lift = TweenService:Create(
                mini,
                TweenInfo.new(0.25, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
                { CFrame = CFrame.new(startPosition + Vector3.new(0, 3.5, 0)) }
            )
            lift:Play()
            task.delay(0.25, function()
                if mini.Parent == nil then
                    return
                end
                TweenService:Create(
                    mini,
                    TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.In),
                    { CFrame = CFrame.new(dome.Position) }
                ):Play()
                task.delay(0.45, function()
                    -- Arrived in the jar: hand it over to the orbit loop
                    mini:SetAttribute("KsOrbiting", true)
                end)
            end)
        end)
    end

    -- Slow orbit inside the chamber (only the keys that have ARRIVED orbit;
    -- the ones still flying in are driven by their tweens)
    local angle = 0
    domeSpin = RunService.Heartbeat:Connect(function(deltaTime: number)
        if dome.Parent == nil then
            clearDome()
            return
        end
        angle += deltaTime * 1.1
        local orbiting: { BasePart } = {}
        for _, part in domeKeys do
            if part:GetAttribute("KsOrbiting") == true then
                table.insert(orbiting, part)
            end
        end
        local count = #orbiting
        for index, part in orbiting do
            local offsetAngle = angle + (index - 1) / count * 2 * math.pi
            local bob = math.sin(angle * 2 + index) * 0.25
            part.CFrame = CFrame.new(
                dome.Position + Vector3.new(math.cos(offsetAngle) * 1.1, bob, math.sin(offsetAngle) * 1.1)
            ) * CFrame.Angles(0, offsetAngle, math.rad(10))
        end
    end)
end

--------------------------------------------------------------------------------
-- UI
--------------------------------------------------------------------------------

local function makeUi(): (Frame, ScrollingFrame, TextLabel, ScrollingFrame)
    local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")

    local screenGui = Instance.new("ScreenGui")
    screenGui.Name = "CauldronUI"
    screenGui.ResetOnSpawn = false
    screenGui.Parent = playerGui

    local panel = Instance.new("Frame")
    panel.Size = UDim2.new(0, 380, 0.6, 0)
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
    title.Text = `⚗️ Mets {Config.FUSION.MinKeys} à {Config.FUSION.MaxKeys} touches`
    title.TextScaled = true
    title.Font = Enum.Font.GothamBold
    title.TextColor3 = Color3.fromRGB(255, 255, 255)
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

    -- Live estimate of the output
    local estimate = Instance.new("TextLabel")
    estimate.Size = UDim2.new(1, -16, 0, 34)
    estimate.Position = UDim2.new(0, 8, 1, -40)
    estimate.BackgroundColor3 = Color3.fromRGB(45, 40, 60)
    estimate.TextScaled = true
    estimate.Font = Enum.Font.GothamBold
    estimate.TextColor3 = Color3.fromRGB(220, 220, 230)
    estimate.Text = ""
    local estimateCorner = Instance.new("UICorner")
    estimateCorner.CornerRadius = UDim.new(0, 8)
    estimateCorner.Parent = estimate
    estimate.Parent = panel

    local list = Instance.new("ScrollingFrame")
    list.Size = UDim2.new(1, -8, 1, -206)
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

    -- Exact output chances for the current mix (the recipe odds)
    local outcomes = Instance.new("ScrollingFrame")
    outcomes.Size = UDim2.new(1, -16, 0, 108)
    outcomes.Position = UDim2.new(0, 8, 1, -154)
    outcomes.BackgroundColor3 = Color3.fromRGB(38, 34, 50)
    outcomes.ScrollBarThickness = 4
    outcomes.AutomaticCanvasSize = Enum.AutomaticSize.Y
    outcomes.CanvasSize = UDim2.new()
    local outcomesCorner = Instance.new("UICorner")
    outcomesCorner.CornerRadius = UDim.new(0, 8)
    outcomesCorner.Parent = outcomes
    local outcomesLayout = Instance.new("UIListLayout")
    outcomesLayout.Padding = UDim.new(0, 2)
    outcomesLayout.SortOrder = Enum.SortOrder.LayoutOrder
    outcomesLayout.Parent = outcomes
    local outcomesPadding = Instance.new("UIPadding")
    outcomesPadding.PaddingTop = UDim.new(0, 6)
    outcomesPadding.PaddingLeft = UDim.new(0, 8)
    outcomesPadding.PaddingRight = UDim.new(0, 8)
    outcomesPadding.Parent = outcomes
    outcomes.Parent = panel

    return panel, list, estimate, outcomes
end

-- One line of the odds panel
local function addOutcomeLine(outcomes: ScrollingFrame, order: number, text: string, color: Color3, bold: boolean)
    local line = Instance.new("TextLabel")
    line.Size = UDim2.new(1, 0, 0, if bold then 22 else 18)
    line.BackgroundTransparency = 1
    line.TextXAlignment = Enum.TextXAlignment.Left
    line.TextScaled = true
    line.Font = if bold then Enum.Font.GothamBold else Enum.Font.Gotham
    line.TextColor3 = color
    line.Text = text
    line.LayoutOrder = order
    line.Parent = outcomes
end

-- The recipe odds: the mix's total value decides the output rarity (certain),
-- then the exact key is drawn UNIFORMLY among that tier's catalog — the same
-- rule the server applies, so these percentages are exact.
local function rebuildOutcomes(outcomes: ScrollingFrame, snapshot: Types.ProfileSnapshot)
    for _, child in outcomes:GetChildren() do
        if child:IsA("TextLabel") then
            child:Destroy()
        end
    end

    local count = selectedCount()
    if count < Config.FUSION.MinKeys then
        addOutcomeLine(
            outcomes,
            1,
            "🎲 Ajoute des touches pour voir les chances de la recette.",
            Color3.fromRGB(170, 170, 180),
            false
        )
        return
    end

    local outputRarity = Config.GetFusionOutputRarity(selectionValue(snapshot), snapshot.Rebirths)
    local candidates: { Types.KeyDef } = {}
    for _, keyDef in Config.SOUNDS do
        -- Same filter as the server's pickOutputKey, so the odds stay exact
        if keyDef.rarity == outputRarity.name and keyDef.soundOnly ~= true then
            table.insert(candidates, keyDef)
        end
    end
    table.sort(candidates, function(a, b)
        return a.name < b.name
    end)
    if #candidates == 0 then
        return
    end

    addOutcomeLine(outcomes, 1, `🎲 Sortie garantie : {outputRarity.name} (100%)`, outputRarity.color, true)
    local percent = 100 / #candidates
    local percentText = if percent % 1 == 0 then `{percent}%` else string.format("%.1f%%", percent)
    for index, keyDef in candidates do
        addOutcomeLine(outcomes, 1 + index, `• {keyDef.name} — {percentText}`, Color3.fromRGB(215, 215, 225), false)
    end
end

local rebuild: (list: ScrollingFrame, estimate: TextLabel, outcomes: ScrollingFrame, snapshot: Types.ProfileSnapshot) -> ()

rebuild = function(list: ScrollingFrame, estimate: TextLabel, outcomes: ScrollingFrame, snapshot: Types.ProfileSnapshot)
    pruneSelection(snapshot)
    for _, child in list:GetChildren() do
        if child:IsA("Frame") then
            child:Destroy()
        end
    end

    for order, keyInstance in snapshot.Keys do
        local keyDef = Config.SOUNDS[keyInstance.keyId]
        if keyDef == nil then
            continue
        end
        local rarity = Config.RarityByName[keyDef.rarity]
        local isSelected = selectedIds[keyInstance.instanceId] == true

        local row = Instance.new("Frame")
        row.Size = UDim2.new(1, -8, 0, ROW_HEIGHT)
        row.BackgroundColor3 = if isSelected then Color3.fromRGB(80, 55, 105) else Color3.fromRGB(45, 45, 55)
        row.LayoutOrder = order
        local rowCorner = Instance.new("UICorner")
        rowCorner.CornerRadius = UDim.new(0, 8)
        rowCorner.Parent = row

        local swatch = Instance.new("Frame")
        swatch.Size = UDim2.fromOffset(10, ROW_HEIGHT - 12)
        swatch.Position = UDim2.fromOffset(6, 6)
        swatch.BackgroundColor3 = rarity.color
        swatch.BorderSizePixel = 0
        swatch.Parent = row

        local label = Instance.new("TextLabel")
        label.Size = UDim2.new(1, -110, 1, 0)
        label.Position = UDim2.fromOffset(24, 0)
        label.BackgroundTransparency = 1
        label.TextXAlignment = Enum.TextXAlignment.Left
        label.TextScaled = true
        label.Font = Enum.Font.Gotham
        label.TextColor3 = Color3.fromRGB(235, 235, 235)
        label.Text = `{keyDef.name} [{keyDef.rarity}]{if keyInstance.letter then ` · {keyInstance.letter}` else ""}`
        label.Parent = row

        local pickButton = Instance.new("TextButton")
        pickButton.Size = UDim2.fromOffset(76, ROW_HEIGHT - 12)
        pickButton.Position = UDim2.new(1, -82, 0, 6)
        pickButton.TextScaled = true
        pickButton.Font = Enum.Font.GothamBold
        pickButton.TextColor3 = Color3.fromRGB(255, 255, 255)
        pickButton.Text = if isSelected then "✓" else "＋"
        pickButton.BackgroundColor3 = if isSelected then Color3.fromRGB(90, 200, 120) else Color3.fromRGB(70, 70, 90)
        local buttonCorner = Instance.new("UICorner")
        buttonCorner.CornerRadius = UDim.new(0, 8)
        buttonCorner.Parent = pickButton
        pickButton.Activated:Connect(function()
            if isSelected then
                selectedIds[keyInstance.instanceId] = nil
            elseif selectedCount() < Config.FUSION.MaxKeys then
                selectedIds[keyInstance.instanceId] = true
            end
            ingredientsLoaded = false -- new mix: the dome must be reloaded
            rebuild(list, estimate, outcomes, snapshot)
        end)
        pickButton.Parent = row

        row.Parent = list
    end

    -- Estimate footer
    local count = selectedCount()
    if count < Config.FUSION.MinKeys then
        estimate.Text = `Choisis encore {Config.FUSION.MinKeys - count} touche(s)…`
        estimate.TextColor3 = Color3.fromRGB(180, 180, 190)
    else
        local outputRarity = Config.GetFusionOutputRarity(selectionValue(snapshot), snapshot.Rebirths)
        estimate.Text = `{count} touches → sortie {outputRarity.name} · bouton vert puis levier !`
        estimate.TextColor3 = outputRarity.color
    end

    rebuildOutcomes(outcomes, snapshot)
    updateMachinePrompts()
    updateDome(snapshot)
end

function CauldronUI.Start()
    local panel, list, estimate, outcomes = makeUi()
    -- The machines may finish building after this client boots: keep the
    -- button/lever prompts in sync with the (empty) selection at first sight
    task.delay(3, updateMachinePrompts)
    updateMachinePrompts()
    if ClientState.Snapshot ~= nil then
        rebuild(list, estimate, outcomes, ClientState.Snapshot :: Types.ProfileSnapshot)
    end
    ClientState.Changed:Connect(function(snapshot: Types.ProfileSnapshot)
        rebuild(list, estimate, outcomes, snapshot)
    end)

    ProximityPromptService.PromptTriggered:Connect(function(prompt: ProximityPrompt, player: Player)
        if player ~= Players.LocalPlayer then
            return
        end
        -- SCREEN: open the key picker
        if prompt.ObjectText == "Cauldron" then
            panel.Visible = true
            return
        end
        -- GREEN BUTTON: load the picked keys into the dome
        if prompt.ObjectText == "CauldronLoad" then
            local snapshot = ClientState.Snapshot
            if snapshot == nil or selectedCount() < Config.FUSION.MinKeys then
                panel.Visible = true -- pick keys on the screen first
                return
            end
            ingredientsLoaded = true
            updateDome(snapshot :: Types.ProfileSnapshot)
            return
        end
        -- LEVER: run the fusion (server re-validates everything). A valid
        -- selection is enough — the green button is optional showmanship, so
        -- the lever can never silently do nothing because of a stale
        -- "loaded" flag.
        if prompt.ObjectText == "CauldronLever" then
            if selectedCount() < Config.FUSION.MinKeys then
                panel.Visible = true -- pick keys on the screen first
                return
            end
            Remotes.FuseRecipe:FireServer(selectedList())
            selectedIds = {}
            ingredientsLoaded = false
            clearDome() -- the brew swallows the keys; podium updates follow
            updateMachinePrompts()
        end
    end)
end

return CauldronUI
