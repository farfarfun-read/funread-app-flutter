#!/usr/bin/env bash
set -euo pipefail
[[ "$GITHUB_ACTIONS" == true && "$(adb shell getprop ro.boot.qemu | tr -d '\r')" == 1 ]]
mode=$1
out="$RUNNER_TEMP/comparison"
mkdir -p "$out"
app=com.farfarfun.funread.debug
# Retain host resource readings in the Actions log even if the runner is stopped.
while true; do
    free --mebi
    ps -eo pid,comm,rss --sort=-rss | sed -n '1,6p'
    df -h "$RUNNER_TEMP" | tail -1
    sleep 45
done >&2 &
monitor=$!
trap 'kill "$monitor" 2>/dev/null || true' EXIT
if [[ "$mode" == screens-* ]]; then
    adb install -t build/app/outputs/apk/app/debug/*.apk
else
    adb install -t "$RUNNER_TEMP"/original/android/app/build/outputs/apk/app/debug/*universal.apk
fi
adb install -t build/app/outputs/apk/androidTest/app/debug/*.apk
# Web requests start a foreground service. Keep its permission dialog off the panel captures.
adb shell pm grant "$app" android.permission.POST_NOTIFICATIONS
# Only the disposable emulator opens a camera preview for the gallery round trip.
if [[ "$mode" == links || "$mode" == screens-* ]]; then
    adb shell pm grant "$app" android.permission.CAMERA
fi
# The v1.3.1 local importer checks this even for its private test directory.
adb shell appops set --uid "$app" MANAGE_EXTERNAL_STORAGE allow
adb shell dumpsys deviceidle whitelist "+$app"
adb shell dumpsys deviceidle whitelist | grep -F "$app,"
adb shell svc wifi disable
adb shell svc data disable
adb shell cmd connectivity airplane-mode enable
# The original app skips PUT without an active transport. Keep this separate
# from all airplane-mode fixtures and point both APKs only at emulator loopback.
progress_write() (
    local log="$out/dav-$1-test.txt"
    adb shell pm clear "$app" | grep -q Success || return 1
    trap 'adb shell svc wifi disable; adb shell svc data disable; adb shell cmd connectivity airplane-mode enable' EXIT
    adb shell cmd connectivity airplane-mode disable || return 1
    adb shell svc data enable || return 1
    adb shell svc wifi enable || return 1
    adb shell am instrument -w -e class com.farfarfun.funread.ProgressWriteTest -e dav loopback \
        "$app.test/androidx.test.runner.AndroidJUnitRunner" | tee "$log" || true
    grep -Fq 'OK (1 test)' "$log" || return 1
    adb exec-out run-as "$app" cat files/dav-upload.txt > "$out/dav-$1.txt" || return 1
    test -s "$out/dav-$1.txt"
)

maintenance() {
    local log="$1" previous current
    adb shell pm clear "$app" | grep -q Success || return 1
    adb shell pm grant "$app" android.permission.POST_NOTIFICATIONS || return 1
    adb shell run-as "$app" mkdir -p files || return 1
    adb shell run-as "$app" touch files/allow-maintenance || return 1
    adb logcat -c || return 1
    # Clearing WebView data calls restart(), which terminates the instrumentation process.
    adb shell am instrument -w -e class com.farfarfun.funread.MaintenanceParityTest -e maintenance disposable \
        "$app.test/androidx.test.runner.AndroidJUnitRunner" > "$log" || true
    previous=$(adb exec-out run-as "$app" cat files/maintenance-pid) || { cat "$log"; return 1; }
    [[ "$previous" =~ ^[0-9]+$ ]] || { cat "$log"; return 1; }
    for _ in {1..30}; do
        current=$(adb shell pidof "$app" | tr -d '\r') || current=""
        if [[ "$current" =~ ^[0-9]+$ && "$current" != "$previous" ]]; then
            adb logcat -d -s ActivityTaskManager:I | grep -E "ui\.welcome\.WelcomeActivity|com\.ryanheise\.audioservice\.AudioServiceActivity" >> "$log" || return 1
            [[ "$(adb exec-out run-as "$app" cat files/ci-keep)" == keep ]] || return 1
            echo "Cache, VACUUM, WebView and restart verified ($previous -> $current)" | tee -a "$log"
            return 0
        fi
        sleep 1
    done
    cat "$log"
    return 1
}

if [[ "$mode" == browser ]]; then
    failed=0
    python3 .github/scripts/browser-device.py original || failed=1
    adb install -r -t build/app/outputs/apk/app/debug/*.apk
    python3 .github/scripts/browser-device.py upgrade || failed=1
    exit "$failed"
fi

if [[ "$mode" == screens-* ]]; then
    failed=0
    shard=${mode#screens-}
    if [[ "$shard" == 0 ]]; then
        python3 .github/scripts/browser-device.py || failed=1
    fi
    adb shell run-as "$app" mkdir -p files/clean-captures
    log="$out/$mode.txt"
    adb shell am instrument -w -e class com.farfarfun.funread.ReaderScreensTest -e fixture clean \
        -e numShards 3 -e shardIndex "$shard" "$app.test/androidx.test.runner.AndroidJUnitRunner" | tee "$log" || failed=1
    grep -Eq '^OK \([1-9][0-9]* tests?\)' "$log" || failed=1
    adb shell run-as "$app" ls files/clean-captures > "$out/$mode-captures.txt" || failed=1
    while read -r name; do
        name=${name%$'\r'}
        [[ "$name" =~ ^[a-zA-Z]+\.png$ ]] || { failed=1; continue; }
        adb exec-out run-as "$app" cat "files/clean-captures/$name" > "$out/clean-$name" || failed=1
    done < "$out/$mode-captures.txt"
    if [[ "$shard" == 1 ]]; then
        maintenance "$out/maintenance.txt" || failed=1
    fi
    exit "$failed"
fi
suite=com.farfarfun.funread.UpgradeParityTest
# Keep the clock stable without cropping any status bar pixels.
adb shell settings put global sysui_demo_allowed 1
adb shell am broadcast -a com.android.systemui.demo -e command enter
adb shell am broadcast -a com.android.systemui.demo -e command clock -e hhmm 1010
compare_room() {
    local phase="$1" log="$out/room-$1-test.txt"
    adb shell am instrument -w -e class com.farfarfun.funread.RoomParityTest,com.farfarfun.funread.MigrationTest -e roomPhase "$phase" \
        "$app.test/androidx.test.runner.AndroidJUnitRunner" | tee "$log" || return 1
    adb exec-out run-as "$app" cat "files/room-$phase.txt" > "$out/room-$phase.txt" || return 1
    adb exec-out run-as "$app" cat files/migrations.txt > "$out/migrations-$phase.txt" || return 1
    grep -Fq 'OK (2 tests)' "$log"
}

# Keep the schema comparison independent of any screen or permission failure.
failed=0
if [[ "$mode" != storage ]]; then
    case "$mode" in
        reader) reports=(positions webdav web sockets provider) ;;
        sources) reports=(source) ;;
        links) reports=(shared) ;;
        dialogs) reports=(components) ;;
        imports|settings) reports=() ;;
        library) reports=(export local encoding scriptHttp archives manga) ;;
        *) exit 2 ;;
    esac
    panels=$(python3 .github/scripts/panels.py "$mode")
    read -ra screens <<< "$panels"
    for phase in original repeat warm upgrade; do
        if [[ "$phase" == upgrade ]]; then
            adb install -r -t build/app/outputs/apk/app/debug/*.apk
        fi
        log="$out/$mode-$phase-test.txt"
        adb shell dumpsys package "$app" | grep -E 'version(Name|Code)=' | tee "$out/$mode-$phase-version.txt"
        adb shell am instrument -w -e class "$suite" -e phase "$phase" -e suite "$mode" \
            "$app.test/androidx.test.runner.AndroidJUnitRunner" | tee "$log" || failed=1
        grep -Fq 'OK (1 test)' "$log" || failed=1
        files=("${screens[@]/%/.png}" "${reports[@]/%/.txt}")
        if [[ "$mode" == dialogs ]]; then
            files+=(photo.txt photoZoom.txt)
        elif [[ "$mode" == reader ]]; then
            if [[ "$phase" == original ]]; then
                files=(info.png chapters.png reader.png "${reports[@]/%/.txt}")
            else
                files+=(selection.txt curl.txt tips.txt)
            fi
        fi
        for file in "${files[@]}"; do
            dest="$out/$phase-$file"
            if ! adb exec-out run-as "$app" cat "files/comparison/$phase-$file" > "$dest" || [[ ! -s "$dest" ]]; then
                echo "::error::Missing $phase-$file"
                failed=1
            fi
        done
        if [[ "$phase" == original ]]; then continue; fi
        for report in "${reports[@]}"; do
            if ! diff -u "$out/original-$report.txt" "$out/$phase-$report.txt" > "$out/$phase-$report.diff"; then
                head -60 "$out/$phase-$report.diff"
                failed=1
            fi
        done
        if [[ "$mode" == reader && "$phase" != repeat ]]; then
            for report in selection curl tips; do
                diff -u "$out/repeat-$report.txt" "$out/$phase-$report.txt" > "$out/$phase-$report.diff" || failed=1
            done
        fi
    done
    python3 .github/scripts/pixels.py "$out" "${screens[@]}" 2>&1 | tee "$out/$mode-pixels.txt" || failed=1
    if [[ "$mode" == reader ]]; then
        adb exec-out run-as "$app" cat files/comparison/saved-position.txt > "$out/saved-position.txt" || failed=1
        progress_write upgrade || failed=1
        maintenance "$out/reader-maintenance-upgrade.txt" || failed=1
        adb uninstall "$app"
        adb install -t "$RUNNER_TEMP"/original/android/app/build/outputs/apk/app/debug/*universal.apk
        progress_write original || failed=1
        diff -u "$out/dav-original.txt" "$out/dav-upgrade.txt" > "$out/dav-upload.diff" || failed=1
        maintenance "$out/reader-maintenance-original.txt" || failed=1
    fi
    exit "$failed"
fi

compare_room original || failed=1
adb install -r -t build/app/outputs/apk/app/debug/*.apk
compare_room upgrade || failed=1
adb exec-out run-as "$app" cat files/room-fresh.txt > "$out/room-fresh.txt" || failed=1
diff -u "$out/room-original.txt" "$out/room-upgrade.txt" || failed=1
diff -u "$out/room-original.txt" "$out/room-fresh.txt" || failed=1
# Compare v1.3.1 with the supported database, and require every older fixture to stay intact.
diff -u <(grep '^75 ' "$out/migrations-original.txt") <(grep '^75 ' "$out/migrations-upgrade.txt") || failed=1
grep -q '^75 75 ' "$out/migrations-upgrade.txt" || failed=1
[[ $(grep -c ' unsupported, schema and progress retained$' "$out/migrations-upgrade.txt") == 78 ]] || failed=1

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
    adb shell -T "run-as $app sh -c 'cat > files/script-fixture'" < "$RUNNER_TEMP/$1.crypto"
}

adb shell pm clear "$app" | grep -q Success
check_backup hybrid write
adb exec-out run-as "$app" cat files/script-fixture > "$RUNNER_TEMP/hybrid.crypto"
adb exec-out run-as "$app" cat files/transfer.zip > "$RUNNER_TEMP/hybrid.zip"
transfer_backup hybrid
check_backup hybrid-self read || failed=1
adb uninstall "$app"
adb install -t "$RUNNER_TEMP"/original/android/app/build/outputs/apk/app/debug/*universal.apk
transfer_backup hybrid
check_backup original read || failed=1
adb shell pm clear "$app" | grep -q Success
check_backup original write
adb exec-out run-as "$app" cat files/script-fixture > "$RUNNER_TEMP/original.crypto"
adb exec-out run-as "$app" cat files/transfer.zip > "$RUNNER_TEMP/original.zip"
adb install -r -t build/app/outputs/apk/app/debug/*.apk
check_backup hybrid upgraded || failed=1
transfer_backup original
check_backup hybrid read || failed=1
adb uninstall "$app"
adb install -t "$RUNNER_TEMP"/original/android/app/build/outputs/apk/app/debug/*universal.apk
transfer_backup original
check_backup original-self read || failed=1
maintenance "$out/maintenance-original.txt" || failed=1
rm -f "$RUNNER_TEMP/hybrid.crypto" "$RUNNER_TEMP/original.crypto"

# Run the comic separately so its saved position cannot affect shelf or backup fixtures.
# SystemUI otherwise overlays and dims all four captures with its immersive tutorial.
adb shell settings put secure immersive_mode_confirmations confirmed
adb shell pm clear "$app" | grep -q Success
for phase in original repeat warm upgrade; do
    if [[ "$phase" == upgrade ]]; then
        adb install -r -t build/app/outputs/apk/app/debug/*.apk
    fi
    log="$out/manga-$phase-test.txt"
    adb shell am instrument -w -e class com.farfarfun.funread.MangaReadingTest -e mangaPhase "$phase" \
        "$app.test/androidx.test.runner.AndroidJUnitRunner" | tee "$log" || failed=1
    grep -Fq 'OK (1 test)' "$log" || failed=1
    for panel in mangaView mangaTint mangaMenu; do
        adb exec-out run-as "$app" cat "files/$phase-$panel.png" > "$out/$phase-$panel.png" || failed=1
    done
done
python3 .github/scripts/pixels.py "$out" mangaView mangaTint mangaMenu 2>&1 | tee "$out/storage-pixels.txt" || failed=1
maintenance "$out/maintenance-upgrade.txt" || failed=1
exit "$failed"
