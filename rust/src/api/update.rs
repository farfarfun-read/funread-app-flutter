use serde::Deserialize;

#[derive(Deserialize)]
struct Asset {
    name: String,
    state: Option<String>,
    content_type: Option<String>,
    browser_download_url: String,
}

fn blank(text: &str) -> bool {
    text.encode_utf16().all(crate::codec::kotlin_space)
}

fn android_case(text: &str) -> String {
    // Additional Unicode characters equal to ASCII under Char.equals(ignoreCase).
    text.chars()
        .map(|c| match c {
            'ı' | 'İ' => 'i',
            'ſ' => 's',
            'K' => 'k',
            _ => c.to_ascii_lowercase(),
        })
        .collect()
}

impl Asset {
    fn variant(&self, beta: bool) -> Option<&'static str> {
        let state = self.state.as_deref().unwrap_or_default();
        if (!blank(state) && !state.eq_ignore_ascii_case("uploaded"))
            || blank(&self.browser_download_url)
        {
            return None;
        }
        let mime = self.content_type.as_deref().unwrap_or_default();
        if android_case(mime) != "application/vnd.android.package-archive"
            && !android_case(&self.name).ends_with(".apk")
        {
            return None;
        }
        Some(if beta && self.name.contains("releaseA") {
            "BETA_RELEASEA"
        } else if beta && self.name.contains("release") {
            "BETA_RELEASE"
        } else {
            "OFFICIAL"
        })
    }
}

pub(crate) fn assets(input: &[u8]) -> serde_json::Result<String> {
    let (beta, assets): (bool, Vec<Asset>) = serde_json::from_slice(input)?;
    let variants: Vec<_> = assets.iter().map(|asset| asset.variant(beta)).collect();
    serde_json::to_string(&variants)
}

fn trim(s: &str) -> &str {
    s.trim_matches(|c: char| crate::codec::kotlin_space(c as u16))
}

fn debug_prefix(s: &str) -> Option<&str> {
    let (prefix, suffix) = s.split_at_checked(s.len().checked_sub(5)?)?;
    suffix.eq_ignore_ascii_case("debug").then_some(prefix)
}

fn normalize(s: &str) -> &str {
    let s = trim(s);
    let s = s.strip_prefix('v').unwrap_or(s);
    let s = s.strip_prefix('V').unwrap_or(s);
    trim(match debug_prefix(s) {
        Some(prefix) => prefix.strip_suffix(['.', '_', '-']).unwrap_or(prefix),
        None => s,
    })
}

fn date_stamp(core: &str) -> bool {
    let mut parts = core.split('.');
    let major = parts.next().and_then(|s| s.parse::<i64>().ok());
    let year = parts.next().and_then(|s| s.parse::<i64>().ok());
    let stamp = parts.next().unwrap_or_default();
    major == Some(1)
        && matches!(year, Some(20..=99))
        && stamp.len() == 6
        && stamp.bytes().all(|b| b.is_ascii_digit())
        && parts.next().is_none()
}

fn compare(a: &str, b: &str) -> i32 {
    let mut left = a.split(['.', '-', '_']);
    let mut right = b.split(['.', '-', '_']);
    loop {
        let pair = (left.next(), right.next());
        if pair == (None, None) {
            return 0;
        }
        let a = pair.0.unwrap_or("0");
        let b = pair.1.unwrap_or("0");
        let diff = match (a.parse::<i64>(), b.parse::<i64>()) {
            (Ok(x), Ok(y)) => x.cmp(&y) as i32,
            // String.compareTo returns the first differing code unit or length difference.
            _ => a
                .bytes()
                .zip(b.bytes())
                .find(|(x, y)| x != y)
                .map_or(a.len() as i32 - b.len() as i32, |(x, y)| {
                    x as i32 - y as i32
                }),
        };
        if diff != 0 {
            return diff;
        }
    }
}

fn newer(remote: &str, local: &str) -> bool {
    let remote = trim(remote);
    let local = trim(local);
    if remote.is_empty() || local.is_empty() {
        return !remote.is_empty();
    }
    let a = normalize(remote);
    let b = normalize(local);
    if date_stamp(b) && !date_stamp(a) {
        return true;
    }
    let diff = compare(a, b);
    diff > 0 || (diff == 0 && debug_prefix(local).is_some() && debug_prefix(remote).is_none())
}

pub(crate) fn version(a: &str, b: &str, offer: bool) -> Option<i32> {
    // JVM digit recognition and UTF-16 ordering apply to non-ASCII tags.
    if !a.is_ascii() || !b.is_ascii() {
        return None;
    }
    Some(if offer {
        i32::from(newer(a, b))
    } else {
        compare(normalize(a), normalize(b))
    })
}

pub(crate) fn redirect_tag(location: &[u16]) -> &[u16] {
    let path = location.split(|&c| c == 63 || c == 35).next().unwrap();
    let mut parts = path
        .split(|&c| c == 47)
        .filter(|part| !part.iter().copied().all(crate::codec::kotlin_space));
    if parts.any(|part| part.iter().copied().eq("tag".encode_utf16())) {
        return parts.next().unwrap_or_default();
    }
    &[]
}

fn release_index(assets: &[Vec<u8>], supported: &[Vec<u8>]) -> usize {
    for abi in supported.iter().filter(|name| !name.is_empty()) {
        if let Some(index) = assets
            .iter()
            .position(|name| name.eq_ignore_ascii_case(abi))
        {
            return index;
        }
    }
    assets
        .iter()
        .position(|name| name == b"universal")
        .or_else(|| assets.iter().position(Vec::is_empty))
        .unwrap_or(0)
}

pub(crate) fn select(assets: &[Vec<u8>], supported: &[Vec<u8>]) -> Option<i32> {
    if assets.is_empty() || supported.iter().any(|abi| !abi.is_ascii()) {
        return None;
    }
    Some(release_index(assets, supported) as i32)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn preserve_release_positions_and_case_sensitive_beta_names() {
        let input = serde_json::json!([true, [
            {"name":"releaseA.APK", "browser_download_url":"x", "state":"UPLOADED"},
            {"name":"release.apk", "browser_download_url":"x", "state":"draft"},
            {"name":"release", "browser_download_url":"x", "content_type":"application/vnd.android.package-archive"},
            {"name":"Release.apk", "browser_download_url":"x"},
            {"name":"release.apk", "browser_download_url":"　"}
        ]]);
        let result = assets(&serde_json::to_vec(&input).unwrap()).unwrap();
        assert_eq!(
            result,
            r#"["BETA_RELEASEA",null,"BETA_RELEASE","OFFICIAL",null]"#
        );
    }

    #[test]
    fn redirect_keeps_the_tag_verbatim() {
        let text: Vec<_> = "/tag// /雪😀%20/?q=x".encode_utf16().collect();
        assert_eq!(String::from_utf16_lossy(redirect_tag(&text)), "雪😀%20");
    }

    #[test]
    fn asset_priority_respects_device_order_then_universal_then_untagged() {
        let assets = [b"x86".to_vec(), vec![], b"universal".to_vec()];
        assert_eq!(release_index(&assets, &[b"X86".to_vec()]), 0);
        assert_eq!(release_index(&assets, &[]), 2);
        assert_eq!(release_index(&assets[..2], &[vec![]]), 1);
        assert_eq!(release_index(&assets[..1], &[]), 0);
    }

    #[test]
    fn version_segments_and_offer_policy_are_distinct() {
        assert_eq!(version("１.３", "1", false), None);
        assert_eq!(version("v2", "1", true), Some(1));
        assert_eq!(select(&[], &[]), None);
        assert_eq!(compare("1.10", "1.2.0"), 1);
        assert_eq!(compare("1.2", "1_02-0"), 0);
        assert_eq!(compare("1.beta", "1.rc"), -16);
        assert_eq!(compare("9223372036854775808", "99"), -7);
        assert_eq!(normalize(" vV1.2.3_DeBuG "), "1.2.3");
        assert!(newer("v1.3.1", "1.26.112912"));
        assert!(newer("1.3.1", "1.3.1-debug"));
        assert!(!newer("1.26.112910", "1.26.112912"));
        assert!(!newer("  ", ""));
    }
}
