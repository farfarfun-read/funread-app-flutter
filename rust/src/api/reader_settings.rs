pub(crate) fn slider_limits(panel: &str) -> Option<&'static [i32]> {
    Some(match panel {
        "readStyle" => &[45, 100, 20, 20],
        "padding" => &[100, 100, 100, 100, 200, 100, 100, 100, 100, 100, 100, 100],
        "tips" => &[10, 100, 100],
        "mangaFilter" => &[255; 5],
        "mangaEpaper" => &[255],
        _ => return None,
    })
}

pub(crate) fn number_bounds(key: &str) -> Option<[i32; 2]> {
    Some(match key {
        "preDownloadNum" | "pageTouchSlop" => [0, 9999],
        "threadCount" => [1, 999],
        "webPort" => [1024, 60000],
        "bitmapCacheSize" => [1, 1024],
        "imageRetainNum" => [0, 999],
        "sourceEditMaxLine" => [10, i32::MAX],
        _ => return None,
    })
}

pub(crate) fn brightness(visible: bool, automatic: bool, value: i32) -> f32 {
    if !visible || automatic || value == -1 {
        -1.0
    } else {
        value.clamp(1, 255) as f32 / 255.0
    }
}

pub(crate) fn source_actions(login: bool, vip: bool, paid: bool) -> i32 {
    i32::from(login) | (i32::from(login && vip && !paid) << 1)
}

pub(crate) fn toolbar(
    local: bool,
    txt: bool,
    epub: bool,
    shelf: bool,
    dav: bool,
    addition: bool,
) -> i32 {
    i32::from(!local)
        | (i32::from(local && txt) << 1)
        | (i32::from(epub) << 2)
        | (i32::from(shelf && dav) << 3)
        | (i32::from(!local && addition) << 4)
}

// Changes without a live action are picked up by the next gesture or command.
pub(crate) fn change(key: &str) -> &'static str {
    match key {
        "readBodyToLh" => "recreate",
        "hideStatusBar" => "statusBar",
        "hideNavigationBar" => "navigationBar",
        "keep_light" => "timeout",
        "selectText" => "selection",
        "screenOrientation" => "orientation",
        "textFullJustify" | "textBottomJustify" | "useZhLayout" => "repaginate",
        "showBrightnessView" => "brightness",
        "expandTextMenu" => "textMenu",
        "doubleHorizontalPage" => "columns",
        "showReadTitleAddition" | "readBarStyleFollowPage" => "toolbar",
        "progressBarBehavior" => "seekBar",
        "noAnimScrollPage" => "animation",
        "optimizeRender" => "renderer",
        "paddingDisplayCutouts" => "insets",
        "pageTouchSlop" => "touchSlop",
        _ => "",
    }
}

// -1 holds the window awake, 0 defers to Android, a positive delay expires in ms.
pub(crate) fn keep_awake(seconds: i32, system_ms: i32, auto_page: bool) -> i64 {
    let requested = i64::from(seconds) * 1000;
    if auto_page || seconds < 0 {
        -1
    } else if requested > i64::from(system_ms) {
        requested
    } else {
        0
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn toolbar_limits_source_text_and_sync_to_their_book_types() {
        assert_eq!(toolbar(false, true, false, false, true, true), 17);
        assert_eq!(toolbar(true, true, false, true, false, true), 2);
        assert_eq!(toolbar(true, false, true, true, true, true), 12);
        assert_eq!(toolbar(false, false, false, true, true, false), 9);
    }

    #[test]
    fn hidden_brightness_defers_to_the_system_and_paid_chapters_hide_payment() {
        assert_eq!(brightness(false, false, 100), -1.0);
        assert_eq!(brightness(true, true, 100), -1.0);
        assert_eq!(brightness(true, false, -1), -1.0);
        assert_eq!(brightness(true, false, 0), 1.0 / 255.0);
        assert_eq!(brightness(true, false, 512), 1.0);
        assert_eq!(source_actions(false, true, false), 0);
        assert_eq!(source_actions(true, true, true), 1);
        assert_eq!(source_actions(true, true, false), 3);
    }

    #[test]
    fn auto_page_and_always_override_the_system_timeout() {
        assert_eq!(keep_awake(60, 30000, false), 60000);
        assert_eq!(keep_awake(60, 60000, false), 0);
        assert_eq!(keep_awake(0, 30000, false), 0);
        assert_eq!(keep_awake(-1, 30000, false), -1);
        assert_eq!(keep_awake(60, 30000, true), -1);
        assert_eq!(keep_awake(i32::MAX, 0, false), 2147483647000);
    }

    #[test]
    fn sliders_follow_the_original_panel_order() {
        assert_eq!(slider_limits("readStyle").unwrap(), [45, 100, 20, 20]);
        assert_eq!(slider_limits("padding").unwrap()[4], 200);
        assert_eq!(slider_limits("tips").unwrap(), [10, 100, 100]);
        assert_eq!(slider_limits("mangaFilter").unwrap(), [255; 5]);
        assert_eq!(slider_limits("mangaEpaper").unwrap(), [255]);
        assert!(slider_limits("unknown").is_none());
    }

    #[test]
    fn numeric_preferences_accept_only_known_keys() {
        assert_eq!(number_bounds("sourceEditMaxLine"), Some([10, i32::MAX]));
        assert_eq!(number_bounds("webPort"), Some([1024, 60000]));
        assert_eq!(number_bounds("webService"), None);
    }

    #[test]
    fn layout_changes_use_the_saved_keys() {
        for key in ["textFullJustify", "textBottomJustify", "useZhLayout"] {
            assert_eq!(change(key), "repaginate");
        }
        assert_eq!(change("doubleHorizontalPage"), "columns");
        assert_eq!(change("keep_light"), "timeout");
        assert_eq!(change("selectText"), "selection");
        assert_eq!(change("pageTouchSlop"), "touchSlop");
        assert_eq!(change("volumeKeyPage"), "");
        assert_eq!(change("unknown"), "");
    }
}
