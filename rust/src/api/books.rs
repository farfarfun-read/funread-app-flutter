const TEXT: i32 = 8;
const AUDIO: i32 = 32;
const IMAGE: i32 = 64;
const WEB_FILE: i32 = 128;
const LOCAL: i32 = 256;

fn media(selection: i32) -> i32 {
    match selection {
        1 => AUDIO,
        2 => IMAGE,
        _ => TEXT,
    }
}

pub(crate) fn source_type(kind: i32, restore: bool) -> i32 {
    match kind {
        3 if restore => WEB_FILE,
        3 => WEB_FILE | TEXT,
        _ => media(kind),
    }
}

pub(crate) fn edit(current: i32, local: bool, selection: i32) -> i32 {
    let retained = current & !(TEXT | AUDIO | IMAGE | LOCAL);
    retained | media(selection) | if local { LOCAL } else { 0 }
}

pub(crate) fn restore(kind: i32, local: bool) -> i32 {
    if kind >= TEXT {
        return kind;
    }
    source_type(kind, true) | if local { LOCAL } else { 0 }
}

pub(crate) fn reader(kind: i32, manga: bool) -> i32 {
    if kind & AUDIO != 0 {
        1
    } else if manga && kind & IMAGE != 0 && kind & LOCAL == 0 {
        2
    } else {
        0
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn audio_takes_priority_and_local_images_use_the_text_reader() {
        assert_eq!(reader(AUDIO | IMAGE | LOCAL, true), 1);
        assert_eq!(reader(IMAGE | LOCAL, true), 0);
        assert_eq!(reader(IMAGE, false), 0);
        assert_eq!(reader(IMAGE | WEB_FILE, true), 2);
    }

    #[test]
    fn downloadable_sources_restore_without_the_text_flag() {
        assert_eq!(source_type(3, true), WEB_FILE);
        assert_eq!(source_type(3, false), WEB_FILE | TEXT);
        assert_eq!(edit(WEB_FILE | AUDIO, false, 3), WEB_FILE | TEXT);
        assert_eq!(edit(512 | IMAGE, true, 1), 512 | LOCAL | AUDIO);
    }
}
