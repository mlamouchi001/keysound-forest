--!strict
-- Server entry point. Boots every service in a deterministic order:
-- all Init() calls first (synchronous, no yielding allowed), then all Start().
-- DataService MUST come first: everything else depends on player profiles.

local SERVICE_ORDER = {
    "DataService",
    "MapService",
    "CarryService",
    "BaseService",
    "KeySpawnService",
    "SoundFloorService",
    "CauldronService",
    "RebirthService",
    "ToolService",
    "ShopService",
    "MonetizationService",
}

type Service = {
    Init: (() -> ())?,
    Start: (() -> ())?,
}

local services: { { name: string, service: Service } } = {}

for _, name in SERVICE_ORDER do
    local moduleInstance = script.Services:FindFirstChild(name)
    if moduleInstance == nil then
        error(`[KeysoundForest] Missing service module: {name}`)
    end
    local service = require(moduleInstance) :: Service
    table.insert(services, { name = name, service = service })
end

for _, entry in services do
    if entry.service.Init then
        entry.service.Init()
    end
end

for _, entry in services do
    if entry.service.Start then
        task.spawn(entry.service.Start :: () -> ())
    end
end

print(`[KeysoundForest] Server started — {#services} services running`)
