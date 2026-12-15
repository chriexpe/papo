package io.github.chriexpe.papo.compose.composer

import io.github.chriexpe.papo.compose.ui.conversation.name

internal data class EmojiChoice(
    val value: String,
    val custom: Boolean = false,
    val name: String = value,
) {
    val key
        get() = "${if (custom) "c" else "u"}:$value"

    val token
        get() = if (custom) ":$name:" else value
}
