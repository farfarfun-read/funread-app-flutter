use serde::Serialize;

#[derive(Serialize)]
pub(crate) struct Plan {
    read: bool,
    local: bool,
    excluded: Vec<&'static str>,
}

pub(crate) fn plan(groups: &[Vec<u8>]) -> Plan {
    let ignores = |key: &str| groups.iter().any(|group| group == key.as_bytes());
    let mut excluded = vec![
        "defaultCover",
        "defaultCoverDark",
        "backupUri",
        "defaultBookTreeUri",
        "webDavDeviceName",
        "launcherIcon",
        "bitmapCacheSize",
        "webServiceWakeLock",
        "readAloudWakeLock",
        "audioPlayWakeLock",
    ];
    if ignores("readConfig") {
        excluded.extend([
            "readStyleSelect",
            "comicStyleSelect",
            "shareLayout",
            "hideStatusBar",
            "hideNavigationBar",
            "autoReadSpeed",
            "clickActionTopLeft",
            "clickActionTopCenter",
            "clickActionTopRight",
            "clickActionMiddleLeft",
            "clickActionMiddleCenter",
            "clickActionMiddleRight",
            "clickActionBottomLeft",
            "clickActionBottomCenter",
            "clickActionBottomRight",
        ]);
    }
    if ignores("themeMode") {
        excluded.push("themeMode");
    }
    if ignores("themeConfig") {
        excluded.extend([
            "colorPrimary",
            "colorAccent",
            "colorBackground",
            "colorBottomBackground",
            "backgroundImage",
            "backgroundImageBlurring",
            "colorPrimaryNight",
            "colorAccentNight",
            "colorBackgroundNight",
            "colorBottomBackgroundNight",
            "backgroundImageNight",
            "backgroundImageNightBlurring",
        ]);
    }
    if ignores("coverConfig") {
        excluded.extend([
            "useDefaultCover",
            "loadCoverOnlyWifi",
            "coverShowName",
            "coverShowAuthor",
            "coverShowNameN",
            "coverShowAuthorN",
        ]);
    }
    if ignores("bookshelfLayout") {
        excluded.push("bookshelfLayout");
    }
    if ignores("showRss") {
        excluded.push("showRss");
    }
    if ignores("threadCount") {
        excluded.push("threadCount");
    }
    Plan {
        read: ignores("readConfig"),
        local: ignores("localBook"),
        excluded,
    }
}

#[test]
fn device_only_values_never_travel_and_unknown_preferences_survive() {
    let empty = plan(&[]);
    assert!(empty.excluded.contains(&"backupUri"));
    assert!(!empty.excluded.contains(&"clickActionTopLeft"));
    let groups = [
        b"readConfig".to_vec(),
        b"localBook".to_vec(),
        b"future".to_vec(),
    ];
    let selected = plan(&groups);
    assert!(selected.read && selected.local);
    assert!(selected.excluded.contains(&"clickActionTopLeft"));
    assert!(!selected.excluded.contains(&"themeMode"));
    assert!(!selected.excluded.contains(&"future"));
}
