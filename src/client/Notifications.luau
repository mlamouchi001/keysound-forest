--!strict
-- Toast notifications from the server (Remotes.Notify) with a small UI sound
-- per kind. Sound asset ids are placeholders — see TODO.md.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Remotes = require(Shared:WaitForChild("Remotes"))
local Types = require(Shared:WaitForChild("Types"))

local TOAST_SECONDS = 3
local MAX_TOASTS = 4

-- Placeholder UI sounds, replace after uploading (TODO.md)
local UI_SOUND_IDS: { [string]: string } = {
    Success = "rbxassetid://0",
    Error = "rbxassetid://0",
    Theft = "rbxassetid://0",
    Info = "rbxassetid://0",
}

local KIND_COLORS: { [string]: Color3 } = {
    Success = Color3.fromRGB(90, 200, 120),
    Error = Color3.fromRGB(230, 90, 90),
    Theft = Color3.fromRGB(255, 160, 60),
    Info = Color3.fromRGB(230, 230, 230),
}

local Notifications = {}

function Notifications.Start()
    local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")

    local screenGui = Instance.new("ScreenGui")
    screenGui.Name = "Notifications"
    screenGui.ResetOnSpawn = false
    screenGui.Parent = playerGui

    local container = Instance.new("Frame")
    container.Size = UDim2.fromOffset(340, 220)
    container.Position = UDim2.new(0.5, -170, 0, 56)
    container.BackgroundTransparency = 1
    container.Parent = screenGui

    local layout = Instance.new("UIListLayout")
    layout.Padding = UDim.new(0, 6)
    layout.SortOrder = Enum.SortOrder.LayoutOrder
    layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
    layout.Parent = container

    local toastCounter = 0

    Remotes.Notify.OnClientEvent:Connect(function(payload: Types.NotifyPayload)
        if typeof(payload) ~= "table" or typeof(payload.message) ~= "string" then
            return
        end
        toastCounter += 1

        -- Cap the stack: drop the oldest toast
        local frames = {}
        for _, child in container:GetChildren() do
            if child:IsA("TextLabel") then
                table.insert(frames, child)
            end
        end
        if #frames >= MAX_TOASTS then
            table.sort(frames, function(a, b)
                return a.LayoutOrder < b.LayoutOrder
            end)
            frames[1]:Destroy()
        end

        local toast = Instance.new("TextLabel")
        toast.Size = UDim2.new(1, 0, 0, 44)
        toast.LayoutOrder = toastCounter
        toast.BackgroundColor3 = Color3.fromRGB(25, 25, 32)
        toast.BackgroundTransparency = 0.15
        toast.TextScaled = true
        toast.Font = Enum.Font.GothamMedium
        toast.TextColor3 = KIND_COLORS[payload.kind] or KIND_COLORS.Info
        toast.Text = payload.message
        local corner = Instance.new("UICorner")
        corner.CornerRadius = UDim.new(0, 10)
        corner.Parent = toast
        toast.Parent = container

        local soundId = UI_SOUND_IDS[payload.kind]
        if soundId ~= nil then
            local sound = Instance.new("Sound")
            sound.SoundId = soundId
            sound.Volume = 0.5
            sound.Parent = SoundService
            sound:Play()
            sound.Ended:Once(function()
                sound:Destroy()
            end)
        end

        task.delay(TOAST_SECONDS, function()
            if toast.Parent ~= nil then
                local tween =
                    TweenService:Create(toast, TweenInfo.new(0.4), { TextTransparency = 1, BackgroundTransparency = 1 })
                tween:Play()
                tween.Completed:Once(function()
                    toast:Destroy()
                end)
            end
        end)
    end)
end

return Notifications
