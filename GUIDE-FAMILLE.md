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

Seulement si le compte de ton fils n'atteint pas le dossier kDrive. Les deux téléphones doivent alors utiliser Supabase.

1. Crée un projet Supabase séparé.
2. **Authentication > Users > Add user** : un compte chacun, avec confirmation automatique. Désactive ensuite les nouvelles inscriptions.
3. **SQL Editor** : colle `tool/supabase-famille.sql`, remplace les deux adresses par celles des comptes, puis Run.
4. Dans l'app, sur chaque téléphone : Arrêter le partage, puis choisis **Supabase** et saisis l'adresse du projet (`https://xxxx.supabase.co`), la clé **publishable** (jamais la clé secrète), l'e-mail et le mot de passe.

Un projet gratuit peut être mis en pause après une période sans activité : il se relance depuis Supabase, et les livres restent sur les téléphones.

## 5. Utilisation

- **Menu + :** Ajouter, Emprunter, Prêter, Rendre. Le reste est sous « Autres façons d'ajouter ».
- **Ajouter** (ou le grand bouton de scan) : livre ou jeu. L'app dit si vous l'avez déjà, sinon elle demande : à nous, prêté ou à acheter. Pour un livre, la fiche de l'édition scannée s'ouvre directement. Une fois enregistré, le livre ou le jeu ouvre sa fiche, pour vérifier ou continuer (prêter, mettre dans sa pile…).
- **Emprunter :** choisis une fois la bibliothèque et la date de retour (28 jours par défaut), puis scanne toute la pile. Le bouton « Voir la liste » de l'appareil photo mène à la liste, où « Emprunter » enregistre tout. Scanne le code de l'éditeur (978 ou 979), pas l'étiquette de la bibliothèque. Un livre inconnu se tape à la main.
- **Rendre :** scanne ce qui repart, ou ce qui revient d'un prêt. L'app dit ensuite ce qu'il reste à rendre. Dans Suivi > À rendre, le menu d'une bibliothèque propose aussi « Prolonger » et « Tout rendre ». « Déjà rendus » garde l'historique.
- **Rappel :** une notification deux jours avant la date, à 18 h, une seule par bibliothèque. Si la date est trop proche, elle arrive le matin même. Android demande l'autorisation au premier emprunt. À couper dans Réglages > Rappel des livres à rendre.
- **Plusieurs à la suite** (Autres façons d'ajouter) : vos propres livres, avec type, genre et « lu » choisis une seule fois.
- **Série complète :** scanne un tome puis choisis « On a toute la série, ou plusieurs tomes ». Les titres, pages et couvertures arrivent ensuite, tome par tome. Pour une série déjà ajoutée : Suivi > Mes séries > flèches circulaires.
- **Bibliothèque :** une carte par série (dès 2 tomes) et par livre seul, de A à Z, avec les lettres à droite. Onglets Tout, Séries et Auteurs. Une recherche montre chaque tome séparément.
- **Plusieurs livres d'un coup :** appui long sur une carte, coche les autres, puis « Lu » pour les marquer comme lus, ou l'icône de liste : type et genre, prêter, récupérer, déplacer. Dans une série, « Plusieurs tomes » choisit du tome … au tome ….
- **Date de lecture :** facultative. Sans date, un livre lu compte dans le total des statistiques, mais dans aucun mois ni aucune année.
- **Scanner :** le grand bouton en bas à droite de la Bibliothèque et de la Ludothèque ouvre l'appareil photo.
- **Déjà lu :** juste après le scan, ou dans le formulaire d'un nouveau livre, « On l'a lu ensemble » le marque comme lu sur les deux téléphones.
- **Type et genre :** à choisir juste après le scan, avec une proposition tirée des catalogues. Ensuite : sur la fiche (pour toute la série d'un coup) ou par appui long sur plusieurs livres. Les nouveaux tomes prennent ceux de la série. En haut de la Bibliothèque, les boutons Type et Genre filtrent la liste ; « À classer » montre ce qui reste. « Nouveau genre » en ajoute un, partagé avec l'autre téléphone.
- **Prêter :** menu + > Prêter. Scanne les livres ou jeux à la suite, puis choisis la personne. Pour une série, un seul tome scanné suffit : coche les autres, ou tape « du tome … au tome … ».
- **À vendre :** sur la fiche ou sur plusieurs livres. La liste est dans Suivi > À vendre. Une fois « Vendu ou offert », l'objet en sort.
- **On ne l'a plus :** sur la fiche, ou sur plusieurs livres. Vendu ou offert, l'objet quitte les listes mais garde ses lectures, et la recherche le retrouve.
- **Pile à lire** (Suivi > À lire) : les livres choisis, dans l'ordre d'arrivée. Un livre commencé ou lu en sort. En dessous, tous les autres livres non lus. « Conseiller à … » met un livre dans la pile de l'autre à la synchronisation suivante.
- **Maisons :** chaque fiche indique où est le livre (Chez papa, Chez maman, ou ailleurs). Le bouton sous le titre « Bibliothèque » dit dans quelle maison est ce téléphone : les livres scannés y sont rangés. Un appui passe à l'autre maison, un appui long en propose d'autres.
- **Lu ensemble :** le livre est marqué lu sur les deux téléphones à la synchronisation suivante. L'annuler ne concerne que son propre téléphone.
- **Garder pour moi :** le livre reste sur ce téléphone et quitte le dossier partagé. Il faut alors une sauvegarde exportée pour ne pas le perdre.
- **Liseuse Kobo :** Réglages > Données > Liseuse Kobo, avec une copie de `.kobo/KoboReader.sqlite`. Ce fichier contient les clés du compte Kobo : ne pas le mettre dans le dossier partagé, et le supprimer ensuite. Les livres numériques supprimés de la bibliothèque, ou ignorés à l'import, ne sont plus proposés.
- **Ludothèque :** les jeux de société, avec filtres par nombre de joueurs et durée. Avec un token BoardGameGeek (Réglages > Recherche, sur chaque téléphone), joueurs, durée, âge et image arrivent au scan, et « Compléter tous les jeux » remplit ceux déjà enregistrés. Sans token, ils se saisissent à la main. Le token est personnel : jamais sur GitHub ni dans le dossier partagé.
- **Jeu inconnu, ou sans code-barres :** « Ajouter un jeu » dans le menu +. Après un scan, les boutons Livre et Jeu corrigent l'app si elle se trompe. Sur une fiche, « C'est un jeu » déplace un jeu enregistré comme livre.
- **On joue à quoi ? :** dans la Ludothèque, tire un jeu au hasard selon le nombre de joueurs et la durée. Les jeux prêtés, ou rangés dans l'autre maison, sont laissés de côté.
- **Étagères :** « Lu par » chacun et « Lu par les deux » se remplissent seules.
- **Regrouper en série :** appui long sur un livre, coche les autres, icône de liste, « Regrouper en série ». L'app propose le nom et les numéros, à corriger si besoin.
- **Vérifier la série** (Suivi > Mes séries) : cherche le nombre de tomes à la BnF et, pour un manga, si la série est terminée sur AniList. C'est une proposition : tu confirmes. Chaque série est ensuite complète, à jour, ou montre ce qui manque.
- **Tomes manquants :** en haut de Suivi > À acheter, à ouvrir en librairie. Seulement pour les séries dont vous possédez au moins un tome.
- **Collections de jeux et extensions :** sur la fiche d'un jeu, « Plus… ». Une collection (Unlock!…) n'a qu'une carte dans la Ludothèque. Une extension se range sous son jeu, n'est jamais tirée au sort seule, et peut augmenter le nombre de joueurs.
- **Éditeurs** (Étagères) : la liste se remplit avec le champ « Éditeur ». Le menu de chacun permet de le renommer, de le fusionner avec un autre ou de lui donner un logo.
- **Nombre de livres et de jeux :** en haut de la Bibliothèque (selon les filtres) et de la Ludothèque, et en détail dans Statistiques. Les prêts comptent, pas les emprunts.
- **Corbeille** (Réglages) : une fiche supprimée, ici ou sur l'autre téléphone, se reprend pendant 30 jours avec ses lectures. Elle revient alors sur les deux téléphones.
- **Sauvegardes** (Réglages) : une copie par semaine, sur le téléphone (complète, sans les images) et dans le dossier partagé (sans les notes, le journal de lecture ni les livres gardés pour soi). Ces fichiers s'appellent `sauvegarde-…zip`.
- **Suivi :** À lire, Mes séries, À rendre, À acheter, Prêtés, À vendre.
- **Fiche :** les boutons utiles tous les jours, et « Plus… » pour le reste : type et genre, maison, conseiller, vendre, garder pour moi, actualiser.
- **Actualiser la fiche :** compare avec les sources en ligne. Les champs vides sont cochés, le reste est à choisir.
- **Compléter toutes les fiches** (Réglages > Recherche) : remplit seulement ce qui manque. Laisse l'écran ouvert jusqu'à la fin.
- « Lu » et la note ne concernent que la personne qui utilise ce téléphone.
- Les livres rendus et à acheter ne sont pas dans la liste principale, mais la recherche les trouve.
- « Récupéré » efface le prêt de l'historique.

## 6. Ce qui est partagé

- **Commun :** fiche, couverture, catégories, collection, emprunts, prêts, liste d'achats, nombre de tomes, joueurs, durée et âge des jeux.
- **Visible par l'autre :** statut de lecture, note et livres conseillés. La pile à lire est dans le fichier partagé, pour la retrouver sur un nouveau téléphone, mais l'app ne l'affiche pas chez l'autre.
- **Privé :** commentaires, pages lues, statistiques, étagères.
- La modification la plus récente l'emporte. Supprimer un livre le supprime aussi chez l'autre, avec ses commentaires et son historique. Au-delà de 5 livres et de 20 % de la bibliothèque, une confirmation est demandée.
- Le mot de passe est enregistré sur le téléphone, dans l'espace privé de l'app, hors des sauvegardes Android.
- Un scan de livre envoie son ISBN à la BnF et aux sources activées dans les réglages (Google Books, Open Library, Inventaire).
- « Vérifier la série » envoie le nom de la série à la BnF et, pour un manga, à AniList, seulement quand on touche le bouton.
- Les rappels restent dans le téléphone.
- Le scan des jeux envoie le code-barres à GameUPC, par son accès de test public. Avec un token, le nom du jeu est aussi envoyé à BoardGameGeek.
