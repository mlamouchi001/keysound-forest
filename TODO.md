# TODO — finitions après publication

## Sons des touches — ✅ audibles dès maintenant (upgrade optionnel)

Le jeu utilise désormais les **sons intégrés du moteur Roblox** (`rbxasset://sounds/…`,
toujours disponibles, aucun upload requis), différenciés par un **pitch unique par
touche** (`soundPitch` dans `Config.SOUNDS`). Le jeu est donc 100 % sonore tel quel.

Optionnel (recommandé pour la version finale) : uploader des sons sur le Creator Hub
et remplacer `soundAssetId` par touche dans
[src/shared/Config.luau](src/shared/Config.luau) :

| keyId | Nom (texture sonore) | Rareté | Asset ID à remplir |
|---|---|---|---|
| key_clicky | Clicky | Common | |
| key_bulle | Bulle | Uncommon | |
| key_eau | Eau | Rare | |
| key_neige | Neige | Epic | |
| key_bonbons | Bonbons | Mythic | |
| key_lave | Lave | Legendary | |
| key_miel | Miel | Secret | |
| key_chocolat | Chocolat | TheRarest | |
| key_caramel | Caramel | Rare (fusion) | |
| key_glace | Glace | Epic (fusion) | |
| key_magma | Magma | Legendary (fusion) | |
| key_choco_noir | Choco Noir | Secret (fusion) | |

Idéal pour la version finale : de vrais enregistrements ASMR par texture
(miel qui colle, chocolat qui craque, neige qui crisse, bulles, lave, eau…).

## Pistes d'ambiance ASMR — ⚠️ ids à remplir

`Config.AMBIENT.Tracks` contient 3 emplacements placeholder. Uploader (ou
acheter sur le Creator Store, avec licence) des pistes ASMR/lofi longues
(2-5 min), puis coller leurs ids. La playlist tourne en boucle mélangée côté
client (volume `Config.AMBIENT.Volume`). Tant que les ids sont des
placeholders : silence, aucun crash.

Suggestions de textures : pluie douce, tapping/clicks lents, forêt nocturne,
lofi minimal.

## Sons UI — ✅ fonctionnels (upgrade optionnel)

Les toasts jouent les sons intégrés définis dans `Config.UI_SOUNDS`
(Success/Error/Theft/Info). Remplaçables par des uploads au même endroit.

## Game Passes Robux (Freeze Slap & Pas TikTok) — ⚠️ à créer

1. Creator Dashboard → ton expérience → **Monetization → Passes** → créer
   "Freeze Slap" et "Pas TikTok" (prix Robux au choix).
2. Coller les ids dans `Config.GAMEPASSES` (`gamePassId`) et passer
   `FreeForTesting = false` sur chaque entrée (sinon tout le monde les a gratuitement !).
3. **Sons de pas TikTok** : `Config.MEMESOUNDS.Tracks` a 6 emplacements (Bruh,
   Vine Boom, Anime Wow, Sheesh, Oh No No No, Sus) avec des sons intégrés de
   substitution. ⚠️ Les vrais sons TikTok sont protégés par le droit d'auteur —
   utiliser des équivalents **licenciés du Creator Store** (beaucoup de sons
   mèmes y sont disponibles légalement) ou tes propres enregistrements, puis
   coller les ids dans `assetId`.

## Developer Products à créer — ⚠️ SEUL vrai bloquant restant (Creator Dashboard → Monetization)

`Config.PRODUCTS` utilise `PLACEHOLDER_PRODUCT_ID` (`0`). Créer les produits puis
reporter leurs ids :

| id interne | Effet | Product ID à remplir |
|---|---|---|
| coins_small | +1 000 coins | |
| coins_medium | +6 000 coins | |
| coins_large | +15 000 coins | |

Procédure :
1. Creator Dashboard → ton expérience → **Monetization → Developer Products** →
   créer les 3 produits (prix Robux au choix).
2. Copier chaque Product ID dans `Config.PRODUCTS` (`productId`).
3. Le `ProcessReceipt` de `MonetizationService` est idempotent : tant que les ids
   sont des placeholders, les achats restent en `NotProcessedYet` (rien n'est
   perdu, Roblox re-livre les reçus une fois les ids remplis).
4. Côté client, déclencher un achat avec
   `MarketplaceService:PromptProductPurchase(player, productId)` (bouton boutique
   à ajouter — pas encore branché dans l'UI du MVP).
5. Game Passes éventuels (VIP, etc.) : à créer au même endroit, puis gérer via
   `MarketplaceService.PromptGamePassPurchaseFinished` (non inclus dans le MVP).
