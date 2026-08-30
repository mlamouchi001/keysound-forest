--!strict
-- Single source of truth for every gameplay value. No magic numbers anywhere else.
-- The client may READ this table for display; the server always re-validates with
-- its own copy before acting.

local Types = require(script.Parent.Types)

type RarityName = Types.RarityName
type RarityDef = Types.RarityDef
type KeyDef = Types.KeyDef
type RebirthItemDef = Types.RebirthItemDef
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
-- Mutations: rolled once when a key spawns in the forest, kept for the copy's
-- whole life (carry, theft, bank, sell, fusion). Multiplies the key's value.
--------------------------------------------------------------------------------

export type MutationDef = {
    id: string,
    name: string,
    icon: string,
    multiplier: number,
    chance: number, -- independent spawn roll, checked in order
    color: Color3,
}

Config.MUTATIONS = {
    { id = "gold", name = "Gold", icon = "✨", multiplier = 1.5, chance = 0.06, color = Color3.fromRGB(255, 196, 56) },
    {
        id = "diamond",
        name = "Diamond",
        icon = "💎",
        multiplier = 2,
        chance = 0.02,
        color = Color3.fromRGB(120, 220, 255),
    },
} :: { MutationDef }

Config.MutationById = {} :: { [string]: MutationDef }
for _, def in Config.MUTATIONS do
    Config.MutationById[def.id] = def
end

function Config.GetMutationMultiplier(mutation: string?): number
    local def = if mutation ~= nil then Config.MutationById[mutation] else nil
    return if def ~= nil then def.multiplier else 1
end

-- One roll per spawned key: rarest mutation first, so chances stay independent
function Config.RollMutation(rng: Random): string?
    local roll = rng:NextNumber()
    local accumulated = 0
    for index = #Config.MUTATIONS, 1, -1 do
        local def = Config.MUTATIONS[index]
        accumulated += def.chance
        if roll < accumulated then
            return def.id
        end
    end
    return nil
end

--------------------------------------------------------------------------------
-- Key catalog ("SOUNDS"): keyId -> { name, soundAssetId, soundPitch, rarity }
--------------------------------------------------------------------------------

local SoundIds = require(script.Parent.SoundIds)

-- The catalog matches the ASMR recordings in src/sound/ one to one (rarity is
-- the filename prefix). SoundIds.luau holds the uploaded asset ids — while an
-- id is still 0, the engine fallback sound plays so the game stays audible.
local function key(keyId: string, name: string, rarity: RarityName, fallbackId: string, fallbackPitch: number): KeyDef
    local assetId = SoundIds[keyId] or 0
    return {
        keyId = keyId,
        name = name,
        rarity = rarity,
        soundAssetId = if assetId ~= 0 then `rbxassetid://{assetId}` else "rbxassetid://0",
        soundPitch = 1,
        fallbackId = fallbackId,
        fallbackPitch = fallbackPitch,
    }
end

Config.SOUNDS = {
    -- Common
    common_bubble_pop = key("common_bubble_pop", "Bubble Pop", "Common", SND.Water, 1.7),
    common_camera_shutter = key("common_camera_shutter", "Camera Shutter", "Common", SND.Click, 1.1),
    common_key_thock = key("common_key_thock", "Key Thock", "Common", SND.Snap, 0.9),
    common_pen_click = key("common_pen_click", "Pen Click", "Common", SND.Click, 1.4),
    common_water_drop = key("common_water_drop", "Water Drop", "Common", SND.Water, 1.3),
    common_zipper = key("common_zipper", "Zipper", "Common", SND.Slash, 1.6),
    -- Uncommon
    uncommon_biscuit_snap = key("uncommon_biscuit_snap", "Biscuit Snap", "Uncommon", SND.Snap, 1.2),
    uncommon_carrot_snap = key("uncommon_carrot_snap", "Carrot Snap", "Uncommon", SND.Snap, 1.35),
    uncommon_cereal_pour = key("uncommon_cereal_pour", "Cereal Pour", "Uncommon", SND.Splat, 1.5),
    uncommon_chip_crunch = key("uncommon_chip_crunch", "Chip Crunch", "Uncommon", SND.Splat, 1.25),
    -- Rare
    rare_candy_clink = key("rare_candy_clink", "Candy Clink", "Rare", SND.Ping, 1.2),
    rare_caramel_stretch = key("rare_caramel_stretch", "Caramel Stretch", "Rare", SND.Splat, 0.8),
    -- soundOnly (below): kept as the brown floor's base sound, out of the game
    rare_chocolate_snap = key("rare_chocolate_snap", "Chocolate Snap", "Rare", SND.Snap, 0.6),
    rare_popcorn = key("rare_popcorn", "Popcorn", "Rare", SND.Snap, 1.5),
    rare_soda_fizz = key("rare_soda_fizz", "Soda Fizz", "Rare", SND.Water, 1.9),
    -- Epic
    epic_bubble_wrap = key("epic_bubble_wrap", "Bubble Wrap", "Epic", SND.Snap, 1.05),
    epic_jelly_wobble = key("epic_jelly_wobble", "Jelly Wobble", "Epic", SND.Water, 0.8),
    epic_slime_squish = key("epic_slime_squish", "Slime Squish", "Epic", SND.Splat, 0.95),
    epic_snow_step = key("epic_snow_step", "Snow Step", "Epic", SND.Splat, 1.35),
    epic_soap_cut = key("epic_soap_cut", "Soap Cut", "Epic", SND.Shing, 0.9),
    -- Mythic
    mythic_fire_crackle = key("mythic_fire_crackle", "Fire Crackle", "Mythic", SND.Bass, 1.3),
    mythic_ice_crack = key("mythic_ice_crack", "Ice Crack", "Mythic", SND.Shing, 1.3),
    mythic_lava_bubble = key("mythic_lava_bubble", "Lava Bubble", "Mythic", SND.Water, 0.5),
    mythic_wind_trees = key("mythic_wind_trees", "Wind Trees", "Mythic", SND.Slash, 0.6),
    -- Legendary
    legendary_kalimba = key("legendary_kalimba", "Kalimba", "Legendary", SND.Ping, 0.9),
    legendary_piano_sparkle = key("legendary_piano_sparkle", "Piano Sparkle", "Legendary", SND.Ping, 1.1),
    legendary_tibetan_bowl = key("legendary_tibetan_bowl", "Tibetan Bowl", "Legendary", SND.Bass, 0.4),
    legendary_wind_chimes = key("legendary_wind_chimes", "Wind Chimes", "Legendary", SND.Ping, 1.6),
    -- Secret
    secret_giant_heartbeat = key("secret_giant_heartbeat", "Giant Heartbeat", "Secret", SND.Bass, 0.5),
    secret_space_ping = key("secret_space_ping", "Space Ping", "Secret", SND.Ping, 0.6),
    secret_static_morse = key("secret_static_morse", "Static Morse", "Secret", SND.Click, 0.7),
    secret_time_glitch = key("secret_time_glitch", "Time Glitch", "Secret", SND.Shing, 0.5),
    -- TheRarest (unique across all servers)
    the_rarest_lotus = key("the_rarest_lotus", "Lotus", "TheRarest", SND.Lunge, 0.6),
} :: { [string]: KeyDef }

-- Chocolate lives on ONLY as the brown floor's base sound: never spawns in
-- the forest, never comes out of the fusion machine
Config.SOUNDS.rare_chocolate_snap.soundOnly = true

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
    -- Selling a stored key pays this fraction of its rarity basePrice
    -- (below 1 so buy->sell can never be a free reroll loop)
    SellRatio = 0.6,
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
-- FREE-FORM fusion: put ANY 2-5 keys in the machine; their combined value
-- decides what comes out (roughly: 3 keys of a rarity ≈ the next rarity, a
-- random key of that tier). The best reachable tier grows with rebirths.
--------------------------------------------------------------------------------
Config.FUSION = {
    MinKeys = 2,
    MaxKeys = 5,
    ValueBonus = 1.1, -- so 3× same rarity always reaches the next tier
    BaseMaxOrder = 3, -- rebirth 0 caps the output at Rare…
    -- …then +1 rarity tier per rebirth, hard-capped at Secret (TheRarest can
    -- NEVER be fused: it stays globally unique)
}

-- Shared client/server rule (client for the live estimate, server as the
-- authority): returns the output rarity for a given combined input value.
function Config.GetFusionOutputRarity(totalValue: number, rebirths: number): RarityDef
    local usable = totalValue * Config.FUSION.ValueBonus
    local maxOrder = math.min(7, Config.FUSION.BaseMaxOrder + rebirths) -- 7 = Secret
    local best = Config.RARITIES[1]
    for _, rarity in Config.RARITIES do
        if rarity.order <= maxOrder and rarity.basePrice <= usable then
            best = rarity
        end
    end
    return best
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
-- Sentinel EquippedInstanceId meaning "deliberately silent": no key sound AND
-- no base floor sound. Never a real instanceId (GUIDs are 36+ chars).
Config.MutedEquipId = "muted"

Config.SOUND_FLOOR = {
    MaxHearDistance = 60,
    MinStepSpeed = 4, -- below this horizontal speed, no footsteps
    GroundRayLength = 8, -- downward raycast to identify the tile underfoot
    -- Base sounds BEFORE any key is equipped, per tile color family (the
    -- "ShadeFamily" attribute MapService stamps on each floor key):
    -- honey-like stretch on the yellow keys, chocolate snap on the brown ones.
    DefaultStepSounds = {
        yellow = { keyId = "rare_caramel_stretch", pitch = 0.85 },
        brown = { keyId = "rare_chocolate_snap", pitch = 1 },
    } :: { [string]: { keyId: string, pitch: number } },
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
    -- Undergrowth clutter (forest-floor realism)
    LogCount = 22,
    StumpCount = 14,
    MushroomCount = 36,
    InnerRadius = 20, -- spawn clearing
    OuterRadius = 300,
    BaseClearance = 45, -- no decor closer than this to a base center
    -- The whole play area is paved with keyboard keycap tiles over a dark
    -- slab: the slab shows through the gaps, reading as recessed grooves
    -- between the caps. Caps sink when stepped on (client animation).
    KEYFLOOR = {
        TileSize = 5, -- stud grid pitch (smaller caps)
        Gap = 0.7, -- groove width between caps
        HalfExtent = 240, -- paved square: -HalfExtent..+HalfExtent
        LetterChance = 1, -- every whole cap shows a letter
        CapHeight = 3.4, -- tall caps: deep grooves and a bigger press travel
        CapTopY = 2.6, -- world height of the cap surface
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
        id = "troll_steps",
        name = "Pas Troll",
        description = "Tes pas jouent des sons trolls que tout le monde entend 🧌",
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

-- Troll-style WALKING sounds ("Pas Troll" game pass): the owner equips one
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
