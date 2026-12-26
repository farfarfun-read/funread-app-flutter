use super::pages::page_break;
use super::typography::{Paragraph, cluster_ends, line_geometry, zh_lines};

#[derive(Default, Clone, Copy)]
pub(crate) struct Frame {
    pub origin: i32,
    pub width: i32,
    pub window: i32,
    pub padding: i32,
    pub padding_top: i32,
    pub descent: f32,
    pub double: bool,
    pub lines: i32,
    pub left: i32,
    pub indent: usize,
    pub indent_width: f32,
    pub font: f32,
}

fn bits(value: f32) -> i32 {
    value.to_bits() as i32
}

fn breaks(
    text: &[u16],
    advances: &[f32],
    width: i32,
    chinese: f32,
    indent: usize,
) -> Option<Vec<i32>> {
    let ends = cluster_ends(text, advances, true);
    let mut words = Vec::with_capacity(ends.len());
    let mut sizes = Vec::with_capacity(ends.len());
    let mut base = 0;
    for end in ends {
        let length = end - base;
        words.push(if length == 1 {
            i32::from(text[base as usize])
        } else {
            !length
        });
        sizes.push(advances[base as usize]);
        base = end;
    }
    let rows = zh_lines(&words, &sizes, width as f32, chinese, indent)?;
    Some(rows.into_iter().step_by(2).collect())
}

// Seven geometry fields, column count, then (UTF-16 end, left, right) per column.
// End offsets are relative to this line and include replaced indent characters.
pub(crate) fn append_line(
    out: &mut Vec<i32>,
    text: &[u16],
    advances: &[f32],
    split: bool,
    alignment: i32,
    frame: &Frame,
) -> Option<()> {
    if advances.len() != text.len() {
        return None;
    }
    let ends = cluster_ends(text, advances, split);
    let mut widths = Vec::with_capacity(ends.len());
    let mut spaces = Vec::with_capacity(ends.len());
    let mut start = 0;
    for &end in &ends {
        widths.push(advances[start]);
        spaces.push(u8::from(end as usize == start + 1 && text[start] == 32));
        start = end as usize;
    }
    let geometry = line_geometry(
        &widths,
        &spaces,
        alignment,
        [frame.origin, frame.width],
        frame.indent,
        frame.indent_width,
        frame.font,
    )?;
    out.extend(geometry[..7].iter().copied().map(bits));
    let columns = geometry[7..].as_chunks::<2>().0;
    out.push(i32::try_from(columns.len()).ok()?);
    for (i, &[left, right]) in columns.iter().enumerate() {
        let end = ends.get(i).copied().unwrap_or(text.len() as i32);
        out.extend([end, bits(left), bits(right)]);
    }
    Some(())
}

// A paragraph is measured once on the device. Native line ends are optional for Chinese wrapping.
pub(crate) fn layout(
    text: &[u16],
    advances: &[f32],
    ends: Option<Vec<i32>>,
    chinese: f32,
    mut frame: Frame,
    mut paragraph: Paragraph,
) -> Option<Vec<i32>> {
    if text.len() != advances.len() || frame.lines < 0 || frame.left < 0 || frame.left > frame.lines
    {
        return None;
    }
    let ends = match ends {
        Some(ends) => ends,
        None => breaks(
            text,
            advances,
            frame.width,
            chinese,
            if paragraph.first { frame.indent } else { 0 },
        )?,
    };
    paragraph.lines = ends.len();
    let plan = paragraph.plan()?;
    let capacity = ends
        .len()
        .checked_mul(17)?
        .checked_add(text.len().checked_mul(3)?)?
        .checked_add(3)?;
    i32::try_from(capacity).ok()?;
    let mut out = Vec::new();
    out.try_reserve_exact(capacity).ok()?;
    out.extend(plan[..3].iter().copied().map(bits));
    let mut start = 0;
    let mut y = plan[1];
    for (end, &[alignment, advance, after]) in ends.into_iter().zip(plan[3..].as_chunks::<3>().0) {
        let stop = usize::try_from(end).ok()?;
        let step = if advance != 0.0 {
            page_break(
                -1.0,
                paragraph.visible,
                frame.double,
                [frame.origin, frame.window, frame.padding],
                [frame.lines, frame.left],
            )
        } else {
            [0, frame.origin, frame.left]
        };
        out.extend(step);
        let top = frame.padding_top as f32 + if step[0] == 0 { y } else { 0.0 };
        let bottom = top + paragraph.height;
        let left = !frame.double || step[1] < frame.window / 2;
        out.extend([
            bits(after),
            end,
            bits(top),
            bits(bottom - frame.descent),
            bits(bottom),
            i32::from(left),
        ]);
        y = after;
        frame.origin = step[1];
        frame.left = step[2];
        if step[0] == 3 {
            frame.left = 0;
            frame.lines = 0;
        }
        frame.lines = frame.lines.checked_add(1)?;
        append_line(
            &mut out,
            text.get(start..stop)?,
            advances.get(start..stop)?,
            true,
            alignment as i32,
            &frame,
        )?;
        start = stop;
    }
    Some(out)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn format(ends: Option<Vec<i32>>) -> Option<Vec<i32>> {
        let frame = Frame {
            origin: 8,
            width: 24,
            window: 64,
            padding: 8,
            padding_top: 3,
            descent: 2.5,
            double: true,
            lines: 1,
            left: 0,
            indent: 0,
            indent_width: 0.0,
            font: 12.0,
        };
        let paragraph = Paragraph {
            lines: 0,
            height: 18.0,
            spacing: 1.0,
            gap: 5,
            visible: 18,
            y: 18.0,
            title_top: 0,
            first_page: true,
            first_top: Some(0.0),
            title: false,
            centered: false,
            volume: false,
            empty: false,
            single: false,
            first: true,
            justify: false,
        };
        layout(
            &"😀甲乙丙".encode_utf16().collect::<Vec<_>>(),
            &[12., 0., 12., 12., 12.],
            ends,
            12.,
            frame,
            paragraph,
        )
    }

    #[test]
    fn columns_publish_only_after_right_side_and_preserve_non_bmp_offsets() {
        let rows = format(None).unwrap();
        assert_eq!(format(Some(vec![3, 5])).unwrap(), rows);
        assert_eq!(&rows[3..8], &[2, 40, 1, bits(18.), 3]);
        assert_eq!(
            &rows[19..26],
            &[2, 2, bits(40.), bits(52.), 3, bits(52.), bits(64.)]
        );
        assert_eq!(&rows[8..12], &[bits(3.), bits(18.5), bits(21.), 0]);
        assert_eq!(&rows[26..31], &[3, 8, 1, bits(18.), 5]);
        assert_eq!(&rows[31..35], &[bits(3.), bits(18.5), bits(21.), 1]);
        assert_eq!(rows[2], bits(27.));
        assert!(format(Some(vec![3, 2])).is_none());
        assert!(format(Some(vec![6])).is_none());
    }
}
