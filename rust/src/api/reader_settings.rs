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
    fn auto_page_and_always_override_the_system_timeout() {
        assert_eq!(keep_awake(60, 30000, false), 60000);
        assert_eq!(keep_awake(60, 60000, false), 0);
        assert_eq!(keep_awake(0, 30000, false), 0);
        assert_eq!(keep_awake(-1, 30000, false), -1);
        assert_eq!(keep_awake(60, 30000, true), -1);
        assert_eq!(keep_awake(i32::MAX, 0, false), 2147483647000);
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
