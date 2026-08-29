--!strict
-- Player data service. SOLE owner of persistence: no other module may touch
-- DataStores or ProfileStore. Everything goes through profile.Data in memory,
-- ProfileStore autosaves and session-locks (one server owns a profile at a time).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Config = require(ReplicatedStorage.Shared.Config)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Types = require(ReplicatedStorage.Shared.Types)

local ProfileStore = require(ServerScriptService.ServerPackages.ProfileStore) :: any

type ProfileData = Types.ProfileData
type ProfileSnapshot = Types.ProfileSnapshot

local CURRENT_SCHEMA_VERSION = 1
local SNAPSHOT_REQUEST_COOLDOWN = 1 -- seconds, anti-spam for RequestSnapshot

local TEMPLATE: ProfileData = {
    SchemaVersion = CURRENT_SCHEMA_VERSION,
    Coins = Config.ECONOMY.StartingCoins,
    Rebirths = 0,
    Keys = {},
    EquippedInstanceId = nil,
    RebirthItems = {},
    DiscoveredRecipes = {},
    ProcessedReceipts = {},
    Stats = { KeysBought = 0, KeysStolen = 0, KeysLostToTheft = 0, Fusions = 0 },
}

-- Never edit a deployed migration; append a new numbered one instead.
local MIGRATIONS: { [number]: (data: ProfileData) -> () } = {}

local PlayerStore = ProfileStore.New("PlayerData", TEMPLATE)

local profiles: { [Player]: any } = {}
local loadedCallbacks: { (player: Player, data: ProfileData) -> () } = {}
local releasedCallbacks: { (player: Player) -> () } = {}
-- Run SYNCHRONOUSLY right before a leaving player's session ends, so services
-- can fold volatile state into the profile (e.g. the carried key)
local beforeSaveCallbacks: { (player: Player, data: ProfileData) -> () } = {}
local lastSnapshotRequest: { [number]: number } = {}

local DataService = {}

--------------------------------------------------------------------------------
-- Derived values
--------------------------------------------------------------------------------

function DataService.GetRebirthCost(data: ProfileData): number
    return math.floor(Config.ECONOMY.RebirthCostBase * Config.ECONOMY.RebirthCostGrowth ^ data.Rebirths)
end

function DataService.GetIncomeMultiplier(data: ProfileData): number
    return 1 + data.Rebirths * Config.ECONOMY.RebirthIncomeBonus
end

-- Highest rebirth among online players: drives the server-wide spawn luck
function DataService.GetMaxRebirths(): number
    local best = 0
    for _, profile in profiles do
        local data = profile.Data :: ProfileData
        if data.Rebirths > best then
            best = data.Rebirths
        end
    end
    return best
end

--------------------------------------------------------------------------------
-- Access
--------------------------------------------------------------------------------

-- Returns nil while the profile session is not active; callers must treat nil
-- as "not ready" and refuse the action.
function DataService.GetData(player: Player): ProfileData?
    local profile = profiles[player]
    if profile ~= nil then
        return profile.Data :: ProfileData
    end
    return nil
end

function DataService.IsSessionActive(player: Player): boolean
    return profiles[player] ~= nil
end

-- Schedule an immediate ProfileStore save. Used by MonetizationService so a
-- Robux purchase is persisted before PurchaseGranted is returned.
function DataService.ForceSave(player: Player)
    local profile = profiles[player]
    if profile ~= nil then
        profile:Save()
    end
end

function DataService.OnProfileLoaded(callback: (player: Player, data: ProfileData) -> ())
    table.insert(loadedCallbacks, callback)
end

function DataService.OnProfileReleased(callback: (player: Player) -> ())
    table.insert(releasedCallbacks, callback)
end

-- The callback MUST be synchronous (no yields): it runs between "the player is
-- leaving" and the final save of their profile.
function DataService.OnBeforeSave(callback: (player: Player, data: ProfileData) -> ())
    table.insert(beforeSaveCallbacks, callback)
end

--------------------------------------------------------------------------------
-- Replication (read-only snapshot for the owning client)
--------------------------------------------------------------------------------

local function buildSnapshot(data: ProfileData): ProfileSnapshot
    local keys: { Types.KeyInstance } = {}
    for _, keyInstance in data.Keys do
        table.insert(keys, keyInstance)
    end
    table.sort(keys, function(a, b)
        return a.obtainedAt < b.obtainedAt
    end)

    local items: { string } = {}
    for itemId in data.RebirthItems do
        table.insert(items, itemId)
    end
    table.sort(items)

    local recipes: { string } = {}
    for recipeId in data.DiscoveredRecipes do
        table.insert(recipes, recipeId)
    end
    table.sort(recipes)

    return {
        Coins = data.Coins,
        Rebirths = data.Rebirths,
        RebirthCost = DataService.GetRebirthCost(data),
        IncomeMultiplier = DataService.GetIncomeMultiplier(data),
        EquippedInstanceId = data.EquippedInstanceId,
        Keys = keys,
        RebirthItems = items,
        DiscoveredRecipes = recipes,
    }
end

-- Built-in player list stats (Coins / Rebirths), visible to everyone
local function updateLeaderstats(player: Player, data: ProfileData)
    local leaderstats = player:FindFirstChild("leaderstats")
    if leaderstats == nil then
        leaderstats = Instance.new("Folder")
        leaderstats.Name = "leaderstats"

        local coins = Instance.new("IntValue")
        coins.Name = "Coins"
        coins.Parent = leaderstats

        local rebirths = Instance.new("IntValue")
        rebirths.Name = "Rebirths"
        rebirths.Parent = leaderstats

        leaderstats.Parent = player
    end
    (leaderstats:FindFirstChild("Coins") :: IntValue).Value = data.Coins;
    (leaderstats:FindFirstChild("Rebirths") :: IntValue).Value = data.Rebirths
end

-- Call after every server-side mutation of profile.Data so the UI stays fresh.
function DataService.Replicate(player: Player)
    local data = DataService.GetData(player)
    if data ~= nil then
        updateLeaderstats(player, data)
        Remotes.ProfileChanged:FireClient(player, buildSnapshot(data))
    end
end

--------------------------------------------------------------------------------
-- Session lifecycle
--------------------------------------------------------------------------------

local function runMigrations(data: ProfileData)
    while data.SchemaVersion < CURRENT_SCHEMA_VERSION do
        local migrate = MIGRATIONS[data.SchemaVersion]
        if migrate == nil then
            error(`[DataService] Missing migration from schema v{data.SchemaVersion}`)
        end
        migrate(data)
        data.SchemaVersion += 1
    end
end

local function onPlayerAdded(player: Player)
    local profile = PlayerStore:StartSessionAsync(`Player_{player.UserId}`, {
        Cancel = function()
            return player.Parent ~= Players
        end,
    })

    if profile == nil then
        -- Session locked by another server or DataStores unavailable
        player:Kick("Your data is locked by another session. Please rejoin in a moment.")
        return
    end

    profile:AddUserId(player.UserId) -- GDPR compliance
    profile:Reconcile() -- fill in missing template fields
    runMigrations(profile.Data :: ProfileData)

    profile.OnSessionEnd:Connect(function()
        profiles[player] = nil
        for _, callback in releasedCallbacks do
            task.spawn(callback, player)
        end
        player:Kick("Your data session ended. Please rejoin.")
    end)

    if player.Parent ~= Players then
        profile:EndSession()
        return
    end

    profiles[player] = profile
    for _, callback in loadedCallbacks do
        task.spawn(callback, player, profile.Data :: ProfileData)
    end
    DataService.Replicate(player)
end

local function onPlayerRemoving(player: Player)
    lastSnapshotRequest[player.UserId] = nil
    local profile = profiles[player]
    if profile ~= nil then
        -- Let services fold their volatile state into the profile, then end
        -- the session — ProfileStore performs the final save.
        for _, callback in beforeSaveCallbacks do
            callback(player, profile.Data :: ProfileData)
        end
        profile:EndSession()
    end
end

--------------------------------------------------------------------------------
-- Passive income: every stored key generates coins per tick
--------------------------------------------------------------------------------

local function incomeTick()
    for player, profile in profiles do
        local data = profile.Data :: ProfileData
        local perSecond = 0
        for _, keyInstance in data.Keys do
            local keyDef = Config.SOUNDS[keyInstance.keyId]
            if keyDef ~= nil then
                local rarity = Config.RarityByName[keyDef.rarity]
                perSecond += Config.ECONOMY.IncomePerSecBase * rarity.valueMultiplier * Config.GetMutationMultiplier(
                    keyInstance.mutation
                )
            end
        end
        if perSecond > 0 then
            local earned = perSecond * Config.ECONOMY.IncomeTickSeconds * DataService.GetIncomeMultiplier(data)
            data.Coins += math.floor(earned)
            DataService.Replicate(player)
        end
    end
end

--------------------------------------------------------------------------------
-- Lifecycle
--------------------------------------------------------------------------------

function DataService.Init()
    Players.PlayerAdded:Connect(function(player)
        task.spawn(onPlayerAdded, player)
    end)
    Players.PlayerRemoving:Connect(onPlayerRemoving)
    for _, player in Players:GetPlayers() do
        task.spawn(onPlayerAdded, player)
    end

    -- Server shutdown: run the same save path for every remaining player.
    -- (ProfileStore also guards shutdown internally; this makes it explicit
    -- and runs our OnBeforeSave hooks.)
    game:BindToClose(function()
        for _, player in Players:GetPlayers() do
            onPlayerRemoving(player)
        end
    end)

    -- RequestSnapshot(): no payload. Rate-limited; only re-fires the caller's own snapshot.
    Remotes.RequestSnapshot.OnServerEvent:Connect(function(player)
        local now = os.clock()
        local last = lastSnapshotRequest[player.UserId]
        if last ~= nil and now - last < SNAPSHOT_REQUEST_COOLDOWN then
            return
        end
        lastSnapshotRequest[player.UserId] = now
        DataService.Replicate(player)
    end)
end

function DataService.Start()
    while true do
        task.wait(Config.ECONOMY.IncomeTickSeconds)
        incomeTick()
    end
end

return DataService
