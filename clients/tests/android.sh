#!/bin/bash
# Builds an isolated, offline test flavor with a throwaway identity.
set -euo pipefail
cd "$(dirname "$0")/.."
stage=${1:?build directory}
export JAVA_HOME="$stage/tools/jdk/Contents/Home"
export PATH="$JAVA_HOME/bin:$stage/tools/android/android-16:$PATH"
sdk="$stage/tools/platform/android-36/android.jar"
build=$(mktemp -d "$stage/mock.XXXXXX")
mkdir -p "$build"/{classes,res/drawable-xxxhdpi,dex}
cp shared/icon.png "$build/res/drawable-xxxhdpi/icon.png"
python3 -B tools/prepare.py android "$build/assets"
# Simulate an existing user who opted out, then enable installation in Fixture.
python3 - "$build/assets/ui/automation.js" <<'PYTEST'
import sys
from pathlib import Path
p=Path(sys.argv[1])
p.write_text(p.read_text().replace("period:60,install:true","period:60,install:false"))
PYTEST
cp dist/android.txt "$build/assets/"
cp dist/PaperDeck-1.2.26-r3-android.apk "$build/assets/test-release.apk"
cp android/*.java tests/Fixture.java "$build/"
sed 's/package="app.paperdeck.mobile"/package="app.paperdeck.lab"/;s/android:versionCode="27"/android:versionCode="1"/;s/android:name="\.MainActivity"/android:name="app.paperdeck.mobile.MainActivity"/; /android.permission.INTERNET/d; /receiver android/d' android/AndroidManifest.xml > "$build/AndroidManifest.xml"
python3 - "$build" <<'PY'
import sys
from pathlib import Path
d=Path(sys.argv[1])
a=d/'MainActivity.java'
a.write_text(a.read_text().replace('home.loadUrl(BASE+"index.html");','home.loadUrl(BASE+"index.html"); Fixture.run(this);'))
a=d/'Automation.java'
a.write_text(a.read_text().replace('final class Job extends WebViewClient {','''final class Job extends WebViewClient {
        @Override public WebResourceResponse shouldInterceptRequest(WebView v,WebResourceRequest r){
            return Fixture.respond(r);
        }'''))
a=d/'Updates.java'
s=a.read_text()
s=s[:s.index('        HttpsURLConnection c=')]+'''        Fixture.checks++;
        return auto.read("android.txt").getBytes(StandardCharsets.US_ASCII);
    }
'''+s[s.index('    void resume()'):]
a.write_text(s.replace('}).show();','}).show();Fixture.permissionRequested=true;'))
PY
javac --release 8 -encoding UTF-8 -classpath "$sdk:$stage/tools/webkit/classes.jar:$stage/tools/annotation/annotation.jar" -d "$build/classes" "$build"/*.java
jar cf "$build/main.jar" -C "$build/classes" .
d8 --lib "$sdk" --min-api 26 --output "$build/dex" "$build/main.jar" "$stage/tools/webkit/classes.jar"
aapt2 compile --dir "$build/res" -o "$build/resources.zip"
aapt2 link -I "$sdk" --manifest "$build/AndroidManifest.xml" -A "$build/assets" -o "$build/base.apk" "$build/resources.zip"
(cd "$build/dex" && zip -q "$build/base.apk" classes.dex)
zipalign -f -p 4 "$build/base.apk" "$build/aligned.apk"
if [ ! -f "$stage/lab.p12" ];then
 keytool -genkeypair -keystore "$stage/lab.p12" -storepass changeit -dname "CN=Test Only" -alias lab -keyalg RSA -validity 3
fi
apksigner sign --ks "$stage/lab.p12" --ks-pass pass:changeit --out "$stage/lab.apk" "$build/aligned.apk"
aapt2 dump badging "$stage/lab.apk" |head -9 || true
