# DEPLOY — mise en route dans Roblox Studio et publication

## 1. Ouvrir le jeu dans Studio

Deux options :

**Option A — place file :**
```sh
rojo build -o build/KeysoundForest.rbxl
```
puis double-cliquer sur `build/KeysoundForest.rbxl`.

**Option B — workflow live (recommandé en dev) :**
```sh
rojo serve          # laisser tourner dans un terminal
```
Ouvrir un Baseplate (ou le .rbxl ci-dessus) dans Studio → onglet **Plugins** →
bouton **Rojo** → **Connect** (`localhost:34872`). Chaque sauvegarde dans VS Code
est alors synchronisée en direct.

> Plugin manquant ? `rojo plugin install` puis redémarrer Studio.

## 2. Activer l'accès API (OBLIGATOIRE pour tester les données)

Studio → **File → Game Settings → Security** →
✅ **Enable Studio Access to API Services**

Requis pour ProfileStore (DataStore) et le claim TheRarest (MemoryStore/DataStore).
Sans ça, chaque joueur est kické avec « Your data is locked… » au join.
Note : Game Settings n'est disponible que si le place est publié (fais une
première publication à vide si besoin, étape 4).

## 3. Tester en multi-client (indispensable)

Studio → onglet **Test** → section **Clients and Servers** →
Players : **2** (ou 3) → **Start**.

À valider à deux joueurs minimum :
- vol : joueur B prend une touche exposée dans la base de A, A reçoit la notif ;
- barrière : fermée par A (levier ou bouton HUD), B est bloqué physiquement ET
  le prompt « Take » refuse ; cooldown 80 s visible par les deux ;
- frappe : B frappe A qui porte une touche (remote MeleeHit) → la touche tombe,
  ramassable par les deux après le délai de grâce ;
- sol sonore : chaque joueur entend les pas de l'autre avec le son de SA touche
  équipée, volume décroissant avec la distance (silencieux tant que les
  PLACEHOLDER_SOUND_ID ne sont pas remplacés — voir TODO.md).

## 4. Publier

Studio → **File → Publish to Roblox As…** → choisir **ton groupe** comme
créateur → créer/sélectionner l'expérience « Keysound Forest ».

## 5. Post-publication

1. Remplacer tous les PLACEHOLDER listés dans [TODO.md](TODO.md) :
   sons des touches, sons UI, Developer Products.
2. Dérouler le test manuel d'unicité TheRarest ([TESTING.md](TESTING.md)) sur
   des serveurs live.
3. Rebuild + republier après chaque remplacement d'ids
   (`rojo build -o build/KeysoundForest.rbxl` ou re-sync via le plugin).
