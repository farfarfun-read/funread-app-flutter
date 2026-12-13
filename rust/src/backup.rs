use jni::JNIEnv;
use jni::objects::{JByteArray, JObject};
use jni::sys::{jboolean, jint};

// Bits follow the order of BackupConfig.ignoreKeys. The localBook flag applies
// to shelf rows only. Keys here are the stored XML names, including old aliases.
fn include(key: &str, ignored: i32) -> bool {
    let flag = match key {
        "defaultCover"
        | "defaultCoverDark"
        | "backupUri"
        | "defaultBookTreeUri"
        | "webDavDeviceName"
        | "launcherIcon"
        | "bitmapCacheSize"
        | "webServiceWakeLock"
        | "readAloudWakeLock"
        | "audioPlayWakeLock" => return false,
        "readStyleSelect"
        | "comicStyleSelect"
        | "shareLayout"
        | "hideStatusBar"
        | "hideNavigationBar"
        | "autoReadSpeed"
        | "clickActionTopLeft"
        | "clickActionTopCenter"
        | "clickActionTopRight"
        | "clickActionMiddleLeft"
        | "clickActionMiddleCenter"
        | "clickActionMiddleRight"
        | "clickActionBottomLeft"
        | "clickActionBottomCenter"
        | "clickActionBottomRight" => 0,
        "themeMode" => 1,
        "colorPrimary"
        | "colorAccent"
        | "colorBackground"
        | "colorBottomBackground"
        | "backgroundImage"
        | "backgroundImageBlurring"
        | "colorPrimaryNight"
        | "colorAccentNight"
        | "colorBackgroundNight"
        | "colorBottomBackgroundNight"
        | "backgroundImageNight"
        | "backgroundImageNightBlurring" => 2,
        "useDefaultCover" | "loadCoverOnlyWifi" | "coverShowName" | "coverShowAuthor"
        | "coverShowNameN" | "coverShowAuthorN" => 3,
        "bookshelfLayout" => 4,
        "showRss" => 5,
        "threadCount" => 6,
        _ => return true,
    };
    ignored & (1 << flag) == 0
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_backupIncludes(
    env: JNIEnv,
    _object: JObject,
    key: JByteArray,
    ignored: jint,
) -> jboolean {
    let Ok(bytes) = env.convert_byte_array(&key) else {
        return 0;
    };
    include(&String::from_utf8_lossy(&bytes), ignored).into()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn device_only_values_never_travel_and_unknown_preferences_survive() {
        assert!(!include("backupUri", 0));
        assert!(include("backupPath", 255));
        assert!(include("clickActionTopLeft", 128));
        assert!(!include("clickActionTopLeft", 1));
        assert!(include("themeMode", 4));
        assert!(!include("themeMode", 2));
        assert!(include("future-key", 255));
    }
}
