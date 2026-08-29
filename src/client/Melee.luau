--!strict
-- Melee shortcut: the real weapon is the "Batte" Tool in the backpack
-- (click while equipped — ToolService). The F key stays as a quick shortcut;
-- either path only sends a request, the server picks the target and validates
-- range and cooldown.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Remotes = require(Shared:WaitForChild("Remotes"))

local Melee = {}

function Melee.Start()
    -- Local debounce for feel only; the server enforces the real cooldown
    local lastSent = 0
    local function sendHit()
        local now = os.clock()
        if now - lastSent < Config.MELEE.Cooldown then
            return
        end
        lastSent = now
        Remotes.MeleeHit:FireServer()

        -- Local swing feedback (never replicated by the client)
        local character = Players.LocalPlayer.Character
        local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
        if root ~= nil and root:IsA("BasePart") then
            local swing = Instance.new("Sound")
            swing.SoundId = Config.MELEE.SwingSoundId
            swing.PlaybackSpeed = Config.MELEE.SwingPitch
            swing.Volume = 0.6
            swing.Parent = root
            swing:Play()
            swing.Ended:Once(function()
                swing:Destroy()
            end)
        end
    end

    local function batEquipped(): boolean
        local character = Players.LocalPlayer.Character
        local tool = if character then character:FindFirstChildOfClass("Tool") else nil
        return tool ~= nil and tool.Name == "Batte"
    end

    UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessed: boolean)
        if gameProcessed then
            return
        end
        if input.KeyCode == Enum.KeyCode.F then
            sendHit()
            return
        end
        -- Tap/click ANYWHERE on the screen swings the bat while it is equipped
        -- (works on mobile; taps on UI are gameProcessed and ignored)
        local isTapOrClick = input.UserInputType == Enum.UserInputType.MouseButton1
            or input.UserInputType == Enum.UserInputType.Touch
        if isTapOrClick and batEquipped() then
            sendHit()
        end
    end)
end

return Melee
