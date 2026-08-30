--!strict
-- Client-side barrier rendering:
--  * lets the LOCAL player walk through their OWN barrier (local CanCollide
--    change — own-character physics is client-authoritative). Server security
--    never relies on this: theft is re-validated server-side.
--  * shows a timer billboard above every base (closed time / cooldown),
--    computed from replicated attributes + the synchronized server clock.

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local localPlayer = Players.LocalPlayer

local Barrier = {}

local function isOwnBase(baseModel: Model): boolean
    return baseModel:GetAttribute("OwnerUserId") == localPlayer.UserId
end

-- The owner walks through their own barrier DOOR (local physics only); the
-- solid enclosure walls stay solid for everyone — you enter through the gate.
-- The owner also sees their own lasers faded, signalling they can pass.
local function applyLocalCollision(baseModel: Model)
    local door = baseModel:FindFirstChild("BarrierDoor")
    local own = isOwnBase(baseModel)
    if door ~= nil and door:IsA("BasePart") and own then
        door.CanCollide = false
    end
    local lasersFolder = baseModel:FindFirstChild("Lasers")
    if lasersFolder ~= nil then
        for _, laser in lasersFolder:GetChildren() do
            if laser:IsA("BasePart") then
                laser.LocalTransparencyModifier = if own then 0.6 else 0
            end
        end
    end
end

local function makeTimerBillboard(baseModel: Model): TextLabel
    -- Big sign above the gate arch; falls back to the lever on custom maps
    local lever = baseModel:WaitForChild("SignAnchor", 10) or baseModel:FindFirstChild("BarrierLever")

    local billboard = Instance.new("BillboardGui")
    billboard.Name = "BarrierTimer"
    billboard.Size = UDim2.fromOffset(240, 56)
    billboard.StudsOffsetWorldSpace = Vector3.new(0, 2, 0)
    billboard.AlwaysOnTop = true
    billboard.MaxDistance = 200

    local label = Instance.new("TextLabel")
    label.Size = UDim2.fromScale(1, 1)
    label.BackgroundTransparency = 1
    label.TextScaled = true
    label.Font = Enum.Font.GothamBold
    label.TextColor3 = Color3.fromRGB(255, 255, 255)
    label.TextStrokeTransparency = 0.4
    label.Text = ""
    label.Parent = billboard

    if lever ~= nil then
        billboard.Adornee = lever :: Instance
        billboard.Parent = lever
    end
    return label
end

local function watchBase(baseModel: Model)
    local label = makeTimerBillboard(baseModel)

    baseModel:GetAttributeChangedSignal("OwnerUserId"):Connect(function()
        applyLocalCollision(baseModel)
    end)
    -- When the server flips wall collision, re-apply the local override
    baseModel:GetAttributeChangedSignal("BarrierClosedUntil"):Connect(function()
        task.defer(applyLocalCollision, baseModel)
    end)
    applyLocalCollision(baseModel)

    task.spawn(function()
        while baseModel.Parent ~= nil do
            local now = Workspace:GetServerTimeNow()
            local closedUntil = baseModel:GetAttribute("BarrierClosedUntil")
            local cooldownUntil = baseModel:GetAttribute("BarrierCooldownUntil")
            local ownerName = baseModel:GetAttribute("OwnerName")

            local baseValue = baseModel:GetAttribute("BaseValue")
            local valueSuffix = if typeof(baseValue) == "number" then ` · 💰{baseValue}` else ""

            -- The owner's name leads the sign in EVERY state
            local namePrefix = if typeof(ownerName) == "string" then `Base de {ownerName}` else nil
            if namePrefix == nil then
                label.Text = ""
            elseif typeof(closedUntil) == "number" and now < closedUntil then
                label.Text = `{namePrefix} · 🔒 {math.ceil(closedUntil - now)}s{valueSuffix}`
                label.TextColor3 = Color3.fromRGB(120, 200, 255)
            elseif typeof(cooldownUntil) == "number" and now < cooldownUntil then
                label.Text = `{namePrefix} · ⏳ {math.ceil(cooldownUntil - now)}s{valueSuffix}`
                label.TextColor3 = Color3.fromRGB(255, 200, 120)
            else
                label.Text = `{namePrefix}{valueSuffix}`
                label.TextColor3 = Color3.fromRGB(255, 255, 255)
            end
            task.wait(0.25)
        end
    end)
end

function Barrier.Start()
    local basesFolder = Workspace:WaitForChild("Bases")
    for _, child in basesFolder:GetChildren() do
        if child:IsA("Model") then
            watchBase(child)
        end
    end
    basesFolder.ChildAdded:Connect(function(child)
        if child:IsA("Model") then
            watchBase(child)
        end
    end)
end

return Barrier
