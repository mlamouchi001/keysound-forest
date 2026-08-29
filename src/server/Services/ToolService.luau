--!strict
-- Puts every usable item in the Roblox BACKPACK as real Tools (no screen
-- buttons): the melee bat for everyone, plus the owned rebirth items.
--   Click-to-use: Bat (melee), Cape (invisibility), Sniper (long-range hit)
--   Active-while-equipped (client-rendered): X-Ray, Detectors
-- All activations are validated server-side (ownership, cooldowns, ranges).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Types = require(ReplicatedStorage.Shared.Types)

local CarryService = require(script.Parent.CarryService)
local DataService = require(script.Parent.DataService)

local capeLastUse: { [number]: number } = {}
local sniperLastUse: { [number]: number } = {}
local INVISIBLE_ATTRIBUTE = "InvisibleUntil" -- replicated character attribute

local ToolService = {}

local function notify(player: Player, kind: string, message: string)
    Remotes.Notify:FireClient(player, { kind = kind, message = message })
end

local function getRoot(player: Player): BasePart?
    local character = player.Character
    local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
    if root ~= nil and root:IsA("BasePart") then
        return root
    end
    return nil
end

--------------------------------------------------------------------------------
-- Item effects (server-authoritative)
--------------------------------------------------------------------------------

local function tryUseCape(player: Player)
    local data = DataService.GetData(player)
    if data == nil or data.RebirthItems["cape"] ~= true then
        return
    end
    local now = os.clock()
    local last = capeLastUse[player.UserId]
    if last ~= nil and now - last < Config.CAPE.Cooldown then
        notify(player, "Error", `Cape on cooldown for {math.ceil(Config.CAPE.Cooldown - (now - last))}s.`)
        return
    end
    local character = player.Character
    if character == nil then
        return
    end
    capeLastUse[player.UserId] = now
    character:SetAttribute(INVISIBLE_ATTRIBUTE, Workspace:GetServerTimeNow() + Config.CAPE.Duration)
    notify(player, "Success", `Invisible for {Config.CAPE.Duration}s!`)
end

-- Long-range hit: the SERVER picks the nearest carrying player in range
local function trySniper(player: Player)
    local data = DataService.GetData(player)
    if data == nil or data.RebirthItems["sniper"] ~= true then
        return
    end
    local now = os.clock()
    local last = sniperLastUse[player.UserId]
    if last ~= nil and now - last < Config.SNIPER.Cooldown then
        return
    end

    local shooterRoot = getRoot(player)
    if shooterRoot == nil then
        return
    end
    local bestTarget: Player? = nil
    local bestDistance = Config.SNIPER.Range
    for _, other in Players:GetPlayers() do
        if other ~= player and CarryService.IsCarrying(other) then
            local otherRoot = getRoot(other)
            if otherRoot ~= nil then
                local distance = (otherRoot.Position - shooterRoot.Position).Magnitude
                if distance <= bestDistance then
                    bestDistance = distance
                    bestTarget = other
                end
            end
        end
    end
    if bestTarget == nil then
        notify(player, "Info", "No carrier in range.")
        return
    end

    sniperLastUse[player.UserId] = now
    if CarryService.ForceDrop(bestTarget) then
        notify(player, "Success", `Sniped {bestTarget.DisplayName}'s key!`)
    end
end

--------------------------------------------------------------------------------
-- Tool building
--------------------------------------------------------------------------------

local function makeTool(name: string, handleSize: Vector3, color: Color3, material: Enum.Material): Tool
    local tool = Instance.new("Tool")
    tool.Name = name
    tool.RequiresHandle = true
    tool.CanBeDropped = false

    local handle = Instance.new("Part")
    handle.Name = "Handle"
    handle.Size = handleSize
    handle.Color = color
    handle.Material = material
    handle.Parent = tool

    return tool
end

-- Build + wire one tool for one player. Connections are made per-clone.
local function buildToolFor(player: Player, itemId: string): Tool?
    if itemId == "bat" then
        local tool = makeTool("Batte", Vector3.new(0.6, 4, 0.6), Color3.fromRGB(140, 95, 50), Enum.Material.Wood)
        tool.ToolTip = "Clique pour frapper un porteur"
        tool.Activated:Connect(function()
            CarryService.TryMelee(player)
        end)
        return tool
    end
    local itemDef = Config.RebirthItemById[itemId]
    if itemDef == nil then
        return nil
    end
    if itemDef.kind == "Cape" then
        local tool = makeTool("Cape", Vector3.new(2, 3, 0.4), Color3.fromRGB(90, 60, 160), Enum.Material.Fabric)
        tool.ToolTip = "Clique pour devenir invisible"
        tool.Activated:Connect(function()
            tryUseCape(player)
        end)
        return tool
    end
    if itemDef.kind == "Sniper" then
        local tool = makeTool("Sniper", Vector3.new(0.5, 0.5, 5), Color3.fromRGB(40, 40, 45), Enum.Material.Metal)
        tool.ToolTip = "Clique pour faire tomber la touche du porteur le plus proche"
        tool.Activated:Connect(function()
            trySniper(player)
        end)
        return tool
    end
    if itemDef.kind == "XRay" then
        local tool = makeTool("X-Ray", Vector3.new(1.6, 0.8, 0.6), Color3.fromRGB(80, 220, 160), Enum.Material.Neon)
        tool.ToolTip = "Équipé : vois les intrus dans ta base"
        return tool -- passive while equipped (client-rendered)
    end
    if itemDef.kind == "Detector" and itemDef.detectorRarity ~= nil then
        local rarity = Config.RarityByName[itemDef.detectorRarity :: string]
        local tool =
            makeTool(`Detector: {itemDef.detectorRarity}`, Vector3.new(1, 1.4, 1), rarity.color, Enum.Material.Neon)
        tool.ToolTip = "Équipé : signale les touches de cette rareté"
        tool:SetAttribute("DetectorRarity", itemDef.detectorRarity)
        return tool -- passive while equipped (client-rendered)
    end
    return nil
end

--------------------------------------------------------------------------------
-- Giving
--------------------------------------------------------------------------------

local function hasTool(player: Player, name: string): boolean
    local backpack = player:FindFirstChildOfClass("Backpack")
    if backpack ~= nil and backpack:FindFirstChild(name) ~= nil then
        return true
    end
    local character = player.Character
    return character ~= nil and character:FindFirstChild(name) ~= nil
end

local function giveTools(player: Player)
    local backpack = player:FindFirstChildOfClass("Backpack")
    if backpack == nil then
        return
    end
    local data = DataService.GetData(player)

    if not hasTool(player, "Batte") then
        local bat = buildToolFor(player, "bat")
        if bat ~= nil then
            bat.Parent = backpack
        end
    end
    if data == nil then
        return
    end
    for itemId in data.RebirthItems :: { [string]: boolean } do
        local itemDef = Config.RebirthItemById[itemId]
        if itemDef ~= nil then
            local toolName = if itemDef.kind == "Detector"
                then `Detector: {itemDef.detectorRarity}`
                elseif itemDef.kind == "Cape" then "Cape"
                elseif itemDef.kind == "Sniper" then "Sniper"
                else "X-Ray"
            if not hasTool(player, toolName) then
                local tool = buildToolFor(player, itemId)
                if tool ~= nil then
                    tool.Parent = backpack
                end
            end
        end
    end
end

-- Called by ShopService right after a purchase so the tool appears instantly
function ToolService.Refresh(player: Player)
    giveTools(player)
end

--------------------------------------------------------------------------------
-- Lifecycle
--------------------------------------------------------------------------------

function ToolService.Init()
    DataService.OnProfileLoaded(function(player: Player, _data: Types.ProfileData)
        giveTools(player)
    end)

    Players.PlayerAdded:Connect(function(player)
        player.CharacterAdded:Connect(function()
            task.wait(0.2) -- let the fresh Backpack appear
            giveTools(player)
        end)
    end)

    Players.PlayerRemoving:Connect(function(player)
        capeLastUse[player.UserId] = nil
        sniperLastUse[player.UserId] = nil
    end)
end

function ToolService.Start() end

return ToolService
