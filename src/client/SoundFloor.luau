--!strict
-- The signature mechanic: walking across the keyboard floor plays the walker's
-- equipped key sound — ONE note per floor tile crossed, deterministic pitch,
-- and ONLY on the keyboard tiles ("FloorCap"). Base floors and any other
-- surface stay silent. Fully local playback for ALL characters (self and
-- others), driven by the replicated "EquippedKeyId" attribute and replicated
-- physics. 3D sounds parented to the character give distance attenuation.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))

local ATTRIBUTE_NAME = "EquippedKeyId"
local FLOOR_TILE_NAME = "FloorCap"

local SoundFloor = {}

-- The floor cap is a body part with a rounded "Dome" child; resolve whichever
-- one the ray hit back to the body (the tile identity)
local function resolveTile(hit: BasePart): BasePart?
    if hit.Name == FLOOR_TILE_NAME then
        return hit
    end
    local parent = hit.Parent
    if hit.Name == "Dome" and parent ~= nil and parent:IsA("BasePart") and parent.Name == FLOOR_TILE_NAME then
        return parent
    end
    return nil
end

local function tweenPartY(part: BasePart, targetY: number, seconds: number): Tween
    local tween = TweenService:Create(
        part,
        TweenInfo.new(seconds, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
        { Position = Vector3.new(part.Position.X, targetY, part.Position.Z) }
    )
    tween:Play()
    return tween
end

-- Keypress animation: body AND dome sink underfoot then spring back.
-- Local-only (each client animates what it sees); guarded so overlapping
-- walkers don't fight over the same cap.
local function pressTile(tile: BasePart)
    if tile:GetAttribute("KsPressing") == true then
        return
    end
    tile:SetAttribute("KsPressing", true)

    local parts: { BasePart } = { tile }
    for _, child in tile:GetChildren() do
        if child:IsA("BasePart") then
            table.insert(parts, child)
        end
    end

    local originals: { [BasePart]: number } = {}
    for _, part in parts do
        local originalY = part:GetAttribute("KsOriginalY")
        if typeof(originalY) ~= "number" then
            originalY = part.Position.Y
            part:SetAttribute("KsOriginalY", originalY)
        end
        originals[part] = originalY :: number
    end

    local depth = Config.MAP.KEYFLOOR.PressDepth
    local pressSeconds = Config.MAP.KEYFLOOR.PressSeconds
    local lastDown: Tween? = nil
    for _, part in parts do
        lastDown = tweenPartY(part, originals[part] - depth, pressSeconds)
    end
    if lastDown == nil then
        tile:SetAttribute("KsPressing", nil)
        return
    end
    lastDown.Completed:Once(function()
        local lastUp: Tween? = nil
        for _, part in parts do
            lastUp = tweenPartY(part, originals[part], pressSeconds * 2)
        end
        if lastUp ~= nil then
            lastUp.Completed:Once(function()
                tile:SetAttribute("KsPressing", nil)
            end)
        end
    end)
end

local function watchCharacter(character: Model)
    local root = character:WaitForChild("HumanoidRootPart", 10)
    if root == nil or not root:IsA("BasePart") then
        return
    end

    local sound = Instance.new("Sound")
    sound.Name = "KeystepSound"
    sound.RollOffMaxDistance = Config.SOUND_FLOOR.MaxHearDistance
    sound.RollOffMinDistance = 8
    sound.Volume = 0.55
    sound.Parent = root

    -- Low "thock" layered under the bright top note (ASMR body)
    local layerSound = Instance.new("Sound")
    layerSound.Name = "KeystepLayer"
    layerSound.RollOffMaxDistance = Config.SOUND_FLOOR.MaxHearDistance
    layerSound.RollOffMinDistance = 8
    layerSound.Volume = 0.35
    layerSound.Parent = root

    local rayParams = RaycastParams.new()
    rayParams.FilterType = Enum.RaycastFilterType.Exclude
    rayParams.FilterDescendantsInstances = { character }

    local lastTile: BasePart? = nil

    local connection: RBXScriptConnection
    connection = RunService.Heartbeat:Connect(function()
        if character.Parent == nil then
            connection:Disconnect()
            return
        end

        -- Cull characters too far from the camera to be heard or seen pressing
        local camera = Workspace.CurrentCamera
        if camera ~= nil then
            local distance = (root.Position - camera.CFrame.Position).Magnitude
            if distance > Config.SOUND_FLOOR.MaxHearDistance then
                return
            end
        end

        -- Must actually be walking (replicated physics; never trusted for gameplay)
        local velocity = root.AssemblyLinearVelocity
        local horizontalSpeed = Vector3.new(velocity.X, 0, velocity.Z).Magnitude
        if horizontalSpeed < Config.SOUND_FLOOR.MinStepSpeed then
            return
        end

        -- What is underfoot? Only keyboard tiles react.
        local result =
            Workspace:Raycast(root.Position, Vector3.new(0, -Config.SOUND_FLOOR.GroundRayLength, 0), rayParams)
        local hit = if result then result.Instance else nil
        local tile = if hit then resolveTile(hit) else nil
        if tile == nil then
            lastTile = nil -- stepping off the keyboard resets the trigger
            return
        end

        -- Each NEW tile crossed: the cap sinks, and plays the walker's
        -- equipped sound (silent press if nothing is equipped)
        if tile ~= lastTile then
            lastTile = tile
            pressTile(tile :: BasePart)

            local keyId = character:GetAttribute(ATTRIBUTE_NAME)
            local keyDef = if typeof(keyId) == "string" then Config.SOUNDS[keyId] else nil
            if keyDef ~= nil then
                sound.SoundId = keyDef.soundAssetId
                sound.PlaybackSpeed = keyDef.soundPitch or 1 -- deterministic, no random jitter
                sound:Play()
                if keyDef.layerAssetId ~= nil then
                    layerSound.SoundId = keyDef.layerAssetId :: string
                    layerSound.PlaybackSpeed = keyDef.layerPitch or 1
                    layerSound:Play()
                end
            end
        end
    end)
end

local function watchPlayer(player: Player)
    if player.Character ~= nil then
        task.spawn(watchCharacter, player.Character :: Model)
    end
    player.CharacterAdded:Connect(function(character)
        task.spawn(watchCharacter, character)
    end)
end

function SoundFloor.Start()
    for _, player in Players:GetPlayers() do
        watchPlayer(player)
    end
    Players.PlayerAdded:Connect(watchPlayer)
end

return SoundFloor
