--!strict
-- Shared type definitions for Keysound Forest. This module exports types only.

export type RarityName = "Common" | "Uncommon" | "Rare" | "Epic" | "Mythic" | "Legendary" | "Secret" | "TheRarest"

export type RarityDef = {
    name: RarityName,
    order: number,
    dropWeight: number,
    color: Color3,
    basePrice: number,
    valueMultiplier: number,
    -- unique = true means one single copy across ALL servers (TheRarest)
    unique: boolean?,
}

export type KeyDef = {
    keyId: string,
    name: string,
    soundAssetId: string,
    -- playback speed giving each key a distinct voice on shared base sounds
    soundPitch: number?,
    -- optional second layer played together with the main sound: the low
    -- "thock" under the bright click, for a fuller ASMR keypress
    layerAssetId: string?,
    layerPitch: number?,
    -- engine sound played while the uploaded asset id is still a placeholder
    fallbackId: string?,
    fallbackPitch: number?,
    rarity: RarityName,
    -- fusionOnly keys never spawn in the forest; they only come out of the cauldron
    fusionOnly: boolean?,
    -- soundOnly keys are out of the game entirely (no forest spawn, no fusion
    -- output): their sound remains available (e.g. the floor's base sounds)
    soundOnly: boolean?,
}

export type RebirthItemKind = "Cape" | "Sniper" | "XRay" | "Detector"

export type RebirthItemDef = {
    id: string,
    name: string,
    kind: RebirthItemKind,
    -- only set for kind == "Detector"
    detectorRarity: RarityName?,
    requiredRebirth: number,
    price: number,
}

export type RecipeDef = {
    id: string,
    name: string,
    requiredRebirth: number,
    -- rarities consumed by the fusion, in any order (e.g. {"Common", "Common", "Common"})
    inputRarities: { RarityName },
    -- fusion-only key produced by the recipe
    outputKeyId: string,
}

export type ProductDef = {
    id: string,
    name: string,
    productId: number,
    grantCoins: number,
}

-- One owned copy of a key. instanceId is a server-generated GUID, unique per copy,
-- and can only ever live in a single profile at a time (anti-duplication invariant).
export type KeyInstance = {
    instanceId: string,
    keyId: string,
    obtainedAt: number,
    -- cosmetic random letter stamped on this copy's keycap, kept for life
    letter: string?,
    -- value mutation rolled at spawn ("gold" | "diamond"), kept for life
    mutation: string?,
}

export type PlayerStats = {
    KeysBought: number,
    KeysStolen: number,
    KeysLostToTheft: number,
    Fusions: number,
}

-- Persisted player profile (ProfileStore template shape). Server-only mutations.
export type ProfileData = {
    SchemaVersion: number,
    Coins: number,
    Rebirths: number,
    Keys: { [string]: KeyInstance },
    EquippedInstanceId: string?,
    RebirthItems: { [string]: boolean },
    DiscoveredRecipes: { [string]: boolean },
    -- MarketplaceService receipt idempotency ledger (PurchaseId -> true)
    ProcessedReceipts: { [string]: boolean },
    Stats: PlayerStats,
}

-- Read-only view replicated to the owning client for UI rendering.
export type ProfileSnapshot = {
    Coins: number,
    Rebirths: number,
    RebirthCost: number,
    IncomeMultiplier: number,
    EquippedInstanceId: string?,
    Keys: { KeyInstance },
    RebirthItems: { string },
    DiscoveredRecipes: { string },
}

export type NotifyPayload = {
    kind: "Info" | "Theft" | "Error" | "Success",
    message: string,
}

return {}
