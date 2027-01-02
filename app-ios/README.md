# Movix pour iPhone

Appli iPhone native (Swift, SwiftUI, AVPlayer), pour iOS 17 ou plus. Elle ne passe pas par le site, contrairement à celle de [`app/`](../app/README.md) ; l'administration, l'aide, les pages légales et l'écriture des commentaires s'ouvrent dans Safari.

## Où regarder

| Dossier de `MovixPhone/` | Contenu |
|---|---|
| `App/` | Démarrage, onglets, navigation |
| `Home/`, `Search/`, `Explore/` | Accueil, recherche, filtres, calendrier, sagas, listes partagées |
| `Title/`, `Comments/` | Fiche, personne, commentaires |
| `Player/`, `Party/`, `Live/` | Lecteur, WatchParty, TV en direct |
| `Library/`, `Downloads/` | Bibliothèque, alertes, téléchargements |
| `Account/`, `Settings/` | Connexion, profils, code parental, paramètres |
| `Kit/` | Couleurs, boutons et cartes communs |

## Code commun avec l'Apple TV

Le projet lit directement les dossiers de [`app-tvos/`](../app-tvos/README.md) : une règle corrigée là-bas vaut aussi pour l'iPhone.

| Commun | Propre à l'iPhone |
|---|---|
| Catalogue, compte, synchronisation, sources, extraction, relais vidéo, contrôleur du lecteur, textes, polices | Écrans (`MovixPhone/`) |
| Tests de `app-tvos/MovixTVTests`, sauf ceux des écrans de la télé | Visite des écrans et lecture d'un film (`MovixPhoneUITests/`) |

Le module s'appelle `MovixTV` comme celui de la télé, pour que ces tests servent aux deux. Un fichier ajouté dans un dossier commun entre aussi dans l'appli iPhone : s'il ne concerne que la télé, le retirer de la cible `MovixPhone`.

## Lancer

Ouvrir `MovixPhone.xcodeproj` avec Xcode 26 ou plus, schéma `MovixPhone`. La clé TMDB vient de `VITE_TMDB_API_KEY` dans le `.env` à la racine du dépôt.

Le workflow `ios-native.yml` lance les tests sur un simulateur et fournit une IPA non signée.

`ios-native-testflight.yml` l'envoie dans TestFlight pour le seul titulaire du compte développeur, quand un tag `app-ios-testflight-*` est poussé. Il faut les secrets `ASC_API_KEY_ID`, `ASC_API_ISSUER_ID` et `ASC_API_KEY_P8`, la variable `APPLE_TEAM_ID`, et une fiche créée à la main dans App Store Connect pour l'identifiant `com.movix.phone`.
