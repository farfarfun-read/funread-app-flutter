pub(crate) fn drag(delta_x: f32, delta_y: f32, slop_squared: i32) -> bool {
    let x = delta_x as i32;
    let y = delta_y as i32;
    x.wrapping_mul(x).wrapping_add(y.wrapping_mul(y)) > slop_squared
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

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn curl_follows_both_axes_and_corrects_an_out_of_bounds_start() {
        let frame = curl_geometry(320.0, 320.0, 0.0, 240.0, 60.0);
        assert_eq!(&frame[..5], &[240.0, 60.0, 100.0, 226.25, 0.0]);
        let frame = curl_geometry(320.0, 320.0, 640.0, 300.0, 10.0);
        assert!(frame[0] > 300.0 && frame[1] > 10.0);
        assert!(frame.iter().all(|v| v.is_finite()));
    }
}
