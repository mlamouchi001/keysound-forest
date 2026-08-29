# TODO — finitions après publication

## Sons des touches — ⚠️ 33 enregistrements ASMR à uploader (script fourni)

Les enregistrements sont dans `src/sound/` (33 sons, nommés `<rareté>_<nom>`),
le catalogue de `Config.SOUNDS` correspond 1 pour 1, et les asset ids vivent
dans [src/shared/SoundIds.luau](src/shared/SoundIds.luau). Tant qu'un id vaut
`0`, un son intégré du moteur joue à la place — le jeu reste 100 % sonore.

**Upload automatique (recommandé, ~3 min)** :
1. https://create.roblox.com/dashboard/credentials → *Create API Key* →
   permissions **Assets : Read + Write** → *Accepted IP* : `0.0.0.0/0`.
2. ```sh
   ROBLOX_API_KEY=ta_clef CREATOR_USER_ID=ton_user_id ./scripts/upload_sounds.sh
   ```
   (utilise `CREATOR_GROUP_ID=...` à la place si l'expérience appartient à un
   groupe). Le script upload les `.ogg`, attend la modération, régénère
   `SoundIds.luau`, et se relance sans doublons.
3. `rojo build -o build/KeysoundForest.rbxl` (ou re-sync Rojo) et c'est joué.

**Alternative manuelle** : Studio → Asset Manager → *Bulk Import* des `.ogg`,
puis recopier chaque id dans `SoundIds.luau`.

Note : les sons uploadés passent par la modération audio Roblox (généralement
quelques minutes) et sont privés à ton compte/groupe — parfait pour le jeu.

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

## Game Passes Robux (Freeze Slap & Pas Troll) — ⚠️ à créer

1. Creator Dashboard → ton expérience → **Monetization → Passes** → créer
   "Freeze Slap" et "Pas Troll" (prix Robux au choix).
2. Coller les ids dans `Config.GAMEPASSES` (`gamePassId`) et passer
   `FreeForTesting = false` sur chaque entrée (sinon tout le monde les a gratuitement !).
3. **Sons de pas Troll** : `Config.MEMESOUNDS.Tracks` a 6 emplacements (Bruh,
   Vine Boom, Anime Wow, Sheesh, Oh No No No, Sus) avec des sons intégrés de
   substitution. ⚠️ Les vrais sons mèmes/TikTok sont protégés par le droit d'auteur —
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
