# Pages et Pions

Fork familial d'[Openshelf](README-OPENSHELF.md) (Flutter, GPL-3.0) : une bibliothèque de livres, BD, mangas et jeux de société partagée en famille, chacun sur son téléphone Android. Gratuit, sans serveur à soi. Guide d'utilisation : [GUIDE-FAMILLE.md](GUIDE-FAMILLE.md).

Ce dépôt est **public** : ni prénom, ni adresse, ni identifiant, ni clé dans les fichiers, les commits ou les messages.

## Règles de travail

- On code et on teste d'abord. On **publie seulement sur accord explicite** : un push sur `famille` crée une version que les téléphones installent.
- Pour essayer sans publier : pousser sur la branche `essai`, puis `gh workflow run famille.yml --ref essai`. Les tests et l'APK tournent, sans créer de version.
- Flutter n'est pas installé en local : l'analyse, les tests et la construction ne tournent que sur GitHub Actions. Avant de pousser, vérifier au moins la syntaxe des fichiers modifiés.
- Une version est prête quand `flutter analyze` ne donne aucune erreur ni aucun avertissement et que tous les tests passent.
- Ne jamais conseiller de désinstaller l'app : les données sont sur le téléphone.
- Les textes de l'app sont en français et en anglais, avec `familyText(context, 'fr', 'en')` ([family_section.dart](lib/views/settings/sections/family_section.dart)). Le français est la langue utilisée : il doit être naturel et court.
- Les commentaires du code sont en anglais et disent pourquoi, pas quoi.

## Publication

- `.github/workflows/famille.yml` : à chaque push sur `famille`, analyse, tests, APK signé, puis version GitHub `3.0.<numéro du run>` avec `openshelf-famille-<version>.apk`.
- Si GitHub Actions est bloqué : `tool/construire-famille.sh` construit l'APK signé sur un ordinateur Ubuntu, à déposer à la main sur une nouvelle version. `famille` est ensuite avancée avec `[skip ci]` dans le dernier commit. Avant la publication suivante par Actions, vérifier que le prochain numéro de run dépasse la dernière version : sinon l'APK publié serait remplacé. Un essai sans publier fait avancer ce numéro.
- Les téléphones se mettent à jour avec Obtainium, depuis les versions GitHub.
- Ce qui ne doit jamais être dans le dépôt : la clé de signature, les mots de passe kDrive, la clé Google Books, le jeton BoardGameGeek. Ils sont dans les secrets GitHub ou saisis dans l'app.
- Une erreur 429 ou réseau pendant Gradle n'est pas un bug : relancer avec `gh run rerun <id> --failed`.

## Architecture

- Flutter 3.47, Riverpod 3, Drift 2 (SQLite). Le code d'Openshelf est gardé tel quel autant que possible. Les ajouts familiaux sont surtout dans `lib/services/family_*`, `lib/views/family/` et `lib/utils/`.
- **Partage** ([family_sync_service.dart](lib/services/family_sync_service.dart)) : chaque membre écrit son propre `openshelf-<nom>.json` dans un dossier WebDAV partagé (kDrive) et lit ceux des autres. Le plus récent gagne, et les suppressions sont propagées. Un fichier coupé pendant l'envoi est réécrit par son propre téléphone, sans bloquer l'autre. Une couverture que personne n'utilise quitte le dossier après 30 jours. Un fichier n'est téléchargé que si sa version (ETag) a changé, sinon la copie de `family_copies` sert, un jour au plus. L'heure de la dernière synchro va dans `passage-<nom>.txt` (table `family_seen`) : jamais dans le gros fichier, qui changerait à chaque fois. La page d'un livre en cours est publiée dans `me.page` et lue dans `family_pages`, pour information seulement. Les données de la famille sont dans les tables `family_*`, créées par `FamilyLibrary.createTables`, en dehors du schéma Drift.
- **Cadeaux surprises** ([family_parcels.dart](lib/services/family_parcels.dart)) : la fiche est « Garder pour moi » et notée dans `family_surprises`, avec son futur `uid`. Le fichier partagé n'annonce que `parcels` (uid, date, empreinte) ; le contenu est dans `paquet-<nom>-<empreinte>.bin`. L'autre téléphone le garde dans `family_parcels` et retient la fiche de même `uid` tant que le paquet n'est pas ouvert. Une ancienne version ignore tout cela et reçoit la fiche à la date.
- **Rangement par catégories** ([family_library.dart](lib/services/family_library.dart)) : jeu, à acheter, à vendre, gardé pour moi, maison (`Chez …`), type et genre, extension (`Extension de : …`), coffret (`Coffret : <code-barres>`, sur chaque livre du coffret), nouveau tome. Ces catégories internes sont masquées par `FamilyLibrary.isInternal`.
- **Où est un objet** (`ItemPlace`) : à nous, prêté, emprunté, rendu, à acheter, parti. Il se déduit du journal de propriété (`ownership_log`). La date de retour est stockée dans la note de l'événement (`dueNote`).
- **Séries** : nom et numéro dans `book_tags` et sur le livre (`collectionName`, `collectionNumber`). Le nombre de tomes et « terminée » sont dans `family_series`, partagée. La vérification hebdomadaire ([series_watch_service.dart](lib/services/series_watch_service.dart)) note dans `family_follow`, partagée aussi, la date, le dernier tome proposé et « ne plus suivre ». Elle ne baisse jamais ce qui a été saisi. Les trous d'une série vont aussi dans « À acheter », sans interroger personne. `family_offered`, partagée, retient chaque tome proposé ou jeté : il n'est jamais proposé deux fois.
- **Cycles** : la BnF donne le même nom et les mêmes numéros aux cycles d'une série, et ne les distingue que par un sous-titre (zone 225 `$e`, « psaume 2 »). `BnfService.getCycles` ne les sépare que si leurs numéros se recouvrent ; le second s'appelle alors « Nom, psaume 2 », une série comme une autre. Un livre d'avant 2007 n'y est connu que par son ISBN à 10 chiffres.
- **Univers** : plusieurs séries et livres seuls sur une seule carte, dans « Tout » et « Séries », dès deux éléments (`withUniverses`, [book_groups.dart](lib/utils/book_groups.dart)). Une série a le sien dans `family_universes`, partagée à part et par nom de série : les nouveaux tomes suivent, et `null` veut dire « retirée ». Un livre seul le porte dans la catégorie interne `Univers : …`. Tout se lit dans `FamilyData.universes` et s'écrit avec `FamilyLibrary.setUniverse`. L'univers d'une série gardée pour soi ne quitte pas le téléphone.
- **Infos des jeux** : la boîte (joueurs, durée, âge) est dans `family_games` et voyage avec la fiche. Ce que dit BoardGameGeek (façon de jouer, difficulté, meilleur nombre, types, numéro) est dans `family_game_info`, partagée à part avec sa propre date : une ancienne version ne l'efface pas. `modes` vaut `null` si personne n'a rien dit, et vide si on l'a décoché : il n'est alors plus rempli tout seul. « Individuel » n'existe pas, par choix. Les termes traduits sont dans [game_facts.dart](lib/utils/game_facts.dart). La liste des extensions existantes est lue à la demande, sans être gardée.
- **Tirages et palmarès** : [game_draw.dart](lib/utils/game_draw.dart), [book_draw.dart](lib/utils/book_draw.dart) (d'une série, seulement le prochain tome) et [game_records.dart](lib/utils/game_records.dart), qui relit les totaux dans la note des parties (« Ann 52, Bob 48 »).
- **Parties** : `family_plays`, partagées avec le jeu. Une partie effacée reste avec `active = 0`, pour l'effacer ailleurs.
- **Feuilles de scores** ([score_sheets.dart](lib/utils/score_sheets.dart), [score_sheet_view.dart](lib/views/family/score_sheet_view.dart)) : le titre du jeu choisit la feuille. Le comptage en cours reste sur le téléphone ; seuls les totaux vont dans la note de la partie, lisible par les anciennes versions. Le tableau commun, une colonne par joueur, est dans [score_table.dart](lib/views/family/score_table.dart) ; Carcassonne et Naishi ont leur propre page, et les Aventuriers du Rail se comptent pendant la partie avec des boutons + et −, un joueur à la fois. Les décors ([score_scenery.dart](lib/views/family/score_scenery.dart)) sont dessinés par le code : aucune image ni logo d'éditeur dans le dépôt. Les rappels de règles ([game_rules.dart](lib/utils/game_rules.dart)) sont écrits avec nos mots, avec un lien vers le livret.
- **Ajout par scan** ([add_scan_view.dart](lib/views/family/add_scan_view.dart)) : un seul écran, que seuls ses boutons d'enregistrement ferment. La série et « du tome … au tome … » y sont toujours visibles, car les catalogues ne donnent pas toujours la série. Plusieurs tomes passent par `FamilyLibrary.receiveVolumes`, qui réutilise les fiches « À acheter », rendues ou parties au lieu d'en créer d'autres. Le raccourci « Scanner » de l'icône ([shortcuts.xml](android/app/src/main/res/xml/shortcuts.xml)) passe par `ScanShortcutActivity` : `MainActivity` est désactivée quand une icône de couleur sert. Tout nouvel alias d'icône doit porter la même ligne `android.app.shortcuts`.
- **Présentation** ([app_theme.dart](lib/theme/app_theme.dart)) : la même que l'app d'agenda de la famille. Fond uni, Roboto seule, ni cadre ni fond teinté derrière les icônes, couleur choisie pour l'action principale, la sélection et les titres de section. Sans choix, c'est l'orange commun aux apps de la famille (`AppPalette.defaultColor`), affiché tel quel. Les écrans prennent leurs polices, boutons, champs, étiquettes et fiches dans le thème, sans les redéfinir. Un seul bouton flottant par écran, icônes d'en-tête avec `HeaderIconButton`, recherche avec `SearchBox`. Les feuilles de scores gardent leur décor.
- **Statuts** : « pas lu » et « en pause » ne sont plus affichés. `wantToRead` reste la valeur de départ en base.
- **Corbeille** ([family_trash.dart](lib/services/family_trash.dart)) : une fiche supprimée est gardée 30 jours, avec ses lectures. La restaurer la fait revenir chez tous.
- **Sauvegardes** ([backup_keeper.dart](lib/services/backup_keeper.dart)) : une par semaine sur le téléphone, et une dans le dossier partagé sans les notes, le journal ni les livres privés. Seuls les fichiers `sauvegarde-<membre>-<date>.zip` du membre peuvent être effacés.
- **Entretien au démarrage** ([maintenance_controller.dart](lib/controllers/maintenance_controller.dart)) : éditeurs, séries vides, corbeille, sauvegardes, rappels, nouveaux tomes.
- **Rappels** : code Android natif ([Reminders.kt](android/app/src/main/kotlin/org/ftena/openshelf/Reminders.kt)) via le canal `org.ftena.openshelf/reminders`.
- **Sources** : Google Books, Open Library, Inventaire, BnF (SRU, licence ouverte Etalab), BoardGameGeek, GameUPC, AniList (mangas). Bedetheque et BDGest n'ont pas d'accès public : on ne lit pas leurs pages automatiquement, on se contente d'un lien.

## Tests

- `test/services/` pour la logique, `test/views/` pour les écrans. Les tests d'écran ouvrent les pages sur un écran étroit en français, et rien ne doit déborder.
- Les requêtes en direct de Drift ne se terminent jamais sous l'horloge simulée des tests d'écran. Il faut écrire les données directement et avancer avec `pump(durée)`, pas avec `pumpAndSettle`.
- Tout changement de la synchronisation se teste avec deux bases, sur le modèle de `family_sync_service_test.dart`.

## Données personnelles

- `KoboReader.sqlite` contient des clés de compte et une adresse e-mail. On n'en lit que la liste des livres, on n'affiche jamais le reste, et le fichier n'entre ni dans le dépôt ni dans le dossier partagé.
- Rien ne quitte le téléphone sans action de l'utilisateur, sauf la synchronisation, les recherches dans les catalogues et la vérification hebdomadaire des séries.
