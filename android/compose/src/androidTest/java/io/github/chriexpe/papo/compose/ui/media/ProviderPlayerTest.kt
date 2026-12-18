package io.github.chriexpe.papo.compose.ui.media

import android.content.pm.ActivityInfo
import android.graphics.Color
import android.util.Base64
import android.view.KeyEvent
import android.view.View
import android.webkit.WebView
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.test.junit4.createEmptyComposeRule
import androidx.compose.ui.unit.dp
import androidx.test.core.app.ActivityScenario
import androidx.test.espresso.Espresso.onView
import androidx.test.espresso.action.GeneralClickAction
import androidx.test.espresso.action.GeneralSwipeAction
import androidx.test.espresso.action.Press
import androidx.test.espresso.action.Swipe
import androidx.test.espresso.action.Tap
import androidx.test.espresso.matcher.ViewMatchers.isAssignableFrom
import androidx.test.platform.app.InstrumentationRegistry
import dev.chrisbanes.haze.HazeState
import dev.chrisbanes.haze.hazeSource
import io.github.chriexpe.papo.compose.testAsset
import io.github.chriexpe.papo.compose.ui.common.SwipeToReply
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import org.junit.After
import org.junit.Assert.*
import org.junit.Before
import org.junit.Rule
import org.junit.Test

/** Local HTML/video exercise Chromium without relying on YouTube/network availability. */
class ProviderPlayerTest {
    @get:Rule val compose = createEmptyComposeRule()
    private lateinit var activity: ActivityScenario<ComponentActivity>
    private lateinit var web: ProviderWebView
    private var replies = 0
    private var actions = 0
    private val visible = mutableStateOf(true)

    @OptIn(androidx.compose.foundation.ExperimentalFoundationApi::class)
    @Before
    fun launch() {
        // A plain host: the app's own screen would make SDK calls that Compose's test interceptor
        // resumes on the SDK's native callback thread (S14), and this fixture needs none of it.
        activity = ActivityScenario.launch(ComponentActivity::class.java)
        activity.onActivity { host ->
            host.setContent {
                MaterialTheme {
                    Box(
                        Modifier.fillMaxSize()
                            .hazeSource(remember { HazeState() })
                            .padding(top = 80.dp)
                    ) {
                        if (visible.value)
                            SwipeToReply("provider-fixture", true, { replies++ }) {
                                Box(
                                    Modifier.height(300.dp)
                                        .combinedClickable(
                                            onClick = {},
                                            onLongClick = { actions++ },
                                        )
                                ) {
                                    ProviderPlayer("about:blank") {}
                                }
                            }
                    }
                }
            }
        }
        compose.waitForIdle()
        onView(isAssignableFrom(ProviderWebView::class.java)).check { view, _ ->
            web = view as ProviderWebView
        }
        val clip = Base64.encodeToString(testAsset("demo/clip.mp4"), Base64.NO_WRAP)
        activity.onActivity {
            web.loadDataWithBaseURL(
                "https://provider.example/",
                """
                <!doctype html><meta name="viewport" content="width=device-width, initial-scale=1">
                <style>html,body{margin:0;width:100%;height:100%;background:#000}
                video{position:absolute;top:0;left:0;width:100%;height:75vh;object-fit:fill}
                input{position:absolute;left:0;bottom:0;width:100%;height:24%;margin:0}</style>
                <video id="video" loop playsinline src="data:video/mp4;base64,$clip"></video>
                <input id="seek" type="range" min="0" max="100" value="60" oninput="video.currentTime=this.value/100*video.duration">
                <script>
                    window.playState = "waiting for tap";
                    video.onclick = async () => {
                        if (!video.paused) return video.pause();
                        window.playState = "requested";
                        try {
                            await video.play();
                            window.playState = "playing";
                        } catch (error) { window.playState = error.name; }
                    };
                </script>
            """
                    .trimIndent(),
                "text/html",
                "UTF-8",
                null,
            )
        }
        compose.waitUntil(15_000) {
            js("document.querySelector('video')?.readyState >= 2") == "true"
        }
        awaitDraw()
    }

    private fun awaitDraw() {
        // The DOM can answer queries while Chromium still displays the previous page.
        // Wait for the controls to be committed before Espresso sends a real touch.
        val drawn = CountDownLatch(1)
        activity.onActivity {
            web.postVisualStateCallback(
                1L,
                object : WebView.VisualStateCallback() {
                    override fun onComplete(requestId: Long) {
                        web.postOnAnimation { drawn.countDown() }
                    }
                },
            )
        }
        assertTrue("Provider controls were not drawn", drawn.await(10, TimeUnit.SECONDS))
    }

    @After
    fun close() {
        activity.close()
    }

    private fun js(expression: String): String {
        val done = CountDownLatch(1)
        var result = ""
        InstrumentationRegistry.getInstrumentation().runOnMainSync {
            web.evaluateJavascript(expression) {
                result = it
                done.countDown()
            }
        }
        check(done.await(5, TimeUnit.SECONDS)) { "Provider JavaScript did not respond" }
        return result
    }

    private fun point(x: Float, y: Float): (View) -> FloatArray = { view ->
        val location = IntArray(2)
        view.getLocationOnScreen(location)
        floatArrayOf(location[0] + view.width * x, location[1] + view.height * y)
    }

    private fun tap(x: Float, y: Float) {
        onView(isAssignableFrom(ProviderWebView::class.java))
            .perform(GeneralClickAction(Tap.SINGLE, point(x, y), Press.FINGER))
    }

    private fun playInline() {
        // The first draw can precede Chromium receiving focus from the new activity.
        activity.onActivity { assertTrue(web.requestFocusFromTouch()) }
        compose.waitUntil(10_000) {
            js(
                "document.hasFocus() && document.elementFromPoint(innerWidth*.5, innerHeight*.35) === video"
            ) == "true"
        }
        tap(.5f, .35f)
        try {
            compose.waitUntil(15_000) {
                js("video.webkitDecodedFrameCount > 2 && !video.paused") == "true"
            }
        } catch (error: androidx.compose.ui.test.ComposeTimeoutException) {
            val details =
                js("[playState, video.paused, video.readyState, video.webkitDecodedFrameCount]")
            throw AssertionError("Inline video did not start: $details", error)
        }
    }

    private fun enterFullscreen(): ProviderFullscreen {
        // A rapid second tap can be consumed by Chromium's gesture recognizer.
        // Use the player's fullscreen shortcut for a distinct user activation.
        activity.onActivity { assertTrue(web.requestFocusFromTouch()) }
        js(
            """
            window.requestState = "waiting for key";
            document.onkeydown = async event => {
                if (event.key !== 'f' || event.repeat) return;
                event.preventDefault();
                window.requestState = "requested";
                try {
                    const player = document.documentElement;
                    await (player.requestFullscreen || player.webkitRequestFullscreen).call(player);
                    window.requestState = "entered";
                } catch (error) { window.requestState = String(error); }
            };
            """
                .trimIndent()
        )
        InstrumentationRegistry.getInstrumentation().sendKeyDownUpSync(KeyEvent.KEYCODE_F)
        try {
            compose.waitUntil(10_000) { js(FULLSCREEN) == "true" }
        } catch (error: androidx.compose.ui.test.ComposeTimeoutException) {
            val details = js("[requestState, document.fullscreenEnabled, navigator.userAgent]")
            throw AssertionError("WebView did not enter fullscreen: $details", error)
        }
        compose.waitForIdle()
        lateinit var chrome: ProviderFullscreen
        activity.onActivity {
            chrome = web.webChromeClient as ProviderFullscreen
            assertTrue(chrome.showing)
            assertEquals(ActivityInfo.SCREEN_ORIENTATION_FULL_SENSOR, it.requestedOrientation)
        }
        return chrome
    }

    private fun coloredVideoSamples(): Int {
        val location = IntArray(2)
        activity.onActivity { web.getLocationOnScreen(location) }
        val screenshot = InstrumentationRegistry.getInstrumentation().uiAutomation.takeScreenshot()
        var colored = 0
        for (y in 1..8) for (x in 1..8) {
            val pixel =
                screenshot.getPixel(
                    location[0] + web.width * x / 10,
                    location[1] + web.height * y / 12,
                )
            if (
                maxOf(Color.red(pixel), Color.green(pixel), Color.blue(pixel)) -
                    minOf(Color.red(pixel), Color.green(pixel), Color.blue(pixel)) > 40
            )
                colored++
        }
        screenshot.recycle()
        return colored
    }

    @Test
    fun videoRendersInTimelineAndSeekGestureDoesNotReplyOrOpenActions() {
        assertEquals("true", js("video.getBoundingClientRect().height > innerHeight * .7"))
        playInline()
        // Chromium's decoder can lead the display compositor by several frames.
        compose.waitUntil(15_000) { coloredVideoSamples() > 10 }
        tap(.5f, .35f)
        onView(isAssignableFrom(ProviderWebView::class.java))
            .perform(
                GeneralSwipeAction(Swipe.SLOW, point(.60f, .88f), point(.10f, .88f), Press.FINGER)
            )
        // The slider starts at 60, so a swipe that misses it cannot pass.
        compose.waitUntil(5_000) {
            js("Number(document.querySelector('input').value)").toDouble() < 40
        }
        assertEquals(0, replies)
        assertEquals(0, actions)
    }

    @Test
    fun fullscreenBackRestoresTheInlineSessionAndOrientation() {
        var previous = 0
        activity.onActivity { previous = it.requestedOrientation }
        playInline()
        val chrome = enterFullscreen()
        activity.onActivity { it.onBackPressedDispatcher.onBackPressed() }
        compose.waitUntil(10_000) { js(FULLSCREEN) == "false" }
        compose.waitForIdle()
        activity.onActivity {
            assertFalse(chrome.showing)
            assertEquals(previous, it.requestedOrientation)
            assertTrue(web.isAttachedToWindow)
        }
        awaitDraw()
        assertEquals("true", js("!video.paused && video.webkitDecodedFrameCount > 0"))
    }

    // Disposal is an independent way to leave fullscreen. Start with a fresh host so
    // the system focus change after Back cannot consume the next activation.
    @Test
    fun disposingFullscreenPlayerDismissesTheCustomViewAndRestoresOrientation() {
        var previous = 0
        activity.onActivity { previous = it.requestedOrientation }
        playInline()
        val chrome = enterFullscreen()
        compose.runOnIdle { visible.value = false }
        compose.waitForIdle()
        activity.onActivity {
            assertFalse(chrome.showing)
            assertEquals(previous, it.requestedOrientation)
        }
    }

    private companion object {
        const val FULLSCREEN = "!!(document.fullscreenElement || document.webkitFullscreenElement)"
    }
}
