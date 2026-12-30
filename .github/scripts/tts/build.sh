#!/usr/bin/env bash
# Compile the fixture separately from the app. Only the emulator installs it.
set -euo pipefail
tools="$ANDROID_HOME/build-tools/36.0.0"
platform="$ANDROID_HOME/platforms/android-35/android.jar"
source_dir=$(dirname "$0")
temporary=$(mktemp -d)
trap 'rm -rf -- "$temporary"' EXIT
mkdir -p build
output=build/test-voice.apk
javac --release 17 -encoding UTF-8 -classpath "$platform" -d "$temporary" "$source_dir/ReplayVoice.java"
"$tools/d8" --min-api 26 --lib "$platform" --output "$temporary" "$temporary/org/funread/testvoice/ReplayVoice.class"
"$tools/aapt2" link -I "$platform" --manifest "$source_dir/AndroidManifest.xml" -o "$output"
zip -q -j "$output" "$temporary/classes.dex"
keytool -genkeypair -alias voice -keystore "$temporary/voice.p12" -storepass ephemeral \
  -keyalg RSA -keysize 2048 -validity 1 -dname CN=TestVoice
"$tools/apksigner" sign --ks "$temporary/voice.p12" --ks-pass pass:ephemeral "$output"
"$tools/apksigner" verify "$output"
