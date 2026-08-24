--!strict
-- Single source of truth for every gameplay value. No magic numbers anywhere else.
-- The client may READ this table for display; the server always re-validates with
-- its own copy before acting.

local Types = require(script.Parent.Types)

type RarityName = Types.RarityName
type RarityDef = Types.RarityDef
type KeyDef = Types.KeyDef
type RebirthItemDef = Types.RebirthItemDef
type RecipeDef = Types.RecipeDef
type ProductDef = Types.ProductDef

-- Replace with real uploaded audio asset ids (see TODO.md)
local PLACEHOLDER_SOUND_ID = "rbxassetid://0"
-- Replace with real Developer Product ids from the Creator Dashboard (see TODO.md)
local PLACEHOLDER_PRODUCT_ID = 0

local Config = {}

--------------------------------------------------------------------------------
-- Rarities
--------------------------------------------------------------------------------
-- TheRarest: dropWeight is intentionally tiny and every spawn roll that hits it
-- must pass the GLOBAL cross-server uniqueness claim (KeySpawnService); if the
-- claim fails the roll downgrades to Secret. There can only ever be ONE copy.
Config.RARITIES = {
    {
        name = "Common" :: RarityName,
        order = 1,
        dropWeight = 55,
        color = Color3.fromRGB(190, 190, 190),
        basePrice = 25,
        valueMultiplier = 1,
    },
    {
        name = "Uncommon" :: RarityName,
        order = 2,
        dropWeight = 25,
        color = Color3.fromRGB(96, 200, 96),
        basePrice = 75,
        valueMultiplier = 2,
    },
    {
        name = "Rare" :: RarityName,
        order = 3,
        dropWeight = 12,
        color = Color3.fromRGB(70, 130, 240),
        basePrice = 250,
        valueMultiplier = 5,
    },
    {
        name = "Epic" :: RarityName,
        order = 4,
        dropWeight = 5,
        color = Color3.fromRGB(170, 80, 230),
        basePrice = 800,
        valueMultiplier = 12,
    },
    {
        name = "Mythic" :: RarityName,
        order = 5,
        dropWeight = 2,
        color = Color3.fromRGB(240, 80, 80),
        basePrice = 2500,
        valueMultiplier = 30,
    },
    {
        name = "Legendary" :: RarityName,
        order = 6,
        dropWeight = 0.8,
        color = Color3.fromRGB(255, 200, 40),
        basePrice = 8000,
        valueMultiplier = 80,
    },
    {
        name = "Secret" :: RarityName,
        order = 7,
        dropWeight = 0.2,
        color = Color3.fromRGB(30, 30, 30),
        basePrice = 25000,
        valueMultiplier = 250,
    },
    {
        name = "TheRarest" :: RarityName,
        order = 8,
        dropWeight = 0.01,
        color = Color3.fromRGB(255, 105, 220),
        basePrice = 100000,
        valueMultiplier = 1000,
        unique = true,
    },
} :: { RarityDef }

Config.RarityByName = {} :: { [string]: RarityDef }
for _, def in Config.RARITIES do
    Config.RarityByName[def.name] = def
end

--------------------------------------------------------------------------------
-- Key catalog ("SOUNDS"): keyId -> { name, soundAssetId, rarity }
--------------------------------------------------------------------------------
Config.SOUNDS = {
    -- Common
    key_q = { keyId = "key_q", name = "Q Key", soundAssetId = PLACEHOLDER_SOUND_ID, rarity = "Common" :: RarityName },
    key_w = { keyId = "key_w", name = "W Key", soundAssetId = PLACEHOLDER_SOUND_ID, rarity = "Common" :: RarityName },
    key_e = { keyId = "key_e", name = "E Key", soundAssetId = PLACEHOLDER_SOUND_ID, rarity = "Common" :: RarityName },
    key_s = { keyId = "key_s", name = "S Key", soundAssetId = PLACEHOLDER_SOUND_ID, rarity = "Common" :: RarityName },
    -- Uncommon
    key_a = { keyId = "key_a", name = "A Key", soundAssetId = PLACEHOLDER_SOUND_ID, rarity = "Uncommon" :: RarityName },
    key_d = { keyId = "key_d", name = "D Key", soundAssetId = PLACEHOLDER_SOUND_ID, rarity = "Uncommon" :: RarityName },
    key_r = { keyId = "key_r", name = "R Key", soundAssetId = PLACEHOLDER_SOUND_ID, rarity = "Uncommon" :: RarityName },
    -- Rare
    key_shift = {
        keyId = "key_shift",
        name = "Shift Key",
        soundAssetId = PLACEHOLDER_SOUND_ID,
        rarity = "Rare" :: RarityName,
    },
    key_tab = {
        keyId = "key_tab",
        name = "Tab Key",
        soundAssetId = PLACEHOLDER_SOUND_ID,
        rarity = "Rare" :: RarityName,
    },
    -- Epic
    key_enter = {
        keyId = "key_enter",
        name = "Enter Key",
        soundAssetId = PLACEHOLDER_SOUND_ID,
        rarity = "Epic" :: RarityName,
    },
    key_backspace = {
        keyId = "key_backspace",
        name = "Backspace Key",
        soundAssetId = PLACEHOLDER_SOUND_ID,
        rarity = "Epic" :: RarityName,
    },
    -- Mythic
    key_space = {
        keyId = "key_space",
        name = "Spacebar",
        soundAssetId = PLACEHOLDER_SOUND_ID,
        rarity = "Mythic" :: RarityName,
    },
    -- Legendary
    key_escape = {
        keyId = "key_escape",
        name = "Escape Key",
        soundAssetId = PLACEHOLDER_SOUND_ID,
        rarity = "Legendary" :: RarityName,
    },
    -- Secret
    key_any = {
        keyId = "key_any",
        name = "The Any Key",
        soundAssetId = PLACEHOLDER_SOUND_ID,
        rarity = "Secret" :: RarityName,
    },
    -- TheRarest (unique across all servers)
    key_therarest = {
        keyId = "key_therarest",
        name = "The Rarest Key",
        soundAssetId = PLACEHOLDER_SOUND_ID,
        rarity = "TheRarest" :: RarityName,
    },
    -- Fusion-only outputs (never spawn in the forest)
    key_fused_brass = {
        keyId = "key_fused_brass",
        name = "Brass Key",
        soundAssetId = PLACEHOLDER_SOUND_ID,
        rarity = "Rare" :: RarityName,
        fusionOnly = true,
    },
    key_fused_silver = {
        keyId = "key_fused_silver",
        name = "Silver Key",
        soundAssetId = PLACEHOLDER_SOUND_ID,
        rarity = "Epic" :: RarityName,
        fusionOnly = true,
    },
    key_omega = {
        keyId = "key_omega",
        name = "Omega Key",
        soundAssetId = PLACEHOLDER_SOUND_ID,
        rarity = "Legendary" :: RarityName,
        fusionOnly = true,
    },
    key_void = {
        keyId = "key_void",
        name = "Void Key",
        soundAssetId = PLACEHOLDER_SOUND_ID,
        rarity = "Secret" :: RarityName,
        fusionOnly = true,
    },
} :: { [string]: KeyDef }

--------------------------------------------------------------------------------
-- Economy
--------------------------------------------------------------------------------
Config.ECONOMY = {
    StartingCoins = 100,
    -- Each key stored in a base generates: IncomePerSecBase * rarity.valueMultiplier * (1 + Rebirths * RebirthIncomeBonus)
    IncomePerSecBase = 1,
    IncomeTickSeconds = 5,
    RebirthCostBase = 2500,
    RebirthCostGrowth = 2.5,
    RebirthIncomeBonus = 0.5,
}

--------------------------------------------------------------------------------
-- Barrier
--------------------------------------------------------------------------------
Config.BARRIER = {
    CloseDuration = 30, -- seconds the barrier stays closed once triggered
    Cooldown = 80, -- seconds between two closes (server-authoritative)
}

--------------------------------------------------------------------------------
-- Carrying / melee / theft
--------------------------------------------------------------------------------
Config.CARRY = {
    MaxCarried = 1, -- one key in hand at a time
    DropPickupDelay = 1.5, -- seconds a dropped key stays unclaimable after a hit
    DroppedDespawnSeconds = 120, -- dropped keys evaporate back to the forest after this
    PickupPromptRange = 8,
}

Config.MELEE = {
    Range = 9, -- max server-verified distance attacker -> victim
    Cooldown = 1.5,
}

--------------------------------------------------------------------------------
-- Rebirth shop items
--------------------------------------------------------------------------------
Config.REBIRTH_ITEMS = {
    { id = "cape", name = "Invisibility Cape", kind = "Cape", requiredRebirth = 1, price = 1500 },
    { id = "sniper", name = "Key Sniper", kind = "Sniper", requiredRebirth = 2, price = 4000 },
    { id = "xray", name = "X-Ray Goggles", kind = "XRay", requiredRebirth = 3, price = 6000 },
    {
        id = "detector_common",
        name = "Common Detector",
        kind = "Detector",
        detectorRarity = "Common",
        requiredRebirth = 1,
        price = 500,
    },
    {
        id = "detector_uncommon",
        name = "Uncommon Detector",
        kind = "Detector",
        detectorRarity = "Uncommon",
        requiredRebirth = 1,
        price = 1000,
    },
    {
        id = "detector_rare",
        name = "Rare Detector",
        kind = "Detector",
        detectorRarity = "Rare",
        requiredRebirth = 2,
        price = 2500,
    },
    {
        id = "detector_epic",
        name = "Epic Detector",
        kind = "Detector",
        detectorRarity = "Epic",
        requiredRebirth = 3,
        price = 5000,
    },
    {
        id = "detector_mythic",
        name = "Mythic Detector",
        kind = "Detector",
        detectorRarity = "Mythic",
        requiredRebirth = 4,
        price = 10000,
    },
    {
        id = "detector_legendary",
        name = "Legendary Detector",
        kind = "Detector",
        detectorRarity = "Legendary",
        requiredRebirth = 5,
        price = 20000,
    },
    {
        id = "detector_secret",
        name = "Secret Detector",
        kind = "Detector",
        detectorRarity = "Secret",
        requiredRebirth = 6,
        price = 50000,
    },
} :: { RebirthItemDef }

Config.RebirthItemById = {} :: { [string]: RebirthItemDef }
for _, item in Config.REBIRTH_ITEMS do
    Config.RebirthItemById[item.id] = item
end

Config.CAPE = {
    Duration = 15,
    Cooldown = 60,
}

Config.SNIPER = {
    Range = 150,
    Cooldown = 6,
}

--------------------------------------------------------------------------------
-- Cauldron recipes (unlocked by rebirth tier)
--------------------------------------------------------------------------------
Config.RECIPES = {
    {
        id = "recipe_brass",
        name = "Brass Fusion",
        requiredRebirth = 1,
        inputRarities = { "Common", "Common", "Common" },
        outputKeyId = "key_fused_brass",
    },
    {
        id = "recipe_silver",
        name = "Silver Fusion",
        requiredRebirth = 2,
        inputRarities = { "Uncommon", "Uncommon", "Rare" },
        outputKeyId = "key_fused_silver",
    },
    {
        id = "recipe_omega",
        name = "Omega Fusion",
        requiredRebirth = 3,
        inputRarities = { "Epic", "Epic", "Mythic" },
        outputKeyId = "key_omega",
    },
    {
        id = "recipe_void",
        name = "Void Fusion",
        requiredRebirth = 4,
        inputRarities = { "Legendary", "Legendary", "Secret" },
        outputKeyId = "key_void",
    },
} :: { RecipeDef }

Config.RecipeById = {} :: { [string]: RecipeDef }
for _, recipe in Config.RECIPES do
    Config.RecipeById[recipe.id] = recipe
end

Config.CAULDRON = {
    InteractRange = 20, -- max server-verified distance player -> cauldron for a fusion
}

--------------------------------------------------------------------------------
-- Key spawning in the forest
--------------------------------------------------------------------------------
Config.SPAWN = {
    IntervalSeconds = 8,
    MaxKeysInWorld = 12,
    -- used only when Workspace/KeySpawns does not provide spawn points
    ProceduralRadius = 120,
    ProceduralPointCount = 24,
    BuyPromptRange = 10,
    UnsoldDespawnSeconds = 60, -- unsold world keys evaporate (TheRarest frees its claim)
}

--------------------------------------------------------------------------------
-- Bases
--------------------------------------------------------------------------------
Config.BASES = {
    Count = 8, -- procedural fallback when Workspace/Bases is absent
    SlotCount = 12, -- key display pedestals per base
    RingRadius = 200, -- procedural placement radius around the forest
}

--------------------------------------------------------------------------------
-- Sound floor
--------------------------------------------------------------------------------
Config.SOUND_FLOOR = {
    StepIntervalSeconds = 0.32, -- footstep cadence at base walk speed
    MaxHearDistance = 60,
    MinStepSpeed = 4, -- below this horizontal speed, no footsteps
    BaseWalkSpeed = 16, -- default Roblox walk speed, scales the cadence
}

--------------------------------------------------------------------------------
-- Monetization (Developer Products)
--------------------------------------------------------------------------------
Config.PRODUCTS = {
    { id = "coins_small", productId = PLACEHOLDER_PRODUCT_ID, grantCoins = 1000 },
    { id = "coins_medium", productId = PLACEHOLDER_PRODUCT_ID, grantCoins = 6000 },
    { id = "coins_large", productId = PLACEHOLDER_PRODUCT_ID, grantCoins = 15000 },
} :: { ProductDef }

return Config
