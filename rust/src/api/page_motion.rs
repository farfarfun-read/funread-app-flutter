// Active actions are also the state for the next event. Ignore leaves it unchanged.
#[repr(i32)]
#[derive(Debug, PartialEq)]
pub(crate) enum Touch {
    Ignore,
    Press,
    Clear,
    Hold,
    Move,
    Select,
    Tap,
    Menu,
    Release,
    End,
}

pub(crate) fn touch(
    previous: i32,
    event: i32,
    [dx, dy]: [f32; 2],
    slop: i32,
    selected: bool,
    dragged: bool,
) -> Touch {
    use Touch::*;
    if event == 0 {
        return if selected { Clear } else { Press };
    }
    let moving = previous == Move as i32 || previous == Select as i32;
    let pressed = previous == Press as i32 || previous == Clear as i32;
    if !moving && !pressed && previous != Hold as i32 {
        return Ignore;
    }
    match event {
        1 if moving || dx.abs() > slop as f32 || dy.abs() > slop as f32 => {
            if selected {
                Select
            } else {
                Move
            }
        }
        2 if pressed => Hold,
        3 if previous == Press as i32 && !dragged => Tap,
        3 | 4 if selected => Menu,
        3 | 4 if dragged => Release,
        3 | 4 => End,
        _ => Ignore,
    }
}

pub(crate) fn drag(delta_x: f32, delta_y: f32, slop_squared: i32) -> bool {
    let x = delta_x as i32;
    let y = delta_y as i32;
    x.wrapping_mul(x).wrapping_add(y.wrapping_mul(y)) > slop_squared
}

// Zero waits for slop, negative turns back, positive turns forward. Magnitude two cancels.
pub(crate) fn horizontal_drag(
    [sx, sy]: [f32; 2],
    [x, y]: [f32; 2],
    pointers: i32,
    threshold: i32,
    direction: i32,
    last_x: f32,
) -> i32 {
    if pointers < 1 {
        return 0;
    }
    let previous = match direction {
        0 => {
            if !drag(
                x / pointers as f32 - sx,
                y / pointers as f32 - sy,
                threshold,
            ) {
                return 0;
            }
            // The original gesture uses the centroid for slop but the sum for turning.
            x - sx > 0.0
        }
        1 => true,
        2 => false,
        _ => return 0,
    };
    match (previous, x.partial_cmp(&last_x)) {
        (true, Some(std::cmp::Ordering::Less)) => -2,
        (true, _) => -1,
        (false, Some(std::cmp::Ordering::Greater)) => 2,
        (false, _) => 1,
    }
}

// Bits 0 and 1 choose the right and lower edge. None preserves the current corner.
pub(crate) fn corner([width, height]: [i32; 2], x: f32, y: f32, direction: i32) -> Option<i32> {
    let half = (width / 2) as f32;
    let (x, y) = match direction {
        0 => (x, y),
        1 => (if x > half { x } else { width as f32 - x }, height as f32),
        2 if x < half => (width as f32 - x, y),
        _ => return None,
    };
    Some(i32::from(x > half) | (i32::from(y > (height / 2) as f32) << 1))
}

pub(crate) fn curl_y(height: i32, start: f32, y: f32, direction: i32) -> f32 {
    let middle = start > (height / 3) as f32;
    if direction == 2 && middle && start < (height / 2) as f32 {
        1.0
    } else if direction == 1 || (middle && start < (height.wrapping_mul(2) / 3) as f32) {
        height as f32
    } else {
        y
    }
}

// Android Scroller uses the same physical scale for every density, then clips the destination.
pub(crate) fn fling(y: i32, velocity: i32, height: i32, density: f32, friction: f32) -> [i32; 2] {
    let scale = friction * (9.80665_f32 * 39.37 * (density * 160.0) * 0.84);
    if velocity == 0 || scale <= 0.0 || height <= 0 {
        return [0, 0];
    }
    let rate = (0.78_f64.ln() / 0.9_f64.ln()) as f32 as f64;
    let exponent = ((0.35 * (velocity as f32).abs() / scale) as f64).ln() / (rate - 1.0);
    let duration = (1000.0 * exponent.exp()) as i32;
    let distance = scale as f64 * (rate * exponent).exp() * velocity.signum() as f64;
    let limit = height.saturating_mul(10);
    let end = y
        .saturating_add((distance + 0.5).floor() as i32)
        .clamp(-limit, limit);
    [duration, end.saturating_sub(y)]
}

pub(crate) fn fling_pixels(time: f32, distance: i32) -> i32 {
    // Sample the platform's cubic fling at each percent before interpolating between samples.
    static POSITIONS: std::sync::LazyLock<[f32; 101]> = std::sync::LazyLock::new(|| {
        let mut left = 0.0_f32;
        std::array::from_fn(|i| {
            if i == 100 {
                return 1.0;
            }
            let mut right = 1.0;
            let target = i as f32 / 100.0;
            loop {
                let t = left + (right - left) * 0.5;
                let blend = 3.0 * t * (1.0 - t);
                let time = blend * ((1.0 - t) * 0.175 + t * (1.0 - (1.0 - 0.35))) + t * t * t;
                if (time - target).abs() < 1.0e-5 {
                    break blend * ((1.0 - t) * 0.5 + t) + t * t * t;
                }
                if time > target {
                    right = t;
                } else {
                    left = t;
                }
            }
        })
    });
    let i = (time * 100.0) as usize;
    if i >= 100 {
        return distance;
    }
    let start = i as f32 / 100.0;
    let end = (i + 1) as f32 / 100.0;
    let slope = (POSITIONS[i + 1] - POSITIONS[i]) / (end - start);
    let progress = POSITIONS[i] + (time - start) * slope;
    (progress * distance as f32 + 0.5).floor() as i32
}

pub(crate) fn scroll_offset(
    forward: bool,
    full_page: bool,
    height: i32,
    top: i32,
    edge: f32,
) -> i32 {
    let overlap = (edge as i32).wrapping_sub(top);
    match (forward, full_page) {
        (true, true) => height.wrapping_neg(),
        (false, true) => height,
        (true, false) => overlap.wrapping_neg(),
        (false, false) => height.wrapping_sub(overlap),
    }
}

// Direction, successful offset, and the offset to hold if the neighbor isn't ready.
// A backward turn subtracts the newly loaded page height after the host switches pages.
pub(crate) fn scroll_step(
    offset: i32,
    height: f32,
    viewport: i32,
    prev: bool,
    next: bool,
) -> [i32; 3] {
    if offset > 0 {
        return if prev { [-1, offset, 0] } else { [2, 0, 0] };
    }
    if !next && offset < 0 && offset as f32 + height < viewport as f32 {
        let bottom = ((viewport as f32 - height) as i32).min(0);
        return [2, bottom, bottom];
    }
    if (offset as f32) < -height {
        return [
            1,
            offset.wrapping_add(height as i32),
            (height as i32).wrapping_neg(),
        ];
    }
    [0, offset, offset]
}

// Current translation, adjacent translation, and shadow origin (-1 when hidden).
pub(crate) fn turn_layers(width: i32, offset: f32, forward: bool, cover: bool) -> Option<[f32; 3]> {
    if width <= 0 || !offset.is_finite() || (forward && offset > 0.0) || (!forward && offset < 0.0)
    {
        return None;
    }
    let width = width as f32;
    let distance = if offset > 0.0 {
        offset - width
    } else {
        offset + width
    };
    if !cover {
        let current = if forward {
            distance - width
        } else {
            distance + width
        };
        return Some([current, distance, -1.0]);
    }
    let shadow = if distance == 0.0 {
        -1.0
    } else if distance < 0.0 {
        distance + width
    } else {
        distance
    };
    Some(if forward {
        [distance - width, 0.0, shadow]
    } else if offset > width {
        [0.0, 0.0, -1.0]
    } else {
        [0.0, distance, shadow]
    })
}

pub(crate) fn turn_duration(speed: i32, size: [i32; 2], delta: [i32; 2]) -> i32 {
    let axis = usize::from(delta[0] == 0);
    if size[axis] <= 0 {
        return 0;
    }
    speed.wrapping_mul(delta[axis].wrapping_abs()) / size[axis]
}

pub(crate) fn curl_geometry(width: f32, cx: f32, cy: f32, mut x: f32, mut y: f32) -> [f32; 23] {
    let controls = |x: f32, y: f32| {
        let mx = (x + cx) / 2.0;
        let my = (y + cy) / 2.0;
        let dx = cx - mx;
        let dy = cy - my;
        let a = mx - dy * dy / dx;
        let b = my - dx * dx / if dy == 0.0 { 0.1 } else { dy };
        (a, b, a - (cx - a) / 2.0)
    };
    let (mut a, mut b, mut sx) = controls(x, y);
    if x > 0.0 && x < width && (sx < 0.0 || sx > width) {
        if sx < 0.0 {
            sx = width - sx;
        }
        let span = (cx - x).abs();
        x = (cx - width * span / sx).abs();
        y = (cy - (cx - x).abs() * (cy - y).abs() / span).abs();
        (a, b, sx) = controls(x, y);
    }
    let sy = b - (cy - b) / 2.0;
    // Preserve the original f32 operation order, including singular intersections at corners.
    let cross = |px: f32, py: f32| {
        let k = (py - y) / (px - x);
        let d = (x * py - px * y) / (x - px);
        let other_k = (sy - cy) / (cx - sx);
        let other_d = (sx * sy - cx * cy) / (sx - cx);
        let u = (other_d - d) / (k - other_k);
        (u, k * u + d)
    };
    let (u, v) = cross(a, cy);
    let (s, t) = cross(cx, b);
    let distance = f64::from(x - cx).hypot(f64::from(y - cy)) as f32;
    let vx = (sx + 2.0 * a + u) / 4.0;
    let vy = (2.0 * cy + cy + v) / 4.0;
    let wx = (cx + 2.0 * cx + s) / 4.0;
    let wy = (2.0 * b + sy + t) / 4.0;
    // The fold shadow uses integer midpoints, but the reflection uses the unrounded controls.
    let fx = (((sx + a) / 2.0) as i32 as f32 - a).abs();
    let fy = (((sy + b) / 2.0) as i32 as f32 - b).abs();
    let fold = if fx.is_nan() || fx < fy { fx } else { fy };
    let norm = (f64::from(cx) - f64::from(a)).hypot(f64::from(b) - f64::from(cy)) as f32;
    let dx = (cx - a) / norm;
    let dy = (b - cy) / norm;
    let xx = 1.0 - 2.0 * dy * dy;
    let xy = 2.0 * dx * dy;
    let yy = 1.0 - 2.0 * dx * dx;
    [
        x, y, distance, sx, cy, cx, sy, a, cy, cx, b, u, v, s, t, vx, vy, wx, wy, fold, xx, xy, yy,
    ]
}

pub(crate) fn turn_delta(
    [width, height]: [i32; 2],
    start: f32,
    [x, y]: [f32; 2],
    next: bool,
    cancel: bool,
    simulation: bool,
    [right, bottom]: [bool; 2],
) -> [i32; 2] {
    let w = width as f32;
    let (dx, dy) = if simulation {
        let dx = match (next, cancel, right) {
            (false, true, _) | (true, false, true) => -(w + x),
            (true, true, false) => -x,
            _ => w - x,
        };
        let dy = if bottom {
            height as f32 - y
        } else if cancel {
            -y
        } else {
            1.0 - y
        };
        (dx, dy)
    } else {
        let dx = match (next, cancel) {
            (true, true) => w - (w - start + x).min(w),
            (true, false) => -(x + (w - start)),
            (false, true) => -(x - start),
            (false, false) => w - (x - start),
        };
        (dx, 0.0)
    };
    [dx as i32, dy as i32]
}

// A drag is anchored at the first move past slop. Taps and keys start near the edge.
pub(crate) fn turn_frame(
    [width, height]: [i32; 2],
    press: [f32; 2],
    movement: Option<[f32; 4]>,
    forward: bool,
    cancel: bool,
    simulation: bool,
    speed: i32,
) -> [f32; 8] {
    let direction = if forward { 2 } else { 1 };
    let corner = corner([width, height], press[0], press[1], direction)
        .or_else(|| corner([width, height], press[0], press[1], 0))
        .unwrap_or(0);
    let right = corner & 1 != 0;
    let bottom = corner & 2 != 0;
    let (start, x, y) = match movement {
        Some([sx, sy, x, y]) => (
            sx,
            x,
            if simulation {
                curl_y(height, sy, y, direction)
            } else {
                y
            },
        ),
        None if forward => {
            let x = width as f32 * 0.9;
            (
                x,
                x,
                if press[1] > (height / 2) as f32 {
                    height as f32 * 0.9
                } else {
                    1.0
                },
            )
        }
        None => (0.0, 0.0, height as f32),
    };
    let delta = turn_delta(
        [width, height],
        start,
        [x, y],
        forward,
        cancel,
        simulation,
        [right, bottom],
    );
    [
        if right { width as f32 } else { 0.0 },
        if bottom { height as f32 } else { 0.0 },
        start,
        x,
        y,
        delta[0] as f32,
        delta[1] as f32,
        turn_duration(speed, [width, height], delta).max(0) as f32,
    ]
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn page_frames_share_one_geometry_for_drags_taps_and_hardware_keys() {
        let frame = |movement, forward, cancel, simulation| {
            turn_frame(
                [300, 600],
                [270., 500.],
                movement,
                forward,
                cancel,
                simulation,
                300,
            )
        };
        assert_eq!(
            frame(None, true, false, false),
            [300., 600., 270., 270., 540., -300., 0., 300.]
        );
        let drag = Some([220., 250., 180., 50.]);
        assert_eq!(
            frame(drag, true, false, false)[2..],
            [220., 180., 50., -260., 0., 260.]
        );
        assert_eq!(frame(drag, true, true, false)[5..], [40., 0., 40.]);
        assert_eq!(frame(drag, true, false, true)[4], 1.);
        assert_eq!(frame(drag, false, false, true)[4], 600.);
    }

    #[test]
    fn horizontal_turns_use_the_original_centroid_and_change_direction_on_reversal() {
        let step = |x, fingers, direction, last| {
            horizontal_drag([80., 0.], [x, 0.], fingers, 25, direction, last)
        };
        assert_eq!(step(85., 1, 0, 85.), 0);
        assert_eq!(step(86., 1, 0, 86.), -1);
        assert_eq!(step(73., 1, 0, 73.), 1);
        assert_eq!(step(150., 2, 0, 75.), 0);
        assert_eq!(step(148., 2, 0, 74.), -1);
        assert_eq!(step(91., 1, 1, 94.), -2);
        assert_eq!(step(80., 1, 2, 79.), 2);
        assert_eq!(step(80., 0, 2, 79.), 0);
    }

    #[test]
    fn curl_corner_and_middle_band_keep_integer_division() {
        assert_eq!(corner([320, 641], 160., 320., 0), Some(0));
        assert_eq!(corner([320, 641], 160., 320., 1), Some(2));
        assert_eq!(corner([320, 641], 160., 320., 2), None);
        assert_eq!(corner([320, 641], 10., 10., 2), Some(1));
        assert_eq!(curl_y(641, 213., 64., 2), 64.);
        assert_eq!(curl_y(641, 214., 64., 2), 1.);
        assert_eq!(curl_y(641, 320., 64., 2), 641.);
        assert_eq!(curl_y(641, 427., 64., 2), 64.);
        assert_eq!(curl_y(641, 10., 64., 1), 641.);
    }

    #[test]
    fn only_an_uninterrupted_press_taps_and_cancel_can_finish_selection() {
        use Touch::*;
        let next = |state: Touch, event, distance, selected, dragged| {
            touch(state as i32, event, [distance, 0.0], 8, selected, dragged)
        };
        assert_eq!(next(Ignore, 0, 0., true, false), Clear);
        assert_eq!(next(Clear, 3, 0., false, false), End);
        assert_eq!(next(Press, 1, -8., false, false), Ignore);
        assert_eq!(next(Press, 1, -8.01, false, false), Move);
        assert_eq!(next(Move, 1, 0., false, false), Move);
        assert_eq!(next(Move, 3, 0., false, true), Release);
        assert_eq!(next(Press, 2, 0., false, false), Hold);
        assert_eq!(next(Hold, 1, 10., true, false), Select);
        assert_eq!(next(Select, 4, 0., true, true), Menu);
        assert_eq!(next(Press, 3, 0., false, false), Tap);
        assert_eq!(next(Press, 4, 0., false, false), End);
        assert_eq!(next(End, 3, 0., false, false), Ignore);
    }

    #[test]
    fn slide_and_cover_translate_different_layers_and_reject_reverse_drag() {
        assert_eq!(
            turn_layers(300, -40.0, true, false),
            Some([-40.0, 260.0, -1.0])
        );
        assert_eq!(
            turn_layers(300, 40.0, false, false),
            Some([40.0, -260.0, -1.0])
        );
        assert_eq!(
            turn_layers(300, -40.0, true, true),
            Some([-40.0, 0.0, 260.0])
        );
        assert_eq!(
            turn_layers(300, 40.0, false, true),
            Some([0.0, -260.0, 40.0])
        );
        assert_eq!(turn_layers(300, 301.0, false, true), Some([0.0, 0.0, -1.0]));
        assert_eq!(turn_layers(300, 40.0, true, true), None);
    }

    #[test]
    fn fling_respects_density_boundaries_and_rounding_in_both_directions() {
        assert_eq!(fling(30, 0, 640, 1., 0.015), [0, 0]);
        for velocity in [-10000, -800, 800, 10000] {
            let [ms, dy] = fling(20, velocity, 640, 1., 0.015);
            assert!(ms > 0 && dy.signum() == velocity.signum());
            assert!((-6400..=6400).contains(&(dy + 20)));
            assert!(fling(20, velocity, 640, 2., 0.015)[0] < ms);
            let mut last = 0;
            for tick in 0..=ms {
                let next = fling_pixels(tick as f32 / ms as f32, dy);
                assert!(next.abs() >= last);
                last = next.abs();
            }
            assert_eq!(last, dy.abs());
        }
    }

    #[test]
    fn scrolling_keeps_fractional_edges_and_unavailable_neighbors() {
        assert_eq!(scroll_step(1, 500.5, 400, false, true), [2, 0, 0]);
        assert_eq!(scroll_step(1, 500.5, 400, true, true), [-1, 1, 0]);
        assert_eq!(scroll_step(-500, 500.5, 400, true, true), [0, -500, -500]);
        assert_eq!(scroll_step(-501, 500.5, 400, true, true), [1, -1, -500]);
        assert_eq!(scroll_step(-501, 500.5, 400, true, false), [2, -100, -100]);
        assert_eq!(scroll_step(-1, 200.0, 400, false, false), [2, 0, 0]);
        assert_eq!(turn_duration(220, [400, 800], [-200, 800]), 110);
        assert_eq!(turn_duration(220, [400, 800], [0, -200]), 55);
        assert_eq!(turn_duration(220, [0, 0], [0, 1]), 0);
    }

    #[test]
    fn curl_follows_both_axes_and_corrects_an_out_of_bounds_start() {
        let frame = curl_geometry(320.0, 320.0, 0.0, 240.0, 60.0);
        assert_eq!(&frame[..5], &[240.0, 60.0, 100.0, 226.25, 0.0]);
        let frame = curl_geometry(320.0, 320.0, 640.0, 300.0, 10.0);
        assert!(frame[0] > 300.0 && frame[1] > 10.0);
        assert!(frame.iter().all(|v| v.is_finite()));
    }
}
