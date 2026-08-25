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

-- Replace with real Developer Product ids from the Creator Dashboard (see TODO.md)
local PLACEHOLDER_PRODUCT_ID = 0

-- Built-in Roblox engine sounds (always available, no upload needed). Each key
-- gets a unique identity through the sound + a per-key pitch. Uploading bespoke
-- audio later just means swapping these ids (see TODO.md).
local SND = {
    Click = "rbxasset://sounds/clickfast.wav",
    Snap = "rbxasset://sounds/snap.wav",
    Ping = "rbxasset://sounds/electronicpingshort.wav",
    Bass = "rbxasset://sounds/bass.wav",
    Shing = "rbxasset://sounds/unsheath.wav",
    Splat = "rbxasset://sounds/splat.wav",
    Water = "rbxasset://sounds/impact_water.mp3",
    Slash = "rbxasset://sounds/swordslash.wav",
    Lunge = "rbxasset://sounds/swordlunge.wav",
    Uuhhh = "rbxasset://sounds/uuhhh.mp3",
}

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
-- Key catalog ("SOUNDS"): keyId -> { name, soundAssetId, soundPitch, rarity }
--------------------------------------------------------------------------------

local function key(keyId: string, name: string, rarity: RarityName, soundAssetId: string, soundPitch: number): KeyDef
    return { keyId = keyId, name = name, rarity = rarity, soundAssetId = soundAssetId, soundPitch = soundPitch }
end

local function fusionKey(
    keyId: string,
    name: string,
    rarity: RarityName,
    soundAssetId: string,
    soundPitch: number
): KeyDef
    local def = key(keyId, name, rarity, soundAssetId, soundPitch)
    def.fusionOnly = true
    return def
end

-- Keys are named after their SOUND (satisfying, ASMR-like), not a letter —
-- the letter shown on a spawned keycap is random and purely cosmetic.
Config.SOUNDS = {
    -- Common
    key_q = key("key_q", "Clic", "Common", SND.Click, 1),
    key_w = key("key_w", "Tap", "Common", SND.Click, 1.15),
    key_e = key("key_e", "Toc", "Common", SND.Click, 1.3),
    key_s = key("key_s", "Pop", "Common", SND.Snap, 1),
    -- Uncommon
    key_a = key("key_a", "Snap", "Uncommon", SND.Snap, 1.2),
    key_d = key("key_d", "Tick", "Uncommon", SND.Ping, 1),
    key_r = key("key_r", "Ding", "Uncommon", SND.Ping, 1.25),
    -- Rare
    key_shift = key("key_shift", "Boom", "Rare", SND.Bass, 1.2),
    key_tab = key("key_tab", "Bass", "Rare", SND.Bass, 0.9),
    -- Epic
    key_enter = key("key_enter", "Shing", "Epic", SND.Shing, 1.1),
    key_backspace = key("key_backspace", "Splat", "Epic", SND.Splat, 1),
    -- Mythic
    key_space = key("key_space", "Splash", "Mythic", SND.Water, 1),
    -- Legendary
    key_escape = key("key_escape", "Slash", "Legendary", SND.Slash, 0.9),
    -- Secret
    key_any = key("key_any", "Bruh", "Secret", SND.Uuhhh, 1),
    -- TheRarest (unique across all servers)
    key_therarest = key("key_therarest", "Chocolat", "TheRarest", SND.Lunge, 0.7),
    -- Fusion-only outputs (never spawn in the forest)
    key_fused_brass = fusionKey("key_fused_brass", "Crunch", "Rare", SND.Snap, 0.7),
    key_fused_silver = fusionKey("key_fused_silver", "Velours", "Epic", SND.Shing, 0.85),
    key_omega = fusionKey("key_omega", "Omega", "Legendary", SND.Lunge, 1.1),
    key_void = fusionKey("key_void", "Néant", "Secret", SND.Water, 0.55),
} :: { [string]: KeyDef }

--------------------------------------------------------------------------------
-- UI feedback sounds (client-side toasts and inputs)
--------------------------------------------------------------------------------
Config.UI_SOUNDS = {
    Success = { soundAssetId = SND.Ping, soundPitch = 1.3 },
    Error = { soundAssetId = SND.Bass, soundPitch = 0.6 },
    Theft = { soundAssetId = SND.Slash, soundPitch = 1 },
    Info = { soundAssetId = SND.Click, soundPitch = 1 },
} :: { [string]: { soundAssetId: string, soundPitch: number } }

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
    SwingSoundId = SND.Slash, -- local swing feedback on the attacker's client
    SwingPitch = 1.2,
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
    ProceduralRadius = 250,
    ProceduralPointCount = 40,
    BuyPromptRange = 10,
    UnsoldDespawnSeconds = 60, -- unsold world keys evaporate (TheRarest frees its claim)
}

--------------------------------------------------------------------------------
-- Bases
--------------------------------------------------------------------------------
Config.BASES = {
    Count = 8, -- procedural fallback when Workspace/Bases is absent
    SlotCount = 12, -- key display pedestals per base
    -- Bases are scattered randomly (seeded), not on a symmetric ring
    MinRadius = 150,
    MaxRadius = 280,
    MinSpacing = 110, -- minimum distance between two base centers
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
-- Procedural forest decor (used when the map provides no Workspace/Forest)
--------------------------------------------------------------------------------
Config.MAP = {
    Seed = 1337, -- deterministic decor layout
    TreeCount = 250,
    TreeMinHeight = 16, -- trunk height range (studs)
    TreeMaxHeight = 40,
    TreeSpacing = 16, -- minimum distance between two trunks
    RockCount = 50,
    InnerRadius = 20, -- spawn clearing
    OuterRadius = 300,
    BaseClearance = 45, -- no decor closer than this to a base center
    -- The whole play area is paved with giant keyboard keycap tiles
    KEYFLOOR = {
        TileSize = 16, -- stud grid pitch
        Gap = 1, -- spacing between caps (bevel illusion)
        HalfExtent = 320, -- paved square: -HalfExtent..+HalfExtent
        LetterChance = 0.15, -- fraction of caps showing a random letter
    },
}

--------------------------------------------------------------------------------
-- Monetization (Developer Products)
--------------------------------------------------------------------------------
Config.PRODUCTS = {
    { id = "coins_small", name = "Pouch of Coins", productId = PLACEHOLDER_PRODUCT_ID, grantCoins = 1000 },
    { id = "coins_medium", name = "Bag of Coins", productId = PLACEHOLDER_PRODUCT_ID, grantCoins = 6000 },
    { id = "coins_large", name = "Chest of Coins", productId = PLACEHOLDER_PRODUCT_ID, grantCoins = 15000 },
} :: { ProductDef }

return Config
