use super::{
    html::{body_parts, chapter_titles, inline_paragraph},
    pages::{finish_page, image_frame, page_break},
    paragraph::{self, Frame},
    typography::Paragraph,
};

pub(crate) trait Host {
    fn load_images(&mut self, sources: Vec<Vec<u16>>) -> Option<()>;
    fn measure(&mut self, text: &[u16], title: bool) -> Option<(Vec<f32>, Option<Vec<i32>>)>;
    fn publish(&mut self, text: Vec<u16>, images: Vec<Vec<u16>>, data: &[i32]) -> Option<()>;
}

#[derive(Clone, Copy)]
pub(crate) struct Font {
    pub height: f32,
    pub descent: f32,
    pub size: f32,
    pub chinese: f32,
}

pub(crate) struct Style {
    pub frame: Frame,
    pub body: Font,
    pub title: Font,
    pub page_height: i32,
    pub bottom: i32,
    pub spacing: f32,
    pub gap: i32,
    pub title_top: i32,
    pub title_bottom: i32,
    pub end_padding: i32,
    pub center: bool,
    pub justify: bool,
    pub align_bottom: bool,
    pub hidden: bool,
    pub volume: bool,
    pub empty: bool,
    pub review: bool,
    pub inline: bool,
    pub single: bool,
    pub full: bool,
    pub scroll: bool,
}

fn bits(x: f32) -> i32 {
    x.to_bits() as i32
}

pub(super) fn number(x: i32) -> f32 {
    f32::from_bits(x as u32)
}

// System line ends and metrics use the same packed page format as chapter text.
pub(crate) fn message_page(
    text: &[u16],
    widths: &[f32],
    lines: &[i32],
    frame: &Frame,
    height: i32,
    measured: i32,
) -> Option<Vec<i32>> {
    let (lines, tail) = lines.as_chunks::<4>();
    if !tail.is_empty() || widths.len() != text.len() || frame.width <= 0 {
        return None;
    }
    let y = frame.padding_top as f32 + (height.checked_sub(measured)? as f32 / 2.0).max(0.0);
    let mut data = vec![i32::try_from(lines.len()).ok()?, 0, bits(height as f32)];
    for &[_, top, base, bottom] in lines {
        data.extend([
            0,
            0,
            bits(y + top as f32),
            bits(y + base as f32),
            bits(y + bottom as f32),
        ]);
    }
    let mut start = 0;
    for &[end, ..] in lines {
        let stop = usize::try_from(end).ok()?;
        let line = text.get(start..stop)?;
        data.extend([start as i32, line.len() as i32, LEFT]);
        paragraph::append_line(&mut data, line, &widths[start..stop], false, 2, frame)?;
        start = stop;
    }
    (start == text.len()).then_some(data)
}

// A single unfinished page is retained between paragraphs, including across image loads.
#[derive(Default)]
struct Page {
    text: Vec<u16>,
    images: Vec<Vec<u16>>,
    positions: Vec<i32>,
    rows: Vec<i32>,
    last: usize,
    height: f32,
}

impl Page {
    fn add(&mut self, text: &[u16], kind: i32, vertical: [i32; 3], geometry: &[i32]) -> Option<()> {
        let pos = i32::try_from(self.text.len()).ok()?;
        self.text.extend_from_slice(text);
        self.last = self.rows.len();
        self.rows.extend([pos, text.len() as i32, kind]);
        self.rows.extend_from_slice(geometry);
        self.positions.extend([pos, i32::from(kind == IMAGE)]);
        self.positions.extend(vertical);
        Some(())
    }

    fn end(&mut self, newline: bool) {
        if let Some(row) = self.positions.last_chunk_mut::<5>() {
            if row[0] >= 0 {
                row[0] = !row[0];
            }
            self.rows[self.last] = row[0];
            if newline {
                self.text.push(10);
            }
        }
    }
}

const TITLE: i32 = 1;
pub(super) const LEFT: i32 = 2;
pub(super) const INLINE: i32 = 4;
pub(super) const IMAGE: i32 = 8;

enum Block {
    Inline(Vec<u16>, Vec<Vec<u16>>),
    Body(Vec<u16>, Vec<i32>),
}

pub(crate) struct Pager {
    style: Style,
    page: Page,
    previous: Option<[i32; 3]>,
    y: f32,
    pending_break: bool,
    pending: Option<Block>,
    started: bool,
    done: bool,
}

impl Pager {
    pub fn new(mut style: Style) -> Self {
        style.frame.origin = style.frame.padding;
        Self {
            style,
            page: Page::default(),
            previous: None,
            y: 0.0,
            pending_break: false,
            pending: None,
            started: false,
            done: false,
        }
    }

    fn publish(&mut self, host: &mut impl Host) -> Option<()> {
        let page = std::mem::take(&mut self.page);
        let style = &mut self.style;
        let frame = &mut style.frame;
        let mut data = Vec::with_capacity(3 + page.positions.len() + page.rows.len());
        data.extend([frame.lines, frame.left, bits(page.height)]);
        data.extend(page.positions);
        finish_page(
            &mut data[1..],
            self.previous.unwrap_or_default(),
            style.body.height * style.spacing,
            style.page_height,
            style.bottom,
            style.align_bottom,
        )?;
        let last = data.last_chunk::<5>()?;
        let length = page.rows[page.last + 1];
        self.previous = Some([
            last[0],
            if page.rows[page.last] < 0 {
                !length
            } else {
                length
            },
            last[1],
        ]);
        data.extend(page.rows);
        frame.lines = 0;
        frame.left = 0;
        host.publish(page.text, page.images, &data)
    }

    fn advance(&mut self, step: [i32; 3], host: &mut impl Host) -> Option<()> {
        let [action, x, left] = step;
        if action != 0 {
            self.page.height = self.page.height.max(self.y);
            self.style.frame.left = left;
            if action == 3 {
                self.publish(host)?;
            }
            self.style.frame.origin = x;
            self.y = 0.0;
        }
        Some(())
    }

    fn page_break(&mut self, requested: f32, host: &mut impl Host) -> Option<()> {
        let f = &self.style.frame;
        self.advance(
            page_break(
                requested,
                self.style.page_height,
                f.double,
                [f.origin, f.window, f.padding],
                [f.lines, f.left],
            ),
            host,
        )
    }

    fn image(&mut self, src: &[u16], [w, h]: [i32; 2], host: &mut impl Host) -> Option<()> {
        if w > 0 && h > 0 && self.style.frame.width > 0 && self.style.page_height > 0 {
            self.page_break(self.y, host)?;
            let s = &self.style;
            let [start, end, top, bottom, advance] = image_frame(
                [w, h],
                [s.frame.width, s.page_height],
                self.y,
                s.full,
                s.single,
                true,
                s.scroll,
            );
            if advance != 0.0 {
                self.page_break(-1.0, host)?;
            }
            let f = &mut self.style.frame;
            let pad = f.padding_top as f32;
            let x = f.origin as f32;
            self.page.images.push(src.to_vec());
            self.page.add(
                &[32],
                IMAGE,
                [bits(top + pad), 0, bits(bottom + pad)],
                &[bits(x + start), bits(x + end)],
            )?;
            f.lines += 1;
            self.y = bottom;
        }
        self.y += self.style.body.height * self.style.gap as f32 / 10.0;
        Some(())
    }

    fn text(
        &mut self,
        text: &[u16],
        title: bool,
        first: bool,
        images: Vec<Vec<u16>>,
        host: &mut impl Host,
    ) -> Option<()> {
        let style = &self.style;
        let mut frame = style.frame;
        let font = if title { style.title } else { style.body };
        frame.descent = font.descent;
        frame.font = font.size;
        let p = Paragraph {
            lines: 0,
            height: font.height,
            spacing: style.spacing,
            gap: style.gap,
            visible: style.page_height,
            y: self.y,
            title_top: style.title_top,
            first_page: self.previous.is_none(),
            first_top: self.page.positions.get(2).copied().map(number),
            title,
            centered: style.center,
            volume: title && style.volume,
            empty: title && style.empty,
            single: style.single,
            first,
            justify: style.justify,
        };
        let (widths, ends) = host.measure(text, title)?;
        let plan = paragraph::layout(text, &widths, ends, font.chinese, frame, p)?;
        let shift = number(plan[0]);
        if shift != 0.0 {
            for row in self.page.positions.as_chunks_mut::<5>().0 {
                for y in &mut row[2..] {
                    *y = bits(number(*y) - shift);
                }
            }
        }
        self.y = number(plan[1]);
        let mut rows = &plan[3..];
        let mut start = 0;
        let mut images = images.into_iter();
        while !rows.is_empty() {
            let (row, rest) = rows.split_first_chunk::<9>()?;
            self.advance([row[0], row[1], row[2]], host)?;
            let end = usize::try_from(row[4]).ok()?;
            let line = text.get(start..end)?;
            let n = usize::try_from(*rest.get(7)?).ok()?;
            let (geometry, tail) = rest.split_at_checked(8 + 3 * n)?;
            let mut kind = if title { TITLE } else { 0 };
            if row[8] != 0 {
                kind |= LEFT;
            }
            self.page
                .add(line, kind, [row[5], row[6], row[7]], geometry)?;
            if !images.as_slice().is_empty() {
                // Complement just the image cluster ends. Clients can advance without rescanning text.
                let last = self.page.last;
                let row = &mut self.page.rows[last..];
                let mut offset = 0;
                for (i, col) in row[11..].as_chunks_mut::<3>().0.iter_mut().enumerate() {
                    let end = col[0] as usize;
                    if i >= number(geometry[2]) as usize
                        && line.get(offset..end) == Some(&['▩' as u16][..])
                    {
                        self.page.images.push(images.next()?);
                        col[0] = !col[0];
                        kind |= INLINE;
                    }
                    offset = end;
                }
                row[2] = kind;
            }
            self.style.frame.lines += 1;
            self.y = number(row[3]);
            self.page.height = self.page.height.max(self.y);
            start = end;
            rows = tail;
        }
        self.y = number(plan[2]);
        Some(())
    }

    // First input is the title, then one paragraph per call. None flushes the last page.
    pub fn feed(
        &mut self,
        input: Option<Vec<u16>>,
        sizes: Option<&[i32]>,
        host: &mut impl Host,
    ) -> Option<()> {
        if self.done || (input.is_some() && sizes.is_some()) {
            return None;
        }
        if let Some(sizes) = sizes {
            let block = self.pending.take()?;
            return self.layout_block(block, sizes, host);
        }
        if self.pending.is_some() {
            return None;
        }
        if !self.started {
            let style = &self.style;
            self.started = true;
            if let Some(titles) = chapter_titles(
                &input?,
                style.hidden,
                style.volume,
                style.empty,
                style.review,
            ) {
                for title in titles {
                    self.text(&title, true, true, vec![], host)?;
                    self.page.end(true);
                }
                self.y += self.style.title_bottom as f32;
                if self.style.single && self.style.frame.lines > 0 && !self.style.empty {
                    self.page_break(-1.0, host)?;
                }
            }
            return Some(());
        }
        let Some(text) = input else {
            self.done = true;
            if self.style.frame.lines == 0 && self.previous.is_none() {
                self.text(&[32], false, true, vec![], host)?;
                self.page.end(false);
            }
            if self.style.frame.lines > 0 {
                let pad = self.style.end_padding as f32;
                self.page.height = if self.page.height < self.y + pad {
                    self.y + pad
                } else {
                    self.page.height + pad
                };
                self.publish(host)?;
            }
            return Some(());
        };
        let (block, sources) = if self.style.inline {
            let mut parts = inline_paragraph(text).into_iter();
            let line = parts.next()?;
            let sources: Vec<_> = parts.collect();
            (Block::Inline(line, sources.clone()), sources)
        } else {
            let parts = body_parts(&text, self.style.single, self.pending_break);
            let sources = parts[1..]
                .as_chunks::<3>()
                .0
                .iter()
                .filter(|p| p[0] == 1)
                .map(|p| text[p[1] as usize..p[2] as usize].to_vec())
                .collect();
            (Block::Body(text, parts), sources)
        };
        if sources.is_empty() {
            return self.layout_block(block, &[], host);
        }
        // The host may suspend while loading images. Never retain a JNI reference or lock here.
        host.load_images(sources)?;
        self.pending = Some(block);
        Some(())
    }

    fn layout_block(&mut self, block: Block, sizes: &[i32], host: &mut impl Host) -> Option<()> {
        match block {
            Block::Inline(line, images) => {
                if !sizes.is_empty() {
                    return None;
                }
                self.text(&line, false, true, images, host)?;
            }
            Block::Body(text, parts) => {
                self.pending_break = parts[0] != 0;
                let (sizes, tail) = sizes.as_chunks::<2>();
                if !tail.is_empty()
                    || parts[1..]
                        .as_chunks::<3>()
                        .0
                        .iter()
                        .filter(|p| p[0] == 1)
                        .count()
                        != sizes.len()
                {
                    return None;
                }
                let mut sizes = sizes.iter();
                for &[kind, start, end] in parts[1..].as_chunks::<3>().0 {
                    let part = &text[start as usize..end as usize];
                    match kind {
                        0 if self.style.review && end as usize == text.len() => {
                            let mut marked = part.to_vec();
                            marked.push('▨' as u16);
                            self.text(&marked, false, start == 0, vec![], host)?;
                        }
                        0 => self.text(part, false, start == 0, vec![], host)?,
                        1 => self.image(part, *sizes.next()?, host)?,
                        _ => self.page_break(-1.0, host)?,
                    }
                }
            }
        }
        self.page.end(true);
        Some(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[derive(Default)]
    struct Capture {
        pages: Vec<(String, Vec<i32>)>,
    }

    impl Host for Capture {
        fn load_images(&mut self, _: Vec<Vec<u16>>) -> Option<()> {
            panic!("unexpected image load")
        }

        fn measure(&mut self, text: &[u16], _: bool) -> Option<(Vec<f32>, Option<Vec<i32>>)> {
            Some((vec![10.0; text.len()], None))
        }

        fn publish(&mut self, text: Vec<u16>, images: Vec<Vec<u16>>, data: &[i32]) -> Option<()> {
            assert!(images.is_empty());
            self.pages
                .push((String::from_utf16(&text).ok()?, data.to_vec()));
            Some(())
        }
    }

    fn chapter(double: bool) -> Pager {
        let font = Font {
            height: 10.,
            descent: 2.,
            size: 10.,
            chinese: 10.,
        };
        Pager::new(Style {
            frame: Frame {
                width: 30,
                padding: 5,
                window: 80,
                double,
                ..Frame::default()
            },
            body: font,
            title: font,
            page_height: 20,
            bottom: 20,
            spacing: 1.,
            gap: 0,
            title_top: 0,
            title_bottom: 0,
            end_padding: 3,
            center: false,
            justify: false,
            align_bottom: false,
            hidden: true,
            volume: false,
            empty: false,
            review: false,
            inline: false,
            single: false,
            full: false,
            scroll: false,
        })
    }

    #[test]
    fn chinese_pages_keep_the_complete_cursor_across_paragraphs() {
        for double in [false, true] {
            let mut layout = chapter(double);
            let mut output = Capture::default();
            let text = "甲乙丙丁戊己庚辛壬癸".repeat(25);
            for input in ["hidden", &text, "末"] {
                layout
                    .feed(Some(input.encode_utf16().collect()), None, &mut output)
                    .unwrap();
            }
            assert!(output.pages.len() > 10);
            layout.feed(None, None, &mut output).unwrap();
            assert!(layout.feed(None, None, &mut output).is_none());
            let mut joined = String::new();
            for (s, data) in output.pages {
                let position = joined.encode_utf16().count();
                assert_eq!(data[3] as usize, position);
                assert_eq!(data[4], if position > 250 { 2 } else { 1 });
                assert!((1..=if double { 4 } else { 2 }).contains(&data[0]));
                joined.push_str(&s);
            }
            assert_eq!(joined, format!("{text}\n末\n"));
        }
    }
}
