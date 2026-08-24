--!strict
-- Player data service. Sole owner of persistence: no other module may touch
-- DataStores. Fully implemented in Milestone 2 (ProfileStore + session-locking).

local DataService = {}

function DataService.Init()
    print("[DataService] Init")
end

function DataService.Start()
    print("[DataService] Start")
end

return DataService
