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

fn tag_core(tag: &[u16]) -> &[u16] {
    let tag = crate::codec::trim_utf16(tag);
    let tag = tag.strip_prefix(&[b'v' as u16]).unwrap_or(tag);
    tag.strip_prefix(&[b'V' as u16]).unwrap_or(tag)
}

pub(crate) fn release_name<'a>(tag: &'a [u16], file: &'a [u16]) -> &'a [u16] {
    let version = tag_core(tag);
    if version.iter().copied().all(crate::codec::kotlin_space) {
        let file = file.strip_suffix(&[46, 97, 112, 107]).unwrap_or(file);
        return file
            .split(|&c| c == 95)
            .nth(2)
            .filter(|part| !part.iter().copied().all(crate::codec::kotlin_space))
            .unwrap_or_default();
    }
    version
}

fn debug_prefix(tag: &[u16]) -> Option<&[u16]> {
    let (prefix, suffix) = tag.split_at(tag.len().checked_sub(5)?);
    suffix
        .iter()
        .zip(b"debug")
        .all(|(&c, b)| u8::try_from(c).is_ok_and(|byte| byte.eq_ignore_ascii_case(b)))
        .then_some(prefix)
}

fn normalize(tag: &[u16]) -> std::borrow::Cow<'_, [u16]> {
    let tag = tag_core(tag);
    // '$' matches before a final NEL. Kotlin trim leaves that terminator in place.
    let body = tag.strip_suffix(&[0x85]).unwrap_or(tag);
    let prefix = match debug_prefix(body) {
        Some([prefix @ .., 46 | 95 | 45]) => prefix,
        Some(prefix) => prefix,
        None => return crate::codec::trim_utf16(tag).into(),
    };
    if body.len() != tag.len() {
        let mut normalized = prefix.to_vec();
        normalized.push(0x85);
        return crate::codec::trim_utf16(&normalized).to_vec().into();
    }
    crate::codec::trim_utf16(prefix).into()
}

fn number(segment: &[u16], digit: &mut impl FnMut(u16) -> i32) -> Option<i64> {
    let digits = segment.strip_prefix(&[43]).unwrap_or(segment);
    if digits.is_empty() {
        return None;
    }
    digits.iter().try_fold(0i64, |value, &unit| {
        let d = digit(unit);
        if d < 0 {
            return None;
        }
        value.checked_mul(10)?.checked_add(i64::from(d))
    })
}

fn date_stamp(core: &[u16], digit: &mut impl FnMut(u16) -> i32) -> bool {
    let mut parts = core.split(|&c| c == 46);
    let major = parts.next().and_then(|s| number(s, digit));
    let year = parts.next().and_then(|s| number(s, digit));
    let stamp = parts.next().unwrap_or_default();
    major == Some(1)
        && matches!(year, Some(20..=99))
        && stamp.len() == 6
        && stamp.iter().all(|&c| digit(c) >= 0)
        && parts.next().is_none()
}

fn compare(a: &[u16], b: &[u16], digit: &mut impl FnMut(u16) -> i32) -> i32 {
    let separator = |c: &u16| matches!(c, 46 | 45 | 95);
    let mut left = a.split(separator);
    let mut right = b.split(separator);
    loop {
        let pair = (left.next(), right.next());
        if pair == (None, None) {
            return 0;
        }
        let a = pair.0.unwrap_or(&[48]);
        let b = pair.1.unwrap_or(&[48]);
        let diff = match (number(a, digit), number(b, digit)) {
            (Some(x), Some(y)) => x.cmp(&y) as i32,
            // String.compareTo returns the first differing UTF-16 unit or length difference.
            _ => a
                .iter()
                .zip(b)
                .find(|(x, y)| x != y)
                .map_or(a.len() as i32 - b.len() as i32, |(&x, &y)| {
                    i32::from(x) - i32::from(y)
                }),
        };
        if diff != 0 {
            return diff;
        }
    }
}

pub(crate) fn version(
    remote: &[u16],
    local: &[u16],
    offer: bool,
    mut platform_digit: impl FnMut(u16) -> i32,
) -> i32 {
    let mut digit = |unit: u16| match unit {
        48..=57 => i32::from(unit) - 48,
        0..=127 => -1,
        _ => platform_digit(unit),
    };
    let remote = crate::codec::trim_utf16(remote);
    let local = crate::codec::trim_utf16(local);
    if offer && (remote.is_empty() || local.is_empty()) {
        return i32::from(!remote.is_empty());
    }
    let a = normalize(remote);
    let b = normalize(local);
    if offer && date_stamp(&b, &mut digit) && !date_stamp(&a, &mut digit) {
        return 1;
    }
    let diff = compare(&a, &b, &mut digit);
    if !offer {
        return diff;
    }
    i32::from(
        diff > 0 || (diff == 0 && debug_prefix(local).is_some() && debug_prefix(remote).is_none()),
    )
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

const ABIS: [&str; 5] = ["arm64-v8a", "armeabi-v7a", "x86_64", "x86", "universal"];

pub(crate) fn official_order(variants: &[Vec<u8>], created: &[i64]) -> Vec<i32> {
    let mut order: Vec<_> = variants
        .iter()
        .zip(created)
        .enumerate()
        .filter_map(|(i, (variant, _))| (variant == b"OFFICIAL").then_some(i as i32))
        .collect();
    order.sort_by_key(|&i| std::cmp::Reverse(created[i as usize]));
    order
}

pub(crate) fn release_abi(name: &[u16]) -> Option<&'static str> {
    let lower = android_case(&String::from_utf16_lossy(name));
    ABIS.into_iter().find(|&abi| lower.contains(abi))
}

fn device_abis(supported: &[Vec<u8>]) -> impl Iterator<Item = String> {
    // JNI modified UTF-8 differs for NUL and surrogate pairs, neither can match an ABI.
    supported
        .iter()
        .filter_map(|name| std::str::from_utf8(name).ok())
        .filter(|name| !name.is_empty())
        .map(android_case)
}

pub(crate) fn preferred_abi(supported: &[Vec<u8>]) -> &'static str {
    for abi in device_abis(supported) {
        if let Some(&name) = ABIS[..2].iter().find(|&&name| name == abi) {
            return name;
        }
    }
    "universal"
}

pub(crate) fn select(assets: &[Vec<u8>], supported: &[Vec<u8>]) -> Option<i32> {
    if assets.is_empty() {
        return None;
    }
    for abi in device_abis(supported) {
        if let Some(index) = assets
            .iter()
            .position(|name| name.eq_ignore_ascii_case(abi.as_bytes()))
        {
            return Some(index as i32);
        }
    }
    let index = assets
        .iter()
        .position(|name| name == b"universal")
        .or_else(|| assets.iter().position(Vec::is_empty))
        .unwrap_or(0);
    Some(index as i32)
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
    fn official_packages_keep_input_order_for_identical_dates() {
        let mut variants = vec![b"OFFICIAL".to_vec(); 4];
        variants[1] = b"BETA_RELEASE".to_vec();
        assert_eq!(
            official_order(&variants, &[i64::MIN, i64::MAX, 5, 5]),
            [2, 3, 0]
        );
    }

    #[test]
    fn asset_priority_respects_device_order_then_universal_then_untagged() {
        let assets = [b"x86".to_vec(), vec![], b"universal".to_vec()];
        assert_eq!(select(&assets, &[b"X86".to_vec()]), Some(0));
        assert_eq!(select(&assets, &[]), Some(2));
        assert_eq!(select(&assets[..2], &[vec![]]), Some(1));
        assert_eq!(select(&assets[..1], &[]), Some(0));
        assert_eq!(select(&[], &[]), None);
        let arm = "ARMEABİ-V7A".as_bytes().to_vec();
        assert_eq!(preferred_abi(&[b"x86".to_vec(), arm]), "armeabi-v7a");
        assert_eq!(preferred_abi(&[b"x86".to_vec()]), "universal");
        let name = "app_x86_64.apk".encode_utf16().collect::<Vec<_>>();
        assert_eq!(release_abi(&name), Some("x86_64"));
    }

    #[test]
    fn version_segments_and_offer_policy_are_distinct() {
        let units = |s: &str| s.encode_utf16().collect::<Vec<_>>();
        let check = |a: &str, b: &str, offer| version(&units(a), &units(b), offer, |_| -1);
        assert_eq!(check("v2", "1", true), 1);
        assert_eq!(check("1.10", "1.2.0", false), 1);
        assert_eq!(check("1.2", "1_02-0", false), 0);
        assert_eq!(check("1.beta", "1.rc", false), -16);
        assert_eq!(check("9223372036854775808", "99", false), -7);
        assert_eq!(check(" vV1.2.3_DeBuG ", "1.2.3", false), 0);
        assert_eq!(check("v1.3.1", "1.26.112912", true), 1);
        assert_eq!(check("1.3.1", "1.3.1-debug", true), 1);
        assert_eq!(check("1.26.112910", "1.26.112912", true), 0);
        assert_eq!(check("  ", "", true), 0);
        assert_eq!(version(&[0xd800], &[0xe000], false, |_| -1), -2048);
        let full = units("１.３");
        assert_eq!(
            version(&full, &units("1.3"), false, |c| i32::from(c) - 0xff10),
            0
        );
        assert_eq!(version(&full, &units("1.3"), false, |_| -1), 0xff10 - 48);
    }
}
