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

## WatchParty

Cas partagés : `watchparty-tv.json` (télés) et `watchpartySyncPolicy.json` (site, serveur et télés).

- Chacun lit sa propre source : le salon ne partage que la position, la pause et la vitesse.
- Sans les commandes, une pause est personnelle. En Fluide, un saut aussi, et la lecture reprend où elle était ; en Synchro, un saut est annulé et la lecture revient sur le salon. Salon en pause : la lecture attend le salon, un second appui annule.
- Fluide : l'écart se rattrape à 3 % de vitesse, jamais par un saut ; dès 5 s, « Rejoindre » est proposé.
- Synchro : 5 % de vitesse. À 1 s de retard, le salon attend ; à 1 s d'avance, le lecteur attend sur place.
- Une vidéo saute seulement pour se placer (arrivée, autre vidéo) ou suivre le saut de quelqu'un.
- Coupure de plus de 5 s : en Fluide, la personne reprend où elle était ; en Synchro, le salon l'attend, et qui commande peut choisir « Ne plus attendre ». « Quitter » ne fait attendre personne.
- Classique : règle du site, `classicSyncThreshold`. L'invité se replace au-delà de 1,5 s en lecture et de 0,5 s à l'arrêt, sans correction de vitesse.
- L'hôte change d'épisode : les autres ouvrent le même. Un invité ne passe pas à l'épisode suivant tout seul.
- Un flux qui demande des en-têtes, ou lié à l'appareil, n'est pas proposé aux autres.
- Un salon réunit des inconnus : les télés masquent la WatchParty pour un profil limité, et quittent le salon si la limite arrive en cours de route.
- Restent sur le site : exclure quelqu'un, reprendre les commandes, le minuteur et le vote de pause.

## Passer l'intro

Cas partagés : `passer.json`. Code du site et de LG : `src/utils/segmentConsensus.ts` et `src/utils/skipSegmentPrefs.ts`.

- Les choix se font sur le site ; les télés les reçoivent du compte et ne les envoient jamais.
- Rien, bouton ou saut tout seul, type par type. Sans choix : le bouton.
- Un passage est sauté tout seul une fois ; revenir en arrière permet de le revoir.
- Un type coupé n'a ni bouton, ni marque sur la barre, et n'annonce plus la fin de l'épisode.
- Salon conduit par quelqu'un d'autre : rien n'est sauté.

## Recherche d'une saga ou d'une personne

Cas partagés : `recherche.json`.

- Sagas puis personnes au-dessus des films, seulement s'il y en a. En panne ou après 3 s, la grille s'affiche sans elles.
- Une personne a une photo, un titre connu, et chaque mot tapé commence un mot de son nom. Six au plus.
- Une saga a une affiche et au moins deux films avec affiche permis au profil. Quatre au plus.
- Recherches récentes : une liste par profil, gardée sur la télé. Sans compte relié, celle de la télé.

## Explorer

Cas partagés : `explorer.json`.

- Grille filtrée : les notes demandent assez de votes, et « Plus récents » s'arrête à aujourd'hui.
- Passer des films aux séries garde les filtres. Un genre sans équivalent est retiré.
- Saga : films dans l'ordre de sortie. Seule la marque « Vu » compte. Le prochain à voir est le premier film sorti et pas encore vu.
- Calendrier : 30 jours, un titre une seule fois, les titres suivis en tête de chaque jour.
- CinéGraph, Listes partagées et Demandes sont cachés à un profil limité. Mon année demande en plus un compte relié.
- Alertes d'épisode : même clé et même format que le site. Une alerte passée est retirée.
- Toutes les pages suivent la limite d'âge du profil.

## Noms de genres

Cas partagés : `genres.json`, un nom par identifiant TMDB, en français et en anglais.

- Le nom vient de l'identifiant, jamais du texte de TMDB. Un genre absent de la table garde le nom de TMDB.
- La table ne sert qu'aux genres : un mot-clé peut avoir le même numéro.

## CinéGraph

Cas partagés : `cinegraph.json`, tirés du calcul du site (`src/services/cineGraph/build.ts`).

- Un titre n'apparaît qu'une fois, dans la zone la plus forte ; ses autres liens sont des raisons en plus.
- Ordre des zones : équipe, saga, réalisateur, acteurs, ambiance. Pour un artiste, son métier principal d'abord.
- Une ambiance s'explique toujours : un thème commun, ou deux genres.

## Listes partagées

Cas partagés : `listes-partagees.json`.

- Un code se tape seul ou avec son adresse. Chaque titre n'est montré qu'une fois.
- Une liste vient d'un autre membre : seules les affiches de TMDB et les avatars de Movix sont chargés.

## Mon année et Demandes

Cas partagés : `annee-demandes.json`.

- Mon année s'ouvre sur l'année en cours, et en janvier sur celle qui vient de finir. Première année : 2024.
- Une année pas assez remplie montre l'avancement vers le bilan. Un chiffre absent n'est pas montré.
- La TV en direct n'a pas de fiche : elle ne figure pas dans les titres de l'année.
- Demandes : un état inconnu se lit « En attente », la saison 0 veut dire toute la série, une ligne abîmée est écartée.
- Demander un titre et voter restent sur le site, qui vérifie que ce n'est pas un robot.

## Rangées de l'accueil et des pages

Liste unique : `src/data/rows.json`, lue par toutes les applis. Une rangée ajoutée, déplacée ou renommée l'est dans ce fichier seulement.

- « Reprendre » vient toujours en premier, avant la liste `home`.
- `params` : demande TMDB. Une valeur comme `-120` est la date d'il y a 120 jours.
- `rank` : Top 10, dix titres numérotés. `anime` : catalogue des animés, par le serveur.
- `month` : la rangée n'existe que ce mois-là.
- `kind` : rangée qui ne vient pas d'une demande TMDB. `providers` : plateformes de la liste `providers` (identifiants TMDB). `sagas` : les vingt premières de la liste `sagas`. `because`, `genres` et `also` : recommandations du profil, données par le serveur ; `each` est le titre de chaque groupe.
- Une rangée sans données ne s'affiche pas. La limite d'âge s'applique à toutes.
- `homeExtras` : rangées qu'une télé peut ajouter à son accueil.
