--!strict
-- Melee input: a large "Hit" button (mobile-first) plus the F key. Only sends
-- the request — the server picks the target and validates range and cooldown.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Remotes = require(Shared:WaitForChild("Remotes"))

local Melee = {}

function Melee.Start()
    local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")

    local screenGui = Instance.new("ScreenGui")
    screenGui.Name = "MeleeUI"
    screenGui.ResetOnSpawn = false
    screenGui.Parent = playerGui

    local button = Instance.new("TextButton")
    button.Size = UDim2.fromOffset(110, 52)
    button.Position = UDim2.new(1, -122, 0.5, 60)
    button.Text = "👊 Hit (F)"
    button.TextScaled = true
    button.Font = Enum.Font.GothamBold
    button.TextColor3 = Color3.fromRGB(255, 255, 255)
    button.BackgroundColor3 = Color3.fromRGB(200, 90, 60)
    local corner = Instance.new("UICorner")
    corner.CornerRadius = UDim.new(0, 12)
    corner.Parent = button
    button.Parent = screenGui

    -- Local debounce for UI feel only; the server enforces the real cooldown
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

    button.Activated:Connect(sendHit)
    UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessed: boolean)
        if not gameProcessed and input.KeyCode == Enum.KeyCode.F then
            sendHit()
        end
    end)
end

return Melee
