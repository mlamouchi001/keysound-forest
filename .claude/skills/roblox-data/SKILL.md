---
name: roblox-data
description: Patterns ProfileStore pour les données joueurs — template de profil, session-locking, Reconcile, migration de schéma, trading sans duplication. À charger pour tout code qui lit ou écrit des données persistantes.
---

# Données joueurs avec ProfileStore

Le module est `ServerPackages/ProfileStore` (lm-loleris/profilestore@1.0.3). Jamais de `DataStoreService`
direct pour les données joueurs.

## Template de profil

Un seul template, défini à un seul endroit (ex. `src/server/Data/ProfileTemplate.luau`) :

```luau
--!strict
local Template = {
    SchemaVersion = 1,
    Coins = 0,
    Rebirths = 0,
    Keys = {} :: { [string]: { keyDefId: string, obtainedAt: number } },
    UnlockedRecipes = {} :: { [string]: boolean },
    RebirthItems = {} :: { [string]: boolean },
    ProcessedReceipts = {} :: { [string]: boolean }, -- idempotence ProcessReceipt
}
return Template
```

- Les entrées de `Keys` sont indexées par un **UID d'instance de touche** (généré serveur, ex.
  `HttpService:GenerateGUID(false)`), pas par le type de touche — indispensable pour le trading et The Rarest.
- Ne stocker que des types sérialisables (pas d'Instance, pas de fonction, pas de clés mixtes).

## Cycle de session (session-locking)

```luau
local profile = PlayerStore:StartSessionAsync(`Player_{player.UserId}`, {
    Cancel = function()
        return player.Parent ~= Players
    end,
})
if profile == nil then
    player:Kick("Données verrouillées par une autre session, rejoins dans un instant.")
    return
end
profile:AddUserId(player.UserId) -- GDPR
profile:Reconcile()              -- complète les champs manquants depuis le template
profile.OnSessionEnd:Connect(function()
    Profiles[player] = nil
    player:Kick("Session de données terminée.")
end)
if player.Parent == Players then
    Profiles[player] = profile
else
    profile:EndSession()
end
```

Règles :
- **Une session = un serveur.** Le session-locking empêche deux serveurs d'écrire le même profil ;
  ne jamais le contourner ("ForceLoad" sauvage, lecture directe DataStore).
- `profile:EndSession()` dans `PlayerRemoving` (et pour tous les joueurs dans `game:BindToClose`).
- Toute écriture passe par `profile.Data` en mémoire ; ProfileStore autosave. Pas de save manuel par action.
- Aucun code ne touche `profile.Data` avant que la session soit active ; tout remote qui arrive avant
  répond "pas prêt" (cf. `NotProcessedYet` pour ProcessReceipt).

## Migration de schéma

- `SchemaVersion` dans le template. Au chargement, après `Reconcile()`, exécuter les migrations en chaîne :

```luau
local Migrations: { [number]: (data: any) -> () } = {
    [1] = function(data) -- v1 -> v2 : exemple
        data.Gems = data.Gems or 0
    end,
}
while profile.Data.SchemaVersion < CURRENT_VERSION do
    Migrations[profile.Data.SchemaVersion](profile.Data)
    profile.Data.SchemaVersion += 1
end
```

- `Reconcile` AJOUTE les champs manquants mais ne transforme jamais les existants : tout renommage,
  changement de forme ou suppression passe par une migration numérotée. Ne jamais éditer une migration
  déjà déployée — en ajouter une nouvelle.

## Trading sans duplication

Le dupe classique : retirer l'item du profil A, crash avant de l'ajouter au profil B (ou l'inverse → duplication).

- Un trade n'implique que des joueurs **du même serveur**, tous deux avec session active. Grâce au
  session-locking, les deux profils sont en mémoire sur CE serveur : l'échange est alors une mutation
  **synchrone, sans aucun yield** entre le retrait chez A et l'ajout chez B — atomique du point de vue Luau.
- Vérifier juste avant la mutation (même frame) : les deux joueurs présents, sessions actives, A possède
  encore l'UID, B a la place. Tout yield (confirmation, son, remote) se fait AVANT ou APRÈS, jamais au milieu.
- Identifier les items par UID d'instance : un UID ne peut exister que dans un seul profil ; en cas de bug,
  la détection de doublon est possible (logs des trades avec UID, timestamps, les deux UserId).
- Verrou d'état par joueur (`player -> tradeSession`) pour empêcher un joueur d'être dans deux trades ou de
  vendre un item en cours de trade.
- Pour The Rarest : le trade suit les mêmes règles, plus la mise à jour du registre global d'unicité (voir
  CLAUDE.md — MemoryStore/DataStore global).
