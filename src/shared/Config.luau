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
        dropWeight = 60,
        color = Color3.fromRGB(190, 190, 190),
        basePrice = 25,
        valueMultiplier = 1,
    },
    {
        name = "Uncommon" :: RarityName,
        order = 2,
        dropWeight = 26,
        color = Color3.fromRGB(96, 200, 96),
        basePrice = 75,
        valueMultiplier = 2,
    },
    {
        name = "Rare" :: RarityName,
        order = 3,
        dropWeight = 9,
        color = Color3.fromRGB(70, 130, 240),
        basePrice = 250,
        valueMultiplier = 5,
    },
    {
        name = "Epic" :: RarityName,
        order = 4,
        dropWeight = 3.5,
        color = Color3.fromRGB(170, 80, 230),
        basePrice = 800,
        valueMultiplier = 12,
    },
    {
        name = "Mythic" :: RarityName,
        order = 5,
        dropWeight = 1.2,
        color = Color3.fromRGB(240, 80, 80),
        basePrice = 2500,
        valueMultiplier = 30,
    },
    {
        name = "Legendary" :: RarityName,
        order = 6,
        dropWeight = 0.35,
        color = Color3.fromRGB(255, 200, 40),
        basePrice = 8000,
        valueMultiplier = 80,
    },
    {
        name = "Secret" :: RarityName,
        order = 7,
        dropWeight = 0.08,
        color = Color3.fromRGB(30, 30, 30),
        basePrice = 25000,
        valueMultiplier = 250,
    },
    {
        name = "TheRarest" :: RarityName,
        order = 8,
        dropWeight = 0.004,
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

local function key(
    keyId: string,
    name: string,
    rarity: RarityName,
    soundAssetId: string,
    soundPitch: number,
    layerAssetId: string?,
    layerPitch: number?
): KeyDef
    return {
        keyId = keyId,
        name = name,
        rarity = rarity,
        soundAssetId = soundAssetId,
        soundPitch = soundPitch,
        layerAssetId = layerAssetId,
        layerPitch = layerPitch,
    }
end

local function fusionKey(
    keyId: string,
    name: string,
    rarity: RarityName,
    soundAssetId: string,
    soundPitch: number,
    layerAssetId: string?,
    layerPitch: number?
): KeyDef
    local def = key(keyId, name, rarity, soundAssetId, soundPitch, layerAssetId, layerPitch)
    def.fusionOnly = true
    return def
end

-- Keys are satisfying TEXTURE sounds (honey, chocolate, candy…), one per
-- rarity. The letter shown on a spawned keycap is random and purely cosmetic.
-- Each key plays TWO layered engine sounds (bright top + low body) tuned for
-- a satisfying "thocky" ASMR keypress. Swap for real ASMR recordings later
-- (TODO.md) — the layer system carries over as-is.
Config.SOUNDS = {
    key_clicky = key("key_clicky", "Clicky", "Common", SND.Click, 1, SND.Snap, 1.5),
    key_bulle = key("key_bulle", "Bulle", "Uncommon", SND.Water, 1.6, SND.Ping, 1.3),
    key_eau = key("key_eau", "Eau", "Rare", SND.Water, 1, SND.Ping, 0.7),
    key_neige = key("key_neige", "Neige", "Epic", SND.Splat, 1.3, SND.Snap, 1.1),
    key_bonbons = key("key_bonbons", "Bonbons", "Mythic", SND.Snap, 1.35, SND.Click, 1.3),
    key_lave = key("key_lave", "Lave", "Legendary", SND.Bass, 0.65, SND.Water, 0.6),
    key_miel = key("key_miel", "Miel", "Secret", SND.Splat, 0.7, SND.Water, 0.9),
    -- TheRarest (unique across all servers)
    key_chocolat = key("key_chocolat", "Chocolat", "TheRarest", SND.Snap, 0.55, SND.Bass, 0.9),
    -- Fusion-only outputs (never spawn in the forest)
    key_caramel = fusionKey("key_caramel", "Caramel", "Rare", SND.Splat, 0.9, SND.Snap, 0.8),
    key_glace = fusionKey("key_glace", "Glace", "Epic", SND.Shing, 1.2, SND.Ping, 1.5),
    key_magma = fusionKey("key_magma", "Magma", "Legendary", SND.Bass, 0.5, SND.Splat, 0.6),
    key_choco_noir = fusionKey("key_choco_noir", "Choco Noir", "Secret", SND.Snap, 0.5, SND.Bass, 0.7),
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
    RebirthCostBase = 1000, -- rebirth 1 price; then doubles every rebirth
    RebirthCostGrowth = 2,
    RebirthIncomeBonus = 0.5,
    -- Server luck: Rare+ spawn weights scale with the highest rebirth count
    -- among online players (+20% per rebirth)
    LuckPerRebirth = 0.2,
}

--------------------------------------------------------------------------------
-- Barrier
--------------------------------------------------------------------------------
Config.BARRIER = {
    CloseDuration = 30, -- seconds the barrier stays closed once triggered
    Cooldown = 0, -- no delay between closes (raise to re-enable a cooldown)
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
    -- A hit LAUNCHES the victim: away from the attacker and up in the air
    KnockbackHorizontal = 45,
    KnockbackUp = 65,
    KnockbackSeconds = 0.25,
}

--------------------------------------------------------------------------------
-- Rebirth shop items
--------------------------------------------------------------------------------
Config.REBIRTH_ITEMS = {
    { id = "cape", name = "Invisibility Cape", kind = "Cape", requiredRebirth = 1, price = 1500 },
    { id = "sniper", name = "Key Sniper", kind = "Sniper", requiredRebirth = 2, price = 4000 },
    { id = "xray", name = "X-Ray Goggles", kind = "XRay", requiredRebirth = 3, price = 6000 },
    -- Detectors start at rebirth 4 (Common), then one rarity per tier
    {
        id = "detector_common",
        name = "Common Detector",
        kind = "Detector",
        detectorRarity = "Common",
        requiredRebirth = 4,
        price = 500,
    },
    {
        id = "detector_uncommon",
        name = "Uncommon Detector",
        kind = "Detector",
        detectorRarity = "Uncommon",
        requiredRebirth = 5,
        price = 1000,
    },
    {
        id = "detector_rare",
        name = "Rare Detector",
        kind = "Detector",
        detectorRarity = "Rare",
        requiredRebirth = 6,
        price = 2500,
    },
    {
        id = "detector_epic",
        name = "Epic Detector",
        kind = "Detector",
        detectorRarity = "Epic",
        requiredRebirth = 7,
        price = 5000,
    },
    {
        id = "detector_mythic",
        name = "Mythic Detector",
        kind = "Detector",
        detectorRarity = "Mythic",
        requiredRebirth = 8,
        price = 10000,
    },
    {
        id = "detector_legendary",
        name = "Legendary Detector",
        kind = "Detector",
        detectorRarity = "Legendary",
        requiredRebirth = 9,
        price = 20000,
    },
    {
        id = "detector_secret",
        name = "Secret Detector",
        kind = "Detector",
        detectorRarity = "Secret",
        requiredRebirth = 10,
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
        id = "recipe_caramel",
        name = "Fusion Caramel",
        requiredRebirth = 1,
        inputRarities = { "Common", "Common", "Common" },
        outputKeyId = "key_caramel",
    },
    {
        id = "recipe_glace",
        name = "Fusion Glace",
        requiredRebirth = 2,
        inputRarities = { "Uncommon", "Uncommon", "Rare" },
        outputKeyId = "key_glace",
    },
    {
        id = "recipe_magma",
        name = "Fusion Magma",
        requiredRebirth = 3,
        inputRarities = { "Epic", "Epic", "Mythic" },
        outputKeyId = "key_magma",
    },
    {
        id = "recipe_choco_noir",
        name = "Fusion Choco Noir",
        requiredRebirth = 4,
        inputRarities = { "Legendary", "Legendary", "Secret" },
        outputKeyId = "key_choco_noir",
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
    IntervalSeconds = 4, -- twice as fast
    MaxKeysInWorld = 24,
    -- used only when Workspace/KeySpawns does not provide spawn points
    ProceduralRadius = 230, -- stay on the keyboard floor
    ProceduralPointCount = 50,
    BuyPromptRange = 10,
    UnsoldDespawnSeconds = 60, -- unsold world keys evaporate (TheRarest frees its claim)
}

--------------------------------------------------------------------------------
-- Bases
--------------------------------------------------------------------------------
Config.BASES = {
    Count = 8, -- procedural fallback when Workspace/Bases is absent
    SlotCount = 12, -- max keys stored per bank
    -- Bases are scattered randomly (seeded), not on a symmetric ring
    MinRadius = 140,
    MaxRadius = 260,
    MinSpacing = 110, -- minimum distance between two base centers
    -- Footprint (incl. walls) used to keep floor tiles and key spawns out
    FootprintX = 52,
    FootprintZ = 68,
    -- Outlined claim square in front of the gate (kept clear of tiles/spawns)
    ClaimZoneSize = 14,
}

--------------------------------------------------------------------------------
-- Sound floor
--------------------------------------------------------------------------------
-- Footsteps play the equipped key sound ONLY while walking on the keyboard
-- floor tiles ("FloorCap"), one note per tile crossed — never inside bases.
Config.SOUND_FLOOR = {
    MaxHearDistance = 60,
    MinStepSpeed = 4, -- below this horizontal speed, no footsteps
    GroundRayLength = 8, -- downward raycast to identify the tile underfoot
}

--------------------------------------------------------------------------------
-- Procedural forest decor (used when the map provides no Workspace/Forest)
--------------------------------------------------------------------------------
Config.MAP = {
    Seed = 1337, -- deterministic decor layout
    TreeCount = 320,
    TreeMinHeight = 16, -- trunk height range (studs)
    TreeMaxHeight = 40,
    TreeSpacing = 16, -- minimum distance between two trunks
    RockCount = 50,
    InnerRadius = 20, -- spawn clearing
    OuterRadius = 300,
    BaseClearance = 45, -- no decor closer than this to a base center
    -- The whole play area is paved with keyboard keycap tiles over a dark
    -- slab: the slab shows through the gaps, reading as recessed grooves
    -- between the caps. Caps sink when stepped on (client animation).
    KEYFLOOR = {
        TileSize = 6, -- stud grid pitch (smaller caps)
        Gap = 0.8, -- groove width between caps
        HalfExtent = 240, -- paved square: -HalfExtent..+HalfExtent
        LetterChance = 0.5, -- fraction of caps showing a letter (perf budget)
        CapHeight = 2.6, -- tall caps: deep grooves and a bigger press travel
        CapTopY = 1.8, -- world height of the cap surface
        SlabTopY = 0.4, -- world height of the groove floor
        PressDepth = 1, -- how far a cap sinks underfoot
        PressSeconds = 0.07, -- sink duration (release is ~2x slower)
    },
}

--------------------------------------------------------------------------------
-- Robux shop (Game Passes). gamePassId = 0 means "not created yet on the
-- Creator Dashboard"; while FreeForTesting is true the items are granted to
-- everyone so the gameplay can be tested. Flip to false for release (TODO.md).
--------------------------------------------------------------------------------
Config.GAMEPASSES = {
    {
        id = "freeze_slap",
        name = "Freeze Slap",
        description = "Gèle le joueur touché pendant 4 s ❄️",
        gamePassId = 0,
        FreeForTesting = true,
    },
    {
        id = "tiktok_steps",
        name = "Pas TikTok",
        description = "Tes pas jouent des sons TikTok que tout le monde entend 📱",
        gamePassId = 0,
        FreeForTesting = true,
    },
} :: { { id: string, name: string, description: string, gamePassId: number, FreeForTesting: boolean } }

Config.GamePassById =
    {} :: { [string]: { id: string, name: string, description: string, gamePassId: number, FreeForTesting: boolean } }
for _, pass in Config.GAMEPASSES do
    Config.GamePassById[pass.id] = pass
end

Config.FREEZE_SLAP = {
    Range = 9,
    Cooldown = 8,
    Duration = 4, -- seconds the victim stays frozen
}

-- TikTok-style WALKING sounds ("Pas TikTok" game pass): the owner equips one
-- and their footsteps on the keyboard play it instead of their key's sound —
-- heard by everyone. assetId = 0 → the built-in fallback plays instead;
-- upload licensed meme sounds and paste their ids (TODO.md — careful with
-- copyright: use Creator Store licensed audio or your own).
Config.MEMESOUNDS = {
    Tracks = {
        { trackId = "bruh", name = "Bruh", assetId = "rbxassetid://0", fallbackId = SND.Uuhhh, fallbackPitch = 1 },
        {
            trackId = "vine_boom",
            name = "Vine Boom",
            assetId = "rbxassetid://0",
            fallbackId = SND.Bass,
            fallbackPitch = 0.45,
        },
        {
            trackId = "anime_wow",
            name = "Anime Wow",
            assetId = "rbxassetid://0",
            fallbackId = SND.Ping,
            fallbackPitch = 1.5,
        },
        {
            trackId = "sheesh",
            name = "Sheesh",
            assetId = "rbxassetid://0",
            fallbackId = SND.Slash,
            fallbackPitch = 1.4,
        },
        {
            trackId = "oh_no",
            name = "Oh No No No",
            assetId = "rbxassetid://0",
            fallbackId = SND.Water,
            fallbackPitch = 1.8,
        },
        { trackId = "sus", name = "Sus", assetId = "rbxassetid://0", fallbackId = SND.Shing, fallbackPitch = 0.7 },
    },
} :: {
    Tracks: { { trackId: string, name: string, assetId: string, fallbackId: string, fallbackPitch: number } },
}

Config.MemeTrackById =
    {} :: { [string]: { trackId: string, name: string, assetId: string, fallbackId: string, fallbackPitch: number } }
for _, track in Config.MEMESOUNDS.Tracks do
    Config.MemeTrackById[track.trackId] = track
end

--------------------------------------------------------------------------------
-- ASMR ambience playlist (looping background tracks, client-side)
-- Replace the placeholder ids with uploaded ASMR/lofi tracks (see TODO.md);
-- placeholder slots are skipped, silence until real ids are pasted.
--------------------------------------------------------------------------------
Config.AMBIENT = {
    Volume = 0.3,
    Tracks = {
        "rbxassetid://0", -- ASMR piste 1 (ex: pluie douce / tapping)
        "rbxassetid://0", -- ASMR piste 2 (ex: chuchotements de forêt)
        "rbxassetid://0", -- ASMR piste 3 (ex: lofi calme)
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
