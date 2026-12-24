fn linear(channel: u8) -> f64 {
    let value = f64::from(channel) / 255.0;
    if value < 0.04045 {
        value / 12.92
    } else {
        ((value + 0.055) / 1.055).powf(2.4)
    }
}

pub(crate) fn luminance(r: u8, g: u8, b: u8) -> f64 {
    linear(r) * 0.2126 + linear(g) * 0.7152 + linear(b) * 0.0722
}

#[test]
fn srgb_endpoints_and_primaries() {
    assert_eq!(luminance(0, 0, 0), 0.0);
    assert_eq!(luminance(255, 255, 255), 1.0);
    assert_eq!(luminance(255, 0, 0), 0.2126);
    assert_eq!(luminance(0, 255, 0), 0.7152);
    assert_eq!(luminance(0, 0, 255), 0.0722);
}
