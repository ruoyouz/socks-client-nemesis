#!/bin/sh
set -eu
cd "$(dirname "$0")"
tools=${BUILD_TOOLS:-$PWD/build/android-14}
jar=${ANDROID_JAR:-$PWD/build/android-4.4.2/android.jar}
export PATH="$tools:$PATH"
mkdir -p build/classes package/app
javac -g:none --release 8 -Xlint:-options -encoding UTF-8 -cp "$jar" -d build/classes app/MainActivity.java
java -cp build/r8.jar com.android.tools.r8.D8 --release --min-api 19 --lib "$jar" --output build build/classes/org/nemesis/socksproxy/*.class
aapt package -f -M app/AndroidManifest.xml -I "$jar" -F build/unsigned.apk
(cd build && zip -q unsigned.apk classes.dex)
zipalign -f 4 build/unsigned.apk build/aligned.apk
if [ ! -e build/local.p12 ]; then
  umask 077
  openssl rand -hex 24 >build/local.pass
  keytool -genkeypair -alias proxy -keyalg RSA -keysize 2048 -validity 10000 \
    -keystore build/local.p12 -storepass:file build/local.pass -dname 'CN=SOCKS5 Proxy'
  umask 022
fi
apksigner sign --ks build/local.p12 --ks-pass file:build/local.pass --min-sdk-version 19 \
    --v1-signing-enabled true --v4-signing-enabled false --out package/app/Proxy.apk build/aligned.apk
apksigner verify --verbose --min-sdk-version 19 package/app/Proxy.apk
