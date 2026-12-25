pub(crate) mod aloud;
pub(crate) mod auto_page;
pub(crate) mod backup;
mod bookmarks;
pub(crate) mod books;
pub(crate) mod chapters;
pub(crate) mod complete;
pub(crate) mod content;
pub(crate) mod epub;
mod favorites;
pub(crate) mod font;
pub(crate) mod html;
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
pub(crate) mod progress;
pub(crate) mod reader_settings;
mod records;
pub(crate) mod reflow;
pub(crate) mod rules;
pub(crate) mod search;
mod segment;
pub(crate) mod selection;
pub(crate) mod shelf;
pub(crate) mod sources;
pub(crate) mod tap;
pub(crate) mod text_file;
pub(crate) mod theme;
pub(crate) mod typography;
pub(crate) mod update;
pub(crate) mod web;

use crate::{codec, color};

pub(crate) fn json(operation: u32, bytes: &[u8]) -> Option<String> {
    match operation {
        0 => records::page(bytes),
        1 => bookmarks::sections(bytes),
        2 => bookmarks::markdown(bytes),
        3 => favorites::groups(bytes),
        4 => favorites::edit(bytes),
        5 => bookmarks::book_markdown(bytes),
        6 => update::assets(bytes),
        7 => manga::tones(bytes),
        8 => return keyboard::edit(bytes),
        _ => return None,
    }
    .ok()
}

pub(crate) fn light_theme(argb: u32) -> bool {
    let [_, r, g, b] = argb.to_be_bytes();
    color::luminance(r, g, b) >= 0.5
}

#[derive(serde::Deserialize, serde::Serialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
pub(crate) struct BookProgress {
    pub name: String,
    pub author: String,
    pub dur_chapter_index: i32,
    pub dur_chapter_pos: i32,
    pub dur_chapter_time: i64,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub dur_chapter_title: Option<String>,
}

impl BookProgress {
    pub fn decode(json: &str) -> Option<Self> {
        if !json.trim_start().starts_with('{') {
            return None;
        }
        serde_json::from_str(json).ok()
    }

    pub fn upload_json(&self, sorted: bool) -> Option<String> {
        codec::pretty_json(self, sorted).ok()
    }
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
