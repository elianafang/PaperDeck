#!/bin/bash
# Validate the live package with the shipped parser and Java, without installing it on a user device.
set -euo pipefail
cd "$(dirname "$0")/.."
stage=${1:?build directory}
export JAVA_HOME="$stage/tools/jdk/Contents/Home"
export PATH="$JAVA_HOME/bin:$stage/tools/android/android-16:$PATH"
work=$(mktemp -d "$stage/feed.XXXXXX")
base=https://paperdeck-mac.vercel.app/releases
curl -fsS --retry 2 --max-time 90 "$base/android.txt" -o "$work/android.txt"
cmp "$work/android.txt" dist/android.txt
curl -fsS --retry 2 --max-time 90 "$base/PaperDeck-1.2.26-android.apk" -o "$work/new.apk"
cmp "$work/new.apk" dist/PaperDeck-1.2.26-r3-android.apk
apksigner verify --print-certs "$work/new.apk" |grep -F '7862b22a6159647b11062eef77ad7ee0ccc0473fcb0699573bc3c1257736a08e'
cat > "$work/Check.java" <<'JAVA'
import java.security.*;
import java.security.spec.X509EncodedKeySpec;
import java.nio.charset.StandardCharsets;
import java.util.Locale;
import java.io.IOException;
import java.nio.file.*;
class Check {
    static class Base64 {
        static final int DEFAULT=0;
        static byte[] decode(String text,int flags){return java.util.Base64.getDecoder().decode(text);}
    }
JAVA
sed -n '/static final class Release {/,/^    }$/p' android/Updates.java >> "$work/Check.java"
cat >> "$work/Check.java" <<'JAVA'
    public static void main(String[] args)throws Exception{
        String data=Files.readString(Path.of(args[0],"android.txt"));
        Release release=new Release(data,Files.readString(Path.of("tools/update-public.pem")));
        if(release.build!=27||!release.version.equals("1.2.26"))throw new AssertionError();
        byte[] apk=Files.readAllBytes(Path.of(args[0],"new.apk"));
        release.verify(apk);
        apk[0]^=1;
        try{release.verify(apk);throw new AssertionError();}catch(SecurityException ok){}
        System.out.println("PASS Android live v"+release.version+" build "+release.build+", certificate, release signature, size, digest, damaged package rejected");
    }
}
JAVA
java "$work/Check.java" "$work"
