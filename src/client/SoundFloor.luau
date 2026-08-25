--!strict
-- The signature mechanic: every footstep plays the walker's equipped key sound.
-- Fully local playback for ALL characters (self and others), driven by the
-- replicated "EquippedKeyId" character attribute and server-replicated physics.
-- Distance attenuation comes from 3D sounds parented to the character.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))

local ATTRIBUTE_NAME = "EquippedKeyId"

local rng = Random.new()

local SoundFloor = {}

local function watchCharacter(character: Model)
    local root = character:WaitForChild("HumanoidRootPart", 10)
    if root == nil or not root:IsA("BasePart") then
        return
    end

    local sound = Instance.new("Sound")
    sound.Name = "KeystepSound"
    sound.RollOffMaxDistance = Config.SOUND_FLOOR.MaxHearDistance
    sound.RollOffMinDistance = 8
    sound.Volume = 0.6
    sound.Parent = root

    local stepTimer = Config.SOUND_FLOOR.StepIntervalSeconds

    local connection: RBXScriptConnection
    connection = RunService.Heartbeat:Connect(function(deltaTime: number)
        if character.Parent == nil then
            connection:Disconnect()
            return
        end

        local keyId = character:GetAttribute(ATTRIBUTE_NAME)
        if typeof(keyId) ~= "string" then
            return
        end
        local keyDef = Config.SOUNDS[keyId]
        if keyDef == nil then
            return
        end

        -- Cull characters too far from the camera to be heard
        local camera = Workspace.CurrentCamera
        if camera ~= nil then
            local distance = (root.Position - camera.CFrame.Position).Magnitude
            if distance > Config.SOUND_FLOOR.MaxHearDistance then
                return
            end
        end

        -- Grounded, walking? (replicated physics; never trusted for gameplay)
        local velocity = root.AssemblyLinearVelocity
        local horizontalSpeed = Vector3.new(velocity.X, 0, velocity.Z).Magnitude
        local falling = math.abs(velocity.Y) > 12
        if horizontalSpeed < Config.SOUND_FLOOR.MinStepSpeed or falling then
            stepTimer = Config.SOUND_FLOOR.StepIntervalSeconds * 0.5
            return
        end

        -- Faster movement = faster step cadence
        stepTimer -= deltaTime * (horizontalSpeed / Config.SOUND_FLOOR.BaseWalkSpeed)
        if stepTimer <= 0 then
            stepTimer = Config.SOUND_FLOOR.StepIntervalSeconds
            sound.SoundId = keyDef.soundAssetId
            sound.PlaybackSpeed = (keyDef.soundPitch or 1) * rng:NextNumber(0.95, 1.05)
            sound:Play()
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
