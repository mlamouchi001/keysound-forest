# Keysound Forest

## Le jeu

Jeu Roblox de collection/vol dans une forêt parsemée de **touches de clavier géantes**, chacune dotée d'un son
satisfaisant unique. Les joueurs achètent des touches (monnaie du jeu), les transportent en main jusqu'à leur base
(la touche tombe si le porteur est frappé), et peuvent voler celles des autres joueurs. Chaque base possède une
barrière fermable avec un cooldown de 80 secondes. Le sol est sonore : chaque pas joue le son de la touche équipée.
Un chaudron de fusion permet de combiner des touches selon des recettes débloquées par rebirth, et une boutique
rebirth vend des objets utilitaires (cape d'invisibilité, sniper, x-ray, détecteurs par rareté).

### Raretés (8)

Common, Uncommon, Rare, Epic, Mythic, Legendary, Secret, **The Rarest** — ce dernier est un exemplaire UNIQUE
à travers tous les serveurs (unicité globale cross-serveurs).

### Vocabulaire du projet

- **Key** : une touche de clavier collectionnable, avec un son unique et une rareté.
- **Rarity** : l'un des 8 niveaux de rareté ci-dessus ; détermine poids de drop, prix et valeur.
- **Base** : la zone personnelle d'un joueur où il stocke ses touches.
- **Barrier** : la barrière fermable d'une base ; cooldown de 80 s entre deux fermetures.
- **Cauldron** : le chaudron de fusion ; combine des touches selon des recettes débloquées par rebirth.
- **Rebirth** : prestige/reset qui débloque recettes de fusion et boutique rebirth.
- **Detector** : objet rebirth qui signale les touches d'une rareté donnée.

## Stack

- **Rojo** (sync/build), **Wally** (packages), **Selene** (lint), **StyLua** (format), **Lune** (scripts), gérés par **Rokit** (`rokit.toml`).
- Langage : **Luau strict** (`--!strict`).
- Données joueurs : **ProfileStore** (`lm-loleris/profilestore@1.0.3`, installé via Wally dans `ServerPackages/`).

### Arborescence

- `src/server/` → `ServerScriptService.Server` — toute la logique autoritaire.
- `src/client/` → `StarterPlayer.StarterPlayerScripts.Client` — rendu, input, sons locaux.
- `src/shared/` → `ReplicatedStorage.Shared` — types, constantes (`Config.luau`), remotes (`Remotes.luau`).
- `Packages/` → `ReplicatedStorage.Packages`, `ServerPackages/` → `ServerScriptService.ServerPackages` (générés par Wally, non versionnés).

### Commandes

```sh
rojo serve                                # sync live vers Studio
rojo build -o game.rbxl                   # build d'un place file
rojo sourcemap --output sourcemap.json    # sourcemap pour luau-lsp
selene src/                               # lint
stylua src/                               # format
wally install                             # installer les dépendances
```

## Règles d'architecture — NON NÉGOCIABLES

1. **`--!strict` en tête de chaque fichier Luau.** Aucune exception.
2. **Serveur autoritaire.** Économie, inventaire, rareté, vol, barrière, fusion vivent dans `src/server`
   UNIQUEMENT. Le client affiche et demande ; il ne décide jamais.
3. **Toute donnée reçue d'un RemoteEvent/RemoteFunction est hostile.** Valider côté serveur avant toute action :
   type, bornes, ownership, cooldown. Ne jamais faire confiance à une position, un prix, un identifiant d'item
   ou un état envoyé par le client.
4. **Remotes déclarés uniquement dans `src/shared/Remotes.luau`.** Pas de création de remotes ailleurs.
5. **Données joueurs : ProfileStore avec session-locking.** Jamais de DataStore direct.
6. **The Rarest : unicité globale** garantie via MemoryStore/DataStore global (conception à faire — un seul
   exemplaire cross-serveurs, avec gestion des courses entre serveurs).
7. **Sons.** Jamais de son joué par décision client pour un autre joueur. Le serveur réplique l'état
   (touche équipée, événement de pas, etc.), et chaque client joue localement ce que cet état implique.

## Workflow

Après chaque tâche : exécuter `stylua src/` puis `selene src/` et corriger toutes les erreurs avant de conclure.

## Skills du projet

- `.claude/skills/luau-security/` — checklist anti-exploit (validation des remotes, sanity checks, ProcessReceipt).
- `.claude/skills/roblox-data/` — patterns ProfileStore (template, session-locking, Reconcile, migrations, trading).
- `.claude/skills/keysound-gameplay/` — règles métier (raretés et poids de drop, barrière, fusion, objets rebirth).
