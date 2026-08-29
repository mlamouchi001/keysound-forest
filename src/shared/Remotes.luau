--!strict
-- Central declaration of ALL remotes. No remote may be created anywhere else.
-- Every client -> server remote is hostile input: the server handler MUST validate
-- type, bounds, ownership, distance and cooldown before mutating anything.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

-- Client -> Server events
-- EquipKey(instanceId: string)
--   Equip a stored key as the player's sound. Server validates: string type,
--   instanceId owned by the caller's profile. nil/empty payload unequips.
-- CloseBarrier()
--   Close the caller's base barrier. Server validates: caller owns a base,
--   barrier cooldown (Config.BARRIER.Cooldown) elapsed.
-- MeleeHit()
--   Light hit to make a carrier drop their key. No payload: the server picks the
--   nearest carrying player using SERVER positions. Validates: range
--   (Config.MELEE.Range), per-player cooldown (Config.MELEE.Cooldown).
-- DropKey()
--   Voluntarily put the carried key down on the ground at the caller's
--   SERVER-side position. Validates: actually carrying, per-player cooldown.
-- EquipMemeSound(trackId: string | nil)
--   Set the caller's WALKING sound to a troll/meme track (nil reverts to the
--   equipped key's sound). Validates: type, track exists, caller owns the
--   "troll_steps" game pass. Replicated as the "MemeTrack" character
--   attribute; every client renders the footsteps locally.
-- SniperShot(targetUserId: number)
--   Long-range hit. Server validates: number type, caller owns the "sniper"
--   rebirth item, target exists/carries a key, server-side distance
--   (Config.SNIPER.Range), cooldown (Config.SNIPER.Cooldown).
-- UseCape()
--   Temporary invisibility. Server validates: caller owns "cape", cooldown
--   (Config.CAPE.Cooldown). Server sets the replicated invisibility state.
-- BuyRebirthItem(itemId: string)
--   Server validates: string type, itemId exists in Config, rebirth tier reached,
--   not already owned, coins sufficient. Deduction is server-side only.
-- SellKey(instanceId: string)
--   Sell a stored key for coins (rarity basePrice × Config.ECONOMY.SellRatio).
--   Server validates: type, ownership, cooldown; the key is removed BEFORE the
--   coins are credited. Selling TheRarest releases the global claim.
-- FuseRecipe(inputInstanceIds: {string})
--   Free-form fusion: 2-5 stored keys. Server validates: types, count bounds,
--   every instanceId owned by the caller, distance to a machine; the output
--   rarity is computed SERVER-side from the combined value + rebirth cap.
--   Inputs are removed atomically BEFORE the output is created.
-- DoRebirth()
--   Server validates: coins >= current rebirth cost. Resets coins, increments
--   rebirth, unlocks tier recipes.
-- RequestSnapshot()
--   Ask the server to re-fire ProfileChanged (used after client UI boot).
--   Rate-limited server-side.
local EVENT_NAMES = {
    "EquipKey",
    "CloseBarrier",
    "MeleeHit",
    "DropKey",
    "EquipMemeSound",
    "SniperShot",
    "UseCape",
    "BuyRebirthItem",
    "SellKey",
    "FuseRecipe",
    "DoRebirth",
    "RequestSnapshot",
    -- Server -> Client events
    -- ProfileChanged(snapshot: Types.ProfileSnapshot) — read-only UI state.
    "ProfileChanged",
    -- Notify(payload: Types.NotifyPayload) — toasts ("X stole your key Y!").
    "Notify",
}

local folder: Folder
if RunService:IsServer() then
    folder = Instance.new("Folder")
    folder.Name = "Remotes"
    for _, name in EVENT_NAMES do
        local event = Instance.new("RemoteEvent")
        event.Name = name
        event.Parent = folder
    end
    folder.Parent = ReplicatedStorage
else
    folder = ReplicatedStorage:WaitForChild("Remotes") :: Folder
end

local Remotes = {} :: { [string]: RemoteEvent }
for _, name in EVENT_NAMES do
    Remotes[name] = folder:WaitForChild(name) :: RemoteEvent
end

return Remotes
