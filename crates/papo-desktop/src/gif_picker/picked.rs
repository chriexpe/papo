//! A GIF the GIF tab offers (`docs/design.md` §16.3, §16.4): GIPHY's, or the account's own copy
//! of one saved from a conversation, and the account's library as Favorites and Recent shelve
//! them, the two kinds mixed in the library's order. GIPHY's pages (Trending, a search) hold
//! only GIPHY's.

use papo_sdk::{ExpressionSnapshot, Gif, LibraryGif, OwnedGif};

use crate::favorite_gifs::FavoriteGif;

/// One GIF on a shelf.
#[derive(Clone, Debug, PartialEq, Eq)]
pub(crate) enum PickedGif {
    /// GIPHY's: picking it sends its link.
    Provider(Gif),
    /// The account's own copy: picking it sends the copy as an attachment.
    Owned(OwnedGif),
}

impl PickedGif {
    /// Its title, as the tile's spoken name.
    pub(crate) fn title(&self) -> &str {
        match self {
            PickedGif::Provider(gif) => &gif.title,
            PickedGif::Owned(gif) => &gif.title,
        }
    }

    /// Its widths and heights in pixels, the one its tile draws first; zero where unknown.
    pub(crate) fn sizes(&self) -> [(u32, u32); 2] {
        match self {
            PickedGif::Provider(gif) => [
                (gif.preview_width, gif.preview_height),
                (gif.width, gif.height),
            ],
            PickedGif::Owned(gif) => [(gif.width, gif.height); 2],
        }
    }

    /// Its identity, unique among a shelf's kinds of GIF (GIPHY may repeat one across pages).
    pub(crate) fn id(&self) -> String {
        match self {
            PickedGif::Provider(gif) => gif.id.clone(),
            PickedGif::Owned(gif) => format!("owned-{}", gif.id),
        }
    }

    /// The favorite its star stands for.
    pub(crate) fn favorite(&self) -> FavoriteGif {
        match self {
            PickedGif::Provider(gif) => FavoriteGif::Provider(gif.clone()),
            PickedGif::Owned(gif) => FavoriteGif::Owned(gif.id),
        }
    }
}

/// The account's `library` as Favorites and Recent shelve them: GIPHY's GIFs and the account's
/// own copies mixed, Favorites newest favorite first, Recent the most recently sent first.
pub(crate) fn shelves(library: ExpressionSnapshot) -> (Vec<PickedGif>, Vec<PickedGif>) {
    let picked = |gif: LibraryGif| match gif {
        LibraryGif::Provider(gif) => PickedGif::Provider(gif),
        LibraryGif::Owned(gif) => PickedGif::Owned(gif),
    };
    let favorites = library.favorites.into_iter().map(picked).collect();
    let recent = library.recents.into_iter().map(picked).collect();
    (favorites, recent)
}

#[cfg(test)]
mod tests {
    use papo_sdk::{ExpressionSnapshot, Gif, LibraryGif, OwnedGif, Uuid};

    use super::{PickedGif, shelves};

    fn giphy(id: &str) -> Gif {
        Gif {
            id: id.to_owned(),
            ..Gif::default()
        }
    }

    fn owned(n: u128) -> OwnedGif {
        OwnedGif {
            id: Uuid::from_u128(n),
            title: format!("klipy-{n}.gif"),
            size_bytes: 35,
            width: 1,
            height: 1,
            animated: false,
        }
    }

    #[test]
    fn favorites_and_recent_mix_giphys_and_own_copies_in_the_librarys_order() {
        let library = ExpressionSnapshot {
            favorites: vec![
                LibraryGif::Owned(owned(2)),
                LibraryGif::Provider(giphy("new")),
                LibraryGif::Owned(owned(1)),
                LibraryGif::Provider(giphy("old")),
            ],
            recents: vec![
                LibraryGif::Owned(owned(1)),
                LibraryGif::Provider(giphy("sent")),
                LibraryGif::Owned(owned(2)),
            ],
            ..ExpressionSnapshot::default()
        };
        let (favorites, recent) = shelves(library);
        assert_eq!(
            favorites,
            [
                PickedGif::Owned(owned(2)),
                PickedGif::Provider(giphy("new")),
                PickedGif::Owned(owned(1)),
                PickedGif::Provider(giphy("old")),
            ],
            "newest favorite first, whatever its kind"
        );
        assert_eq!(
            recent,
            [
                PickedGif::Owned(owned(1)),
                PickedGif::Provider(giphy("sent")),
                PickedGif::Owned(owned(2)),
            ]
        );
    }
}
