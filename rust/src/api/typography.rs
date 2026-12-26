// The low bit selects whole-line shaping. The remaining bits select no, hairline or ink underline.
pub(crate) fn line_style(
    optimize: bool,
    overflow: bool,
    text_only: bool,
    message: bool,
    spacing: bool,
    highlight: (bool, i32),
    underline: (bool, bool, bool),
) -> i32 {
    let (reading, hits) = highlight;
    let (ink, normal, image) = underline;
    let whole = optimize && !overflow && text_only && !message && spacing && hits == 0;
    let stroke = if ink && (reading || hits > 0) {
        2
    } else {
        i32::from(normal && !image)
    };
    (stroke << 1) | i32::from(whole)
}

pub(crate) fn cluster_ends(text: &[u16], widths: &[f32], split_joiners: bool) -> Vec<i32> {
    let mut ends = Vec::new();
    for (i, (&unit, &advance)) in text.iter().zip(widths).enumerate().skip(1) {
        if advance != 0.0 || (split_joiners && matches!(unit, 8203..=8205 | 8288)) {
            ends.push(i as i32);
        }
    }
    if !text.is_empty() {
        ends.push(text.len() as i32);
    }
    ends
}

// Extra word and letter spacing, followed by the unshifted right edges.
pub(crate) fn column_edges(widths: &[f32], spaces: &[u8], mut x: f32, residual: f32) -> Vec<f32> {
    let count = spaces.iter().filter(|&&space| space != 0).count();
    let mut edges = Vec::with_capacity(widths.len() + 2);
    let by_word = count > 1;
    let gap = if by_word {
        residual / count as f32
    } else if widths.len() > 1 {
        residual / (widths.len() - 1) as f32
    } else {
        0.0
    };
    edges.extend(if by_word { [gap, 0.0] } else { [0.0, gap] });
    for (i, width) in widths.iter().enumerate() {
        x += width;
        if i + 1 < widths.len() && (!by_word || spaces[i] != 0) {
            x += gap;
        }
        edges.push(x);
    }
    edges
}

// Only overflowing lines append a shift for each affected column.
pub(crate) fn append_shifts(
    edges: &mut Vec<f32>,
    spaces: &[u8],
    origin: i32,
    width: i32,
    asynchronous: bool,
) {
    if spaces.is_empty() || (asynchronous && spaces.len() < 2) {
        return;
    }
    let count = spaces.len() - usize::from(asynchronous && spaces.last() == Some(&1));
    let end = origin as f32 + edges[count + 1];
    let limit = origin.wrapping_add(width);
    if asynchronous {
        let rounded = (f64::from(end) + 0.5).floor() as i32;
        if rounded > limit {
            let step = rounded.wrapping_sub(limit) / count as i32;
            edges.extend((1..=count).map(|i| step.wrapping_mul(i as i32) as f32));
        }
    } else if end > limit as f32 {
        let step = (end - limit as f32) / count as f32;
        edges.extend((1..=count).map(|i| step * i as f32));
    }
}

// A single UTF-16 unit is passed verbatim. Longer clusters encode their
// complemented length so an emoji or combining sequence stays one word.
fn units(word: i32) -> i32 {
    if word < 0 { !word } else { 1 }
}

fn opening(word: i32) -> bool {
    char::from_u32(word as u32).is_some_and(|ch| "“（《【‘(<[{「".contains(ch))
}

fn closing(word: i32) -> bool {
    char::from_u32(word as u32).is_some_and(|ch| "，。：？！、”’）》}】)>],.?!:」；;".contains(ch))
}

pub(crate) fn zh_lines(
    words: &[i32],
    widths: &[f32],
    width: f32,
    chinese: f32,
    indent: usize,
) -> Option<Vec<i32>> {
    if words.len() != widths.len() {
        return None;
    }
    let mut output = Vec::new();
    let mut used = 0.0;
    let mut position = 0;
    let mut start = indent;
    for (i, &cw) in widths.iter().enumerate() {
        used += cw;
        let last = i + 1 == words.len();
        let length = units(words[i]);
        // An oversized leading closing mark has no preceding word to carry.
        if used > width && !(i == 0 && closing(words[i])) {
            let prev_open = i >= 1 && opening(words[i - 1]);
            let post = closing(words[i]);
            let pair = if prev_open {
                (i >= 2 && opening(words[i - 2])).then(|| (i - 1, i - 2))
            } else if post && i >= 1 && closing(words[i - 1]) {
                Some((i, i - 1))
            } else if post && i >= 2 && opening(words[i - 2]) {
                Some((i, i - 2))
            } else {
                None
            };
            let (mut end, mut carry, mut count) = (position, cw, 1);
            if let Some((a, b)) = pair {
                let recheck =
                    widths[a] < chinese || widths[b] < chinese || (!last && closing(words[i + 1]));
                if recheck && i > 2 {
                    let mut back_width = 0.0;
                    let mut back_length = 0;
                    // The original compares word indices to a UTF-16 offset here.
                    for j in (start + 1..=i).rev() {
                        if j != i {
                            back_width += widths[j];
                            back_length += units(words[j]);
                        }
                        if !closing(words[j]) && !opening(words[j - 1]) {
                            end -= back_length;
                            carry += back_width;
                            count += (i - j) as i32;
                            break;
                        }
                    }
                } else {
                    end += length;
                    carry = 0.0;
                    count = 0;
                }
            } else if prev_open || (post && i > 0) {
                let previous = i - 1;
                end -= units(words[previous]);
                carry += widths[previous];
                count = 2;
            }
            output.extend([end, (used - carry).to_bits() as i32]);
            start = end as usize;
            used = carry;
            if last && count > 0 {
                // v1.3.1 adds the number of carried words, even for surrogate pairs.
                output.extend([end + count, used.to_bits() as i32]);
            }
        } else if last {
            output.extend([position + length, used.to_bits() as i32]);
        }
        position += length;
    }
    Some(output)
}

pub(crate) struct Paragraph {
    pub lines: usize,
    pub height: f32,
    pub spacing: f32,
    pub gap: i32,
    pub visible: i32,
    pub y: f32,
    pub title_top: i32,
    pub first_page: bool,
    pub first_top: Option<f32>,
    pub title: bool,
    pub centered: bool,
    pub volume: bool,
    pub empty: bool,
    pub single: bool,
    pub first: bool,
    pub justify: bool,
}

#[repr(u8)]
enum Alignment {
    Natural,
    Indented,
    Center,
    Justified,
    IndentedJustified,
}

// Header: start x, indent width and count, word and letter spacing, letter offset, overflow.
// Each following pair is an absolute column interval, including synthetic indent columns.
pub(crate) fn line_geometry(
    widths: &[f32],
    spaces: &[u8],
    alignment: i32,
    [origin, width]: [i32; 2],
    indent: usize,
    indent_width: f32,
    font: f32,
) -> Option<Vec<f32>> {
    use Alignment::*;
    let mode = [Natural, Indented, Center, Justified, IndentedJustified]
        .get(usize::try_from(alignment).ok()?)?;
    if widths.len() != spaces.len() {
        return None;
    }
    let mut out = vec![0.0; 7];
    let remaining = width as f32 - widths.iter().sum::<f32>();
    let mut start = if matches!(mode, Center) {
        remaining / 2.0
    } else {
        0.0
    };
    let skip = if matches!(mode, IndentedJustified) {
        indent
    } else {
        0
    };
    let pairs = skip.max(widths.len()).checked_mul(2)?;
    i32::try_from(pairs.checked_add(7)?).ok()?;
    out.try_reserve_exact(pairs).ok()?;
    for _ in 0..skip {
        let end = start + indent_width;
        out.extend([origin as f32 + start, origin as f32 + end]);
        start = end;
    }
    out[1] = if skip == 0 { 0.0 } else { start };
    out[2] = skip as f32;
    if matches!(mode, IndentedJustified) && skip >= widths.len() {
        return Some(out);
    }
    let justify = matches!(mode, Justified | IndentedJustified);
    let spaces = &spaces[skip..];
    let residual = if justify { remaining } else { 0.0 };
    let mut edges = column_edges(&widths[skip..], spaces, start, residual);
    append_shifts(&mut edges, spaces, origin, width, true);
    let shifts = &edges[spaces.len() + 2..];
    out[0] = origin as f32 + start;
    if matches!(mode, Indented) && indent > 0 && indent <= spaces.len() {
        out[1] = edges[indent + 1];
    }
    if justify {
        if spaces.iter().filter(|&&s| s != 0).count() > 1 {
            out[3] = edges[0];
        } else {
            out[4] = edges[1] / font;
            out[5] = -edges[1] / 2.0;
        }
    }
    out[6] = u8::from(!shifts.is_empty()) as f32;
    for (i, &end) in edges[2..spaces.len() + 2].iter().enumerate() {
        let shift = shifts.get(i).copied().unwrap_or(0.0);
        out.extend([origin as f32 + start - shift, origin as f32 + end - shift]);
        start = end;
    }
    Some(out)
}

impl Paragraph {
    fn alignment(&self, line: usize) -> Alignment {
        use Alignment::*;
        if self.title && (self.centered || self.empty || self.volume || self.single) {
            return Center;
        }
        let last = line + 1 == self.lines;
        if !self.title && line == 0 && (self.first || last) {
            return if !last && self.justify {
                IndentedJustified
            } else {
                Indented
            };
        }
        if last || !self.justify {
            Natural
        } else {
            Justified
        }
    }

    // Shift of prior title rows, initial y, final y, then (alignment, break before, y after) per row.
    pub(crate) fn plan(&self) -> Option<Vec<f32>> {
        let mut result = Vec::new();
        result
            .try_reserve_exact(self.lines.checked_mul(3)?.checked_add(3)?)
            .ok()?;
        let mut shift = 0.0;
        let mut y = self.y;
        if self.first_page && self.title {
            let top = self.title_top as f32;
            let block = self.lines as f32 * self.height;
            if let Some(first) = self.first_top {
                if self.empty {
                    shift = if first < block + top {
                        first - top
                    } else {
                        block
                    };
                    y -= shift;
                }
            } else if self.empty || self.single {
                y = ((self.visible as f32 - block) / 2.0).max(top);
            } else {
                y += top;
            }
        }
        result.extend([shift, y, 0.0]);
        for line in 0..self.lines {
            let request = y + self.height;
            let advance = request > self.visible as f32 || request == -1.0;
            if advance {
                y = 0.0;
            }
            y += self.height * self.spacing;
            result.extend([
                self.alignment(line) as u8 as f32,
                u8::from(advance) as f32,
                y,
            ]);
        }
        result[2] = y + self.height * self.gap as f32 / 10.0;
        Some(result)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn text_shaping_and_ink_highlights_are_independent() {
        let style = |spacing, reading, hits, ink, image| {
            line_style(
                true,
                false,
                true,
                false,
                spacing,
                (reading, hits),
                (ink, true, image),
            )
        };
        assert_eq!(style(true, false, 0, false, false), 3);
        assert_eq!(style(false, false, 0, false, false), 2);
        assert_eq!(style(true, true, 0, true, false), 5);
        assert_eq!(style(true, false, 1, true, false), 4);
        assert_eq!(style(false, false, 0, true, true), 0);
    }

    #[test]
    fn lines_preserve_synthetic_indent_and_centered_title_coordinates() {
        let data = |mode| line_geometry(&[10., 10., 10., 10.], &[0; 4], mode, [5, 50], 2, 10., 20.);
        assert_eq!(
            data(2).unwrap(),
            [
                10., 0., 0., 0., 0., 0., 0., 10., 20., 20., 30., 30., 40., 40., 50.
            ]
        );
        assert_eq!(
            data(4).unwrap(),
            [
                25., 20., 2., 0., 0.5, -5., 0., 5., 15., 15., 25., 25., 45., 45., 55.
            ]
        );
        assert!(data(5).is_none());
        assert!(line_geometry(&[], &[0], 1, [0, 0], 0, 0., 1.).is_none());
    }

    #[test]
    fn paragraph_breaks_preserve_exact_fits_indent_and_fragment_rules() {
        let mut p = Paragraph {
            lines: 3,
            height: 20.0,
            spacing: 1.25,
            gap: 3,
            visible: 50,
            y: 5.0,
            title_top: 8,
            first_page: true,
            first_top: None,
            title: false,
            centered: false,
            volume: false,
            empty: false,
            single: false,
            first: true,
            justify: true,
        };
        assert_eq!(
            p.plan().unwrap(),
            [0., 5., 31., 4., 0., 30., 3., 0., 55., 0., 1., 25.]
        );
        p.first = false;
        assert_eq!(p.plan().unwrap()[3], 3.);
        p.lines = 1;
        assert_eq!(p.plan().unwrap()[3], 1.);
        p.title = true;
        p.empty = true;
        assert_eq!(p.plan().unwrap(), [0., 15., 46., 2., 0., 40.]);
        p.first_top = Some(18.);
        p.y = 40.;
        assert_eq!(p.plan().unwrap(), [10., 30., 61., 2., 0., 55.]);
        p.first_page = false;
        assert_eq!(p.plan().unwrap(), [0., 40., 31., 2., 1., 25.]);
    }

    #[test]
    fn overflow_keeps_the_original_integer_and_float_paths() {
        let spaces = [0, 0, 1];
        let mut edges = vec![0.0, 0.0, 7.0, 11.5, 13.0];
        append_shifts(&mut edges, &spaces, 40, 10, true);
        assert_eq!(&edges[5..], [1.0, 2.0]);
        edges.truncate(5);
        append_shifts(&mut edges, &spaces, 40, 11, true);
        assert_eq!(&edges[5..], [0.0, 0.0]);
        edges.truncate(5);
        append_shifts(&mut edges, &spaces, 40, 10, false);
        assert_eq!(&edges[5..], [1.0, 2.0, 3.0]);
    }

    #[test]
    fn trailing_space_counts_but_gets_no_extra_gap() {
        let widths = [4.0, 2.0, 4.0, 2.0];
        let result = column_edges(&widths, &[0, 1, 0, 1], 3.0, 8.0);
        assert_eq!(result, [4.0, 0.0, 7.0, 13.0, 17.0, 19.0]);
        let result = column_edges(&widths, &[0, 1, 0, 0], 0.0, -3.0);
        assert_eq!(result, [0.0, -1.0, 3.0, 4.0, 7.0, 9.0]);
    }

    #[test]
    fn joiners_split_only_in_async_layout() {
        let text: Vec<_> = "甲😀\u{200d}字".encode_utf16().collect();
        let advances = [1.0, 1.0, 0.0, 0.0, 1.0];
        assert_eq!(cluster_ends(&text, &advances, false), [1, 4, 5]);
        assert_eq!(cluster_ends(&text, &advances, true), [1, 3, 4, 5]);
        assert!(cluster_ends(&[], &[], true).is_empty());
    }

    #[test]
    fn punctuation_fits_or_moves_with_its_neighbour() {
        let lines = |text: &str| {
            let words: Vec<_> = text.chars().map(|c| c as i32).collect();
            let widths = vec![10.0; words.len()];
            let lines = zh_lines(&words, &widths, 20.0, 10.0, 0).unwrap();
            lines.into_iter().step_by(2).collect::<Vec<_>>()
        };
        assert_eq!(lines("甲乙。"), [1, 3]);
        assert_eq!(lines("甲《乙"), [1, 3]);
        assert_eq!(lines("甲！》"), [3]);
        assert_eq!(lines("《乙》"), [3]);
        assert_eq!(lines("甲乙丙"), [2, 3]);
        let wide = zh_lines(&['。' as i32], &[21.0], 20.0, 10.0, 0).unwrap();
        assert_eq!(wide, [1, 21.0f32.to_bits() as i32]);
    }
}
