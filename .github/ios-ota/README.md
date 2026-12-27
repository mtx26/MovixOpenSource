# Builds de test sur iPhone (OTA)

Installe sur un iPhone l'app d'une branche du dépôt, ou la dernière release officielle, depuis une page web, sans App Store ni ordinateur. Pour installer, il faut le mot de passe de la page, et l'iPhone doit figurer dans le profil Ad Hoc qui sert à signer : la page `/udid/` donne son identifiant, et le workflow peut l'ajouter au compte Apple.

## Fonctionnement

Le workflow **iOS OTA publish** :

1. récupère l'IPA non signée : celle de la dernière release officielle `ios-v*`, ou le build **iOS unsigned IPA** de la branche demandée, lancé puis attendu s'il n'existe pas encore pour ce commit ;
2. récupère le profil Ad Hoc : par l'API App Store Connect si sa clé est configurée (le profil est recréé quand un appareil est ajouté au compte), sinon depuis le secret `IOS_OTA_PROFILE` ;
3. vérifie le profil, le certificat et les entitlements, puis signe l'IPA ;
4. publie la page d'installation et la page `/udid/` sur Cloudflare Pages, et les relit en ligne. Les fichiers sont rangés dans un dossier dérivé du mot de passe (PBKDF2, volontairement lent) : la page refait le calcul à partir de ce qui est tapé, et ni le mot de passe ni le nom du dossier ne sont écrits dans la page.

Il tourne toutes les heures pour suivre les releases officielles et les changements de profil. Un build de branche est numéroté `<build>.<n>` (55.1, 55.2…) : la release officielle suivante le remplace.

## Configuration

Le compte Apple est fixé dans `verification.py` (`TEAM`). L'App ID `com.movix.app.<TEAM>` doit avoir DNS Settings, Associated Domains (`applinks:movix.tax`) et le groupe de trousseau de l'équipe, et le profil Ad Hoc doit les couvrir. Pour un autre compte, changer `TEAM`.

Les secrets et variables se règlent dans **Settings → Secrets and variables → Actions**. Tant qu'un élément manque, le workflow ne publie rien. GitHub ne lance le workflow, à l'heure comme à la main, que s'il se trouve sur la branche par défaut.

| Nom | Type | Contenu |
|---|---|---|
| `IOS_OTA_P12` | secret | Certificat de distribution `.p12`, en base64 |
| `IOS_OTA_P12_PASSWORD` | secret | Mot de passe du `.p12`, en base64 |
| `IOS_OTA_CERT` | secret | Le même certificat au format `.cer`, en base64 |
| `ASC_API_KEY_ID` | secret | Identifiant d'une clé API App Store Connect d'équipe, rôle Admin (**Users and Access → Integrations**) ; la même que pour le build App Store Connect |
| `ASC_API_ISSUER_ID` | secret | Issuer ID affiché sur la même page |
| `ASC_API_KEY_P8` | secret | Contenu du fichier `.p8` de cette clé |
| `IOS_OTA_PROFILE` | secret | Sans clé App Store Connect seulement : profil Ad Hoc `.mobileprovision` listant les iPhone autorisés, en base64 |
| `IOS_OTA_PASSWORD` | secret | Le mot de passe de la page, en clair, 11 caractères minimum (20 conseillés) : il sert à installer et, avec la clé App Store Connect et le jeton ci-dessous, à autoriser un iPhone depuis `/udid/`. Prendre 4 ou 5 mots tirés au hasard (`cheval-agrafe-nuage-pivoine`), pas une phrase connue : la page n'a pas de limite d'essais |
| `IOS_OTA_GITHUB_TOKEN` | secret | Jeton GitHub *fine-grained* limité à ce dépôt, permission **Actions : Read and write**, avec lequel la page `/udid/` lance ce workflow |
| `CLOUDFLARE_API_TOKEN` | secret | Jeton Cloudflare autorisé à déployer sur Pages |
| `CLOUDFLARE_ACCOUNT_ID` | secret | Identifiant du compte Cloudflare |
| `IOS_OTA_DOMAIN` | variable | Domaine de la page, relié au projet Pages |
| `IOS_OTA_PAGES_PROJECT` | variable | Nom du projet Cloudflare Pages |

## Autoriser un iPhone

Un compte Apple Developer accepte 100 iPhone par an ; un appareil retiré ne libère sa place qu'au renouvellement de l'abonnement.

1. Sur l'iPhone, ouvrir `https://<IOS_OTA_DOMAIN>/udid/` dans Safari, toucher le bouton, puis **Réglages → Profil téléchargé → Installer**. La page affiche l'UDID.
2. Avec `IOS_OTA_GITHUB_TOKEN` configuré, saisir le mot de passe et toucher **Autoriser cet iPhone** : la page lance le workflow avec cet UDID et indique quand l'installation est prête, en quelques minutes.
3. Sinon, copier l'UDID puis **Actions → iOS OTA publish → Run workflow** : coller l'UDID et, si besoin, un nom. Un appareil ajouté directement sur developer.apple.com est pris en compte à l'exécution horaire suivante.
4. Sur l'iPhone, ouvrir `https://<IOS_OTA_DOMAIN>`, entrer le mot de passe et installer.

Le mot de passe est la seule protection de l'installation et des places du compte : le choisir long et le changer s'il circule. Cloudflare ne reçoit que son empreinte et le jeton GitHub ; la clé App Store Connect reste dans GitHub.

Un build de branche déjà publié n'est pas re-signé automatiquement : relancer la source `fork` pour y inclure le nouvel iPhone.

## Tester une branche

1. Pousser la branche sur le dépôt.
2. **Actions → iOS OTA publish → Run workflow** : source `fork`, puis le nom de la branche.
3. Sur l'iPhone, ouvrir `https://<IOS_OTA_DOMAIN>` dans Safari, entrer le mot de passe, puis toucher **Installer ou mettre à jour Movix**.

La source `officiel` republie la dernière release officielle, pour revenir à la version normale.

## Fichiers

| Fichier | Rôle |
|---|---|
| `../workflows/ios-ota-publish.yml` | Déclenchement, récupération de l'IPA, secrets |
| `publish.py` | Signature, page, manifestes, déploiement et vérification en ligne |
| `provisioning.py` | Ajout d'appareils et profil Ad Hoc par l'API App Store Connect |
| `verification.py` | Contrôle du profil, du certificat jusqu'à la racine Apple, des entitlements et des signatures |
| `site/` | Page d'installation, page `/udid/` et son Worker, icônes |
| `apple-root.pem` | Certificat racine public d'Apple, pour cette vérification |
