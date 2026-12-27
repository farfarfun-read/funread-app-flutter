set -euo pipefail

# Build with the same Gradle debug signing configuration as the app and its instrumentation.
git worktree add --detach "$RUNNER_TEMP/original" 576786196d75cdc2494b056fa1424dea5e490630
original="$RUNNER_TEMP/original/android"
# The source tag has 16 commits, the imported snapshot has one.
sed -i 's/versionCode 10000 + gitCommits/versionCode 10016/' "$original/app/build.gradle"
# Pin D8 for the unmodified reference independently of the app.
cat > "$RUNNER_TEMP/d8.gradle" <<'GRADLE'
    buildscript {
        repositories { google() }
        dependencies { classpath 'com.android.tools:r8:9.1.57' }
    }
GRADLE
sed -i "/^pluginManagement {/r $RUNNER_TEMP/d8.gradle" "$original/settings.gradle"
"$original/gradlew" -p "$original" --build-cache -PVERSION_NAME=1.3.1 :app:assembleAppDebug
cp "$original"/app/build/outputs/apk/app/debug/*universal.apk "$RUNNER_TEMP/original-universal.apk"
