--!strict
-- Client rendering for rebirth items (the items themselves are Tools in the
-- backpack — see ToolService):
--  * Cape: renders the replicated "InvisibleUntil" attribute (others become
--    invisible; you stay half-visible to yourself).
--  * X-Ray: WHILE the "X-Ray" tool is equipped, highlights intruders in MY base.
--  * Detectors: WHILE a detector tool is equipped, billboards over world keys
--    of its rarity.
-- Everything here is cosmetic; no gameplay authority.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))

local INVISIBLE_ATTRIBUTE = "InvisibleUntil"
local EFFECT_TICK_SECONDS = 0.25
local SWEEP_TICK_SECONDS = 1

local localPlayer = Players.LocalPlayer

local RebirthEffects = {}

local function equippedTool(): Tool?
    local character = localPlayer.Character
    if character == nil then
        return nil
    end
    return character:FindFirstChildOfClass("Tool")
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
-- X-ray: highlight intruders inside my base (while the tool is equipped)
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
-- Detector: billboards over world keys of the equipped detector's rarity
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

local function clearDetectorTags()
    for _, folderName in { "KeysoundKeys", "DroppedKeys" } do
        local folder = Workspace:FindFirstChild(folderName)
        if folder == nil then
            continue
        end
        for _, child in folder:GetChildren() do
            local tag = child:FindFirstChild("KsDetectorTag")
            if tag ~= nil then
                tag:Destroy()
            end
        end
    end
end

local function detectorSweep(rarityName: string?)
    if rarityName == nil then
        clearDetectorTags()
        return
    end
    for _, folderName in { "KeysoundKeys", "DroppedKeys" } do
        local folder = Workspace:FindFirstChild(folderName)
        if folder == nil then
            continue
        end
        for _, child in folder:GetChildren() do
            if child:IsA("BasePart") then
                if child:GetAttribute("Rarity") == rarityName then
                    tagKeyPart(child)
                else
                    local tag = child:FindFirstChild("KsDetectorTag")
                    if tag ~= nil then
                        tag:Destroy()
                    end
                end
            end
        end
    end
end

--------------------------------------------------------------------------------
-- Lifecycle
--------------------------------------------------------------------------------

function RebirthEffects.Start()
    task.spawn(function()
        while true do
            local tool = equippedTool()
            capeTick()
            xrayTick(tool ~= nil and tool.Name == "X-Ray")
            task.wait(EFFECT_TICK_SECONDS)
        end
    end)

    task.spawn(function()
        while true do
            local tool = equippedTool()
            local detectorRarity = if tool then tool:GetAttribute("DetectorRarity") else nil
            detectorSweep(if typeof(detectorRarity) == "string" then detectorRarity else nil)
            task.wait(SWEEP_TICK_SECONDS)
        end
    end)
end

return RebirthEffects
