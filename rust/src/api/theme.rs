use serde_json::{Map, Value};

pub(crate) fn background_allowed(argb: u32, night: bool) -> bool {
    super::light_theme(argb) != night
}

#[test]
fn background_checks_the_day_night_luminance_boundary() {
    assert!(background_allowed(0xffbbbbbb, true));
    assert!(!background_allowed(0xffbbbbbb, false));
    assert!(!background_allowed(0xffbcbcbc, true));
    assert!(background_allowed(0xffbcbcbc, false));
}

// v1.3.1 exports the selected style's indent, divider color, page mode and background.
pub(crate) fn export_style(selected: &str, shared: &str) -> Option<Vec<u8>> {
    let mut style: Map<String, Value> = serde_json::from_str(selected).ok()?;
    let mut layout: Map<String, Value> = serde_json::from_str(shared).ok()?;
    for key in [
        "textFont",
        "textBold",
        "textSize",
        "letterSpacing",
        "lineSpacingExtra",
        "paragraphSpacing",
        "titleMode",
        "titleSize",
        "titleTopSpacing",
        "titleBottomSpacing",
        "paddingBottom",
        "paddingLeft",
        "paddingRight",
        "paddingTop",
        "headerPaddingBottom",
        "headerPaddingLeft",
        "headerPaddingRight",
        "headerPaddingTop",
        "footerPaddingBottom",
        "footerPaddingLeft",
        "footerPaddingRight",
        "footerPaddingTop",
        "showHeaderLine",
        "showFooterLine",
        "tipHeaderLeft",
        "tipHeaderMiddle",
        "tipHeaderRight",
        "tipFooterLeft",
        "tipFooterMiddle",
        "tipFooterRight",
        "tipColor",
        "headerMode",
        "footerMode",
    ] {
        *style.get_mut(key)? = layout.remove(key)?;
    }
    serde_json::to_vec(&style).ok()
}

pub(crate) fn style_assets(json: &str, root: &str, has_font: bool) -> Option<Vec<u8>> {
    let style: Value = serde_json::from_str(json).ok()?;
    let font = style.get("textFont")?.as_str()?;
    if font.contains('\0') || font.split('/').any(|part| part == "..") {
        return None;
    }
    let font_path = if has_font && !font.is_empty() {
        format!("{root}/font/{font}")
    } else {
        String::new()
    };
    let mut paths = vec![font_path];
    for suffix in ["", "Night", "EInk"] {
        let kind = style.get(format!("bgType{suffix}"))?.as_i64()?;
        let path = style.get(format!("bgStr{suffix}"))?.as_str()?;
        let value = if kind == 2 {
            // Unlike fonts, even a missing picture keeps its new device path.
            if path.contains('\0') {
                return None;
            }
            let name = path.rsplit('/').next()?;
            match name {
                "." | ".." => return None,
                "" => format!("{root}/bg"),
                _ => format!("{root}/bg/{name}"),
            }
        } else {
            path.to_owned()
        };
        paths.push(value);
    }
    serde_json::to_vec(&paths).ok()
}

#[test]
fn validate_all_assets_before_copying() {
    let mut style = serde_json::json!({
        "textFont": "雪.ttf", "bgType": 0, "bgStr": "#abcdef",
        "bgTypeNight": 1, "bgStrNight": "asset",
        "bgTypeEInk": 2, "bgStrEInk": "/old/纸.png"
    });
    let paths = style_assets(&style.to_string(), "/root", false).unwrap();
    let values: Vec<String> = serde_json::from_slice(&paths).unwrap();
    assert_eq!(values, ["", "#abcdef", "asset", "/root/bg/纸.png"]);
    for path in ["..", "old/.", "x\0y"] {
        style["bgStrEInk"] = Value::from(path);
        assert!(style_assets(&style.to_string(), "/root", true).is_none());
    }
}
