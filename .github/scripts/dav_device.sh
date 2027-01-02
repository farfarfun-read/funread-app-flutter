#!/usr/bin/env bash
# The server key and test APK stay on this runner, outside the artifact paths.
set -euo pipefail
umask 077
directory="$RUNNER_TEMP/dav"
mkdir -p "$directory" build/device-apk
openssl req -x509 -newkey rsa:2048 -nodes -days 1 -subj /CN=localhost \
  -addext subjectAltName=IP:10.0.2.2 -keyout "$directory/server.key" -out "$directory/server.pem"
certificate=$(base64 -w0 "$directory/server.pem")
define=$(printf 'DAV_REPLAY_CERT=%s' "$certificate" | base64 -w0)
(cd android && ./gradlew --stacktrace --build-cache -Psplit-per-abi=true -Ptarget-platform=android-arm64 \
  -Ptarget=.github/scripts/dav_device.dart "-Pdart-defines=$define" :app:assembleAppRelease)
apk=app-arm64-v8a-app-release.apk
mv "build/app/outputs/flutter-apk/$apk" build/device-apk/
keytool -genkeypair -alias emulator -keystore "$directory/emulator.p12" -storepass ephemeral \
  -keyalg RSA -keysize 2048 -validity 1 -dname CN=Emulator
"$ANDROID_HOME/build-tools/36.0.0/apksigner" sign --ks "$directory/emulator.p12" \
  --ks-pass pass:ephemeral "build/device-apk/$apk"
sudo chmod a+rw /dev/kvm
python3 -m pip install Pillow
python3 .github/scripts/archives.py
