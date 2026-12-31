# Règles communes à toutes les applis

Le site, Android TV, Apple TV et LG doivent se comporter pareil. Chaque règle est décrite ici une fois et vérifiée par des cas partagés, dans ce dossier.

Le site et LG partagent le même code. Kotlin et Swift réécrivent la règle et jouent les mêmes cas.

## Synchronisation

Cas partagés : `synchro.json` et `refus.json`. Code du site et de LG : `src/utils/syncOps.ts`.

- Une appli envoie seulement ce qui a changé, jamais une liste entière qui effacerait l'ajout d'un autre appareil.
- Un envoi raté est gardé, puis renvoyé avant les suivants. Un refus définitif du serveur (400, 403, 404, 413…) est abandonné. Une panne passagère, jamais.
- Titre ouvert sur deux appareils : la dernière ouverture gagne.
- Titre retiré ailleurs : il ne revient pas.
- Se déconnecter d'une télé envoie d'abord ce qui attend, puis efface l'historique et les listes de la télé, jamais du compte (`deconnexion.json`).
- Profil entièrement vide reçu du serveur : les reprises de l'appareil sont gardées.
- « Historique désactivé » vient du compte. Les télés le suivent, sans le modifier.

## Code parental

Cas partagés : `parental.json`. Compte relié : le serveur garde le code et le vérifie (`API/Mainapi/utils/parentalCode.js`), pour tous les appareils. Télé sans compte : le code reste sur elle.

- Quatre chiffres, facultatif, gardé haché.
- Profil limité : le code est demandé pour lever la limite, passer sur un profil moins limité, gérer les profils, relier un compte ou se déconnecter (le site : déconnecter n'importe quel appareil). Un profil sans limite ne le demande pas, même au lancement.
- Compte relié : le serveur le demande aussi, quel que soit le profil ouvert, pour lever une limite, ajouter ou supprimer un profil.
- Compte délié alors qu'un code existe : la limite la plus stricte reste sur la télé.
- Cinq erreurs : pause de 60 secondes, puis une nouvelle pause à chaque erreur. Relancer l'appli n'y change rien. Compte relié : le serveur oublie les erreurs après 24 heures sans essai raté.
- Code oublié : compte relié, en choisir un autre sur le site après s'être reconnecté avec le moyen de connexion d'origine ; télé sans compte, réinstaller l'appli.
