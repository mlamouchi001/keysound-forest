--!strict
-- Deterministic, seeded scatter of base plots: random positions and slightly
-- randomized facing (roughly toward the map center), never symmetric. Shared
-- by BaseService (builds the bases) and MapService (keeps decor away from
-- them), so both always agree on where the bases are.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)

local MAX_ATTEMPTS = 800

local BaseLayout = {}

local cached: { CFrame }? = nil

function BaseLayout.GetCFrames(): { CFrame }
    if cached ~= nil then
        return cached :: { CFrame }
    end

    local rng = Random.new(Config.MAP.Seed + 7)
    local positions: { Vector3 } = {}
    local cframes: { CFrame } = {}
    local attempts = 0

    while #cframes < Config.BASES.Count and attempts < MAX_ATTEMPTS do
        attempts += 1
        local angle = rng:NextNumber(0, 2 * math.pi)
        local radius = rng:NextNumber(Config.BASES.MinRadius, Config.BASES.MaxRadius)
        local position = Vector3.new(math.cos(angle) * radius, 0.5, math.sin(angle) * radius)

        local farEnough = true
        for _, other in positions do
            if (position - other).Magnitude < Config.BASES.MinSpacing then
                farEnough = false
                break
            end
        end
        if farEnough then
            table.insert(positions, position)
            -- Gate faces the map center, snapped to the nearest 90°: base
            -- footprints stay axis-aligned so the floor keycaps can be CUT
            -- into clean rectangular pieces along their edges (MapService)
            local yaw = math.atan2(position.X, position.Z)
            local snappedYaw = math.round(yaw / (math.pi / 2)) * (math.pi / 2)
            local cframe = CFrame.new(position) * CFrame.Angles(0, snappedYaw, 0)
            table.insert(cframes, cframe)
        end
    end

    cached = cframes
    return cframes
end

-- Where a base's claim square sits: centered in front of the gate, just past
-- the walls (must match BaseService's zone construction)
function BaseLayout.ClaimZoneCFrame(baseCFrame: CFrame): CFrame
    local offset = Config.BASES.FootprintZ / 2 + Config.BASES.ClaimZoneSize / 2 + 2
    return baseCFrame * CFrame.new(0, 0, -offset)
end

-- True when a world position lands inside any base's claim square (+margin);
-- used to keep floor tiles and key spawns out of the zones
function BaseLayout.IsInAnyClaimZone(position: Vector3, margin: number): boolean
    local half = Config.BASES.ClaimZoneSize / 2 + margin
    for _, baseCFrame in BaseLayout.GetCFrames() do
        local offset = BaseLayout.ClaimZoneCFrame(baseCFrame):PointToObjectSpace(position)
        if math.abs(offset.X) <= half and math.abs(offset.Z) <= half then
            return true
        end
    end
    return false
end

return BaseLayout
