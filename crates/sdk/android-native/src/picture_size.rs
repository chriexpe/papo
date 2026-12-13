//! The size of the picture a destination shows, told to Kotlin: a `com.papo.sdk.PictureSizeSink`
//! handed over with the Surface gets each new size (in pixels, upright, as written to the
//! window) from the destination's writer thread, so a view can take the picture's shape. Only
//! changes are told: the first frame, a turn, a new resolution.
//!
//! Owns the sink's reference and the JVM's handle for that thread; the writing is
//! `destination.rs`'s.

use jni::{
    JNIEnv, JavaVM,
    objects::{GlobalRef, JObject, JValue},
};

/// Tells one destination's sink the size of each new picture.
pub(crate) struct PictureSize {
    vm: JavaVM,
    sink: GlobalRef,
    told: Option<[u32; 2]>,
}

impl PictureSize {
    /// The teller for `sink`; `None` for a null sink, or when it can't be kept.
    pub(crate) fn of(env: &JNIEnv<'_>, sink: &JObject<'_>) -> Option<Self> {
        if sink.is_null() {
            return None;
        }
        Some(Self {
            vm: env.get_java_vm().ok()?,
            sink: env.new_global_ref(sink).ok()?,
            told: None,
        })
    }

    /// The picture now shown is `size_px` (width, height): told when it changed.
    pub(crate) fn shown(&mut self, size_px: [u32; 2]) {
        if self.told == Some(size_px) {
            return;
        }
        let (Ok(width), Ok(height)) = (i32::try_from(size_px[0]), i32::try_from(size_px[1])) else {
            return;
        };
        let Ok(mut env) = self.vm.attach_current_thread_permanently() else {
            return;
        };
        let told = env.call_method(
            self.sink.as_obj(),
            "shown",
            "(II)V",
            &[JValue::Int(width), JValue::Int(height)],
        );
        if env.exception_check().unwrap_or(true) {
            let _ = env.exception_clear();
            return;
        }
        if told.is_ok() {
            self.told = Some(size_px);
        }
    }
}
