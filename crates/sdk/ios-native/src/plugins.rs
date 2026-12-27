//! Registers the native call, recording and media export plugins linked in this final image.

/// Elements that calls need, checked after registration. The engine's own start checks the rest.
#[cfg(target_os = "ios")]
const REQUIRED: &[&str] = &[
    "webrtcbin",
    "nicesrc",
    "nicesink",
    "dtlssrtpenc",
    "dtlssrtpdec",
    "srtpenc",
    "srtpdec",
    "rtpbin",
    "appsrc",
    "appsink",
    "opusenc",
    "opusdec",
    "rtpopuspay",
    "rtpopusdepay",
    "rtphdrextclientaudiolevel",
    "vp8enc",
    "vp8dec",
    "rtpvp8pay",
    "rtpvp8depay",
    "queue",
    "audioconvert",
    "audioresample",
    "audiomixer",
    "level",
    "volume",
    "webrtcdsp",
    "webrtcechoprobe",
    "videoconvert",
    "videoscale",
    "videorate",
    "osxaudiosink",
    "osxaudiosrc",
    "avfvideosrc",
];

#[cfg(target_os = "ios")]
macro_rules! plugins {
    ($($(#[$when:meta])? $register:ident),+ $(,)?) => {
        unsafe extern "C" { $($(#[$when])? fn $register();)+ }

        /// Starts `GStreamer` and registers the plugins; false when it can't start or one of
        /// [`REQUIRED`] is missing afterwards.
        pub fn initialize() -> bool {
            if let Err(error) = gstreamer::init() {
                eprintln!("GStreamer did not start: {error}");
                return false;
            }
            // SAFETY: The matching GStreamer 1.0 iOS archive is linked into this image.
            unsafe { $($(#[$when])? $register();)+ }
            let mut complete = true;
            for name in REQUIRED {
                if gstreamer::ElementFactory::find(name).is_none() {
                    eprintln!("GStreamer element {name} is missing");
                    complete = false;
                }
            }
            complete
        }
    };
}

#[cfg(target_os = "ios")]
plugins!(
    gst_plugin_app_register,
    gst_plugin_applemedia_register,
    gst_plugin_audioconvert_register,
    gst_plugin_audiomixer_register,
    gst_plugin_audioparsers_register,
    gst_plugin_audioresample_register,
    gst_plugin_audiotestsrc_register,
    gst_plugin_coreelements_register,
    gst_plugin_dtls_register,
    gst_plugin_isomp4_register,
    gst_plugin_level_register,
    // Decodes what is encoded again, and the beginning of what was cut, to check it.
    gst_plugin_libav_register,
    gst_plugin_matroska_register,
    gst_plugin_mpg123_register,
    gst_plugin_nice_register,
    gst_plugin_ogg_register,
    gst_plugin_opus_register,
    gst_plugin_opusparse_register,
    gst_plugin_osxaudio_register,
    gst_plugin_rtp_register,
    gst_plugin_rtpmanager_register,
    gst_plugin_srtp_register,
    gst_plugin_typefindfunctions_register,
    gst_plugin_videoconvertscale_register,
    // Reads the frames of the films that are cut.
    gst_plugin_videoparsersbad_register,
    gst_plugin_videorate_register,
    // The pictures of the other side in the app's tests.
    #[cfg(feature = "integration-proof")]
    gst_plugin_videotestsrc_register,
    // Encodes the sound of the films that are encoded again.
    gst_plugin_voaacenc_register,
    gst_plugin_volume_register,
    gst_plugin_vpx_register,
    gst_plugin_webrtc_register,
    gst_plugin_webrtcdsp_register,
);

/// The workspace's host build uses the system's `GStreamer`, which loads its own plugins.
#[cfg(not(target_os = "ios"))]
pub fn initialize() -> bool {
    gstreamer::init().is_ok()
}
