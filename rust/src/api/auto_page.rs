// Ordinals match AutoPageState and AutoPageEvent on Android.
pub(crate) fn next_state(state: i32, event: i32) -> i32 {
    const STOPPED: i32 = 0;
    const ANIMATING: i32 = 1;
    const PAUSED: i32 = 2;
    const TIMER: i32 = 3;
    const TIMER_PAUSED: i32 = 4;
    match (state, event) {
        (_, 0) => ANIMATING,
        (_, 1) => TIMER,
        (ANIMATING, 2) => PAUSED,
        (TIMER, 2) => TIMER_PAUSED,
        (PAUSED, 3) => ANIMATING,
        (TIMER_PAUSED, 3) => TIMER,
        (STOPPED..=TIMER_PAUSED, 2 | 3) => state,
        _ => STOPPED,
    }
}

pub(crate) fn step(
    motion: &mut [f64; 3],
    height: i32,
    seconds: i32,
    elapsed: i64,
    scroll: bool,
) -> bool {
    let [fraction, offset, progress] = motion;
    *fraction += height as f64 / (seconds as f64 * 1000.0) * elapsed as f64;
    if *fraction < 1.0 {
        return false;
    }
    let pixels = *fraction as i32;
    *fraction -= pixels as f64;
    *offset = pixels as f64;
    if scroll {
        return false;
    }
    *progress = (*progress as i32).wrapping_add(pixels) as f64;
    *progress >= height as f64
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn pause_and_resume_preserve_mode_and_never_restart_a_stopped_reader() {
        for (start, active, paused) in [(0, 1, 2), (1, 3, 4)] {
            assert_eq!(next_state(0, start), active);
            assert_eq!(next_state(active, 2), paused);
            assert_eq!(next_state(paused, 2), paused);
            assert_eq!(next_state(paused, 3), active);
            assert_eq!(next_state(active, 3), active);
            assert_eq!(next_state(paused, 4), 0);
            assert_eq!(next_state(active, 4), 0);
        }
        assert_eq!(next_state(0, 3), 0);
        assert_eq!(next_state(0, 2), 0);
    }

    #[test]
    fn automatic_paging_preserves_pending_scroll_and_partial_pixels() {
        let mut motion = [0.0, 3.0, 99.0];
        assert!(!step(&mut motion, 100, 1, 5, true));
        assert_eq!(motion, [0.5, 3.0, 99.0]);
        assert!(!step(&mut motion, 100, 1, 10, true));
        assert_eq!(motion, [0.5, 1.0, 99.0]);
        assert!(step(&mut motion, 100, 1, 5, false));
        assert_eq!(motion, [0.0, 1.0, 100.0]);
    }
}
