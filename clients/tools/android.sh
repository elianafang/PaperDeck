#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
stage=${1:?build directory}
export JAVA_HOME="$stage/tools/jdk/Contents/Home"
export PATH="$JAVA_HOME/bin:$stage/tools/android/android-16:$PATH"
sdk="$stage/tools/platform/android-36/android.jar"
build="$stage/apk"
mkdir -p "$PWD/dist"
out="$PWD/dist/PaperDeck-1.2.26-r2-android.apk"
mkdir -p "$build"/{classes,res/drawable-xxxhdpi,dex}
cp shared/icon.png "$build/res/drawable-xxxhdpi/icon.png"
python3 -B tools/prepare.py android "$build/assets"
webkit="$stage/tools/webkit/classes.jar"
javac --release 8 -encoding UTF-8 -classpath "$sdk:$webkit:$stage/tools/annotation/annotation.jar" -d "$build/classes" android/*.java
jar cf "$build/main.jar" -C "$build/classes" .
d8 --lib "$sdk" --min-api 26 --output "$build/dex" "$build/main.jar" "$webkit"
aapt2 compile --dir "$build/res" -o "$build/resources.zip"
aapt2 link -I "$sdk" --manifest android/AndroidManifest.xml -A "$build/assets" -o "$build/base.apk" "$build/resources.zip"
(cd "$build/dex" && zip -q "$build/base.apk" classes.dex)
zipalign -f -p 4 "$build/base.apk" "$build/aligned.apk"
# Sign local builds with an isolated debug key. Release keys stay outside this tree.
keys="$stage/dev-signing"
mkdir -p "$keys"
if [[ ! -e "$keys/debug.p12" ]]; then
    keytool -genkeypair -keystore "$keys/debug.p12" -storetype PKCS12 -alias androiddebugkey -keyalg RSA -keysize 2048 -validity 3650 -storepass android -keypass android -dname "CN=Android Debug,O=Android,C=US"
fi
apksigner sign --v4-signing-enabled false --ks "$keys/debug.p12" --ks-pass pass:android --ks-key-alias androiddebugkey --out "$out" "$build/aligned.apk"
apksigner verify --verbose --print-certs "$out"
zipalign -c 4 "$out"
aapt2 dump badging "$out" | head -14 || true
