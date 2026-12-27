#[unsafe(no_mangle)]
pub extern "C" fn funread_color_light(argb: u32) -> bool {
    crate::api::light_theme(argb)
}

#[test]
fn light_colors_ignore_alpha() {
    for alpha in 0..=255 {
        let color = alpha << 24;
        assert!(!funread_color_light(color | 0xbbbbbb));
        assert!(funread_color_light(color | 0xbcbcbc));
        assert!(funread_color_light(color | 0x00ff00));
        assert!(!funread_color_light(color | 0xff00ff));
    }
}
