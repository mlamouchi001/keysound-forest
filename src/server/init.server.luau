--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config")) :: any

print(`[KeysoundForest] Server started — {#Config.Rarities} rarities loaded`)
