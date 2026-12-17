#!/usr/bin/env bash
# Crée la clé de signature de l'app et prépare les deux secrets GitHub.
set -euo pipefail
umask 077
dossier="$HOME/openshelf-famille-cle"
if [ -e "$dossier" ]; then echo "La clé existe déjà dans $dossier. Rien n'a été modifié."; exit 1; fi
mkdir "$dossier"; cd "$dossier"
openssl rand -hex 24 | tr -d '\n' > mot-de-passe.txt
openssl req -x509 -newkey rsa:3072 -sha256 -days 10950 -nodes -subj "/CN=Openshelf Famille" -keyout cle.pem -out cert.pem 2>/dev/null
openssl pkcs12 -export -name openshelf -inkey cle.pem -in cert.pem -out famille.p12 -passout file:mot-de-passe.txt
rm cle.pem cert.pem
base64 -w0 famille.p12 > famille.p12.base64.txt
echo "Clé créée dans $dossier"
echo "Secret FAMILLE_KEYSTORE_BASE64   : contenu de famille.p12.base64.txt"
echo "Secret FAMILLE_KEYSTORE_PASSWORD : contenu de mot-de-passe.txt"
echo "Garde une copie de ce dossier : sans elle, plus de mise à jour possible de l'app."
