use crate::codec;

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
