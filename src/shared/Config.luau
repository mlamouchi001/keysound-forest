--!strict
-- Source de vérité des valeurs de gameplay. Tout nombre d'équilibrage vit ici.

export type RarityName = "Common" | "Uncommon" | "Rare" | "Epic" | "Mythic" | "Legendary" | "Secret" | "TheRarest"

export type RarityDef = {
    name: RarityName,
    order: number,
    dropWeight: number,
}

local Config = {}

-- TheRarest a un poids de 0 : exemplaire unique cross-serveurs, jamais obtenu par tirage pondéré.
Config.Rarities = {
    { name = "Common" :: RarityName, order = 1, dropWeight = 55 },
    { name = "Uncommon" :: RarityName, order = 2, dropWeight = 25 },
    { name = "Rare" :: RarityName, order = 3, dropWeight = 12 },
    { name = "Epic" :: RarityName, order = 4, dropWeight = 5 },
    { name = "Mythic" :: RarityName, order = 5, dropWeight = 2 },
    { name = "Legendary" :: RarityName, order = 6, dropWeight = 0.8 },
    { name = "Secret" :: RarityName, order = 7, dropWeight = 0.2 },
    { name = "TheRarest" :: RarityName, order = 8, dropWeight = 0 },
} :: { RarityDef }

Config.BarrierCooldown = 80 -- secondes entre deux fermetures de barrière

return Config
