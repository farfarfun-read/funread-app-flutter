#!/usr/bin/env bash
set -euo pipefail
[[ "$GITHUB_ACTIONS" == true && "$(adb shell getprop ro.boot.qemu | tr -d '\r')" == 1 ]]
app=com.farfarfun.funread.debug
suite=com.farfarfun.funread.UpgradeParityTest
out="$RUNNER_TEMP/comparison"
mkdir -p "$out"
adb install -t "$RUNNER_TEMP"/original/android/app/build/outputs/apk/app/debug/*universal.apk
adb install -t build/app/outputs/apk/androidTest/app/debug/*.apk
adb shell svc wifi disable
adb shell svc data disable
adb shell cmd connectivity airplane-mode enable
for phase in original repeat warm upgrade; do
    if [[ "$phase" == upgrade ]]; then
        adb install -r -t build/app/outputs/apk/app/debug/*.apk
    fi
    adb shell dumpsys package "$app" | grep -E 'version(Name|Code)=' | tee "$out/$phase-version.txt"
    adb shell am instrument -w -e class "$suite" -e phase "$phase" \
        "$app.test/androidx.test.runner.AndroidJUnitRunner" | tee "$out/$phase-test.txt"
    for file in records.png bookmarks.png favorites.png encoding.txt info.png chapters.png reader.png positions.txt; do
        adb exec-out run-as "$app" cat "files/comparison/$phase-$file" > "$out/$phase-$file"
    done
    if [[ "$phase" != original ]]; then
        adb exec-out run-as "$app" cat "files/comparison/$phase-grid.png" > "$out/$phase-grid.png"
    fi
    grep -Fq 'OK (1 test)' "$out/$phase-test.txt"
done
adb exec-out run-as "$app" cat files/comparison/saved-position.txt > "$out/saved-position.txt"
python3 .github/scripts/pixels.py "$out" | tee "$out/pixels.txt"
cmp "$out/original-encoding.txt" "$out/repeat-encoding.txt"
diff -u "$out/original-encoding.txt" "$out/upgrade-encoding.txt"
cmp "$out/original-positions.txt" "$out/repeat-positions.txt"
cmp "$out/original-positions.txt" "$out/warm-positions.txt"
cmp "$out/original-encoding.txt" "$out/warm-encoding.txt"
diff -u "$out/original-positions.txt" "$out/upgrade-positions.txt"
