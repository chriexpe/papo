// The colours of an issue's or pull request's state on a link card (papo-link-cards-design §4.4):
// the ink of the state's pill word and icon, the pill's fill, and the card's rule, each from the
// state's base colour: `success` for Open, a violet at 300° for Merged, `danger` for Closed,
// `text.muted` for Draft. Fitted to the floors as the desktop fits them; which state a card is is
// the SDK's.

package io.github.chriexpe.papo.compose.design

/** The violet of a merged pull request: `danger`'s chroma and lightness at 300°. */
private const val MERGED_HUE = 300f
private const val MERGED_CHROMA = 0.11f

/** How much of the state's colour the pill's fill mixes into the message list, in OKLab. */
private const val PILL_FILL_SHARE = 0.16f

/** The contrast the pill's word and icon keep on the pill's fill. */
private const val INK_FLOOR = 4.5f

/** The contrast the card's rule keeps on the message list (`docs/design.md` §15.1). */
private const val RULE_FLOOR = 3f

/** How far the ink's lightness moves per step toward the text (as on the desktop). */
private const val INK_STEP = 0.01f

/** How far the rule's lightness moves per step, as the other fitted colours do. */
private const val RULE_STEP = 0.002f

/** One state's colours, ready to fit or draw. */
internal data class StateColours<C>(
    /** The pill's word and icon. */
    val ink: C,
    /** The pill behind them. */
    val fill: C,
    /** The card's 2 dp rule. */
    val rule: C,
)

/** The four states, each fitted on one palette. */
internal class CardStates(
    val open: StateColours<LinearColour>,
    val merged: StateColours<LinearColour>,
    val closed: StateColours<LinearColour>,
    val draft: StateColours<LinearColour>,
) {
    val all
        get() = listOf(open, merged, closed, draft)

    companion object {
        /**
         * Each state from its base colour, as the desktop fits it: the fill is the message list
         * (the first of [list]) mixed 16 % toward the base; the rule is the base moved toward the
         * text until it holds 3:1 on every surface of [list]; the word and icon are the base moved
         * toward the text in 0.01 steps (hue and chroma kept, in gamut) until they hold 4.5:1 on
         * the fill. A colour that already holds keeps its design value.
         */
        fun of(
            dark: Boolean,
            success: LinearColour,
            danger: LinearColour,
            muted: LinearColour,
            list: List<LinearColour>,
        ): CardStates {
            val merged = oklch(if (dark) 0.74f else 0.52f, MERGED_CHROMA, MERGED_HUE)
            fun fitted(base: LinearColour) = fit(base, dark, list)
            return CardStates(
                open = fitted(success),
                merged = fitted(merged),
                closed = fitted(danger),
                draft = fitted(muted),
            )
        }

        private fun fit(
            base: LinearColour,
            dark: Boolean,
            list: List<LinearColour>,
        ): StateColours<LinearColour> {
            val fill = mixOklab(list.first(), base, PILL_FILL_SHARE)
            val ink = towardText(base, dark, INK_STEP) { contrast(it, fill) >= INK_FLOOR }
            val rule =
                towardText(base, dark, RULE_STEP) { rule ->
                    list.all { contrast(rule, it) >= RULE_FLOOR }
                }
            return StateColours(ink, fill, rule)
        }

        /** [base] when it [holds], else its lightness moved toward the text until it does. */
        private fun towardText(
            base: LinearColour,
            dark: Boolean,
            step: Float,
            holds: (LinearColour) -> Boolean,
        ): LinearColour {
            if (holds(base)) return base
            val (lightness, chroma, hue) = base.toOklch()
            return reachFloor(lightness, chroma, hue, if (dark) step else -step, holds)
        }
    }
}
