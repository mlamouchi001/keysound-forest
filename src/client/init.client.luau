--!strict
-- Client entry point. Requires every client module in a deterministic order and
-- runs their Start() concurrently. Client code renders and requests — it never
-- decides gameplay outcomes.

local MODULE_ORDER = {
    "ClientState",
    "Ambience",
    "Barrier",
    "SoundFloor",
    "CarryPose",
    "InventoryUI",
    "RebirthEffects",
    "Melee",
    "HUD",
    "ShopUI",
    "RebirthUI",
    "RobuxShopUI",
    "MemeSoundsUI",
    "CauldronUI",
    "Notifications",
}

type ClientModule = {
    Start: (() -> ())?,
}

for _, name in MODULE_ORDER do
    local moduleInstance = script:WaitForChild(name)
    local clientModule = require(moduleInstance) :: ClientModule
    if clientModule.Start then
        task.spawn(clientModule.Start :: () -> ())
    end
end

print(`[KeysoundForest] Client started — {#MODULE_ORDER} modules running`)
