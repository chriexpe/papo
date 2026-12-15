package io.github.chriexpe.papo.compose.call

import android.media.AudioDeviceInfo

/** Where a call's sound plays, as the person chooses it. */
internal enum class CallAudioOutput {
    Earpiece,
    Speaker,
    Wired,
    Bluetooth,
}

/** The output an Android communication device is; null for one a call never routes to. */
internal fun callAudioOutput(deviceType: Int): CallAudioOutput? =
    when (deviceType) {
        AudioDeviceInfo.TYPE_BUILTIN_SPEAKER -> CallAudioOutput.Speaker
        AudioDeviceInfo.TYPE_BUILTIN_EARPIECE -> CallAudioOutput.Earpiece
        AudioDeviceInfo.TYPE_BLUETOOTH_SCO,
        AudioDeviceInfo.TYPE_BLE_HEADSET -> CallAudioOutput.Bluetooth
        AudioDeviceInfo.TYPE_WIRED_HEADSET,
        AudioDeviceInfo.TYPE_WIRED_HEADPHONES,
        AudioDeviceInfo.TYPE_USB_HEADSET,
        AudioDeviceInfo.TYPE_USB_DEVICE -> CallAudioOutput.Wired
        else -> null
    }

/**
 * Where a call starts: a headset the person put on (Bluetooth, then wired or USB), else the
 * speaker, as the accepted Android call behaviour has it; the earpiece only when chosen.
 */
internal fun startingOutput(available: Collection<CallAudioOutput>): CallAudioOutput? =
    when {
        CallAudioOutput.Bluetooth in available -> CallAudioOutput.Bluetooth
        CallAudioOutput.Wired in available -> CallAudioOutput.Wired
        CallAudioOutput.Speaker in available -> CallAudioOutput.Speaker
        else -> available.firstOrNull()
    }

/**
 * Where the sound goes after devices come or go during a call: a headset just connected takes it; a
 * lost current output gives way to where a call would start now; otherwise it stays put. Null means
 * no change.
 */
internal fun outputAfterChange(
    current: CallAudioOutput?,
    added: Collection<CallAudioOutput>,
    available: Collection<CallAudioOutput>,
): CallAudioOutput? {
    val headset =
        listOf(CallAudioOutput.Bluetooth, CallAudioOutput.Wired).firstOrNull {
            it in added && it in available
        }
    return when {
        headset != null && headset != current -> headset
        current == null || current !in available -> startingOutput(available)
        else -> null
    }
}
