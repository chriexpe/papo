package io.github.chriexpe.papo.compose

import io.github.chriexpe.papo.compose.media.AudioWaveformTest
import io.github.chriexpe.papo.compose.ui.common.PickerHeightStateTest
import io.github.chriexpe.papo.compose.ui.common.PickerHeightTest
import io.github.chriexpe.papo.compose.ui.composer.ComposerMarkdownTest
import io.github.chriexpe.papo.compose.ui.conversation.ConversationMarkersTest
import io.github.chriexpe.papo.compose.ui.conversation.HistoryPrefetchTest
import io.github.chriexpe.papo.compose.ui.conversation.StateMachineRegressionTest
import io.github.chriexpe.papo.compose.ui.media.LinkCardRenders
import io.github.chriexpe.papo.compose.ui.media.MediaLifecycleTest
import io.github.chriexpe.papo.compose.ui.media.PortraitCardRenders
import io.github.chriexpe.papo.compose.ui.media.ProviderPlayerTest
import org.junit.runner.RunWith
import org.junit.runners.Suite

@RunWith(Suite::class)
@Suite.SuiteClasses(
    ConversationMarkersTest::class,
    HistoryPrefetchTest::class,
    StateMachineRegressionTest::class,
    AudioWaveformTest::class,
    ComposerMarkdownTest::class,
    PickerHeightTest::class,
    PickerHeightStateTest::class,
    MediaLifecycleTest::class,
    ProviderPlayerTest::class,
    LinkCardRenders::class,
    PortraitCardRenders::class,
)
class AllTests
