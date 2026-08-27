--!strict
-- ASMR ambience: loops through the Config.AMBIENT playlist in shuffled order,
-- client-side only. Placeholder ids ("rbxassetid://0") are skipped — the module
-- stays silent until real tracks are pasted into Config (see TODO.md).

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))

local TRACK_GAP_SECONDS = 2 -- short breath between tracks

local rng = Random.new()

local Ambience = {}

local function shuffled(source: { string }): { string }
    local copy = table.clone(source)
    for index = #copy, 2, -1 do
        local swap = rng:NextInteger(1, index)
        copy[index], copy[swap] = copy[swap], copy[index]
    end
    return copy
end

function Ambience.Start()
    local tracks: { string } = {}
    for _, assetId in Config.AMBIENT.Tracks do
        if assetId ~= "rbxassetid://0" then
            table.insert(tracks, assetId)
        end
    end
    if #tracks == 0 then
        return -- no real tracks yet
    end

    local sound = Instance.new("Sound")
    sound.Name = "AmbienceTrack"
    sound.Volume = Config.AMBIENT.Volume
    sound.Parent = SoundService

    task.spawn(function()
        while true do
            for _, assetId in shuffled(tracks) do
                sound.SoundId = assetId
                sound:Play()
                sound.Ended:Wait()
                task.wait(TRACK_GAP_SECONDS)
            end
        end
    end)
end

return Ambience
