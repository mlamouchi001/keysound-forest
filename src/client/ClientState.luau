--!strict
-- Client-side cache of the read-only profile snapshot replicated by the server.
-- UI modules subscribe to Changed instead of talking to remotes themselves.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Remotes = require(Shared:WaitForChild("Remotes"))
local Types = require(Shared:WaitForChild("Types"))

local changedEvent = Instance.new("BindableEvent")

local ClientState = {}
ClientState.Snapshot = nil :: Types.ProfileSnapshot?
ClientState.Changed = changedEvent.Event

function ClientState.Start()
    Remotes.ProfileChanged.OnClientEvent:Connect(function(snapshot: Types.ProfileSnapshot)
        ClientState.Snapshot = snapshot
        changedEvent:Fire(snapshot)
    end)
    Remotes.RequestSnapshot:FireServer()
end

return ClientState
