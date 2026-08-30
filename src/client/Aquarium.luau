--!strict
-- Client-only aquarium fish: small schools swimming in the water flanking
-- each base's underground glass corridor. Pure visuals — nothing gameplay
-- related, nothing replicated.

local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local FISH_PER_SIDE = 4
local SWIM_HALF_LENGTH = 24 -- z amplitude inside the 62-stud water strips
local FISH_COLORS = {
    Color3.fromRGB(255, 140, 60), -- clownfish orange
    Color3.fromRGB(90, 180, 255), -- blue tang
    Color3.fromRGB(255, 210, 80), -- yellow
    Color3.fromRGB(200, 120, 220), -- violet
    Color3.fromRGB(120, 230, 170), -- green
}

type Fish = {
    body: BasePart,
    tail: BasePart,
    baseFloor: BasePart,
    sideX: number,
    depth: number,
    speed: number,
    phase: number,
    wander: number,
}

local Aquarium = {}

local fishes: { Fish } = {}
local handledBases: { [Instance]: boolean } = {}

local function makeFishPart(size: Vector3, color: Color3): BasePart
    local part = Instance.new("Part")
    part.Shape = Enum.PartType.Ball
    part.Size = size
    part.Color = color
    part.Material = Enum.Material.SmoothPlastic
    part.Anchored = true
    part.CanCollide = false
    part.CastShadow = false
    part.Parent = Workspace
    return part
end

local function spawnFishForBase(baseModel: Model)
    if handledBases[baseModel] then
        return
    end
    local floor = baseModel:FindFirstChild("Floor")
    if floor == nil or not floor:IsA("BasePart") then
        return
    end
    handledBases[baseModel] = true

    local rng = Random.new(baseModel.Name:len() + math.floor(floor.Position.X))
    for _, sideX in { -30.4, -1.8 } do -- centers of the two water strips
        for _ = 1, FISH_PER_SIDE do
            local color = FISH_COLORS[rng:NextInteger(1, #FISH_COLORS)]
            local scale = rng:NextNumber(0.7, 1.3)
            local body = makeFishPart(Vector3.new(1.8, 0.8, 0.6) * scale, color)
            local tail = makeFishPart(Vector3.new(0.6, 0.7, 0.2) * scale, color:Lerp(Color3.new(0, 0, 0), 0.2))
            table.insert(fishes, {
                body = body,
                tail = tail,
                baseFloor = floor,
                sideX = sideX + rng:NextNumber(-2.2, 2.2),
                depth = rng:NextNumber(-14, -4),
                speed = rng:NextNumber(0.15, 0.35),
                phase = rng:NextNumber(0, 2 * math.pi),
                wander = rng:NextNumber(0.5, 1.4),
            })
        end
    end
end

local function scanBases()
    local basesFolder = Workspace:FindFirstChild("Bases")
    if basesFolder == nil then
        return
    end
    for _, child in basesFolder:GetChildren() do
        if child:IsA("Model") then
            spawnFishForBase(child)
        end
    end
end

function Aquarium.Start()
    task.spawn(function()
        while true do
            scanBases()
            task.wait(5)
        end
    end)

    RunService.Heartbeat:Connect(function()
        local now = os.clock()
        local camera = Workspace.CurrentCamera
        local cameraPosition = if camera then camera.CFrame.Position else Vector3.zero
        for _, fish in fishes do
            if fish.baseFloor.Parent == nil then
                continue
            end
            local cf = fish.baseFloor.CFrame
            -- Skip far-away schools entirely (cheap distance cull)
            if (cf.Position - cameraPosition).Magnitude > 220 then
                continue
            end
            -- Back-and-forth swim along the strip + gentle bobbing/weaving
            local along = math.sin(now * fish.speed + fish.phase) * SWIM_HALF_LENGTH
            local forward = math.cos(now * fish.speed + fish.phase) -- travel direction sign
            local bob = math.sin(now * 0.8 + fish.phase * 2) * 1.6
            local weave = math.sin(now * 1.3 + fish.phase * 3) * fish.wander
            local relPosition = Vector3.new(fish.sideX + weave, fish.depth + bob, 1 + along)
            local worldPosition = cf:PointToWorldSpace(relPosition)
            local travel = cf:VectorToWorldSpace(Vector3.new(0, 0, if forward >= 0 then 1 else -1))
            -- Body faces its travel direction (fish length is local X)
            local look = CFrame.lookAt(worldPosition, worldPosition + travel) * CFrame.Angles(0, math.rad(90), 0)
            fish.body.CFrame = look
            -- Tail trails behind, flapping
            local flap = math.sin(now * 6 + fish.phase) * 0.35
            fish.tail.CFrame = look * CFrame.new(-fish.body.Size.X / 2 - 0.2, 0, 0) * CFrame.Angles(0, flap, 0)
        end
    end)
end

return Aquarium
