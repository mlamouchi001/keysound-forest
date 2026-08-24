---
name: luau-security
description: Checklist anti-exploit Roblox — validation des remotes, sanity checks serveur, idempotence de ProcessReceipt, pièges classiques. À charger avant d'écrire ou de relire tout code serveur qui touche aux remotes, à l'économie ou aux drops.
---

# Sécurité Luau / anti-exploit

Principe unique : **le client est un attaquant**. Tout ce qui arrive d'un remote peut être forgé, rejoué,
spammé ou envoyé dans le désordre par un exploiteur avec un exécuteur.

## Checklist de validation d'un remote (dans l'ordre)

Pour CHAQUE handler de RemoteEvent/RemoteFunction côté serveur :

1. **Type** : vérifier `typeof()` de chaque argument avant tout usage. Un client peut envoyer `nil`, une table,
   un `Instance`, un NaN, un nombre négatif ou `math.huge` là où on attend un petit entier.
   ```luau
   if typeof(keyId) ~= "string" or #keyId > 64 then return end
   if typeof(amount) ~= "number" or amount ~= amount or amount ~= math.floor(amount) then return end
   ```
2. **Bornes** : clamp/rejeter les valeurs hors domaine (quantités ≤ 0, index hors table, enum inconnu).
   Rejeter, ne pas clamper, quand la valeur hors bornes signale un exploit.
3. **Ownership** : le joueur qui appelle possède-t-il réellement l'objet ? Ne jamais accepter un identifiant
   d'item d'un autre joueur, ni une référence d'Instance hors de sa portée légitime.
4. **État** : l'action est-elle légale MAINTENANT ? (le joueur est vivant, sa barrière est ouverte, la touche
   est encore au sol, la recette est débloquée par son niveau de rebirth…)
5. **Cooldown / rate-limit** : chaque remote sensible a un cooldown serveur par joueur (table `lastCall[userId]`).
   Débouncer aussi les remotes "inoffensifs" — le spam de remote est un vecteur de DoS serveur.
6. **Seulement ensuite** : muter l'état, puis répliquer.

## Sanity checks physiques

- **Distance** : pour ramasser/voler/acheter/déposer, vérifier `(charPos - targetPos).Magnitude <= MAX_DIST`
  côté serveur. Ne JAMAIS utiliser une position envoyée par le client — lire `HumanoidRootPart.Position`
  côté serveur.
- **Vitesse / téléportation** : si une action suppose un déplacement, vérifier que la distance parcourue depuis
  le dernier check est plausible (`dist / dt <= maxSpeed * marge`). Tolérer la latence (marge ×1.5–2),
  logger avant de punir.
- **Ligne de vue / murs** : pour le vol en base, vérifier que la barrière est bien ouverte côté serveur au moment
  de l'action, pas au moment où le client a affiché le bouton.

## ProcessReceipt (achats Robux) — idempotence obligatoire

`ProcessReceipt` peut être appelé PLUSIEURS FOIS pour le même achat (retry Roblox après crash/timeout).

- Clé d'idempotence : `receiptInfo.PurchaseId` (le stocker dans le profil du joueur, PAS en mémoire).
- Pattern : dans la transaction de sauvegarde du profil, si `PurchaseId` déjà présent → retourner
  `PurchaseGranted` sans re-créditer. Sinon créditer + enregistrer le `PurchaseId` atomiquement,
  puis retourner `PurchaseGranted`.
- Retourner `NotProcessedYet` si le profil n'est pas chargé (session lock pas acquis) — Roblox réessaiera.
- Ne JAMAIS retourner `PurchaseGranted` avant que le crédit soit durablement dans le profil.

## Pièges classiques du projet

- **Trust de la position client** : le drop d'une touche quand le porteur est frappé doit être calculé serveur
  (position du serveur au moment du hit), sinon un exploiteur "drop" sa touche à travers la map.
- **Race sur les drops de touches** : deux joueurs ramassent la même touche au sol dans la même frame.
  Le pickup doit être sérialisé : marquer la touche `claimed = userId` de façon atomique (une seule table
  serveur, un seul point d'entrée) avant de la donner ; le second appel voit `claimed` et échoue proprement.
- **Race achat/solde** : lire-le-solde-puis-débiter en deux temps permet le double-achat. Débiter et vérifier
  dans la même fonction synchrone, sans yield entre la vérification et la mutation.
- **Remotes "debug" oubliés** : tout remote présent en prod est appelable par n'importe qui. Pas de remote
  de test dans `src/shared/Remotes.luau`.
- **Réplication involontaire** : ne rien mettre dans ReplicatedStorage qui révèle des secrets (positions des
  touches Secret/The Rarest, tables de drop exactes si elles doivent rester cachées).

## Réflexe final

Avant de conclure une tâche serveur : relire chaque handler ajouté et se demander
"qu'est-ce qu'un exécuteur peut envoyer ici pour dupliquer, voler ou crasher ?"
