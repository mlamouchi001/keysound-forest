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
local FLOOR_PLATE_NAME = "FloorTop" -- raised top plate, child of the cap

local SoundFloor = {}

-- Keypress animation: the cap sinks underfoot then springs back. Local-only
-- (each client animates what it sees); guarded so overlapping walkers don't
-- fight over the same cap.
local function pressTile(tile: BasePart)
    if tile:GetAttribute("KsPressing") == true then
        return
    end
    tile:SetAttribute("KsPressing", true)

    -- The cap and its raised top plate sink together
    local parts: { BasePart } = { tile }
    local plate = tile:FindFirstChild(FLOOR_PLATE_NAME)
    if plate ~= nil and plate:IsA("BasePart") then
        table.insert(parts, plate)
    end

    local downInfo = TweenInfo.new(Config.MAP.KEYFLOOR.PressSeconds, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
    local upInfo = TweenInfo.new(Config.MAP.KEYFLOOR.PressSeconds * 2, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

    for index, part in parts do
        local originalY = part:GetAttribute("KsOriginalY")
        if typeof(originalY) ~= "number" then
            originalY = part.Position.Y
            part:SetAttribute("KsOriginalY", originalY)
        end
        local basePosition = Vector3.new(part.Position.X, originalY :: number, part.Position.Z)
        local pressedPosition = basePosition - Vector3.new(0, Config.MAP.KEYFLOOR.PressDepth, 0)

        local down = TweenService:Create(part, downInfo, { Position = pressedPosition })
        local up = TweenService:Create(part, upInfo, { Position = basePosition })
        down.Completed:Once(function()
            if index == 1 then
                up.Completed:Once(function()
                    tile:SetAttribute("KsPressing", nil)
                end)
            end
            up:Play()
        end)
        down:Play()
    end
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
    -- Skip decorative non-collide parts (the caps' convex FloorDome, foliage):
    -- the ray must land on the walkable FloorCap itself
    rayParams.RespectCanCollide = true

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
        local hit: Instance? = if result then result.Instance else nil
        -- Feet usually land on one of the cap's stacked tiers (top plate,
        -- pyramid steps): resolve any child part to its parent cap
        if hit ~= nil and hit.Name ~= FLOOR_TILE_NAME then
            local parent = hit.Parent
            if parent ~= nil and parent.Name == FLOOR_TILE_NAME then
                hit = parent
            end
        end
        if hit == nil or hit.Name ~= FLOOR_TILE_NAME or not hit:IsA("BasePart") then
            lastTile = nil -- stepping off the keyboard resets the trigger
            return
        end

        -- Each NEW tile crossed: the cap sinks, and plays the walker's
        -- equipped sound (silent press if nothing is equipped)
        if hit ~= lastTile then
            lastTile = hit :: BasePart
            pressTile(hit :: BasePart)

            -- "Pas Troll" pass: a chosen meme track overrides the key sound
            local memeTrackId = character:GetAttribute("MemeTrack")
            local memeTrack = if typeof(memeTrackId) == "string" then Config.MemeTrackById[memeTrackId] else nil
            if memeTrack ~= nil then
                if memeTrack.assetId ~= "rbxassetid://0" then
                    sound.SoundId = memeTrack.assetId
                    sound.PlaybackSpeed = 1
                else
                    sound.SoundId = memeTrack.fallbackId
                    sound.PlaybackSpeed = memeTrack.fallbackPitch
                end
                sound:Play()
            elseif character:GetAttribute(ATTRIBUTE_NAME) ~= Config.MutedEquipId then
                local keyId = character:GetAttribute(ATTRIBUTE_NAME)
                local keyDef = if typeof(keyId) == "string" then Config.SOUNDS[keyId] else nil
                local pitchScale = 1
                if keyDef == nil then
                    -- No key equipped yet: base sound by TILE color — honey
                    -- stretch on yellow keys, chocolate snap on brown keys
                    local family = hit:GetAttribute("ShadeFamily")
                    local default = if typeof(family) == "string"
                        then Config.SOUND_FLOOR.DefaultStepSounds[family]
                        else nil
                    if default ~= nil then
                        keyDef = Config.SOUNDS[default.keyId]
                        pitchScale = default.pitch
                    end
                end
                if keyDef ~= nil then
                    if keyDef.soundAssetId ~= "rbxassetid://0" then
                        -- Uploaded ASMR recording
                        sound.SoundId = keyDef.soundAssetId
                        sound.PlaybackSpeed = (keyDef.soundPitch or 1) * pitchScale
                    else
                        -- Not uploaded yet: engine fallback keeps the game audible
                        sound.SoundId = keyDef.fallbackId or keyDef.soundAssetId
                        sound.PlaybackSpeed = (keyDef.fallbackPitch or 1) * pitchScale
                    end
                    sound:Play()
                    if keyDef.layerAssetId ~= nil then
                        layerSound.SoundId = keyDef.layerAssetId :: string
                        layerSound.PlaybackSpeed = keyDef.layerPitch or 1
                        layerSound:Play()
                    end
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
