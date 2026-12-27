pub(crate) mod aloud;
pub(crate) mod archive;
pub(crate) mod auto_page;
pub(crate) mod backup;
mod bookmarks;
pub(crate) mod books;
pub(crate) mod cache;
pub(crate) mod chapters;
pub(crate) mod chinese;
pub(crate) mod complete;
pub(crate) mod content;
pub(crate) mod database;
mod dav;
pub(crate) mod epub;
pub(crate) mod epub_read;
pub(crate) mod epub_write;
mod favorites;
mod feeds;
pub(crate) mod font;
pub(crate) mod html;
mod html4;
pub(crate) mod images;
pub(crate) mod imports;
mod keyboard;
pub(crate) mod maintenance;
pub(crate) mod manga;
pub(crate) mod mobi;
pub(crate) mod network;
pub(crate) mod page_keys;
pub(crate) mod page_motion;
pub(crate) mod pages;
pub(crate) mod pagination;
pub(crate) mod paragraph;
pub(crate) mod preferences;
pub(crate) mod progress;
#[cfg(any(test, target_os = "android"))]
pub(crate) mod raster;
pub(crate) mod rate;
pub(crate) mod reader_settings;
pub(crate) mod records;
pub(crate) mod reflow;
pub(crate) mod rule_json;
pub(crate) mod rules;
mod script;
pub(crate) mod search;
mod segment;
pub(crate) mod selection;
pub(crate) mod shelf;
mod source_draft;
pub(crate) mod sources;
pub(crate) mod svg;
pub(crate) mod tap;
pub(crate) mod text_file;
pub(crate) mod theme;
pub(crate) mod typography;
pub(crate) mod umd;
pub(crate) mod update;
pub(crate) mod web;

use crate::{codec, color};

pub(crate) fn json(operation: u32, bytes: &[u8]) -> Option<String> {
    match operation {
        #[cfg(not(target_os = "android"))]
        0 => records::page(bytes),
        #[cfg(not(target_os = "android"))]
        1 => bookmarks::sections(bytes),
        2 => bookmarks::markdown(bytes),
        #[cfg(not(target_os = "android"))]
        3 => favorites::groups(bytes),
        4 => favorites::edit(bytes),
        5 => bookmarks::book_markdown(bytes),
        6 => update::assets(bytes),
        7 => manga::tones(bytes),
        19 => manga::footer(bytes),
        20 => return manga::matrix(bytes),
        21 => manga::presentation(bytes),
        23 => return pages::measured_pages(bytes),
        24 => return feeds::parse(bytes),
        38 => {
            let (text, mode): (String, i32) = serde_json::from_slice(bytes).ok()?;
            let tokens = rules::split_rule(&text.encode_utf16().collect::<Vec<_>>(), mode, false);
            let parts: Vec<_> = tokens.iter().map(|s| String::from_utf16_lossy(s)).collect();
            serde_json::to_string(&parts)
        }
        37 => {
            use base64::{Engine, engine::general_purpose::STANDARD};
            let input: String = serde_json::from_slice(bytes).ok()?;
            if input.len() > 24 << 20 {
                return None;
            }
            let svg = svg::Svg::parse(&STANDARD.decode(input).ok()?)?;
            let [w, h] = svg.target(2048, 2048)?;
            let mut pixels = vec![0u8; (w * h * 4) as usize];
            svg.render(&mut pixels, w as u32, h as u32)?;
            serde_json::to_string(&(w, h, STANDARD.encode(pixels)))
        }
        35 => return chinese::render(bytes),
        36 => {
            let (x, y, width, height, actions, playing): (f32, f32, f32, f32, [i32; 9], bool) =
                serde_json::from_slice(bytes).ok()?;
            serde_json::to_string(&tap::action(
                tap::tap_zone(x, y, width, height, false),
                &actions,
                playing,
            ))
        }
        33 => {
            let keys: Vec<String> = serde_json::from_slice(bytes).ok()?;
            serde_json::to_string(imports::import_kind(
                keys.into_iter().map(|s| Some(s.into_bytes())),
            )?)
        }
        31 => {
            let (name, author): (String, String) = serde_json::from_slice(bytes).ok()?;
            let path = progress::file_name(
                &name.encode_utf16().collect::<Vec<_>>(),
                &author.encode_utf16().collect::<Vec<_>>(),
            );
            serde_json::to_string(&String::from_utf16(&path).ok()?)
        }
        29 => return Some(script::execute(bytes)),
        30 => return script::parts(bytes),
        27 => return aloud::utterances(bytes),
        28 => {
            let [mode, index, count, draw]: [i32; 4] = serde_json::from_slice(bytes).ok()?;
            serde_json::to_string(&(
                aloud::next_audio_mode(mode),
                aloud::next_audio(mode, index, count, draw),
            ))
        }
        26 => return manga::chapter(bytes),
        25 => return feeds::decode(bytes),
        10 => return source_draft::edit(bytes),
        12 => return dav::listing(bytes),
        13 => return rule_json::editor_data(bytes),
        16 => return rule_json::clipboard(bytes),
        18 => return rule_json::replacement_clipboard(bytes),
        17 => serde_json::to_string(&tap::CELLS),
        15 => return sources::drag(bytes),
        _ => return None,
    }
    .ok()
}

pub(crate) fn light_theme(argb: u32) -> bool {
    let [_, r, g, b] = argb.to_be_bytes();
    color::luminance(r, g, b) >= 0.5
}

pub(crate) fn web_dav_root(url: &[u16], directory: &[u16]) -> Vec<u16> {
    let mut root = codec::trim_utf16(url).to_vec();
    if root.is_empty() {
        root.extend("https://dav.jianguoyun.com/dav/".encode_utf16());
    }
    let slash = u16::from(b'/');
    if root.last() != Some(&slash) {
        root.push(slash);
    }
    // Existing installations can have a directory with its own leading or trailing slash.
    let directory = codec::trim_utf16(directory);
    if !directory.is_empty() {
        root.extend_from_slice(directory);
        root.push(slash);
    }
    root
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn invalid_requests_never_produce_a_partial_result() {
        assert!(json(6, b"[]").is_none());
        for operation in 0..=5 {
            assert!(json(operation, b"{").is_none());
        }
    }

    #[test]
    fn default_root_and_explicit_slashes_match_existing_installations() {
        let root = |url: &str, dir: &str| {
            let url = url.encode_utf16().collect::<Vec<_>>();
            let dir = dir.encode_utf16().collect::<Vec<_>>();
            String::from_utf16(&web_dav_root(&url, &dir)).unwrap()
        };
        assert_eq!(root(" ", ""), "https://dav.jianguoyun.com/dav/");
        assert_eq!(root(" https://a ", " /雪/ "), "https://a//雪//");
    }
}
