# Openshelf Famille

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

Avec le nouveau fichier `.patch` dans Téléchargements, depuis le dossier `Openshelf` sur Ubuntu :

```bash
git checkout famille
git pull
git am ~/Téléchargements/openshelf-famille-v2.patch
git push
```

Si `git am` affiche une erreur, tape `git am --abort` : rien n'est modifié.

Quand la ligne est verte dans l'onglet **Actions**, télécharge l'APK et installe-le **par-dessus** l'app. Ne la désinstalle pas. Exporte une sauvegarde avant.

## 3. Téléphones

1. Installe l'APK. Sur GrapheneOS, si l'app se ferme au lancement : Paramètres > Applications > Openshelf Famille > Protection contre les exploits, et autorise le chargement dynamique de code depuis la mémoire.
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

- **Scanner** (bouton +) : livre ou jeu de société. L'app dit si vous l'avez déjà, sinon elle demande : à nous, prêté ou à acheter.
- **Suivi** (en bas à droite) : Mes séries, À rendre, À acheter, Prêtés.
- **Fiche d'un livre :** Prêter, C'est un emprunt, Rendu, À acheter, Acheté.
- **Séries :** remplis la collection et le numéro du tome, ou utilise « Ajouter des tomes ». L'icône de réglage indique le nombre de tomes parus et si la série est terminée.
- Les livres rendus et à acheter n'apparaissent pas dans la liste principale, mais la recherche les trouve.
- « Récupéré » efface le prêt de l'historique.

## 6. Ce qui est partagé

- **Commun :** fiche, couverture, catégories, collection, emprunts, prêts, liste d'achats, nombre de tomes.
- **Visible par l'autre :** statut de lecture et note.
- **Privé :** commentaires, pages lues, statistiques, étagères.
- La modification la plus récente l'emporte. Supprimer un livre le supprime aussi chez l'autre, avec ses commentaires et son historique. Au-delà de 5 livres et de 20 % de la bibliothèque, une confirmation est demandée.
- Le mot de passe est enregistré sur le téléphone, dans l'espace privé de l'app, hors des sauvegardes Android.
- Le scan des jeux envoie le code-barres à GameUPC, par son accès de test public.
