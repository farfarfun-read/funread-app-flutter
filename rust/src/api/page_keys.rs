pub(crate) fn matches(keys: &[u8], code: i32) -> bool {
    let expected = code.to_string();
    code != 0 && keys.split(|&b| b == b',').any(|s| s == expected.as_bytes())
}

#[derive(Clone, Copy, Default)]
pub(crate) struct KeyEvent {
    pub code: i32,
    pub prev: bool,
    pub next: bool,
    pub volume: bool,
    pub playing: bool,
    pub during_playback: bool,
    pub release: bool,
    pub repeat: bool,
    pub immediate: bool,
    pub manga: bool,
}

// Signed 1/2 turn immediately/after debounce. 3 consumes a repeat, 4 ends a volume turn.
pub(crate) fn action(event: KeyEvent) -> i32 {
    let scroll = match event.code {
        24 => -1,
        25 => 1,
        _ => 0,
    };
    if event.manga {
        return if event.release { 0 } else { scroll };
    }
    let volume = scroll != 0 && event.volume && (!event.playing || event.during_playback);
    if event.release {
        return if volume { 4 } else { 0 };
    }
    let direction = match event.code {
        _ if event.prev => -1,
        _ if event.next => 1,
        _ if volume => scroll,
        92 => -1,
        93 | 62 => 1,
        _ => return 0,
    };
    if event.immediate {
        direction
    } else if event.repeat {
        3
    } else {
        direction * 2
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn playback_only_blocks_default_text_volume_turns() {
        assert!(matches(b"92,24", 24));
        assert!(!matches(b"024, 24", 24));
        assert!(!matches(b"0", 0));
        let mut event = KeyEvent {
            code: 24,
            volume: true,
            playing: true,
            ..Default::default()
        };
        assert_eq!(action(event), 0);
        event.next = true;
        assert_eq!(action(event), 2);
        event.manga = true;
        assert_eq!(action(event), -1);
        event.release = true;
        assert_eq!(action(event), 0);
    }
}
