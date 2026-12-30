# Règles communes à toutes les applis

Le site, Android TV, Apple TV et LG doivent se comporter pareil. Chaque règle est décrite ici une fois et vérifiée par des cas partagés, dans ce dossier.

Le site et LG partagent le même code. Kotlin et Swift réécrivent la règle et jouent les mêmes cas.

## Synchronisation

Cas partagés : `synchro.json`. Code du site et de LG : `src/utils/syncOps.ts`.

- Une appli envoie seulement ce qui a changé, jamais une liste entière qui effacerait l'ajout d'un autre appareil.
- Un envoi raté est gardé, puis renvoyé avant les suivants. Un refus définitif du serveur n'est pas renvoyé.
- Titre ouvert sur deux appareils : la dernière ouverture gagne.
- Titre retiré ailleurs : il ne revient pas.
- Profil entièrement vide reçu du serveur : les reprises de l'appareil sont gardées.
- « Historique désactivé » vient du compte. Les télés le suivent, sans le modifier.

## Temps regardé

Cas partagés : `temps-regarde.json`. Code du site et de LG : `src/utils/wrappedTrackerCore.ts`. Sert au bilan de l'année et au parrainage.

- Seul le temps où l'image avance compte : ni pause, ni chargement, ni veille. Une avance rapide ou un retour en arrière n'ajoute rien.
- Exception : sur le site, le lecteur intégré d'un autre site ne dit pas s'il est en pause. Son temps compte tant que la page est ouverte et visible.
- Un film ou un épisode regardé en salon compte comme ailleurs, pour chaque participant.
- Le temps appartient au titre en cours : un autre épisode ou la fermeture envoie d'abord le reste de l'ancien.
- Envoi toutes les 30 secondes. Un envoi raté est gardé, 60 secondes au plus, et retenté une fois 4 secondes après.
- Collecte refusée dans les réglages du profil : rien n'est compté ni envoyé. Les télés reçoivent ce choix, sans le modifier. Sur LG et Apple TV, rien ne part tant qu'il n'a pas été reçu.
- Le serveur ne crédite jamais plus que le temps réel d'un profil, même sur deux appareils à la fois.

Dans `tracker`, les étapes se jouent dans l'ordre : `wait` avance l'horloge, en secondes ; `tick` est l'envoi périodique.
