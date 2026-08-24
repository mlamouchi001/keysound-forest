--!strict
-- Client rendering + activation for rebirth items:
--  * Cape: renders the replicated "InvisibleUntil" attribute (others become
--    invisible; you stay half-visible to yourself). Activation button.
--  * Sniper: targeting button — picks the nearest visible carrier, the SERVER
--    validates ownership, range and cooldown.
--  * X-ray: local highlight of intruders inside MY base.
--  * Detectors: local billboards over world keys of the owned rarities.
-- Everything here is cosmetic or a request; no gameplay authority.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Remotes = require(Shared:WaitForChild("Remotes"))
local Types = require(Shared:WaitForChild("Types"))

local ClientState = require(script.Parent:WaitForChild("ClientState"))

local INVISIBLE_ATTRIBUTE = "InvisibleUntil"
local EFFECT_TICK_SECONDS = 0.25
local SWEEP_TICK_SECONDS = 1

local localPlayer = Players.LocalPlayer

local RebirthEffects = {}

local function ownedItems(): { [string]: boolean }
    local set: { [string]: boolean } = {}
    local snapshot = ClientState.Snapshot
    if snapshot ~= nil then
        for _, itemId in snapshot.RebirthItems do
            set[itemId] = true
        end
    end
    return set
end

local function detectorRarities(owned: { [string]: boolean }): { [string]: boolean }
    local set: { [string]: boolean } = {}
    for _, itemDef in Config.REBIRTH_ITEMS do
        if itemDef.kind == "Detector" and itemDef.detectorRarity ~= nil and owned[itemDef.id] then
            set[itemDef.detectorRarity :: string] = true
        end
    end
    return set
end

--------------------------------------------------------------------------------
-- Cape rendering
--------------------------------------------------------------------------------

local function applyCharacterTransparency(character: Model, modifier: number)
    for _, descendant in character:GetDescendants() do
        if descendant:IsA("BasePart") and descendant.Name ~= "HumanoidRootPart" then
            descendant.LocalTransparencyModifier = modifier
        end
    end
end

local function capeTick()
    local now = Workspace:GetServerTimeNow()
    for _, player in Players:GetPlayers() do
        local character = player.Character
        if character == nil then
            continue
        end
        local invisibleUntil = character:GetAttribute(INVISIBLE_ATTRIBUTE)
        local active = typeof(invisibleUntil) == "number" and now < invisibleUntil
        if active then
            applyCharacterTransparency(character, if player == localPlayer then 0.6 else 1)
        elseif character:GetAttribute("KsWasInvisible") == true then
            applyCharacterTransparency(character, 0)
        end
        -- Local-only bookkeeping so we reset exactly once after expiry
        if character:GetAttribute("KsWasInvisible") ~= active then
            character:SetAttribute("KsWasInvisible", active)
        end
    end
end

--------------------------------------------------------------------------------
-- Sniper targeting
--------------------------------------------------------------------------------

local function isCarryingKey(character: Model): boolean
    local tool = character:FindFirstChildOfClass("Tool")
    return tool ~= nil and tool:GetAttribute("KeyId") ~= nil
end

local function fireSniper()
    local myCharacter = localPlayer.Character
    local myRoot = if myCharacter then myCharacter:FindFirstChild("HumanoidRootPart") else nil
    if myRoot == nil or not myRoot:IsA("BasePart") then
        return
    end
    local bestTarget: Player? = nil
    local bestDistance = Config.SNIPER.Range
    for _, player in Players:GetPlayers() do
        local character = player.Character
        if player == localPlayer or character == nil or not isCarryingKey(character) then
            continue
        end
        local root = character:FindFirstChild("HumanoidRootPart")
        if root ~= nil and root:IsA("BasePart") then
            local distance = (root.Position - myRoot.Position).Magnitude
            if distance <= bestDistance then
                bestDistance = distance
                bestTarget = player
            end
        end
    end
    if bestTarget ~= nil then
        Remotes.SniperShot:FireServer(bestTarget.UserId)
    end
end

--------------------------------------------------------------------------------
-- X-ray: highlight intruders inside my base
--------------------------------------------------------------------------------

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

local function xrayTick(enabled: boolean)
    local base = if enabled then findMyBase() else nil
    local floor = if base then base:FindFirstChild("Floor") else nil
    for _, player in Players:GetPlayers() do
        local character = player.Character
        if character == nil or player == localPlayer then
            continue
        end
        local highlight = character:FindFirstChild("KsXRayHighlight")
        local inside = false
        if floor ~= nil and floor:IsA("BasePart") then
            local root = character:FindFirstChild("HumanoidRootPart")
            if root ~= nil and root:IsA("BasePart") then
                local offset = floor.CFrame:PointToObjectSpace(root.Position)
                inside = math.abs(offset.X) <= floor.Size.X / 2 and math.abs(offset.Z) <= floor.Size.Z / 2
            end
        end
        if inside and highlight == nil then
            local newHighlight = Instance.new("Highlight")
            newHighlight.Name = "KsXRayHighlight"
            newHighlight.FillColor = Color3.fromRGB(255, 80, 80)
            newHighlight.OutlineColor = Color3.fromRGB(255, 200, 200)
            newHighlight.Parent = character
        elseif not inside and highlight ~= nil then
            highlight:Destroy()
        end
    end
end

--------------------------------------------------------------------------------
-- Detectors: billboards over world keys of owned rarities
--------------------------------------------------------------------------------

local function tagKeyPart(part: BasePart)
    if part:FindFirstChild("KsDetectorTag") ~= nil then
        return
    end
    local rarityName = part:GetAttribute("Rarity")
    if typeof(rarityName) ~= "string" then
        return
    end
    local rarity = Config.RarityByName[rarityName]

    local billboard = Instance.new("BillboardGui")
    billboard.Name = "KsDetectorTag"
    billboard.Size = UDim2.fromOffset(140, 32)
    billboard.StudsOffsetWorldSpace = Vector3.new(0, 4, 0)
    billboard.AlwaysOnTop = true
    billboard.MaxDistance = 500

    local label = Instance.new("TextLabel")
    label.Size = UDim2.fromScale(1, 1)
    label.BackgroundTransparency = 1
    label.TextScaled = true
    label.Font = Enum.Font.GothamBold
    label.TextColor3 = rarity.color
    label.TextStrokeTransparency = 0.2
    label.Text = `⚿ {rarityName}`
    label.Parent = billboard

    billboard.Parent = part
end

local function detectorSweep(rarities: { [string]: boolean })
    for _, folderName in { "KeysoundKeys", "DroppedKeys" } do
        local folder = Workspace:FindFirstChild(folderName)
        if folder == nil then
            continue
        end
        for _, child in folder:GetChildren() do
            if child:IsA("BasePart") then
                local rarityName = child:GetAttribute("Rarity")
                if typeof(rarityName) == "string" and rarities[rarityName] then
                    tagKeyPart(child)
                end
            end
        end
    end
end

--------------------------------------------------------------------------------
-- Item buttons (cape + sniper), shown only when owned
--------------------------------------------------------------------------------

local function makeButtons(): (TextButton, TextButton)
    local playerGui = localPlayer:WaitForChild("PlayerGui")

    local screenGui = Instance.new("ScreenGui")
    screenGui.Name = "RebirthEffectsUI"
    screenGui.ResetOnSpawn = false
    screenGui.Parent = playerGui

    local function makeButton(text: string, yOffset: number): TextButton
        local button = Instance.new("TextButton")
        button.Size = UDim2.fromOffset(110, 52)
        button.Position = UDim2.new(1, -122, 0.5, yOffset)
        button.Text = text
        button.TextScaled = true
        button.Font = Enum.Font.GothamBold
        button.TextColor3 = Color3.fromRGB(255, 255, 255)
        button.BackgroundColor3 = Color3.fromRGB(50, 50, 60)
        button.Visible = false
        local corner = Instance.new("UICorner")
        corner.CornerRadius = UDim.new(0, 12)
        corner.Parent = button
        button.Parent = screenGui
        return button
    end

    local capeButton = makeButton("🧥 Cape", -60)
    local sniperButton = makeButton("🎯 Snipe", 0)

    capeButton.Activated:Connect(function()
        Remotes.UseCape:FireServer()
    end)
    sniperButton.Activated:Connect(fireSniper)

    return capeButton, sniperButton
end

--------------------------------------------------------------------------------
-- Lifecycle
--------------------------------------------------------------------------------

function RebirthEffects.Start()
    local capeButton, sniperButton = makeButtons()

    local function refreshButtons()
        local owned = ownedItems()
        capeButton.Visible = owned["cape"] == true
        sniperButton.Visible = owned["sniper"] == true
    end
    refreshButtons()
    ClientState.Changed:Connect(function(_snapshot: Types.ProfileSnapshot)
        refreshButtons()
    end)

    task.spawn(function()
        while true do
            capeTick()
            xrayTick(ownedItems()["xray"] == true)
            task.wait(EFFECT_TICK_SECONDS)
        end
    end)

    task.spawn(function()
        while true do
            detectorSweep(detectorRarities(ownedItems()))
            task.wait(SWEEP_TICK_SECONDS)
        end
    end)
end

return RebirthEffects
