package io.github.chriexpe.papo.compose.ui.conversation

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.mutableStateOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.performClick
import androidx.compose.ui.unit.dp
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test

class ConversationMarkersTest {
    @get:Rule val compose = createComposeRule()

    @Test
    fun halosAnchorToOuterScreenEdgesWithoutMovingRowsOrBlockingTouches() {
        val haloState =
            mutableStateOf(UnreadHaloState(top = 1f, bottom = 0.6f, remainingCatchUp = 8))
        val headerHeight = mutableStateOf(56)
        val composerHeight = mutableStateOf(64)
        var clicked: Int? = null
        lateinit var list: LazyListState

        compose.setContent {
            MaterialTheme {
                list = rememberLazyListState(initialFirstVisibleItemIndex = 4)
                Box(Modifier.size(320.dp, 420.dp).testTag("screen-root")) {
                    LazyColumn(
                        state = list,
                        reverseLayout = true,
                        contentPadding =
                            PaddingValues(
                                top = headerHeight.value.dp,
                                bottom = composerHeight.value.dp,
                            ),
                        modifier = Modifier.fillMaxSize().testTag("marker-test-list"),
                    ) {
                        items((0..20).toList(), key = { "row-$it" }) { n ->
                            Column(Modifier.fillMaxWidth()) {
                                if (n == 6) NewMessagesDivider()
                                Box(
                                    Modifier.fillMaxWidth()
                                        .height(64.dp)
                                        .testTag("row-$n")
                                        .clickable {
                                            clicked = n
                                        }
                                ) {
                                    Text("Message $n")
                                }
                            }
                        }
                    }
                    UnreadEdgeHalos(state = haloState.value, modifier = Modifier.fillMaxSize())
                    Box(
                        Modifier.align(Alignment.TopCenter)
                            .padding(top = 12.dp)
                            .fillMaxWidth()
                            .height(headerHeight.value.dp)
                            .testTag("floating-header")
                    )
                    Box(
                        Modifier.align(Alignment.BottomCenter)
                            .padding(bottom = 12.dp)
                            .fillMaxWidth()
                            .height(composerHeight.value.dp)
                            .testTag("floating-composer")
                    )
                }
            }
        }

        val rootBounds = compose.onNodeWithTag("screen-root").fetchSemanticsNode().boundsInRoot
        val topHaloBounds =
            compose
                .onNodeWithTag("unread-halo-top")
                .assertIsDisplayed()
                .fetchSemanticsNode()
                .boundsInRoot
        val bottomHaloBounds =
            compose
                .onNodeWithTag("unread-halo-bottom")
                .assertIsDisplayed()
                .fetchSemanticsNode()
                .boundsInRoot

        // Stationary inline "New messages" divider is visible alongside the catch-up halos.
        compose.onNodeWithTag("new-messages-divider").assertIsDisplayed()

        // Halos must originate from the actual outer screen edges, NOT inner header/composer edges.
        assertEquals(rootBounds.top, topHaloBounds.top, 1f)
        assertEquals(rootBounds.bottom, bottomHaloBounds.bottom, 1f)

        val boundsBefore =
            (5..7).associateWith {
                compose.onNodeWithTag("row-$it").fetchSemanticsNode().boundsInRoot
            }
        val index = list.firstVisibleItemIndex
        val offset = list.firstVisibleItemScrollOffset

        // Changing halo intensity independently must not shift message geometry or scroll position.
        compose.runOnIdle {
            haloState.value = UnreadHaloState(top = 0.4f, bottom = 0f, remainingCatchUp = 4)
        }
        compose.waitForIdle()
        compose.onNodeWithTag("unread-halo-top").assertIsDisplayed()
        compose.onNodeWithTag("unread-halo-bottom").assertDoesNotExist()
        assertEquals(index, list.firstVisibleItemIndex)
        assertEquals(offset, list.firstVisibleItemScrollOffset)
        boundsBefore.forEach { (n, bounds) ->
            assertEquals(
                "Changing unread halo intensity must not move rows",
                bounds,
                compose.onNodeWithTag("row-$n").fetchSemanticsNode().boundsInRoot,
            )
        }

        // Expanding composer and header must not displace the outer screen-edge halo anchors.
        compose.runOnIdle {
            haloState.value = UnreadHaloState(top = 1f, bottom = 1f, remainingCatchUp = 4)
            headerHeight.value = 96
            composerHeight.value = 128
        }
        compose.waitForIdle()
        assertEquals(
            rootBounds.top,
            compose.onNodeWithTag("unread-halo-top").fetchSemanticsNode().boundsInRoot.top,
            1f,
        )
        assertEquals(
            rootBounds.bottom,
            compose.onNodeWithTag("unread-halo-bottom").fetchSemanticsNode().boundsInRoot.bottom,
            1f,
        )

        // Halos must never intercept message taps.
        compose.onNodeWithTag("row-6").performClick()
        compose.runOnIdle { assertEquals(6, clicked) }

        // Clearing both halos removes both semantic indicators cleanly.
        compose.runOnIdle {
            haloState.value = UnreadHaloState(top = 0f, bottom = 0f, remainingCatchUp = null)
        }
        compose.waitForIdle()
        compose.onNodeWithTag("unread-halo-top").assertDoesNotExist()
        compose.onNodeWithTag("unread-halo-bottom").assertDoesNotExist()
    }
}
