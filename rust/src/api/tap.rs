pub(crate) const CELLS: [(&str, i32); 9] = [
    ("clickActionTopLeft", 2),
    ("clickActionTopCenter", 2),
    ("clickActionTopRight", 1),
    ("clickActionMiddleLeft", 2),
    ("clickActionMiddleCenter", 0),
    ("clickActionMiddleRight", 1),
    ("clickActionBottomLeft", 2),
    ("clickActionBottomCenter", 1),
    ("clickActionBottomRight", 1),
];

pub(crate) fn tap_zone(x: f32, y: f32, width: f32, height: f32, interrupted: bool) -> i32 {
    if !(x >= 0.0 && x < width && y >= 0.0 && y < height) {
        return -1;
    }
    // The top-center rectangle wins its overlap with top-right in v1.3.1.
    let axis = |p, size: f32| i32::from(p >= size * 0.33) + i32::from(p >= size * 0.66);
    let cell = axis(y, height) * 3 + axis(x, width);
    if interrupted && cell == 4 { -1 } else { cell }
}

pub(crate) fn action(zone: i32, actions: &[i32; 9], playing: bool) -> i32 {
    match actions.get(zone as usize).copied() {
        Some(13) if !playing => 14, // Resume, distinct from pause. Only 13 is persisted.
        Some(action @ 0..=13) => action,
        _ => -1,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn tap_zones_exclude_outer_edges_and_interrupted_center() {
        assert_eq!(tap_zone(33.0, 33.0, 100.0, 100.0, false), 4);
        assert_eq!(tap_zone(33.0, 33.0, 100.0, 100.0, true), -1);
        assert_eq!(tap_zone(66.0, 0.0, 100.0, 100.0, true), 2);
        assert_eq!(tap_zone(100.0, 99.0, 100.0, 100.0, false), -1);
    }

    #[test]
    fn resume_is_only_available_through_the_playback_toggle() {
        let actions = [13, 14, -1, 2, 0, 1, 8, 12, 10];
        assert_eq!(action(-1, &actions, false), -1);
        assert_eq!(action(0, &actions, false), 14);
        assert_eq!(action(0, &actions, true), 13);
        assert_eq!(action(1, &actions, false), -1);
        assert_eq!(action(4, &actions, true), 0);
    }
}
