# DECISIONS — choix de design pris pendant le développement du MVP

Décisions standards du genre (Steal a Brainrot / Grow a Garden) prises sans blocage,
à challenger plus tard si besoin.

- **Revenu passif** : chaque touche stockée en base génère des coins par seconde
  (`IncomePerSecBase × valueMultiplier × (1 + Rebirths × RebirthIncomeBonus)`), c'est la
  boucle économique principale (comme les brainrots posés en base).
- **Une touche en main à la fois** (`Config.CARRY.MaxCarried = 1`) : force les
  allers-retours et crée des fenêtres de vol.
- **Touche portée = non persistée** : une touche n'entre dans le profil (ProfileStore)
  qu'au dépôt en base. Un porteur qui quitte le serveur perd la touche portée
  (anti-duplication ; standard du genre). Exception : TheRarest — son claim global est
  libéré si l'exemplaire est détruit, pour qu'il puisse réapparaître.
- **TheRarest peut sortir du tirage pondéré** avec un poids infime (0.01), mais chaque
  roll est soumis à un claim global atomique cross-serveurs (MemoryStore + fallback
  DataStore). Si le claim échoue, le roll est rétrogradé en Secret. (Révision de la
  décision initiale "poids 0" pour coller au cahier des charges du milestone 3.)
- **Barrière** : bloque physiquement tout le monde côté serveur ; le client du
  propriétaire désactive localement la collision pour pouvoir passer (la physique du
  propre personnage est client-authoritative). La sécurité ne repose PAS sur la
  physique : toute action de vol re-vérifie l'état de la barrière côté serveur.
- **Équipement du son par instanceId** (pas par keyId) : si la touche équipée est volée,
  le serveur déséquipe automatiquement.
- **Remotes** : réplication des états passifs (touche équipée, invisibilité, état de
  barrière) via des attributs d'Instance répliqués plutôt que des RemoteEvents dédiés —
  moins de surface d'attaque, synchronisation gratuite pour les joueurs qui arrivent
  en cours de partie.
- **Rebirth** : reset des coins uniquement ; l'inventaire de touches et les objets
  rebirth sont conservés. Chaque rebirth : +50 % de revenus et déblocage du palier
  (recettes + objets boutique).
- **X-ray et détecteurs** : rendu purement client (les données nécessaires sont déjà
  répliquées par Roblox). Un exploiteur peut se les donner visuellement — assumé,
  aucun avantage serveur n'en découle.
- **Sons via assets intégrés du moteur** (`rbxasset://sounds/…`) plutôt que des
  placeholders muets : chaque touche obtient une voix distincte par la paire
  (son de base, `soundPitch`). Aucune dépendance à un upload ; les ids restent
  remplaçables un par un dans `Config.SOUNDS` pour la version finale.
- **Décor procédural déterministe** (MapService, seed fixe dans `Config.MAP`) :
  arbres/rochers/touches géantes décoratives générés au boot si `Workspace/Forest`
  n'existe pas. Une map construite à la main dans Studio (dossier `Forest`)
  désactive automatiquement la génération.
- **Leaderstats natifs** (Coins/Rebirths) + valeur totale de la base affichée sur
  son billboard — boucle de compétition standard du genre.
- **Boutique Robux** : les produits avec `productId = 0` s'affichent "Soon" et sont
  inactifs ; ils s'activent seuls une fois les vrais ids Developer Products remplis.
