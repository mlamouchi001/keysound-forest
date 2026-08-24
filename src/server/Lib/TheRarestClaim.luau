--!strict
-- Global cross-server uniqueness for TheRarest. There can only ever be ONE copy
-- in the whole game, across all servers.
--
-- Authority: a DataStore record written with an atomic set-if-absent
-- (UpdateAsync). MemoryStore is only a fast negative cache in front of it.
-- Every API failure fails CLOSED (treated as "already claimed") so an outage
-- can never mint a second copy.

local DataStoreService = game:GetService("DataStoreService")
local MemoryStoreService = game:GetService("MemoryStoreService")

local DATASTORE_NAME = "TheRarestV1"
local CLAIM_KEY = "claim"
local MEMORY_MAP_NAME = "TheRarestV1"
local MEMORY_TTL_SECONDS = 45 * 24 * 60 * 60 -- MemoryStore maximum expiration

local TheRarestClaim = {}

local function getStore(): DataStore
    return DataStoreService:GetDataStore(DATASTORE_NAME)
end

local function getMap(): MemoryStoreSortedMap
    return MemoryStoreService:GetSortedMap(MEMORY_MAP_NAME)
end

-- Fast check. Fails closed: any uncertainty reads as "claimed".
function TheRarestClaim.IsClaimed(): boolean
    local cacheOk, cached = pcall(function()
        return getMap():GetAsync(CLAIM_KEY)
    end)
    if cacheOk and cached ~= nil then
        return true
    end

    local storeOk, record = pcall(function()
        return getStore():GetAsync(CLAIM_KEY)
    end)
    if not storeOk then
        return true -- fail closed
    end
    return record ~= nil
end

-- Atomically claim the single global copy. Returns true only if THIS call
-- performed the claim. DataStore UpdateAsync is atomic across servers: two
-- concurrent claims can never both succeed.
function TheRarestClaim.TryClaim(): boolean
    if TheRarestClaim.IsClaimed() then
        return false
    end

    local claimedByUs = false
    local ok = pcall(function()
        getStore():UpdateAsync(CLAIM_KEY, function(current: any)
            if current == nil then
                claimedByUs = true
                return { placeId = game.PlaceId, jobId = game.JobId, at = os.time() }
            end
            claimedByUs = false
            return nil -- cancel the write, another server owns the claim
        end)
    end)
    if not ok then
        return false -- fail closed
    end

    if claimedByUs then
        -- Best-effort cache marker so other servers skip the DataStore read
        pcall(function()
            getMap():SetAsync(CLAIM_KEY, true, MEMORY_TTL_SECONDS)
        end)
    end
    return claimedByUs
end

-- Release the claim ONLY when the unique copy is destroyed (unsold despawn, or
-- its carrier left the server before banking it). While the copy sits in a
-- player's profile the claim must stay held forever.
function TheRarestClaim.Release()
    pcall(function()
        getStore():RemoveAsync(CLAIM_KEY)
    end)
    pcall(function()
        getMap():RemoveAsync(CLAIM_KEY)
    end)
end

return TheRarestClaim
