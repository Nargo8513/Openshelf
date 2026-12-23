#!/usr/bin/env bash
# Construit l'app signée sur un ordinateur Ubuntu, quand GitHub Actions ne
# marche pas. Rien n'est envoyé ni publié : la clé reste sur l'ordinateur.
#
#   bash construire-famille.sh [dossier de la clé]
set -euo pipefail
umask 077

version=3.0.34
numero=134
branche=${BRANCHE:-claude/project-thread-xzjiuy}
depot=https://github.com/Nargo8513/Openshelf
cle=$(realpath -m "${1:-$HOME/openshelf-famille-cle}")
travail=$HOME/pages-et-pions-construction

flutter_version=3.47.7
flutter_sha=af7455f540df951184c7953fbe3cf884766e7541dacf8571f9f582db03dd6230
outils_android=commandlinetools-linux-11076708_latest.zip
# Certificat des versions déjà publiées. Il est public, comme l'APK. Avec une
# autre clé, Android refuserait la mise à jour.
certificat=590dbc51d6424986e240f3a7e1448e42ad1b6553ffe4e3cd052af4dcffdde680

dire() { printf '\n== %s\n' "$*"; }
arret() { printf '\nARRÊT : %s\n' "$*" >&2; exit 1; }
trap 'printf "\nARRÊT à la ligne %s. Rien n’est publié. Garde les 30 dernières lignes affichées.\n" "$LINENO" >&2' ERR

dire "1/6 Vérifications"
[ "$(uname -s)-$(uname -m)" = Linux-x86_64 ] || arret "il faut un Linux 64 bits (x86_64)."
paquets=()
for outil in git curl unzip openssl; do command -v "$outil" > /dev/null || paquets+=("$outil"); done
command -v xz > /dev/null || paquets+=(xz-utils)
java_home=${JAVA_21:-/usr/lib/jvm/java-21-openjdk-amd64}
[ -x "$java_home/bin/javac" ] || paquets+=(openjdk-21-jdk-headless)
[ ${#paquets[@]} -eq 0 ] || arret "il manque des outils. Tape cette ligne, puis relance le script :
sudo apt update && sudo apt install -y ${paquets[*]}"

for fichier in famille.p12 mot-de-passe.txt; do
  [ -f "$cle/$fichier" ] || arret "$fichier est introuvable dans $cle.
Si le dossier de la clé est ailleurs, relance avec son chemin à la fin de la commande."
done
trouve=$(openssl pkcs12 -in "$cle/famille.p12" -passin "file:$cle/mot-de-passe.txt" -nokeys -clcerts 2> /dev/null \
  | openssl x509 -outform DER 2> /dev/null | sha256sum | cut -d' ' -f1) || arret "la clé ne s'ouvre pas avec ce mot de passe."
[ "$trouve" = "$certificat" ] || arret "ce n'est pas la clé des versions déjà installées. Les téléphones refuseraient la mise à jour."
echo "La clé est la bonne."

mkdir -p "$travail"
if [ ! -d "$travail/android-sdk/platforms" ]; then
  libre=$(df --output=avail -BG "$travail" | tail -1 | tr -dc 0-9)
  [ "$libre" -ge 15 ] || arret "il faut environ 15 Go libres, il en reste $libre."
fi
cd "$travail"

dire "2/6 Flutter $flutter_version (environ 1,5 Go la première fois)"
if [ ! -x "flutter-$flutter_version/bin/flutter" ]; then
  # Déjà complet si le script a été coupé pendant l'extraction.
  echo "$flutter_sha  flutter.tar.xz" | sha256sum -c --status 2> /dev/null || curl -fL --progress-bar --retry 3 -C - -o flutter.tar.xz \
    "https://storage.googleapis.com/flutter_infra_release/releases/stable/linux/flutter_linux_$flutter_version-stable.tar.xz"
  echo "$flutter_sha  flutter.tar.xz" | sha256sum -c --quiet || { rm flutter.tar.xz; arret "téléchargement abîmé, relance le script."; }
  rm -rf flutter.partiel && mkdir flutter.partiel
  tar xf flutter.tar.xz --no-same-owner -C flutter.partiel
  mv flutter.partiel/flutter "flutter-$flutter_version"
  rmdir flutter.partiel && rm flutter.tar.xz
fi

dire "3/6 Outils Android"
export JAVA_HOME=$java_home ANDROID_HOME=$travail/android-sdk ANDROID_SDK_ROOT=$travail/android-sdk
export GRADLE_USER_HOME=$travail/gradle PUB_CACHE=$travail/pub
# Des réglages à part, pour ne pas changer ceux d'un autre Flutter.
export XDG_CONFIG_HOME=$travail/reglages
export PATH=$travail/flutter-$flutter_version/bin:$JAVA_HOME/bin:$PATH
sdkmanager=$ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager
if [ ! -x "$sdkmanager" ]; then
  curl -fL --progress-bar --retry 3 -o outils.zip "https://dl.google.com/android/repository/$outils_android"
  rm -rf outils && unzip -q outils.zip -d outils
  mkdir -p "$ANDROID_HOME/cmdline-tools"
  mv outils/cmdline-tools "$ANDROID_HOME/cmdline-tools/latest"
  rm -r outils outils.zip
fi
if [ ! -f "$ANDROID_HOME/licenses/android-sdk-license" ]; then
  echo "Google demande d'accepter la licence du SDK Android :"
  echo "https://developer.android.com/studio/terms"
  read -r -p "Tu l'acceptes ? [o/N] " reponse < /dev/tty
  [[ $reponse == [oOyY]* ]] || arret "sans cette licence, l'app ne peut pas être construite."
  # « yes » est coupé dès que sdkmanager a fini : ce n'est pas une erreur.
  (set +o pipefail; yes | "$sdkmanager" --licenses > /dev/null)
fi

dire "4/6 Code de l'app"
rm -rf code
git clone -q --depth 1 --branch "$branche" "$depot" code
cd code
echo "Version $version, code $(git rev-parse --short HEAD)"

# Le mot de passe n'est écrit que le temps de la construction.
trap 'rm -f "$travail/code/android/key.properties"' EXIT
passe=$(cat "$cle/mot-de-passe.txt")
printf 'storePassword=%s\nkeyPassword=%s\nkeyAlias=openshelf\nstoreFile=%s\n' "$passe" "$passe" "$cle/famille.p12" \
  > android/key.properties
unset passe
# Le projet demande 8 Go de mémoire, trop pour un ordinateur de bureau.
mkdir -p "$GRADLE_USER_HOME"
printf 'org.gradle.jvmargs=-Xmx4G -XX:MaxMetaspaceSize=1G\norg.gradle.daemon=false\n' > "$GRADLE_USER_HOME/gradle.properties"

dire "5/6 Vérification du code et tests"
flutter --disable-analytics > /dev/null
# Flutter préfère le Java d'Android Studio à JAVA_HOME, et Gradle 8.14 refuse
# un Java trop récent.
flutter config --jdk-dir="$JAVA_HOME" > /dev/null
flutter pub get --enforce-lockfile > /dev/null
dart run tool/l10n_fallback.dart > /dev/null && flutter gen-l10n > /dev/null
flutter analyze --no-pub --no-fatal-infos --no-fatal-warnings | tail -1
flutter test --no-pub > "$travail/tests.log" 2>&1 || arret "des tests échouent. Envoie la fin de $travail/tests.log."
tail -1 "$travail/tests.log" | tr '\r' '\n' | tail -1

dire "6/6 Construction (10 à 30 minutes la première fois)"
flutter build apk --release --split-per-abi --target-platform android-arm64 --build-name="$version" --build-number="$numero"

apk=build/app/outputs/flutter-apk/app-arm64-v8a-release.apk
signataire=$(find "$ANDROID_HOME/build-tools" -name apksigner | sort -V | tail -1)
empreintes=$("$signataire" verify --print-certs "$apk") || arret "la signature de l'APK n'est pas valable."
grep -qi "$certificat" <<< "$empreintes" || arret "l'APK n'est pas signé avec la bonne clé."
sortie=$(env -u XDG_CONFIG_HOME xdg-user-dir DOWNLOAD 2> /dev/null || true)
[ -d "$sortie" ] || sortie=$HOME
install -m 644 "$apk" "$sortie/openshelf-famille-$version.apk"

dire "C'est prêt"
echo "Fichier : $sortie/openshelf-famille-$version.apk"
echo "Il est signé avec la bonne clé. Rien n'est encore publié."
echo "Garde $travail pour la prochaine fois, ou supprime-le pour libérer la place."
