# TESTING — tests manuels

## Test 1 — Unicité globale de TheRarest (cross-serveurs)

Objectif : prouver qu'il ne peut JAMAIS exister deux exemplaires de
`key_therarest`, même avec deux serveurs qui tirent en même temps.

Pré-requis :
- Jeu publié (les DataStores/MemoryStores ne sont pas partagés entre sessions
  Studio ; ce test doit tourner sur des serveurs live).
- Temporairement, dans `Config.RARITIES`, monter `dropWeight` de TheRarest à `50`
  et baisser `UnsoldDespawnSeconds` à `20` pour accélérer le test. REMETTRE les
  valeurs après le test.

Procédure :
1. Publier, puis ouvrir DEUX serveurs distincts (deux comptes sur deux appareils,
   ou "serveurs privés" x2). Vérifier dans la console dev que les JobId diffèrent.
2. Observer les spawns pendant ~2 minutes sur les deux serveurs.
   **Attendu** : au plus UN exemplaire de "The Rarest Key" apparaît, tous serveurs
   confondus. Tous les autres rolls TheRarest sont rétrogradés en Secret.
3. Ne pas l'acheter. Attendre le despawn (20 s).
   **Attendu** : l'exemplaire peut réapparaître ensuite (sur n'importe quel
   serveur) — le claim a été libéré — mais toujours un seul à la fois.
4. L'acheter, puis quitter le serveur avec la touche EN MAIN (sans la déposer).
   **Attendu** : la touche est perdue et le claim libéré → elle peut respawn.
5. L'acheter, la déposer en base, quitter, revenir.
   **Attendu** : elle est dans l'inventaire (profil), et plus AUCUN spawn de
   TheRarest ne se produit nulle part (claim détenu à vie par le profil).
6. Vérification directe du claim : dans la console serveur d'un serveur live,
   `game:GetService("DataStoreService"):GetDataStore("TheRarestV1"):GetAsync("claim")`
   → table `{placeId, jobId, at}` quand claimé, `nil` quand libéré.

Cas de panne (fail-closed) : si l'API DataStore est en erreur pendant le test
(simulable en coupant l'accès API), **aucun** TheRarest ne doit spawner — le
système préfère ne pas spawner plutôt que risquer un doublon.
