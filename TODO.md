# TODO — placeholders à remplacer après publication

## Sons à uploader sur le Creator Hub (Audio)

Chaque entrée de `Config.SOUNDS` utilise `PLACEHOLDER_SOUND_ID` (`rbxassetid://0`).
Uploader un son satisfaisant unique par touche, puis remplacer l'id dans
[src/shared/Config.luau](src/shared/Config.luau) :

| keyId | Nom | Rareté | Asset ID à remplir |
|---|---|---|---|
| key_q | Q Key | Common | |
| key_w | W Key | Common | |
| key_e | E Key | Common | |
| key_s | S Key | Common | |
| key_a | A Key | Uncommon | |
| key_d | D Key | Uncommon | |
| key_r | R Key | Uncommon | |
| key_shift | Shift Key | Rare | |
| key_tab | Tab Key | Rare | |
| key_enter | Enter Key | Epic | |
| key_backspace | Backspace Key | Epic | |
| key_space | Spacebar | Mythic | |
| key_escape | Escape Key | Legendary | |
| key_any | The Any Key | Secret | |
| key_therarest | The Rarest Key | TheRarest | |
| key_fused_brass | Brass Key | Rare (fusion) | |
| key_fused_silver | Silver Key | Epic (fusion) | |
| key_omega | Omega Key | Legendary (fusion) | |
| key_void | Void Key | Secret (fusion) | |

## Sons UI à uploader

`src/client/Notifications.luau` (`UI_SOUND_IDS`) utilise des placeholders :

| Kind | Usage | Asset ID à remplir |
|---|---|---|
| Success | achat/dépôt/fusion réussis | |
| Error | action refusée | |
| Theft | vol subi / touche tombée | |
| Info | messages neutres | |

## Developer Products à créer (Creator Dashboard → Monetization)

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
