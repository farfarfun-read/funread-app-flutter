#!/usr/bin/env bash
set -euo pipefail
[[ "$GITHUB_ACTIONS" == true && "$(adb shell getprop ro.boot.qemu | tr -d '\r')" == 1 ]]
app=com.farfarfun.funread.debug
suite=com.farfarfun.funread.UpgradeParityTest
out="$RUNNER_TEMP/comparison"
mkdir -p "$out"
adb install -t "$RUNNER_TEMP"/original/android/app/build/outputs/apk/app/debug/*universal.apk
adb install -t build/app/outputs/apk/androidTest/app/debug/*.apk
# Web requests start a foreground service. Keep its permission dialog off the panel captures.
adb shell pm grant "$app" android.permission.POST_NOTIFICATIONS
adb shell dumpsys deviceidle whitelist "+$app"
adb shell dumpsys deviceidle whitelist | grep -F "$app,"
adb shell svc wifi disable
adb shell svc data disable
adb shell cmd connectivity airplane-mode enable
# Keep the clock stable without cropping any status bar pixels.
adb shell settings put global sysui_demo_allowed 1
adb shell am broadcast -a com.android.systemui.demo -e command enter
adb shell am broadcast -a com.android.systemui.demo -e command clock -e hhmm 1010
compare_room() {
    local phase="$1" log="$out/room-$1-test.txt"
    adb shell am instrument -w -e class com.farfarfun.funread.RoomParityTest -e roomPhase "$phase" \
        "$app.test/androidx.test.runner.AndroidJUnitRunner" | tee "$log" || return 1
    adb exec-out run-as "$app" cat "files/room-$phase.txt" > "$out/room-$phase.txt" || return 1
    grep -Fq 'OK (1 test)' "$log"
}

# Keep the schema comparison independent of any screen or permission failure.
room_failed=0
compare_room original || room_failed=1
# Preserve failures but run ZIP compatibility even when a screen or a replay differs.
set +e
(
set -e
for phase in original repeat warm upgrade; do
    if [[ "$phase" == upgrade ]]; then
        adb install -r -t build/app/outputs/apk/app/debug/*.apk
    fi
    adb shell dumpsys package "$app" | grep -E 'version(Name|Code)=' | tee "$out/$phase-version.txt"
    adb shell am instrument -w -e class "$suite" -e phase "$phase" \
        "$app.test/androidx.test.runner.AndroidJUnitRunner" | tee "$out/$phase-test.txt"
    for file in records.png bookmarks.png favorites.png encoding.txt info.png chapters.png reader.png edit.png edited.png positions.txt source.txt local.txt web.txt; do
        adb exec-out run-as "$app" cat "files/comparison/$phase-$file" > "$out/$phase-$file"
    done
    if [[ "$phase" != original ]]; then
        for panel in grid auto keys padding; do
            adb exec-out run-as "$app" cat "files/comparison/$phase-$panel.png" > "$out/$phase-$panel.png"
        done
    fi
    grep -Fq 'OK (1 test)' "$out/$phase-test.txt"
done
adb exec-out run-as "$app" cat files/comparison/saved-position.txt > "$out/saved-position.txt"
python3 .github/scripts/pixels.py "$out" | tee "$out/pixels.txt"
for phase in repeat warm upgrade; do
    diff -u "$out/original-local.txt" "$out/$phase-local.txt"
    diff -u "$out/original-web.txt" "$out/$phase-web.txt"
    diff -u "$out/original-source.txt" "$out/$phase-source.txt"
done
cmp "$out/original-encoding.txt" "$out/repeat-encoding.txt"
diff -u "$out/original-encoding.txt" "$out/upgrade-encoding.txt"
cmp "$out/original-positions.txt" "$out/repeat-positions.txt"
cmp "$out/original-positions.txt" "$out/warm-positions.txt"
cmp "$out/original-encoding.txt" "$out/warm-encoding.txt"
diff -u "$out/original-positions.txt" "$out/upgrade-positions.txt"

)
failed=$?
set -e
if ((failed)); then
    adb install -r -t build/app/outputs/apk/app/debug/*.apk
fi

compare_room upgrade || room_failed=1
adb exec-out run-as "$app" cat files/room-fresh.txt > "$out/room-fresh.txt" || room_failed=1
diff -u "$out/room-original.txt" "$out/room-upgrade.txt" || room_failed=1
diff -u "$out/room-original.txt" "$out/room-fresh.txt" || room_failed=1
if ((room_failed)); then failed=1; fi

# Exchange only synthetic backups. Keep ZIP files private to this disposable emulator job.
check_backup() {
    local version="$1" mode="$2" log="$out/backup-$1-$2.txt"
    # Only v1.3.1 has an asynchronous cleaner that can delete config.xml during restore.
    if [[ "$version" == original* ]]; then
        adb shell run-as "$app" mkdir -p files/backup
    fi
    adb shell am instrument -w -e class com.farfarfun.funread.BackupParityTest -e backup "$mode" -e version "$version" \
        "$app.test/androidx.test.runner.AndroidJUnitRunner" | tee "$log"
    grep -Fq 'OK (1 test)' "$log"
}

transfer_backup() {
    local archive="$RUNNER_TEMP/$1.zip"
    adb shell pm clear "$app" | grep -q Success
    adb shell -T "run-as $app sh -c 'mkdir -p files && cat > files/transfer.zip'" < "$archive"
    adb exec-out run-as "$app" cat files/transfer.zip | cmp "$archive" -
}

adb shell pm clear "$app" | grep -q Success
check_backup hybrid write
adb exec-out run-as "$app" cat files/transfer.zip > "$RUNNER_TEMP/hybrid.zip"
transfer_backup hybrid
check_backup hybrid-self read || failed=1
adb uninstall "$app"
adb install -t "$RUNNER_TEMP"/original/android/app/build/outputs/apk/app/debug/*universal.apk
transfer_backup hybrid
check_backup original read || failed=1
adb shell pm clear "$app" | grep -q Success
check_backup original write
adb exec-out run-as "$app" cat files/transfer.zip > "$RUNNER_TEMP/original.zip"
adb install -r -t build/app/outputs/apk/app/debug/*.apk
check_backup hybrid upgraded || failed=1
transfer_backup original
check_backup hybrid read || failed=1
adb uninstall "$app"
adb install -t "$RUNNER_TEMP"/original/android/app/build/outputs/apk/app/debug/*universal.apk
transfer_backup original
check_backup original-self read || failed=1
exit "$failed"
