package io.github.chriexpe.papo.compose.notifications

import android.content.Context
import android.content.Intent
import androidx.core.app.Person
import androidx.core.content.LocusIdCompat
import androidx.core.content.pm.ShortcutInfoCompat
import androidx.core.content.pm.ShortcutManagerCompat
import androidx.core.graphics.drawable.IconCompat

/**
 * The conversations Android knows by name: each one a message card was posted for gets a long-lived
 * shortcut, which puts its card in the shade's Conversations section (where it can be made a
 * priority conversation) and gives it its picture. Owns their publication and removal; the card
 * names its shortcut.
 */
internal object ConversationShortcuts {
    /**
     * Publishes the conversation [id] (the card's tag): [label] and [icon] as the shade shows them,
     * [opens] for a tap on the shortcut itself, and [person] for a direct message.
     */
    fun publish(
        context: Context,
        id: String,
        label: String,
        icon: IconCompat?,
        opens: Intent,
        person: Person?,
    ) {
        val shortcut =
            ShortcutInfoCompat.Builder(context, id)
                .setShortLabel(label)
                .setLongLived(true)
                .setLocusId(LocusIdCompat(id))
                .setIntent(opens.setAction(Intent.ACTION_VIEW))
                .apply {
                    icon?.let(::setIcon)
                    person?.let(::setPerson)
                }
                .build()
        // A refused shortcut (the launcher's limit) leaves the card as a plain one.
        runCatching { ShortcutManagerCompat.pushDynamicShortcut(context, shortcut) }
    }

    /** Removes the shortcuts whose id starts with [prefix]: one account's conversations. */
    fun forget(context: Context, prefix: String) {
        val ids =
            ShortcutManagerCompat.getShortcuts(
                    context,
                    ShortcutManagerCompat.FLAG_MATCH_DYNAMIC or
                        ShortcutManagerCompat.FLAG_MATCH_CACHED,
                )
                .map { it.id }
                .filter { it.startsWith(prefix) }
        if (ids.isNotEmpty()) ShortcutManagerCompat.removeLongLivedShortcuts(context, ids)
    }
}
