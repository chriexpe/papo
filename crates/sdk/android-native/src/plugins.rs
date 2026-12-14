//! Registers the native call, recording, CPU video and media export plugins linked in this final
//! image.

#[cfg(target_os = "android")]
macro_rules! plugins {
    ($($register:ident),+ $(,)?) => {
        unsafe extern "C" { $(fn $register();)+ }

        pub fn initialize() -> bool {
            if gstreamer::init().is_err() {
                return false;
            }
            // SAFETY: The matching GStreamer 1.0 Android archives are linked into this library.
            unsafe { $($register();)+ }
            [
                "webrtcbin", "nicesrc", "appsrc", "appsink", "rtpvp8depay", "vp8dec", "videoconvert",
                "videorate",
            ]
                .iter()
                .all(|name| gstreamer::ElementFactory::find(name).is_some())
        }
    };
}

#[cfg(target_os = "android")]
plugins!(
    gst_plugin_app_register,
    gst_plugin_coreelements_register,
    gst_plugin_audioconvert_register,
    gst_plugin_audioresample_register,
    gst_plugin_audiomixer_register,
    gst_plugin_audiotestsrc_register,
    gst_plugin_level_register,
    gst_plugin_volume_register,
    gst_plugin_webrtcdsp_register,
    gst_plugin_mpg123_register,
    gst_plugin_opus_register,
    gst_plugin_opusparse_register,
    gst_plugin_rtp_register,
    gst_plugin_rtpmanager_register,
    gst_plugin_webrtc_register,
    gst_plugin_nice_register,
    gst_plugin_dtls_register,
    gst_plugin_srtp_register,
    gst_plugin_vpx_register,
    gst_plugin_videoconvertscale_register,
    gst_plugin_videorate_register,
    gst_plugin_typefindfunctions_register,
    gst_plugin_ogg_register,
    gst_plugin_opensles_register,
    gst_plugin_isomp4_register,
    gst_plugin_matroska_register,
    gst_plugin_videoparsersbad_register,
    gst_plugin_audioparsers_register,
    gst_plugin_libav_register,
    gst_plugin_x264_register,
    gst_plugin_voaacenc_register,
);

#[cfg(not(target_os = "android"))]
pub fn initialize() -> bool {
    gstreamer::init().is_ok()
}
