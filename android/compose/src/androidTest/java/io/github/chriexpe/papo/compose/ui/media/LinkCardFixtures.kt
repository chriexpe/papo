// Link cards shaped like the server's, one or more per kind, for `LinkCardRenders`. Pictures have
// no source here, so each shows its reserved box as while loading.
package io.github.chriexpe.papo.compose.ui.media

import com.papo.sdk.generated.FfiAttachmentKind
import com.papo.sdk.generated.FfiCardDetails
import com.papo.sdk.generated.FfiCardKind
import com.papo.sdk.generated.FfiCardPicture
import com.papo.sdk.generated.FfiCardQuote
import com.papo.sdk.generated.FfiCardState
import com.papo.sdk.generated.FfiCardVideo
import com.papo.sdk.generated.FfiGalleryPicture
import com.papo.sdk.generated.FfiLinkCardView
import com.papo.sdk.generated.FfiMediaSize
import com.papo.sdk.generated.FfiMediaSource
import com.papo.sdk.generated.FfiPageLink
import com.papo.sdk.generated.FfiRgb

internal const val LONG_TEXT =
    "Spent the weekend chasing a resize stutter in our desktop client. The cause was not the " +
        "renderer. It was a layout pass that measured every row in the list again on each " +
        "frame, including the ones far off screen.\n\nThree things fixed it. Measure once and " +
        "keep the height per row. Keep the anchor on a message, not on a pixel offset. Let " +
        "floating surfaces grow, and never the rows under them.\n\nThe numbers, the flame " +
        "graphs and the two commits that did most of the work are in the write-up: " +
        "https://nadia.example/resize"

private const val EMBED = "00000000-0000-4000-8000-000000000001"

private fun picture(width: Int, height: Int) =
    FfiCardPicture(
        FfiMediaSource.EmbedImage(EMBED, "r1"),
        FfiMediaSize.Exact(width.toUInt(), height.toUInt()),
        FfiAttachmentKind.IMAGE,
        "image/jpeg",
    )

private fun gallery(count: Int) =
    (1..count).map {
        FfiGalleryPicture(
            FfiCardPicture(
                FfiMediaSource.EmbedPicture(EMBED, "p$it"),
                FfiMediaSize.Exact(1200u, 800u),
                FfiAttachmentKind.IMAGE,
                "image/jpeg",
            ),
            altText = null,
        )
    }

private fun details(
    authorName: String? = null,
    authorHandle: String? = null,
    published: String? = null,
    quote: FfiCardQuote? = null,
    mediaFromQuote: Boolean = false,
    avatar: Boolean = authorName != null,
    community: String? = null,
    duration: UInt? = null,
    reading: UInt? = null,
    repository: String? = null,
    language: String? = null,
    stars: ULong? = null,
    license: String? = null,
    updated: String? = null,
    number: UInt? = null,
    state: FfiCardState? = null,
    comments: ULong? = null,
    labels: List<String> = emptyList(),
) =
    FfiCardDetails(
        authorName = authorName,
        authorHandle = authorHandle,
        avatar = if (avatar) FfiMediaSource.EmbedAvatar(EMBED, "r1") else null,
        publishedAt = published,
        truncated = false,
        quote = quote,
        mediaFromQuote = mediaFromQuote,
        community = community,
        durationSeconds = duration,
        readingMinutes = reading,
        repository = repository,
        language = language,
        stars = stars,
        license = license,
        updatedAt = updated,
        number = number,
        state = state,
        comments = comments,
        labels = labels,
    )

private fun card(
    kind: FfiCardKind,
    host: String,
    provider: String?,
    title: String? = null,
    description: String? = null,
    author: String? = null,
    details: FfiCardDetails = details(),
    pictures: List<FfiGalleryPicture> = emptyList(),
    rowPictures: Int = minOf(pictures.size, 4),
    picture: FfiCardPicture? = null,
    video: FfiCardVideo? = null,
    colour: FfiRgb? = null,
) =
    FfiLinkCardView(
        kind = kind,
        details = details,
        pictures = pictures,
        rowPictureCount = rowPictures.toULong(),
        bodyLines =
            when (kind) {
                FfiCardKind.POST -> 8u
                FfiCardKind.ARTICLE,
                FfiCardKind.COMMUNITY_POST -> 3u
                else -> 2u
            },
        quoteLines = 3u,
        embedId = "$kind-$title-${description?.length}-${pictures.size}",
        page = FfiPageLink("https://$host/item", host),
        colour = colour,
        provider = provider,
        author = author,
        title = title,
        description = description,
        fields = emptyList(),
        picture = picture,
        video = video,
        track = null,
        footer = null,
    )

internal fun post(
    text: String,
    pictures: Int,
    quote: Boolean = false,
    picturesFromQuote: Boolean = false,
) =
    card(
        FfiCardKind.POST,
        "chirp.example",
        "Chirp",
        description = text,
        details =
            details(
                authorName = "Nadia Okafor",
                authorHandle = "@nadia_builds",
                published = "2026-12-16T14:01:00-03:00",
                quote =
                    if (quote)
                        FfiCardQuote(
                            "Rafa Lima",
                            "@rafalima",
                            "Anyone else see the stutter when the member list is open? It is " +
                                "worse on the big servers, and worst right after a reconnect " +
                                "when every row arrives at once and the list measures them all.",
                            null,
                            false,
                        )
                    else null,
                mediaFromQuote = picturesFromQuote,
            ),
        pictures = gallery(pictures),
        colour = FfiRgb(53u, 86u, 143u),
    )

internal val community =
    card(
        FfiCardKind.COMMUNITY_POST,
        "commons.example",
        "Commons",
        title = "Moved my whole chat server to a single small box. Notes after a month.",
        description =
            "Memory stays under 300 MB with forty people online. The only real surprise was " +
                "media: thumbnails are cheap, but video previews want a second core. Full numbers " +
                "and my compose file inside, with the backup script I run every night.",
        author = "mira",
        details = details(community = "selfhosted", published = "2026-12-15T09:00:00Z"),
        pictures = gallery(5),
        rowPictures = 1,
    )

internal val repository =
    card(
        FfiCardKind.REPOSITORY,
        "depot.example",
        "Depot",
        title = "lumen/relay",
        description = "A small gateway that keeps chat sessions alive across reconnects.",
        details =
            details(
                repository = "lumen/relay",
                language = "Rust",
                stars = 1234u,
                license = "MIT",
                updated = "2026-12-13T10:00:00Z",
                avatar = true,
            ),
    )

/** A repository whose owner arrives as the card's thumbnail, without an author picture. */
internal val repositoryByThumbnail =
    card(
        FfiCardKind.REPOSITORY,
        "depot.example",
        "Depot",
        title = "lumen/relay",
        description = "A small gateway that keeps chat sessions alive across reconnects.",
        details = details(repository = "lumen/relay", language = "Rust"),
        picture = picture(400, 400),
    )

internal val quotedPictures =
    post(
        "Before and after, from the thread below.",
        pictures = 6,
        quote = true,
        picturesFromQuote = true,
    )

internal fun issue(state: FfiCardState, number: UInt, title: String, text: String? = null) =
    card(
        if (state == FfiCardState.MERGED || state == FfiCardState.DRAFT) FfiCardKind.PULL_REQUEST
        else FfiCardKind.ISSUE,
        "depot.example",
        "Depot",
        title = title,
        description = text,
        author = "yuki",
        details =
            details(
                repository = "lumen/relay",
                number = number,
                state = state,
                comments = if (text != null) 12u else 1u,
                labels = if (text != null) listOf("bug", "gateway") else emptyList(),
            ),
    )

internal val video =
    card(
        FfiCardKind.VIDEO,
        "reel.example",
        "Reel",
        title = "Measuring a list once: a walkthrough",
        description = "How the list keeps its rows still.",
        author = "Workshop Notes",
        details = details(duration = 768u),
        picture = picture(1280, 720),
        video = FfiCardVideo.Provider(null),
    )

internal val track =
    card(
        FfiCardKind.TRACK,
        "tune.example",
        "Tune",
        title = "Slow Tide",
        author = "Mira Vance",
        details = details(duration = 222u),
        picture = picture(300, 300),
    )

internal val article =
    card(
        FfiCardKind.ARTICLE,
        "ledger.example",
        "The Ledger",
        title = "Why small servers are having a moment",
        description =
            "People who ran everything in someone else's cloud are moving a few services home " +
                "again. The reasons are cost, control and the plain fun of it. We asked six of " +
                "them how it is going, and what they would do differently next time round.",
        details = details(reading = 6u),
        picture = picture(1200, 630),
    )

internal val generic =
    card(
        FfiCardKind.GENERIC,
        "aurora.example",
        "aurora.example",
        title = "Aurora: a tiny status page",
        description = "One binary, one file of config, and a page that tells people what is up.",
    )

internal val genericLong =
    card(
        FfiCardKind.GENERIC,
        "notes.example",
        "Notes",
        title = "A long description on today's card",
        description = LONG_TEXT,
    )
