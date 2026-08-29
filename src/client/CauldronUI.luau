--!strict
-- Cauldron menu. Lists recipes; "Fuse" auto-picks matching input keys from the
-- inventory (oldest first, never the equipped key when avoidable) and sends the
-- request — the server re-validates everything (tier, ownership, rarities,
-- distance to the cauldron).

local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Remotes = require(Shared:WaitForChild("Remotes"))
local Types = require(Shared:WaitForChild("Types"))

local ClientState = require(script.Parent:WaitForChild("ClientState"))

local ROW_HEIGHT = 56

local CauldronUI = {}

-- Recipe picked on the SCREEN, keys loaded with the GREEN BUTTON, fusion run
-- with the LEVER
local selectedRecipeId: string? = nil
local ingredientsLoaded = false

-- Greedy pick: for each required rarity, take the oldest owned key of that
-- rarity not already picked, preferring non-equipped keys.
local function pickInputs(snapshot: Types.ProfileSnapshot, recipe: Types.RecipeDef): { string }?
    local picked: { [string]: boolean } = {}
    local result: { string } = {}
    for _, rarityName in recipe.inputRarities do
        local found: string? = nil
        for _, preferNonEquipped in { true, false } do
            for _, keyInstance in snapshot.Keys do
                local keyDef = Config.SOUNDS[keyInstance.keyId]
                local isEquipped = snapshot.EquippedInstanceId == keyInstance.instanceId
                if
                    keyDef ~= nil
                    and keyDef.rarity == rarityName
                    and not picked[keyInstance.instanceId]
                    and (not preferNonEquipped or not isEquipped)
                then
                    found = keyInstance.instanceId
                    break
                end
            end
            if found ~= nil then
                break
            end
        end
        if found == nil then
            return nil
        end
        picked[found] = true
        table.insert(result, found)
    end
    return result
end

local function recipeText(recipe: Types.RecipeDef): string
    local counts: { [string]: number } = {}
    local order: { string } = {}
    for _, rarityName in recipe.inputRarities do
        if counts[rarityName] == nil then
            table.insert(order, rarityName)
        end
        counts[rarityName] = (counts[rarityName] or 0) + 1
    end
    local parts: { string } = {}
    for _, rarityName in order do
        table.insert(parts, `{counts[rarityName]}× {rarityName}`)
    end
    local output = Config.SOUNDS[recipe.outputKeyId]
    return `{table.concat(parts, " + ")} → {output.name}`
end

--------------------------------------------------------------------------------
-- Dome preview: the selected recipe's ingredient keys float inside the glass
-- dome ("bocal") on top of MY base's fuse machine, slowly orbiting. Purely
-- client-local rendering.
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

local function findMyDome(): BasePart?
    local basesFolder = Workspace:FindFirstChild("Bases")
    if basesFolder == nil then
        return nil
    end
    for _, child in basesFolder:GetChildren() do
        if child:IsA("Model") and child:GetAttribute("OwnerUserId") == Players.LocalPlayer.UserId then
            local machine = child:FindFirstChild("Cauldron")
            local dome = if machine then machine:FindFirstChild("Dome") else nil
            if dome ~= nil and dome:IsA("BasePart") then
                return dome
            end
        end
    end
    return nil
end

local function updateDome(snapshot: Types.ProfileSnapshot)
    clearDome()
    local recipe = if selectedRecipeId then Config.RecipeById[selectedRecipeId :: string] else nil
    if recipe == nil then
        return
    end
    local inputs = pickInputs(snapshot, recipe)
    local dome = findMyDome()
    if inputs == nil or dome == nil then
        return
    end

    local keysById: { [string]: Types.KeyInstance } = {}
    for _, keyInstance in snapshot.Keys do
        keysById[keyInstance.instanceId] = keyInstance
    end

    for _, instanceId in inputs do
        local keyInstance = keysById[instanceId]
        local keyDef = if keyInstance then Config.SOUNDS[keyInstance.keyId] else nil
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

        mini.Parent = Workspace
        table.insert(domeKeys, mini)
    end

    -- Slow orbit inside the dome
    local angle = 0
    domeSpin = RunService.Heartbeat:Connect(function(deltaTime: number)
        if dome.Parent == nil then
            clearDome()
            return
        end
        angle += deltaTime * 1.1
        local count = #domeKeys
        for index, part in domeKeys do
            local offsetAngle = angle + (index - 1) / count * 2 * math.pi
            local bob = math.sin(angle * 2 + index) * 0.25
            part.CFrame = CFrame.new(
                dome.Position + Vector3.new(math.cos(offsetAngle) * 1.1, bob, math.sin(offsetAngle) * 1.1)
            ) * CFrame.Angles(0, offsetAngle, math.rad(10))
        end
    end)
end

-- No toggle button: the panel opens by interacting with any cauldron in the
-- world (the central one or the one inside each base).
local function makeUi(): (Frame, ScrollingFrame)
    local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")

    local screenGui = Instance.new("ScreenGui")
    screenGui.Name = "CauldronUI"
    screenGui.ResetOnSpawn = false
    screenGui.Parent = playerGui

    local panel = Instance.new("Frame")
    panel.Size = UDim2.new(0, 380, 0.55, 0)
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
    title.Size = UDim2.new(1, -48, 0, 40)
    title.BackgroundTransparency = 1
    title.Text = "⚗️ Chaudron"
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

    return panel, list
end

local function rebuild(list: ScrollingFrame, snapshot: Types.ProfileSnapshot)
    for _, child in list:GetChildren() do
        if child:IsA("Frame") then
            child:Destroy()
        end
    end

    for order, recipe in Config.RECIPES do
        local isLocked = snapshot.Rebirths < recipe.requiredRebirth
        local inputs = if isLocked then nil else pickInputs(snapshot, recipe)

        local row = Instance.new("Frame")
        row.Size = UDim2.new(1, -8, 0, ROW_HEIGHT)
        row.BackgroundColor3 = Color3.fromRGB(45, 45, 55)
        row.LayoutOrder = order
        local rowCorner = Instance.new("UICorner")
        rowCorner.CornerRadius = UDim.new(0, 8)
        rowCorner.Parent = row

        local label = Instance.new("TextLabel")
        label.Size = UDim2.new(1, -100, 1, 0)
        label.Position = UDim2.fromOffset(10, 0)
        label.BackgroundTransparency = 1
        label.TextXAlignment = Enum.TextXAlignment.Left
        label.TextScaled = true
        label.Font = Enum.Font.Gotham
        label.TextColor3 = if isLocked then Color3.fromRGB(140, 140, 150) else Color3.fromRGB(235, 235, 235)
        label.Text = `{recipe.name}\n{recipeText(recipe)}`
        label.Parent = row

        local fuseButton = Instance.new("TextButton")
        fuseButton.Size = UDim2.fromOffset(80, ROW_HEIGHT - 12)
        fuseButton.Position = UDim2.new(1, -88, 0, 6)
        fuseButton.TextScaled = true
        fuseButton.Font = Enum.Font.GothamBold
        fuseButton.TextColor3 = Color3.fromRGB(255, 255, 255)
        local buttonCorner = Instance.new("UICorner")
        buttonCorner.CornerRadius = UDim.new(0, 8)
        buttonCorner.Parent = fuseButton

        local isSelected = selectedRecipeId == recipe.id
        if isSelected then
            row.BackgroundColor3 = Color3.fromRGB(80, 55, 105)
        end

        if isLocked then
            fuseButton.Text = `♻ {recipe.requiredRebirth}`
            fuseButton.BackgroundColor3 = Color3.fromRGB(70, 70, 80)
            fuseButton.Active = false
            fuseButton.AutoButtonColor = false
        elseif inputs == nil then
            fuseButton.Text = "Manque"
            fuseButton.BackgroundColor3 = Color3.fromRGB(70, 70, 80)
            fuseButton.Active = false
            fuseButton.AutoButtonColor = false
        else
            -- Selecting on the SCREEN; the LEVER runs the fusion
            fuseButton.Text = if isSelected then "✓ Choisi" else "Choisir"
            fuseButton.BackgroundColor3 = if isSelected
                then Color3.fromRGB(90, 200, 120)
                else Color3.fromRGB(170, 80, 230)
            fuseButton.Activated:Connect(function()
                selectedRecipeId = if isSelected then nil else recipe.id
                ingredientsLoaded = false -- new choice: the dome must be reloaded
                rebuild(list, snapshot)
            end)
        end
        fuseButton.Parent = row

        row.Parent = list
    end

    -- The dome shows the keys only once they have been LOADED (green button)
    if ingredientsLoaded then
        updateDome(snapshot)
    else
        clearDome()
    end
end

function CauldronUI.Start()
    local panel, list = makeUi()
    if ClientState.Snapshot ~= nil then
        rebuild(list, ClientState.Snapshot :: Types.ProfileSnapshot)
    end
    ClientState.Changed:Connect(function(snapshot: Types.ProfileSnapshot)
        rebuild(list, snapshot)
    end)

    ProximityPromptService.PromptTriggered:Connect(function(prompt: ProximityPrompt, player: Player)
        if player ~= Players.LocalPlayer then
            return
        end
        -- SCREEN: browse and pick a recipe
        if prompt.ObjectText == "Cauldron" then
            panel.Visible = true
            return
        end
        -- GREEN BUTTON: load the chosen recipe's keys into the dome
        if prompt.ObjectText == "CauldronLoad" then
            local snapshot = ClientState.Snapshot
            local recipe = if selectedRecipeId then Config.RecipeById[selectedRecipeId :: string] else nil
            if recipe == nil or snapshot == nil then
                panel.Visible = true -- pick a recipe on the screen first
                return
            end
            if pickInputs(snapshot :: Types.ProfileSnapshot, recipe) == nil then
                panel.Visible = true -- missing ingredients: show what's needed
                return
            end
            ingredientsLoaded = true
            updateDome(snapshot :: Types.ProfileSnapshot)
            return
        end
        -- LEVER: run the loaded recipe (server re-validates everything)
        if prompt.ObjectText == "CauldronLever" then
            local snapshot = ClientState.Snapshot
            local recipe = if selectedRecipeId then Config.RecipeById[selectedRecipeId :: string] else nil
            if recipe == nil or snapshot == nil or not ingredientsLoaded then
                panel.Visible = true -- choose on the screen, then load, then pull
                return
            end
            local inputs = pickInputs(snapshot :: Types.ProfileSnapshot, recipe)
            if inputs == nil then
                ingredientsLoaded = false
                clearDome()
                panel.Visible = true -- ingredients vanished (stolen?): re-check
                return
            end
            Remotes.FuseRecipe:FireServer(recipe.id, inputs)
            ingredientsLoaded = false
            clearDome() -- the brew swallows the keys; podium updates follow
        end
    end)
end

return CauldronUI
