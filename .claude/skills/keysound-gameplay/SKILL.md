---
name: keysound-gameplay
description: Règles métier de Keysound Forest — table des 8 raretés et poids de drop, cycle de barrière 80 s, règles de fusion du chaudron, objets rebirth. À charger pour toute feature de gameplay, d'économie ou d'équilibrage.
---

# Règles métier Keysound Forest

Source de vérité des valeurs : `src/shared/Config.luau`. Ce skill décrit les règles ; les nombres exacts
vivent dans Config.luau et sont paramétrables (ne jamais dupliquer les valeurs en dur ailleurs).

## Raretés et poids de drop

8 raretés, de la plus commune à l'unique. Poids de drop par défaut (paramétrables dans Config) :

| Rareté     | Poids (défaut) | Notes |
|------------|----------------|-------|
| Common     | 55             | |
| Uncommon   | 25             | |
| Rare       | 12             | |
| Epic       | 5              | |
| Mythic     | 2              | |
| Legendary  | 0.8            | |
| Secret     | 0.2            | jamais annoncée dans le lore/UI de drop standard |
| TheRarest  | 0              | JAMAIS obtenue par tirage pondéré — attribution contrôlée globalement |

- Tirage : somme des poids, tirage uniforme serveur (`Random.new()` serveur, jamais côté client).
- **TheRarest a un poids de 0 dans la table** : son attribution passe exclusivement par le système
  d'unicité globale (MemoryStore/DataStore global, un seul exemplaire cross-serveurs). Aucun chemin de
  code de drop normal ne doit pouvoir la produire.
- Chaque touche (KeyDef) a : id, nom, rareté, soundId, prix boutique, et ses éventuelles recettes.

## Barrière de base — cycle 80 s

- La barrière d'une base peut être **fermée** par son propriétaire ; le **cooldown est de 80 secondes**
  (`Config.BarrierCooldown = 80`).
- Machine à états serveur : `Open -> Closed (durée de protection) -> Open`, avec `lastClosedAt` par base ;
  une demande de fermeture pendant le cooldown est rejetée serveur (et l'UI affiche le temps restant).
- Barrière fermée = aucun vol possible dans cette base ; la vérification se fait côté serveur AU MOMENT
  de l'action de vol (jamais en se fiant à l'état affiché par le client).
- Le cooldown persiste au respawn du propriétaire (état par base, pas par personnage).

## Chaudron de fusion

- Le chaudron combine N touches (entrées) en une touche (sortie) selon des **recettes**.
- Les recettes sont **débloquées par palier de rebirth** : chaque recette a `requiredRebirth`.
  Un joueur ne peut lancer que les recettes dont `profile.Data.Rebirths >= requiredRebirth`.
- Validation serveur d'une fusion : joueur possède TOUS les UID d'entrée, recette débloquée, chaudron à
  portée, pas de fusion déjà en cours pour ce joueur. Les entrées sont retirées et la sortie ajoutée dans
  la même mutation synchrone (pas de yield au milieu — même règle que le trading).
- Les entrées sont consommées définitivement. La sortie est une nouvelle instance (nouvel UID).
- Aucune recette ne produit TheRarest.

## Objets rebirth (boutique rebirth)

Achetables uniquement avec la monnaie/les points de rebirth ; effets appliqués côté serveur, rendus côté client :

- **Cape d'invisibilité** : rend le joueur invisible aux autres joueurs pendant une durée limitée
  (l'invisibilité est un état serveur répliqué ; le client du porteur se voit toujours).
- **Sniper** : permet de frapper un porteur de touche à longue distance pour le faire dropper
  (le drop est calculé serveur à la position serveur du porteur).
- **X-ray** : voit à travers les murs/bases (rendu purement local chez l'acheteur, à partir d'états
  que le serveur accepte de lui répliquer — ne jamais répliquer plus que ce que l'objet autorise).
- **Détecteurs par rareté** : un détecteur par rareté (Rare, Epic, Mythic, Legendary, Secret…) qui signale
  les touches de cette rareté à proximité. Le serveur ne pousse au client que les détections autorisées
  par les détecteurs possédés.

## Sol sonore

- Chaque pas d'un joueur joue le son de la touche qu'il a équipée. Réplication : le serveur réplique
  "joueur X a équipé la touche Y" ; chaque client joue localement les sons de pas des personnages qu'il
  voit. Jamais de `RemoteEvent` "joue ce son" initié par un client pour les autres.

## Réflexes d'équilibrage

- Tout nouveau nombre de gameplay (prix, poids, durée, portée) va dans `src/shared/Config.luau`.
- Le client peut LIRE Config (il est dans shared) pour l'affichage, mais le serveur re-vérifie toujours
  avec sa propre copie — Config partagé n'est une autorité que côté serveur.
