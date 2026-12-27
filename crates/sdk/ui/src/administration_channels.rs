//! Existing desktop channel-move grouping, and what to ask of the backend to put a channel beside
//! another. Order and positions stay in the shared channel list.

use papo_sdk::{OperationError, Uuid, operations::records::ChangeChannelPositionRequest};

/// Categories move among categories; ordinary channels move among channels under the same parent.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub struct ChannelMoveGroup {
    /// Whether this group contains category rows.
    pub category: bool,
    /// Exact optional parent category identity.
    pub parent: Option<Uuid>,
}

/// Desktop's original sibling selector, expressed as an equality key for native lists.
#[must_use]
pub const fn channel_move_group(category: bool, parent: Option<Uuid>) -> ChannelMoveGroup {
    ChannelMoveGroup { category, parent }
}

/// What a move needs to know of a channel in the shared list.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct ChannelPlace {
    /// Channel identity.
    pub id: Uuid,
    /// Whether it is a category.
    pub category: bool,
    /// The category that it is in.
    pub parent: Option<Uuid>,
    /// Backend position, one-based and counted over all channels and categories.
    pub position: Option<i64>,
}

/// The channel or category beside which another one is put.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ChannelNeighbour {
    /// Right before this one in the order of the whole server.
    Before(Uuid),
    /// Right after this one in the order of the whole server.
    After(Uuid),
}

/// The request that puts `moved` beside `neighbour` and into the category `parent`, or into none.
/// `None` when it is there already. The category is named only when the move leaves its group, so
/// that a mere change of order never undoes somebody else's change of category.
///
/// The backend takes one place at a time: after another move, make the request from the list as it
/// is then.
/// # Errors
/// Returns `InvalidInput` for a channel that is not listed or has no position, a parent that is no
/// listed category, a category that would get a parent, and a channel beside itself.
pub fn channel_move(
    channels: &[ChannelPlace],
    moved: Uuid,
    parent: Option<Uuid>,
    neighbour: ChannelNeighbour,
) -> Result<Option<ChangeChannelPositionRequest>, OperationError> {
    let listed = |id: Uuid| channels.iter().find(|channel| channel.id == id);
    let moved = listed(moved).ok_or(OperationError::InvalidInput)?;
    let is_possible = match parent {
        Some(parent) => !moved.category && listed(parent).is_some_and(|parent| parent.category),
        None => true,
    };
    let (beside, is_after) = match neighbour {
        ChannelNeighbour::Before(id) => (id, false),
        ChannelNeighbour::After(id) => (id, true),
    };
    if !is_possible || beside == moved.id {
        return Err(OperationError::InvalidInput);
    }
    let position = |channel: &ChannelPlace| channel.position.ok_or(OperationError::InvalidInput);
    let from = position(moved)?;
    let beside = position(listed(beside).ok_or(OperationError::InvalidInput)?)?;
    // Whoever is behind the old place moves up by one once it is free.
    let to = match (from < beside, is_after) {
        (true, true) | (false, false) => beside,
        (true, false) => beside - 1,
        (false, true) => beside + 1,
    };
    let leaves_group = channel_move_group(moved.category, moved.parent)
        != channel_move_group(moved.category, parent);
    if to == from && !leaves_group {
        return Ok(None);
    }
    Ok(Some(ChangeChannelPositionRequest {
        old_position: from,
        new_position: to,
        parent_id: leaves_group.then(|| parent.map_or_else(String::new, |id| id.to_string())),
    }))
}

/// Desktop's initial role access preserves the read/send/voice access of an open channel.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
#[expect(
    clippy::struct_excessive_bools,
    reason = "four independent channel permission inputs"
)]
pub struct NewChannelRoleAccess {
    /// Initially readable.
    pub read: bool,
    /// Initially accepts messages.
    pub send: bool,
    /// Moderation is not initially granted.
    pub delete: bool,
    /// Initially accepts voice connections.
    pub voice: bool,
}

/// Existing desktop Add-role defaults. They remain tentative until a client submits them.
#[must_use]
pub const fn new_channel_role_access() -> NewChannelRoleAccess {
    NewChannelRoleAccess {
        read: true,
        send: true,
        delete: false,
        voice: true,
    }
}

#[cfg(test)]
mod tests {
    //! The places that a move asks for, on a synthetic server.

    use super::*;

    fn uuid(id: u8) -> Uuid {
        Uuid::from_u128(u128::from(id))
    }

    /// 1 and 2 without a category, the category 3 with 4 and 5 in it, and the empty category 6.
    fn channels() -> Vec<ChannelPlace> {
        [
            (1, false, None),
            (2, false, None),
            (3, true, None),
            (4, false, Some(3)),
            (5, false, Some(3)),
            (6, true, None),
        ]
        .map(|(id, category, parent)| ChannelPlace {
            id: uuid(id),
            category,
            parent: parent.map(uuid),
            position: Some(i64::from(id)),
        })
        .to_vec()
    }

    /// The channels in the order that the backend gives them when it carries the request out.
    fn order_after(channels: &[ChannelPlace], request: &ChangeChannelPositionRequest) -> Vec<Uuid> {
        let mut order: Vec<_> = channels.iter().map(|channel| channel.id).collect();
        let place = |position: i64| usize::try_from(position - 1).unwrap();
        let moved = order.remove(place(request.old_position));
        order.insert(place(request.new_position), moved);
        order
    }

    #[test]
    fn a_moved_channel_stands_right_beside_its_neighbour() {
        let channels = channels();
        for moved in 1..=6 {
            for beside in (1..=6).filter(|beside| *beside != moved) {
                for is_after in [false, true] {
                    let neighbour = if is_after {
                        ChannelNeighbour::After(uuid(beside))
                    } else {
                        ChannelNeighbour::Before(uuid(beside))
                    };
                    let mut expected: Vec<_> = channels
                        .iter()
                        .map(|channel| channel.id)
                        .filter(|id| *id != uuid(moved))
                        .collect();
                    let index = expected.iter().position(|id| *id == uuid(beside)).unwrap();
                    expected.insert(index + usize::from(is_after), uuid(moved));

                    let request = channel_move(&channels, uuid(moved), None, neighbour).unwrap();
                    let order = request.map_or_else(
                        || channels.iter().map(|channel| channel.id).collect(),
                        |request| order_after(&channels, &request),
                    );
                    assert_eq!(order, expected);
                }
            }
        }
    }

    #[test]
    fn only_a_move_out_of_its_group_names_the_category() {
        let channels = channels();
        let parent_id = |moved, parent: Option<u8>, beside| {
            let neighbour = ChannelNeighbour::After(uuid(beside));
            channel_move(&channels, uuid(moved), parent.map(uuid), neighbour)
                .unwrap()
                .unwrap()
                .parent_id
        };
        assert_eq!(parent_id(4, Some(3), 5), None);
        assert_eq!(parent_id(1, None, 2), None);
        assert_eq!(parent_id(3, None, 6), None);
        assert_eq!(parent_id(4, None, 2), Some(String::new()));
        assert_eq!(parent_id(1, Some(6), 6), Some(uuid(6).to_string()));
        // It stays in its place and changes the category alone.
        assert_eq!(parent_id(4, None, 3), Some(String::new()));
    }

    #[test]
    fn a_channel_that_is_there_already_asks_for_nothing() {
        let neighbour = ChannelNeighbour::After(uuid(4));
        let request = channel_move(&channels(), uuid(5), Some(uuid(3)), neighbour);
        assert!(matches!(request, Ok(None)));
    }

    #[test]
    fn an_impossible_move_is_refused() {
        let mut channels = channels();
        channels[1].position = None;
        for (moved, parent, beside) in [
            (9, None, 1),
            (1, None, 9),
            (1, None, 1),
            (1, None, 2),
            (2, None, 1),
            (1, Some(4), 4),
            (6, Some(3), 5),
        ] {
            let neighbour = ChannelNeighbour::Before(uuid(beside));
            let request = channel_move(&channels, uuid(moved), parent.map(uuid), neighbour);
            assert!(matches!(request, Err(OperationError::InvalidInput)));
        }
    }
}
