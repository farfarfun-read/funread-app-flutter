use std::cmp::Ordering;

#[repr(i32)]
#[derive(Debug, PartialEq)]
pub(crate) enum Action {
    Ignore,
    Upload,
    Equal,
    Notify,
    Prompt,
    Apply,
}

pub(crate) fn decide(
    mode: i32,
    remote: Option<(i32, i32)>,
    local: (i32, i32),
    chapters: i32,
) -> Action {
    use Action::*;
    use Ordering::{Greater, Less};

    let order = remote.map(|position| position.cmp(&local));
    match (mode, order) {
        // Explicit sync may create a missing file. Read errors never reach this API.
        (0, None | Some(Less)) => Upload,
        (0, Some(Ordering::Equal)) => Equal,
        (0, Some(Greater)) => Notify,
        // Opening a book respects the simulated chapter limit. Batch sync uses the full book.
        (1, Some(Less)) => Prompt,
        (1, Some(Greater)) if remote.is_some_and(|(index, _)| index < chapters) => Apply,
        (2, Some(Greater)) => Apply,
        _ => Ignore,
    }
}

// The reader passes the TOC sentinel as its limit. Shelf downloads pass the last index.
pub(crate) fn prefetch_bounds(current: i32, limit: i32, ahead: i32, forward: bool) -> [i32; 2] {
    if forward {
        let end = current.wrapping_add(ahead).min(limit);
        [current.wrapping_add(2), end]
    } else {
        let end = current.wrapping_sub(ahead.min(5));
        [current.wrapping_sub(2), end]
    }
}

pub(crate) fn prefetch_action(index: i32, count: i32, downloaded: bool, failures: i32) -> i32 {
    if downloaded || failures >= 3 || index < 0 {
        0
    } else if index > count.wrapping_sub(1) {
        1
    } else {
        2
    }
}

#[cfg(test)]
mod tests {
    use super::Action::*;
    use super::{decide, prefetch_action, prefetch_bounds};

    #[test]
    fn prefetch_rechecks_retry_and_cache_state_at_the_toc_boundary() {
        assert_eq!(prefetch_bounds(8, 10, 7, true), [10, 10]);
        assert_eq!(prefetch_bounds(8, 10, 7, false), [6, 3]);
        assert_eq!(prefetch_action(10, 10, false, 2), 1);
        assert_eq!(prefetch_action(10, 10, false, 3), 0);
        assert_eq!(prefetch_action(9, 10, true, 0), 0);
        assert_eq!(prefetch_action(9, 10, false, 0), 2);
    }

    #[test]
    fn missing_and_hidden_progress_depend_on_sync_mode() {
        let local = (2, 3);
        let hidden = Some((3, 0));
        assert_eq!(decide(0, None, local, 3), Upload);
        assert_eq!(decide(1, None, local, 3), Ignore);
        assert_eq!(decide(2, None, local, 3), Ignore);
        assert_eq!(decide(0, hidden, local, 3), Notify);
        assert_eq!(decide(1, hidden, local, 3), Ignore);
        assert_eq!(decide(2, hidden, local, 3), Apply);
        assert_eq!(decide(3, hidden, local, 3), Ignore);
    }
}
