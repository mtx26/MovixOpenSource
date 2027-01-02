# Règles communes à toutes les applis

Le site, Android TV, Apple TV et LG doivent se comporter pareil. Chaque règle est décrite ici une fois et vérifiée par des cas partagés, dans ce dossier.

Le site et LG partagent le même code. Kotlin et Swift réécrivent la règle et jouent les mêmes cas.

## Son et sous-titres d'office

Cas partagés : `sous-titres.json`. Code du site et de LG : `src/utils/autoTracks.ts`.

- Une préférence réglée passe avant tout.
- Son étranger : les français complets de la source, sinon le premier trouvé en ligne.
- VOSTFR : les français de la source, jamais en ligne (ils sont presque toujours dans l'image). Le son d'origine se lance.
- Son français : seulement les français forcés.

## Synchronisation

Cas partagés : `synchro.json` et `refus.json`. Code du site et de LG : `src/utils/syncOps.ts`.

- Une appli envoie seulement ce qui a changé, jamais une liste entière qui effacerait l'ajout d'un autre appareil.
- Un envoi raté est gardé, puis renvoyé avant les suivants. Un refus définitif du serveur (400, 403, 404, 413…) est abandonné. Une panne passagère, jamais.
- Titre ouvert sur deux appareils : la dernière ouverture gagne.
- Titre retiré ailleurs : il ne revient pas.
- Se déconnecter envoie d'abord ce qui attend, puis efface l'historique et les listes de l'appareil, jamais du compte, même si l'envoi a échoué (`deconnexion.json`). La clé VIP est retirée aussi. Les réglages restent.
- Profil entièrement vide reçu du serveur : les reprises de l'appareil sont gardées.
- « Historique désactivé » vient du compte. Les télés le suivent, sans le modifier.

## Réglages qui suivent le compte

Cas partagés : `reglages.json`. Code de LG : `app-webos/src/app/lib/followed.ts`.

- Langue, épisode suivant, écran de veille, style des sous-titres, choix de la source, version préférée et nom dans la WatchParty ont la même valeur sur le site et les télés, par profil. Sans compte, ils restent sur l'appareil.
- Première synchronisation d'un profil : le vrai choix du compte gagne. S'il n'a rien, ou la valeur d'origine du site, le vrai choix de l'appareil y est envoyé. Ensuite, la dernière modification gagne.
- Une télé réécrit seulement le champ changé, jamais un format plus récent qu'elle.
- « Langue de la télé » : cet appareil ne suit pas la langue du compte, qui ne change pas.
- « VO » n'existe pas sur le site : elle reste sur la télé.
- Qualité maximale et son 5.1 restent sur l'appareil.
- Se déconnecter laisse les derniers réglages sur l'appareil, sauf le nom de WatchParty du compte : il partirait dans le compte suivant. Celui tapé sur l'appareil avant de relier un compte revient.

## « Vu » et reprise

Cas partagés : `vu.json`. Code du site et de LG : `src/utils/watchProgress.ts`. Épisode suivant de LG : `API/Mainapi/utils/historyRules.js`.

- Un titre est « Vu » au début du générique de fin, à 95 % ou à la fin réelle. Jamais sous 60 secondes, ni quand l'historique est désactivé.
- Le marquage se fait une seule fois, au passage du seuil : un « Vu » retiré ne revient pas tout seul.
- La coche suit les marques seules, pas la position de lecture.
- La position n'est pas enregistrée dans les 30 premières ni les 30 dernières secondes. Un titre fini est enregistré à sa durée.
- « Reprendre » montre la rangée du serveur, avec seulement ce que l'appareil a changé depuis : un titre retiré ailleurs ne revient pas. Historique désactivé : rien, même sans réseau (`reprendre.json`).
- La fiche d'une série propose le dernier épisode regardé. S'il est fini, elle propose le suivant, saison suivante comprise, seulement s'il est déjà diffusé.

## Un titre, un seul état

Règle du serveur : `API/Mainapi/utils/historyRules.js` (`advancedTitles`, `leaveWatchlist`) et `historyOverview.js`. Les applis l'affichent, elles ne la recalculent pas.

Sans compte, il n'y a pas de serveur : l'appli applique elle-même la sortie d'« À voir ». Cas partagés : `quitte-a-voir.json`. Code du site et de LG : `src/components/profile/watchMarks.ts` (`settleWatchlist`).

- « À voir » : ajouté, pas commencé. « En cours » : au moins 5 % vus, ou un épisode vu. « Vu » : film fini, ou série dont tous les épisodes sortis sont vus. Sous 5 %, rien ne change.
- Un titre qui avance quitte « À voir ». La réponse de `/api/sync` le dit (`leftWatchlist`). Favoris et listes ne bougent pas.
- « En cours » se lit sur `/api/history/list?status=in_progress`. Un nouvel épisode sorti y remet une série vue ; `newSeason` annonce une nouvelle saison.
- « Retirer » enlève d'« En cours » et de « Reprendre », et garde la progression. Le titre revient à la prochaine lecture.
- Film vu relancé : il reste « Vu » et apparaît aussi dans « Reprendre ».
- Historique désactivé : une lecture ne change pas l'état d'un titre, une marque posée à la main si.

## Alertes de sortie

Cas partagés : `dates-de-sortie.json` (serveur), `alertes-films.json` et `alertes-series.json` (applis). Dates données par le serveur : `GET /api/releases`.

- Épisode : clé `episodeReleaseAlerts`. Film : clé `movieReleaseAlerts`, une alerte par film, pour la sortie choisie (`home` ou `cinema`).
- Série : clé `showReleaseAlerts`, une alerte par série. Elle suit le prochain épisode daté (`tv:id`), même annoncé plus tard, et reste jusqu'à ce qu'on la retire. Si cet épisode a déjà sa cloche, seule la cloche prévient. Pas de bouton pour une série terminée ou annulée, sauf pour retirer une alerte déjà posée.
- Film ou série sans date connue : `airDate` vaut `null`, l'alerte attend.
- « M'alerter » propose les sorties à venir. Sortie à la maison inconnue : proposée tant que le film est au cinéma depuis moins d'un an. Rien à proposer : pas de bouton. Délais d'un film ou d'une série : le jour même, 1 jour ou 7 jours avant.
- Les dates sont relues avant de montrer une alerte. Si une date change, l'alerte la suit et redevient active. Sans réponse, la date connue reste.
- « Mes alertes », dans « À voir », réunit les trois clés, la sortie la plus proche d'abord, celles sans date à la fin. Un profil limité en âge n'y voit que les titres permis.

## Questionnaire de Suggestions

Cas partagés : `suggestions.json`. Code du site et de LG : `src/utils/suggestionQuiz.ts`.

- Les mêmes six questions partout. Les trois genres les plus cités comptent, avec la durée et l'époque choisies.
- Une série se cherche avec les genres de séries de TMDB. Un genre qui n'y existe pas est laissé de côté.
- Rien ne convient : le genre le plus cité seul, puis un titre au hasard du même type. Un titre déjà proposé ne revient pas tant qu'il en reste d'autres.

## Page 4K

Cas partagés : `page-4k.json`. Code du site et de LG : `src/utils/uhdBoard.ts` et `src/components/uhd/uhdProgress.ts`.

- Sur les télés, la page vient d'« Explorer » et s'ouvre sur la 4K. Le filtre n'apparaît que si le serveur sait rendre plusieurs qualités.
- Un titre en route dit son temps restant seulement pendant l'encodage, une fois sa vitesse vue entre deux lectures ; sinon « En préparation » ou « En file d'attente ».
- Un profil limité en âge n'y voit que les titres permis.

## Commentaires d'une fiche

Cas partagés : `commentaires.json`. Code du site et de LG : `src/utils/timeAgo.ts`.

- Les télés les lisent seulement : écrire demande la vérification anti-robot du site.
- Rien pour un profil limité en âge, ni quand ils sont masqués dans les réglages du site (`settings_hide_comments_section`).
- Un spoiler reste caché jusqu'à OK. Un avatar qui ne vient pas de Movix n'est jamais chargé.
- Plus de sept jours : la date, sinon « il y a … ».

## Épisode suivant

Cas partagés : `next` de `vu.json`.

- Le lecteur propose l'épisode suivant au début du générique de fin, sinon dans les 25 dernières secondes.
- Il le lance après 10 secondes, sauf si l'enchaînement est désactivé dans les réglages.
- Après « Regarder le générique », l'épisode suivant part à la fin du générique, si l'enchaînement est actif.
- Télés, vidéo au bout (`fin-video.json`) : l'enchaînement coupé, la carte de l'épisode suivant reste et rien ne part tout seul ; sans épisode suivant, la vidéo se ferme.
- Fin d'un film, télés et site : rien pendant le générique. Au bout de la vidéo, la suite de sa saga si elle est sortie (`explorer.json`, `sagaNext`), sinon « Tu pourrais aimer » : les trois premières recommandations de TMDB permises au profil. OK ouvre la fiche du film choisi, avec son année, son âge, sa note, sa durée, ses genres et son résumé. Rien ne part tout seul. Rien n'est proposé dans une WatchParty.
- Télés, Gauche et Droite (`sauts.json`) : des appuis séparés de moins de 0,45 s se suivent, et le saut grandit.
- Après 3 épisodes enchaînés sans action, il demande « Tu regardes toujours ? ». Sur les télés, Retour ferme alors la vidéo et garde la place.
- Un épisode pas encore diffusé n'est ni proposé ni lancé.
- Fiche de la série illisible : l'épisode suivant de la même saison, seulement si sa date est connue et passée (`nextUnread` de `vu.json` ; `airDate` absent du cas : pas d'épisode suivant dans la liste).

## « Vu » à la main, « Reprendre » et anti-spoil

Cas partagés : `vu-manuel.json`. Code du site et de LG : `src/components/profile/watchMarks.ts`.

- Une série est vue quand tous ses épisodes diffusés le sont. La marquer marque ces épisodes ; la démarquer les démarque.
- Un épisode pas encore diffusé ne peut pas être marqué.
- Un titre retiré de « Reprendre » revient s'il est regardé à nouveau.
- L'anti-spoil est éteint au départ. Allumé, il masque seulement les épisodes pas encore vus.

## Choix de la source

Cas partagés : `sources.json`. Code du site et de LG : `src/utils/qualityRule.ts`.

- La version préférée passe avant la qualité. Une source sans langue annoncée passe après les versions voulues.
- Dans une même version : d'abord les sources sous la qualité maximale, puis celles de hauteur inconnue, puis celles au-dessus (la plus basse d'abord), enfin les liens muets ou illisibles.
- Dans le lecteur, les sources sont rangées par fournisseur, dans l'ordre du site. Dans Vodix, la meilleure image d'abord ; ailleurs, l'ordre de lancement.
- « Auto », « Meilleure qualité » et « Plus basse qualité » s'enregistrent `manual`, `best` et `lowest`.
- En « Auto », dans la langue préférée, la plus haute qualité jusqu'à 1080p passe d'abord (1080 et 1088 lignes se valent) ; l'ordre des sources départage. La 4K passe après les hauteurs inconnues, et un lien muet en dernier.
  Toutes les plateformes mesurent les sources. Sur le site, si la première source de l'ordre n'annonce pas sa langue, les sources sans langue gardent la main, sauf si la meilleure est sous 720p, trop grande ou muette.
- La qualité maximale (sans limite, 1080p, 720p, 480p) est propre à l'appareil et n'est jamais synchronisée. Elle borne aussi l'image d'un flux à plusieurs définitions. Un choix fait dans le lecteur l'emporte.

## Favoris et listes

Cas partagés : `listes.json`.

- Mêmes clés que le site : favoris, « À voir », « Vu » et listes perso suivent le profil.
- Le dernier ajouté est en tête. Un titre déjà présent est retiré.
- Une liste perso modifiée sur deux appareils garde les titres des deux.
- Un nom vide ne crée pas et ne renomme pas de liste.
- Une saga ouvre sa collection. Elle n'a pas d'âge : elle est masquée pour un profil limité.

## Vote « J'aime »

Cas partagés : `votes.json`.

- Un vote par compte, le même pour tous ses profils. Le même choix une seconde fois le retire ; l'autre choix le remplace.
- Une télé reliée par code vote sans captcha, sur les films et les séries seulement.

## TV en direct

Cas partagés : `tv-direct.json`. Code du site et de LG : `src/utils/vavooChannelGroups.ts`.

- Télés : les listes à lecteur web viennent après les autres ; leurs chaînes, grisées, disent « Seulement sur le site » et ne s'ouvrent pas.
- Les serveurs d'une même chaîne sont réunis en une seule carte. Les chaînes avec un logo sont en tête.
- Les rencontres demandent une clé VIP.
- Un serveur sans image laisse la place au suivant.
- Les chaînes n'ont pas d'âge : la page est masquée pour un profil limité.

## Filmographie d'une personne

Cas partagés : `filmographie.json`.

- « Réalisation et scénario » réunit les titres réalisés, écrits ou créés. Produire ou assister ne compte pas.
- Cette rangée passe en premier pour une personne plus connue derrière la caméra.
- Un documentaire réalisé est montré ; un documentaire où la personne apparaît ne l'est pas.

## Distribution et équipe

Cas partagés : `equipe.json`.

- Chaque personne une fois, avec tous ses métiers. Réalisation, scénario, image, musique et montage d'abord ; les autres dans l'ordre de TMDB.
- Un métier sans traduction garde le mot de TMDB, comme sur le site.

## Temps regardé

Cas partagés : `temps-regarde.json`. Code du site et de LG : `src/utils/wrappedTrackerCore.ts`. Sert au bilan de l'année et au parrainage.

- Seul le temps où l'image avance compte : ni pause, ni chargement, ni veille. Une avance rapide ou un retour en arrière n'ajoute rien.
- Exception : sur le site, le lecteur intégré d'un autre site ne dit pas s'il est en pause. Son temps compte tant que la page est ouverte et visible.
- La TV en direct compte aussi, au nom de la chaîne.
- Un film ou un épisode regardé en salon compte comme ailleurs, pour chaque participant.
- Le temps appartient au titre en cours : un autre épisode ou la fermeture envoie d'abord le reste de l'ancien.
- Envoi toutes les 30 secondes. Un envoi raté est gardé, 60 secondes au plus, et retenté une fois 4 secondes après.
- Collecte refusée dans les réglages du profil : rien n'est compté ni envoyé. Les télés reçoivent ce choix, sans le modifier. Sur LG et Apple TV, rien ne part tant qu'il n'a pas été reçu.
- Le serveur ne crédite jamais plus que le temps réel d'un profil, même sur deux appareils à la fois.

Dans `tracker`, les étapes se jouent dans l'ordre : `wait` avance l'horloge, en secondes ; `tick` est l'envoi périodique.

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
- Lancer un minuteur ou un vote de pause se fait sur le site. Les télés votent et peuvent annuler la pause.

## Proposer l'épisode suivant

Cas partagés : `episode-suivant.json`. Code du site et de LG : `src/utils/nextContentPrefs.ts`.

- Au début du générique, s'il est connu ; sinon, ou si la personne préfère, au temps choisi avant la fin.
- L'épisode part après le décompte choisi. « Jamais » : la carte reste, et la suite automatique attend la fin de la vidéo.
- Même réglage sur le site et les télés. Le pourcentage et l'affichage de la proposition se choisissent sur le site ; une télé suit le premier et garde les deux.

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
- CinéGraph, Listes partagées et Demandes sont cachés à un profil limité. Mon année est montrée sans compte relié : la page dit alors d'en relier un.
- Alertes d'épisode : même clé et même format que le site. Une alerte passée est retirée.
- Toutes les pages suivent la limite d'âge du profil.

## Page d'une plateforme

Cas partagés : `plateforme.json`, tirés de la page du site (`ProviderContent.tsx`).

- Trois pages de films et de séries. Rien sans affiche, sans résumé, ou resté en chinois.
- Rangées : tendances, séries puis films récents, genres, mieux notés. Un titre n'est que dans la première qui le veut ; seules les tendances montrent toujours les leurs.

## Noms de genres

Cas partagés : `genres.json`, un nom par identifiant TMDB, en français et en anglais.

Noms des pages et boutons d'Explorer : `explore-names.json`, joué par `tests/exploreNames.test.ts` sur les textes du site et d'Android TV (LG reprend ceux d'Android TV).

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

## Saisons et épisodes à venir

Cas partagés : `saisons.json`, `episodes-sortis.json` et `episodes-a-venir.json`. Code du site et de LG : `src/utils/tvSeasons.ts` et `src/utils/episodeDates.ts`.

- Liste des épisodes : TMDB, TVmaze ou le découpage de Netflix, avec les réglages du site (`settings_episode_list_source`, et le même suivi de `_tv_<id>` pour une série). Le choix n'apparaît que si une autre liste compte autrement que TMDB. Code : `src/utils/tvmazeEpisodes.ts`.
- « Épisodes spéciaux » (saison 0) est un choix à part, après les saisons. Ils ne comptent ni dans les saisons, ni dans les épisodes, ni pour « Vu ».
- Une saison sans épisode n'est pas montrée. Une saison compte dès que son premier épisode est sorti.
- Sans heure connue, un épisode est sorti dès le jour annoncé. Avant, sa date est affichée.
- Heure connue (`heure-de-sortie.json`) : l'épisode sort à cette heure, à l'heure de l'appareil.
- Date absente ou impossible : rien n'est affiché.

## Mon année et Demandes

Cas partagés : `annee-demandes.json`.

- Mon année s'ouvre sur l'année en cours, et en janvier sur celle qui vient de finir. Première année : 2024.
- En décembre, une carte annonce l'année en haut de l'accueil, avec un compte, jusqu'à « Ne plus afficher ». Jamais sous une limite d'âge ni sans collecte des données. Code du site et de LG : `src/utils/wrappedPromo.ts`.
- Une année pas assez remplie montre l'avancement vers le bilan. Un chiffre absent n'est pas montré.
- La TV en direct n'a pas de fiche : elle ne figure pas dans les titres de l'année.
- Une devinette sur les trois premiers titres précède le bilan, une seule fois par profil et par année. Sous trois titres, pas de devinette.
- Demandes : un état inconnu se lit « En attente », la saison 0 veut dire toute la série, une ligne abîmée est écartée.
- Les chiffres des demandes viennent du serveur ; absents ou à zéro, la ligne est cachée.
- Demander un titre et voter restent sur le site, qui vérifie que ce n'est pas un robot.

## Rangées de l'accueil et des pages

Liste unique : `src/data/rows.json`, lue par toutes les applis. Une rangée ajoutée, déplacée ou renommée l'est dans ce fichier seulement.

- Cas partagés des recommandations : `recommandations.json`.
- « Reprendre » vient toujours en premier, avant la liste `home`.
- `params` : demande TMDB. Une valeur comme `-120` est la date d'il y a 120 jours.
- `rank` : Top 10, dix titres numérotés. `anime` : catalogue des animés, par le serveur.
- `month` : la rangée n'existe que ce mois-là.
- `kind` : rangée qui ne vient pas d'une demande TMDB. `providers` : plateformes de la liste `providers` (identifiants TMDB). `sagas` : les vingt premières de la liste `sagas`. `because`, `genres` et `also` : recommandations du profil, données par le serveur ; `each` est le titre de chaque groupe.
- Une rangée sans données ne s'affiche pas. La limite d'âge s'applique à toutes.
- Un titre déjà montré dans une rangée plus haute, Top 10 compris, n'est pas répété. Sous 8 titres, la rangée se complète avec les titres retirés ; un Top 10 garde les siens.
- Sous 6 titres, une rangée est cachée ; un Top 10 ou une rangée personnelle (`kind`) reste dès 3.
- « Voir tout » ouvre la suite de la rangée, sauf pour un Top 10 et une rangée personnelle.
- `homeExtras` : rangées qu'une télé peut ajouter à son accueil.
