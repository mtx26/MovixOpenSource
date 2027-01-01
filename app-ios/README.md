# Movix pour iPhone

Appli iPhone native (Swift, SwiftUI, AVPlayer), pour iOS 17 ou plus. Elle est en cours de construction : accueil, fiche courte et lecture. L'appli iPhone complète reste celle de [`app/`](../app/README.md).

## Code commun avec l'Apple TV

Le projet lit directement les dossiers de [`app-tvos/`](../app-tvos/README.md) : une règle corrigée là-bas vaut aussi pour l'iPhone.

| Commun | Propre à l'iPhone |
|---|---|
| Catalogue, compte, synchronisation, sources, extraction, relais vidéo, contrôleur du lecteur, textes, polices | Écrans (`MovixPhone/`) |
| Tests de `app-tvos/MovixTVTests`, sauf ceux des écrans de la télé | Essai « un film se lance » (`MovixPhoneUITests/`) |

Le module s'appelle `MovixTV` comme celui de la télé, pour que ces tests servent aux deux. Un fichier ajouté dans un dossier commun entre aussi dans l'appli iPhone : s'il ne concerne que la télé, le retirer de la cible `MovixPhone`.

## Lancer

Ouvrir `MovixPhone.xcodeproj` avec Xcode 26 ou plus, schéma `MovixPhone`. La clé TMDB vient de `VITE_TMDB_API_KEY` dans le `.env` à la racine du dépôt.

Le workflow `ios-native.yml` lance les tests sur un simulateur et fournit une IPA non signée.
