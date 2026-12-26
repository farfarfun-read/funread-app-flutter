pub(crate) fn sample(width: i32, height: i32, target_width: i32, target_height: i32) -> i32 {
    let ratio = |size: i32, target: i32| if target > 0 { size / target } else { 0 };
    ratio(width, target_width)
        .max(ratio(height, target_height))
        .max(1)
}

pub(crate) fn artwork(
    width: i32,
    height: i32,
    target_width: i32,
    target_height: i32,
    fit: bool,
) -> Option<[i32; 3]> {
    if width <= 0 || height <= 0 {
        return None;
    }
    if target_width <= 0 || target_height <= 0 {
        return Some([1, width, height]);
    }
    let x = target_width as f32 / width as f32;
    let y = target_height as f32 / height as f32;
    let scale = if fit { x.min(y) } else { x.max(y) };
    let sample = (1.0 / scale).max(1.0) as u32;
    let sample = 1 << sample.ilog2();
    let size = |source: i32, target: i32| {
        if fit {
            ((source as f32 * scale).round() as i32).clamp(1, target)
        } else {
            target
        }
    };
    Some([
        sample,
        size(width, target_width),
        size(height, target_height),
    ])
}

pub(crate) fn thumbnail_sample(width: i32, height: i32, side: i32, pixels: i32) -> i32 {
    let lower = if pixels > 0 {
        (f64::from(width) * f64::from(height) / f64::from(pixels))
            .sqrt()
            .ceil() as i32
    } else {
        1
    };
    let value = if side > 0 {
        lower.max(width.min(height) / side)
    } else {
        lower
    };
    match value {
        ..=1 => 1,
        2 => 2,
        3..=4 => 4,
        5..=8 => 8,
        _ => value.saturating_add(7) / 8 * 8,
    }
}

pub(crate) fn cache_mb(value: i32) -> i32 {
    if (1..=1024).contains(&value) {
        value
    } else {
        50
    }
}

pub(crate) fn capacity(limit: i32, used: i32, items: i32, incoming: i32) -> i32 {
    let base = if incoming > limit {
        0
    } else if items < 5 && used.saturating_add(incoming) > limit {
        used
    } else {
        return limit;
    };
    let requested = (f64::from(base) + f64::from(incoming) * 1.3) as i32;
    limit.max(requested.min(256 * 1024 * 1024))
}

// Match Color.rgb's integer packing, including carry when the original bias exceeds 255.
pub(crate) fn paper_color(samples: &[i32]) -> i32 {
    if samples.is_empty() {
        return 0;
    }
    let channel = |shift: u32| {
        let total: i64 = samples
            .iter()
            .map(|pixel| i64::from((pixel >> shift) & 255))
            .sum();
        (total / samples.len() as i64) as i32 + 3
    };
    -0x0100_0000 | (channel(16) << 16) | (channel(8) << 8) | channel(0)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn artwork_preserves_aspect_or_crops_without_undersampling() {
        assert_eq!(artwork(500, 1000, 80, 112, false), Some([4, 80, 112]));
        assert_eq!(artwork(500, 1000, 80, 112, true), Some([8, 56, 112]));
        assert_eq!(artwork(1, 800, 10, 10, true), Some([64, 1, 10]));
        assert_eq!(artwork(5, 4, 0, 0, false), Some([1, 5, 4]));
        assert_eq!(artwork(0, 4, 0, 0, true), None);
    }

    #[test]
    fn background_average_ignores_alpha_and_preserves_rgb_packing() {
        assert_eq!(paper_color(&[0x112233, 0x334455]), 0xff253647u32 as i32);
        assert_eq!(paper_color(&[-1]), 0xff030302u32 as i32);
        assert_eq!(paper_color(&[]), 0);
    }

    #[test]
    fn sample_uses_the_limiting_axis_and_original_thumbnail_steps() {
        assert_eq!(sample(1024, 2048, 256, 256), 8);
        assert_eq!(sample(1024, 2048, 256, 0), 4);
        assert_eq!(sample(-1, -1, 0, 0), 1);
        assert_eq!(thumbnail_sample(384, 384, -1, 128 * 128), 4);
        assert_eq!(thumbnail_sample(1025, 1025, -1, 128 * 128), 16);
        assert_eq!(thumbnail_sample(1024, 768, 128, -1), 8);
    }

    #[test]
    fn cache_growth_stops_after_five_and_preserves_larger_manual_limits() {
        assert_eq!(cache_mb(0), 50);
        assert_eq!(cache_mb(1024), 1024);
        assert_eq!(capacity(100, 90, 4, 50), 155);
        assert_eq!(capacity(100, 90, 5, 50), 100);
        assert_eq!(capacity(100, 90, 5, 120), 156);
        assert_eq!(capacity(1 << 29, 0, 1, i32::MAX), 1 << 29);
    }
}
