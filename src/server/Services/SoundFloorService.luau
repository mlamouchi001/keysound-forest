--!strict
-- Replicates each player's "equipped sound" as a character attribute
-- ("EquippedKeyId"). Clients play footstep sounds LOCALLY from that state —
-- no client ever triggers a sound for another player through a remote.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Remotes = require(ReplicatedStorage.Shared.Remotes)

local DataService = require(script.Parent.DataService)
local MonetizationService = require(script.Parent.MonetizationService)

local ATTRIBUTE_NAME = "EquippedKeyId"
local MEME_ATTRIBUTE = "MemeTrack" -- Troll walking sound ("troll_steps" pass)
local APPLY_TICK_SECONDS = 0.5
local MAX_INSTANCE_ID_LENGTH = 64

-- Session choice of meme walking sound (not persisted)
local memeChoice: { [number]: string } = {}

local SoundFloorService = {}

-- EquipKey(instanceId: string | nil). nil unequips. Validates type, bounds and
-- ownership: the instanceId must be in the caller's own profile.
local function onEquipKey(player: Player, instanceId: unknown)
    local data = DataService.GetData(player)
    if data == nil then
        return
    end

    if instanceId == nil then
        data.EquippedInstanceId = nil
    else
        if typeof(instanceId) ~= "string" or #instanceId > MAX_INSTANCE_ID_LENGTH then
            return
        end
        if instanceId == Config.MutedEquipId then
            -- Deliberate silence: no key sound, no base floor sound
            data.EquippedInstanceId = Config.MutedEquipId
        else
            if data.Keys[instanceId] == nil then
                return -- not owned (hostile or stale request)
            end
            data.EquippedInstanceId = instanceId
        end
    end
    DataService.Replicate(player)
end

-- Reconciles the replicated attribute with the profile. Runs on a short tick so
-- indirect changes (equipped key stolen, respawn, profile load) are picked up
-- without coupling other services to this one.
local function applyEquippedAttributes()
    for _, player in Players:GetPlayers() do
        local character = player.Character
        if character == nil then
            continue
        end
        local data = DataService.GetData(player)
        local keyId: string? = nil
        if data ~= nil and data.EquippedInstanceId ~= nil then
            if data.EquippedInstanceId == Config.MutedEquipId then
                keyId = Config.MutedEquipId -- clients render this as silence
            else
                local keyInstance = data.Keys[data.EquippedInstanceId :: string]
                if keyInstance ~= nil and Config.SOUNDS[keyInstance.keyId] ~= nil then
                    keyId = keyInstance.keyId
                end
            end
        end
        if character:GetAttribute(ATTRIBUTE_NAME) ~= keyId then
            character:SetAttribute(ATTRIBUTE_NAME, keyId)
        end

        -- Troll walking sound overrides the key sound while chosen
        local memeTrack = memeChoice[player.UserId]
        if character:GetAttribute(MEME_ATTRIBUTE) ~= memeTrack then
            character:SetAttribute(MEME_ATTRIBUTE, memeTrack)
        end
    end
end

-- EquipMemeSound(trackId: string | nil). nil reverts to the key sound.
-- Validates: type, track exists, caller owns the "troll_steps" game pass.
local function onEquipMemeSound(player: Player, trackId: unknown)
    if trackId == nil then
        memeChoice[player.UserId] = nil
        Remotes.Notify:FireClient(player, { kind = "Info", message = "Pas Troll désactivés." })
        return
    end
    if typeof(trackId) ~= "string" then
        return
    end
    local track = Config.MemeTrackById[trackId]
    if track == nil then
        return
    end
    if not MonetizationService.OwnsPass(player, "troll_steps") then
        Remotes.Notify:FireClient(player, { kind = "Error", message = "Pass « Pas Troll » requis 💎" })
        return
    end
    memeChoice[player.UserId] = trackId
    Remotes.Notify:FireClient(player, { kind = "Success", message = `Tes pas jouent maintenant : {track.name} 📱` })
end

function SoundFloorService.Init()
    Remotes.EquipKey.OnServerEvent:Connect(onEquipKey)
    Remotes.EquipMemeSound.OnServerEvent:Connect(onEquipMemeSound)

    Players.PlayerRemoving:Connect(function(player)
        memeChoice[player.UserId] = nil
    end)
end

function SoundFloorService.Start()
    while true do
        task.wait(APPLY_TICK_SECONDS)
        applyEquippedAttributes()
    end
end

return SoundFloorService
