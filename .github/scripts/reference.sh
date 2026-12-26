set -euo pipefail

# Keep the reference revision, source adjustments and cache invalidation together.
git worktree add --detach "$RUNNER_TEMP/original" 576786196d75cdc2494b056fa1424dea5e490630
original="$RUNNER_TEMP/original/android"
# The source tag has 16 commits, the imported snapshot has one.
sed -i 's/versionCode 10000 + gitCommits/versionCode 10016/' "$original/app/build.gradle"
# Compile the temporary reference with the same Kotlin metadata writer.
sed -n '/^    buildscript {$/,/^    }$/p' android/settings.gradle > "$RUNNER_TEMP/d8.gradle"
grep -Fq 'com.android.tools:r8:' "$RUNNER_TEMP/d8.gradle"
sed -i "/^pluginManagement {/r $RUNNER_TEMP/d8.gradle" "$original/settings.gradle"
"$original/gradlew" -p "$original" --build-cache -PVERSION_NAME=1.3.1 :app:assembleAppDebug
mkdir -p "$RUNNER_TEMP/reference"
cp "$original"/app/build/outputs/apk/app/debug/*universal.apk "$RUNNER_TEMP/reference/original.apk"
