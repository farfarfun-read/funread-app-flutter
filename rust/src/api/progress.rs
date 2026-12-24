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

#[cfg(test)]
mod tests {
    use super::Action::*;
    use super::decide;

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
