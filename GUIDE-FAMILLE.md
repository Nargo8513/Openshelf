# Pages et Pions : guide

Version modifiée d'Openshelf (licence GPL-3.0, auteur d'origine : Swappppy) : une liste de livres commune à deux téléphones, par un dossier WebDAV.
Base : Openshelf 1.6.0, commit 1b9dc14.

## 1. GitHub (une seule fois)

1. Crée le compte, puis ouvre https://github.com/Swappppy/Openshelf et clique sur **Fork**.
2. Dans ta copie, onglet **Actions** : active les workflows.
3. Sur ton ordinateur Ubuntu, avec le fichier `openshelf-famille.patch` dans Téléchargements (remplace `TON-COMPTE`) :

```bash
sudo apt install -y git openssl
git clone https://github.com/TON-COMPTE/Openshelf.git
cd Openshelf
git config user.name "TON-COMPTE"
git config user.email "TON-COMPTE@users.noreply.github.com"
git checkout -b famille 1b9dc14
git am ~/Téléchargements/openshelf-famille.patch
./tool/creer-cle-famille.sh
```

4. Dans ta copie sur GitHub : **Settings > Secrets and variables > Actions > New repository secret**. Crée les deux secrets indiqués par le script. Ne les envoie à personne et garde une copie du dossier `openshelf-famille-cle`.
5. Envoie le code : `git push -u origin famille`. Pour le mot de passe, GitHub demande un jeton : **Settings du compte > Developer settings > Personal access tokens > Fine-grained tokens**, limité à ce dépôt, avec **Contents** et **Workflows** en lecture et écriture.
6. Onglet **Actions** : quand la ligne devient verte, ouvre-la et télécharge `openshelf-famille`. Le zip contient l'app (.apk).

## 2. Mettre à jour l'app

Avec le nouveau fichier `.patch` dans Téléchargements (adapte le numéro de version), depuis le dossier `Openshelf` sur Ubuntu :

```bash
git checkout famille
git pull
git am ~/Téléchargements/openshelf-famille-v3.patch
git push
```

Si `git am` affiche une erreur, tape `git am --abort` : rien n'est modifié.

Quand les deux étapes sont vertes dans l'onglet **Actions**, la version est publiée dans **Releases** et Obtainium la propose. Exporte une sauvegarde avant d'installer et ne désinstalle pas l'ancienne app.

### Obtainium (une fois par téléphone)

1. Installe Obtainium depuis https://github.com/ImranR98/Obtainium/releases ou F-Droid.
2. **Ajouter une application** : colle l'adresse de ton dépôt GitHub, puis **Ajouter**.
3. Installe la version proposée par-dessus l'app actuelle et autorise Obtainium à installer des apps.

Le dépôt doit être public. Il ne contient ni vos livres, ni vos mots de passe.

## 3. Téléphones

1. Installe l'APK. Sur GrapheneOS, si l'app se ferme au lancement : Paramètres > Applications > Pages et Pions > Protection contre les exploits, et autorise le chargement dynamique de code depuis la mémoire.
2. Réglages > **Partage en famille** : un prénom différent sur chaque téléphone, l'e-mail et un mot de passe d'application.
3. Dans « Numéro du kDrive », tape seulement le nombre qui suit `/drive/` dans l'adresse de kDrive sur le web, puis touche **Choisir le dossier**. L'app montre les dossiers que ce compte peut atteindre.
4. Choisis `Livres`, puis **Utiliser « Livres »** et **Activer le partage**.

## 4. Solution de secours : Supabase

Seulement si un compte de la famille n'atteint pas le dossier kDrive. Les deux téléphones doivent alors utiliser Supabase.

1. Crée un projet Supabase séparé.
2. **Authentication > Users > Add user** : un compte chacun, avec confirmation automatique. Désactive ensuite les nouvelles inscriptions.
3. **SQL Editor** : colle `tool/supabase-famille.sql`, remplace les deux adresses par celles des comptes, puis Run.
4. Dans l'app, sur chaque téléphone : Arrêter le partage, puis choisis **Supabase** et saisis l'adresse du projet (`https://xxxx.supabase.co`), la clé **publishable** (jamais la clé secrète), l'e-mail et le mot de passe.

Un projet gratuit peut être mis en pause après une période sans activité : il se relance depuis Supabase, et les livres restent sur les téléphones.

## 5. Utilisation

- **Onglets :** Bibliothèque, Ludothèque, Suivi, Plus. « Plus » contient étagères, statistiques, réglages, sauvegardes et corbeille.
- **Menu + :** Ajouter, Emprunter, Prêter, Rendre, « Je l'ai déjà ? ». Le reste est sous « Autres façons d'ajouter ».
- **Ajouter** (ou le grand bouton de scan) : tout se choisit sur un seul écran, et seuls les deux boutons du bas enregistrent. « Enregistrer » ouvre la fiche. « Enregistrer et scanner le suivant » retourne à l'appareil photo, en gardant : à nous, emprunté ou à acheter, la maison, la personne et la date. Le crayon corrige le titre, l'auteur ou la série.
- **Je l'ai déjà ? :** scanne en magasin. L'app répond oui ou non, sans rien ajouter.
- **Emprunter :** le même écran, avec « Emprunté » déjà coché. La personne et la date de retour (28 jours par défaut) restent d'un livre à l'autre. Scanne le code de l'éditeur (978 ou 979), pas l'étiquette de la bibliothèque.
- **Rendre :** scanne ce qui repart, ou ce qui revient d'un prêt. L'app dit ensuite ce qu'il reste à rendre. Dans Suivi > À rendre, le menu d'une bibliothèque propose aussi « Prolonger » et « Tout rendre ». « Déjà rendus » garde l'historique.
- **Rappel :** une notification deux jours avant la date, à 18 h, une seule par bibliothèque. Si la date est trop proche, elle arrive le matin même. Android demande l'autorisation au premier emprunt. À couper dans Réglages > Rappel des livres à rendre.
- **Plusieurs tomes d'un coup :** après le scan, « Série et tomes » est toujours affiché. La série est remplie si elle est trouvée, sinon tape-la. « Du tome … au tome … » ajoute toute une suite ; sans « au tome », seul le livre scanné est ajouté. « Toute la série » cherche le dernier tome paru, « Choisir un par un » montre des cases à cocher. Si deux cycles ont les mêmes numéros (« Paradis perdu » et « Paradis perdu, psaume 2 »), l'app montre leurs titres et demande lequel : chacun est une série à part. Les tomes qui étaient dans « À acheter » en sortent, et ceux que vous avez déjà ne changent pas. Si le tome scanné est déjà enregistré, touche « Ajouter d'autres tomes ».
- **Coffret :** après le scan, touche « Coffret », puis indique les tomes, ou ajoute des livres différents en les scannant ou en tapant leur titre. Chaque livre a sa fiche, et le coffret ne compte pas en plus. Son code est retenu : « Je l'ai déjà ? » le reconnaît. Une intégrale en un seul volume reste un livre.
- **Fiches d'une série :** les titres, pages et couvertures arrivent ensuite, tome par tome. Pour une série déjà ajoutée : Suivi > Mes séries > menu ⋮ > « Compléter les fiches ».
- **Bibliothèque :** une carte par série (dès 2 tomes) et par livre seul, de A à Z, avec les lettres à droite. Une coche sur la couverture d'une série dit que tous ses tomes sont lus. Onglets Tout, Séries et Auteurs. Sur la fiche d'un livre, toucher un auteur montre ses livres. « Filtres » réunit lecture, type, genre et maison. Une recherche trouve aussi les jeux et les tomes par le nom de leur série, sans tenir compte des accents ni de l'ordre des mots.
- **Synchroniser :** tire une liste vers le bas. Un nuage barré en haut de l'écran signale que le partage ne passe pas. « Plus » montre quand chaque téléphone a synchronisé.
- **Plusieurs livres d'un coup :** appui long sur une carte, coche les autres, puis « Lu » pour les marquer comme lus, ou l'icône de liste : type et genre, prêter, récupérer, déplacer. Dans une série, « Plusieurs tomes » choisit du tome … au tome ….
- **Date de lecture :** facultative. Sans date, un livre lu compte dans le total des statistiques, mais dans aucun mois ni aucune année, ni dans le graphique par an.
- **Scanner :** le grand bouton en bas à droite de la Bibliothèque et de la Ludothèque ouvre l'appareil photo. Le + en haut de l'écran ouvre le menu des autres façons d'ajouter, et la loupe la recherche. Un appui long sur l'icône de l'app propose aussi « Scanner ».
- **Déjà lu :** juste après le scan, ou dans le formulaire d'un nouveau livre, « Lu ensemble » le marque comme lu sur les deux téléphones.
- **Type et genre :** à choisir juste après le scan, avec une proposition tirée des catalogues. Ensuite : sur la fiche (pour toute la série d'un coup) ou par appui long sur plusieurs livres. Les nouveaux tomes prennent ceux de la série. Dans la Bibliothèque, « Filtres » limite la liste ; « À classer » montre ce qui reste. « Nouveau genre » en ajoute un, partagé avec l'autre téléphone.
- **Prêter :** menu + > Prêter. Scanne les livres ou jeux à la suite, puis choisis la personne. Pour une série, un seul tome scanné suffit : coche les autres, ou tape « du tome … au tome … ».
- **À vendre :** menu ⋮ de la fiche, ou sur plusieurs livres. La liste est dans Suivi > À vendre. Une fois « Vendu ou offert », l'objet en sort.
- **On ne l'a plus :** sur la fiche, ou sur plusieurs livres. Vendu ou offert, l'objet quitte les listes mais garde ses lectures, et la recherche le retrouve.
- **Ma pile** (en haut de la Bibliothèque, ou Suivi > Ma pile) : les livres choisis, dans l'ordre d'arrivée. « Commencer à lire » sort le livre de la pile, avec la date du jour. « Conseiller à … » met un livre dans la pile de l'autre à la synchronisation suivante.
- **Maisons :** chaque fiche indique où est le livre (Chez papa, Chez maman, ou ailleurs). Le bouton sous le titre « Bibliothèque » dit dans quelle maison est ce téléphone : les livres scannés y sont rangés. Un appui passe à l'autre maison, un appui long en propose d'autres.
- **Lu ensemble :** le livre est marqué lu sur les deux téléphones à la synchronisation suivante. L'annuler ne concerne que son propre téléphone.
- **Garder pour moi :** le livre reste sur ce téléphone et quitte le dossier partagé. Il faut alors une sauvegarde exportée pour ne pas le perdre.
- **Cadeau surprise :** à cocher en ajoutant un jeu ou un livre, ou dans le menu ⋮ de sa fiche. Choisis le jour et l'heure : jusque-là, l'autre téléphone ne voit qu'un paquet fermé avec un compte à rebours, ou rien du tout. Le moment venu, on déchire le paquet en trois fois, avec un indice à chaque fois. Synchronise ton téléphone une fois après l'avoir emballé ; il peut ensuite rester éteint. Il faut la même version de l'app des deux côtés : une version plus ancienne montre seulement la fiche le jour venu. Un paquet jamais ouvert devient une fiche normale après 30 jours.
- **Liseuse Kobo :** Réglages > Données > Liseuse Kobo, avec une copie de `.kobo/KoboReader.sqlite`. Ce fichier contient les clés du compte Kobo : ne pas le mettre dans le dossier partagé, et le supprimer ensuite. Les livres numériques supprimés de la bibliothèque, ou ignorés à l'import, ne sont plus proposés.
- **Ludothèque :** les jeux de société, avec filtres par nombre de joueurs et durée. « Filtres » ajoute collaboratif, en équipe, la difficulté et les jeux oubliés (jamais joués, ou pas depuis six mois). Avec un token BoardGameGeek (Réglages > Recherche, sur chaque téléphone), joueurs, durée, âge, difficulté, meilleur nombre de joueurs, type et image arrivent au scan, et « Compléter tous les jeux » remplit ceux déjà enregistrés. Sans token, ils se saisissent à la main. Le token est personnel : jamais sur GitHub ni dans le dossier partagé.
- **Chercher un jeu par son nom :** menu + > « Autres façons d'ajouter » > « Rechercher un jeu », ou depuis la recherche de la Ludothèque quand elle ne trouve rien. Il faut un token BoardGameGeek sur ce téléphone ; sans lui, « Ajouter à la main » garde le nom tapé. Si vous avez déjà le jeu, l'app le dit. Après un scan, les boutons Livre et Jeu corrigent l'app si elle se trompe. En bas des « Informations » d'une fiche, « C'est un jeu » déplace un jeu enregistré comme livre.
- **On joue à quoi ? :** le dé de la Ludothèque tire un jeu au hasard selon les mêmes filtres. Les jeux prêtés, ou rangés dans l'autre maison, sont laissés de côté.
- **Étagères :** « Lu par » chacun et « Lu par les deux » se remplissent seules.
- **Regrouper en série :** appui long sur un livre, coche les autres, icône de liste, « Regrouper en série ». L'app propose le nom et les numéros, à corriger si besoin.
- **Univers :** pour une série et ses séries dérivées (spin-offs), ou un hors-série. Appui long sur une carte de la Bibliothèque, coche les autres, icône de liste, « Ranger dans un univers ». Il n'y a plus qu'une carte ; en l'ouvrant, tu vois chaque série, puis les autres livres. Chaque série garde son nom, ses numéros et ses tomes manquants, et ses nouveaux tomes suivent. Aussi dans le menu ⋮ d'une série ou d'un livre. Le crayon, dans l'univers, le renomme ou le défait. Il faut cette version sur les deux téléphones.
- **Ajouter des tomes sans scanner :** menu + > « Autres façons d'ajouter » > « Ajouter des tomes ». L'app reprend le dernier choix entre « Empruntés, rendus » et « À la maison ».
- **Séries suivies :** une fois par semaine, un des deux téléphones demande à la BnF (et à AniList pour les mangas) s'il y a de nouveaux tomes. Ils vont dans « À acheter », marqués « Nouveau ». Les tomes plus anciens qui vous manquent y vont aussi, marqués « Manque à la série », même si la série est terminée. L'app ne baisse jamais un nombre que vous avez saisi, et un tome retiré ne revient pas. « Ne plus suivre » arrête tout pour cette série, et une série « terminée » n'est plus vérifiée.
- **Séries empruntées :** une série dont vous n'avez que des tomes empruntés, même rendus, reste dans « Mes séries » avec la mention « Emprunté ». « Mettre dans À acheter » est alors dans son menu ⋮.
- **Voir sur Bedetheque :** sur les BD et mangas, ouvre la recherche du site dans le navigateur.
- **Tomes manquants :** en haut de Suivi > À acheter, à ouvrir en librairie. Seulement pour les séries dont vous possédez au moins un tome.
- **On lit quoi ? :** le dé de la Bibliothèque tire un livre pas encore lu, selon le type ou le genre. D'une série, seul le prochain tome est proposé.
- **Palmarès :** la coupe de la Ludothèque montre les victoires de chacun, les jeux les plus joués et les meilleurs scores, à partir des parties notées.
- **Extensions existantes :** sur la fiche d'un jeu, avec un token BoardGameGeek, la liste des extensions et celles qui vous manquent. Si l'une des vôtres n'est pas reconnue, touche sa ligne pour la relier.
- **Collections de jeux et extensions :** menu ⋮ de la fiche d'un jeu. Pour une extension, touche « Extension » juste après le scan et choisis son jeu de base. Une collection (Unlock!…) n'a qu'une carte dans la Ludothèque. Une extension se range sous son jeu, n'est jamais tirée au sort seule, et peut augmenter le nombre de joueurs.
- **Parties :** sur la fiche d'un jeu, « Noter une partie » garde la date, les joueurs et le gagnant, sur les deux téléphones.
- **Compter les points :** sur la fiche d'un jeu, une feuille calcule les totaux, puis enregistre la partie avec le gagnant et les scores. Akropolis, Carcassonne (avec La Tour, Princesse et Dragon), Les Aventuriers du Rail (États-Unis et Europe), Faraway, Naishi (avec Légendes et Voyageurs), Tarot (3 à 5 joueurs), Rummikub, Skyjo, Flip 7, 6 qui prend et Dékal ont leur propre feuille. Les autres jeux se comptent par manche. Tous les joueurs sont sur la même page, une colonne chacun, sauf à Carcassonne et aux Aventuriers du Rail, qui se comptent pendant la partie, un joueur à la fois. La limite qui termine la partie (100 à Skyjo) se change avant de commencer, ou s'efface pour jouer sans limite. Chaque feuille a son décor, et l'icône de livre ouvre un rappel des règles avec des liens. Un comptage interrompu se reprend sur le même téléphone.
- **Éditeurs** (Étagères) : la liste se remplit avec le champ « Éditeur ». Le menu de chacun permet de le renommer, de le fusionner avec un autre ou de lui donner un logo.
- **Nombre de livres et de jeux :** en haut de la Bibliothèque (selon les filtres) et de la Ludothèque, et en détail dans Statistiques. Les prêts comptent, pas les emprunts.
- **Corbeille** (Réglages) : une fiche supprimée, ici ou sur l'autre téléphone, se reprend pendant 30 jours avec ses lectures. Elle revient alors sur les deux téléphones.
- **Sauvegardes** (Réglages) : une copie par semaine, sur le téléphone (complète, sans les images) et dans le dossier partagé (sans les notes, le journal de lecture ni les livres gardés pour soi). Ces fichiers s'appellent `sauvegarde-…zip`.
- **Suivi :** ce que tu lis, ce que lit l'autre, puis À rendre, Ma pile, Mes séries, À acheter, Prêtés, À vendre. Une pastille signale un retour dans deux jours ou moins, ou en retard.
- **Lecture de l'autre :** en haut de Suivi, avec son prénom, sa page et le pourcentage. Il faut qu'il note sa page dans l'app ; elle date de sa dernière synchronisation. Il voit aussi la tienne. Un livre « Garder pour moi » n'apparaît jamais. Il faut cette version sur les deux téléphones.
- **Fiche :** une seule page. En haut, trois boutons au plus. Le menu ⋮ contient le reste, et « Informations » tous les détails et l'historique.
- **Actualiser la fiche** (en bas de « Informations ») : compare avec les sources en ligne. Les champs vides sont cochés, le reste est à choisir.
- **Compléter toutes les fiches** (Réglages > Recherche) : remplit seulement ce qui manque. Laisse l'écran ouvert jusqu'à la fin.
- « Lu » et la note ne concernent que la personne qui utilise ce téléphone.
- Les livres rendus et à acheter ne sont pas dans la liste principale, mais la recherche les trouve.
- « Rendu », « Récupéré » et « Acheté » sont des boutons colorés, les mêmes dans Suivi et sur la fiche. Après l'appui, « Annuler » reste affiché quelques secondes.
- « Récupéré » efface le prêt de l'historique.

## 6. Ce qui est partagé

- **Commun :** parties de jeux, séries suivies, univers, fiche, couverture, catégories, collection, emprunts, prêts, liste d'achats, nombre de tomes, joueurs, durée, âge, difficulté et façon de jouer des jeux.
- **Visible par l'autre :** statut de lecture, page du livre en cours, note et livres conseillés. La pile à lire est dans le fichier partagé, pour la retrouver sur un nouveau téléphone, mais l'app ne l'affiche pas chez l'autre.
- **Privé :** commentaires, journal de lecture, statistiques, étagères.
- **Cadeaux surprises :** leur contenu est dans le dossier partagé, compressé et sans titre lisible, mais pas chiffré.
- **Dernière synchronisation :** chaque téléphone écrit son prénom et l'heure dans un petit fichier `passage-….txt`.
- La modification la plus récente l'emporte. Supprimer un livre le supprime aussi chez l'autre, avec ses commentaires et son historique. Au-delà de 5 livres et de 20 % de la bibliothèque, une confirmation est demandée.
- Changer de prénom (arrêter le partage, puis le réactiver sous un autre nom) retire l'ancien chez l'autre à la synchronisation suivante.
- Le mot de passe est enregistré sur le téléphone, dans l'espace privé de l'app, hors des sauvegardes Android.
- Un scan ou une recherche de livre envoie son ISBN, son titre ou son auteur à la BnF et aux sources activées dans les réglages (Google Books, Open Library, Inventaire).
- La vérification des séries envoie leur nom à la BnF et, pour un manga, à AniList, une fois par semaine. Jamais pour une série gardée pour soi. « Ne plus suivre » l'arrête.
- Les rappels restent dans le téléphone.
- Le scan des jeux envoie le code-barres à GameUPC, par son accès de test public. Avec un token, le nom du jeu est aussi envoyé à BoardGameGeek.
