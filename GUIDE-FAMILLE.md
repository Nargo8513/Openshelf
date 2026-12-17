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

## 2. kDrive

1. Crée un dossier dédié, par exemple `Livres`, dans les dossiers communs.
2. Ton fils se connecte avec son propre compte, limité à ce dossier, pas avec le tien.
3. Chacun crée un mot de passe d'application.
4. Adresse : `https://IDKDRIVE.connect.kdrive.infomaniak.com/Common documents/Livres`

## 3. Téléphones

1. Dans Openshelf, exporte une sauvegarde complète (Réglages). Garde-la.
2. Installe l'apk. L'app s'appelle « Openshelf Famille » et s'installe à côté de l'originale.
3. GrapheneOS, si elle se ferme au lancement : Paramètres > Applications > Openshelf Famille > Protection contre les exploits, et autorise le chargement dynamique de code depuis la mémoire.
4. Importe ta sauvegarde dans Openshelf Famille.
5. Réglages > **Partage en famille** : prénom, adresse, e-mail, mot de passe d'application. Attends la fin de la synchronisation avant d'activer le deuxième téléphone.

## Fonctionnement

- **Commun :** fiche du livre, couverture, catégories, collection, possession et prêts.
- **Visible par l'autre :** statut de lecture et note.
- **Privé :** commentaires, pages lues, statistiques, étagères.
- La modification la plus récente l'emporte. Supprimer un livre le supprime aussi chez l'autre, avec ses commentaires et son historique. Au-delà de 5 livres et de 20 % de la bibliothèque, une confirmation est demandée.
- Les logos d'éditeurs ne sont pas partagés.
- Le mot de passe est enregistré sur le téléphone, dans l'espace privé de l'app, hors des sauvegardes Android.
