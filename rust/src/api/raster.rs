// Bitmap channels are premultiplied. Keep the intermediate filters in floating point.
fn cubic([a, b, c, d]: [f32; 4], t: f32) -> f32 {
    b + 0.5 * t * (c - a + t * (2.0 * a - 5.0 * b + 4.0 * c - d + t * (3.0 * (b - c) + d - a)))
}

fn sample(index: usize, input: usize, output: usize) -> ([usize; 4], f32) {
    let center = (index as f32 + 0.5) * (input as f32 / output as f32) - 0.5;
    let start = (center - 1.0).floor() as isize;
    let indices = [0, 1, 2, 3].map(|delta| (start + delta).clamp(0, input as isize - 1) as usize);
    (indices, center - center.floor())
}

pub(crate) fn resize<const N: usize>(
    src: &[[u8; N]],
    width: usize,
    dst: &mut [[u8; N]],
    target: usize,
) {
    let height = src.len() / width;
    let rows = dst.len() / target;
    let xs: Vec<_> = (0..target).map(|x| sample(x, width, target)).collect();
    let mut lines = vec![[0.0; N]; 4 * target];
    let mut cached = [usize::MAX; 4];
    for (y, output) in dst.chunks_exact_mut(target).enumerate() {
        let (ys, t) = sample(y, height, rows);
        for row in ys {
            let slot = row % 4;
            if cached[slot] == row {
                continue;
            }
            cached[slot] = row;
            let input = &src[row * width..][..width];
            for (x, &(ix, s)) in xs.iter().enumerate() {
                lines[slot * target + x] =
                    std::array::from_fn(|c| cubic(ix.map(|i| f32::from(input[i][c])), s));
            }
        }
        for (x, pixel) in output.iter_mut().enumerate() {
            *pixel = std::array::from_fn(|c| {
                (cubic(ys.map(|i| lines[(i % 4) * target + x][c]), t) + 0.5) as u8
            });
        }
    }
}

pub(crate) fn blur<const N: usize>(
    src: &[[u8; N]],
    width: usize,
    dst: &mut [[u8; N]],
    radius: usize,
) {
    let sigma = 0.4 * radius as f32 + 0.6;
    let factor = 1.0 / (std::f32::consts::TAU.sqrt() * sigma);
    let exponent = -1.0 / (2.0 * sigma * sigma);
    let mut weights: Vec<_> = (0..=radius * 2)
        .map(|i| {
            let offset = i.abs_diff(radius) as f32;
            factor * std::f32::consts::E.powf(offset * offset * exponent)
        })
        .collect();
    let normalize = 1.0 / weights.iter().sum::<f32>();
    for weight in &mut weights {
        *weight *= normalize;
    }
    let height = src.len() / width;
    let mut line = vec![[0.0; N]; width + 2 * radius];
    for (y, output) in dst.chunks_exact_mut(width).enumerate() {
        let middle = &mut line[radius..][..width];
        middle.fill([0.0; N]);
        for (i, &weight) in weights.iter().enumerate() {
            let row = (y + i).saturating_sub(radius).min(height - 1);
            for (sum, pixel) in middle.iter_mut().zip(&src[row * width..]) {
                for c in 0..N {
                    sum[c] += f32::from(pixel[c]) * weight;
                }
            }
        }
        let (left, right) = (middle[0], middle[width - 1]);
        line[..radius].fill(left);
        line[radius + width..].fill(right);
        for (x, pixel) in output.iter_mut().enumerate() {
            let mut sum = [0.0; N];
            for (&weight, value) in weights.iter().zip(&line[x..]) {
                for c in 0..N {
                    sum[c] += value[c] * weight;
                }
            }
            *pixel = sum.map(|channel| channel as u8);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn resize_clamps_borders_and_preserves_center_and_alpha() {
        let src = [[0, 0, 0, 0], [100, 80, 20, 200]];
        let mut dst = [[0; 4]; 9];
        resize(&src, 2, &mut dst, 3);
        for row in dst.as_chunks::<3>().0 {
            assert_eq!(row[0], [0; 4]);
            assert_eq!(row[1], [50, 40, 10, 100]);
            assert!(row[2][3] > 200);
        }
        let mut tiny = [[0; 4]];
        resize(&src, 2, &mut tiny, 1);
        assert_eq!(tiny[0], [50, 40, 10, 100]);
    }

    #[test]
    fn blur_uses_both_axes_even_when_radius_exceeds_the_image() {
        let mut src = [[0; 1]; 9];
        src[4] = [255];
        let mut dst = [[0; 1]; 9];
        blur(&src, 3, &mut dst, 1);
        assert_eq!(dst.map(|[v]| v), [19, 31, 19, 31, 52, 31, 19, 31, 19]);
        blur(&src, 3, &mut dst, 25);
        assert_eq!(dst, [[0]; 9]);
    }
}
