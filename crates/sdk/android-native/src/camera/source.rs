//! `papocamerasrc`: the phone's camera as the call engine opens a camera source. A bin around a
//! live `appsrc`, its `src` pad the bin's own. Going to READY opens the Camera2 device of its
//! `facing` through the Kotlin host and fixes its caps (upright I420 at the opened size, 30 a
//! second), so the engine reads the size it captures at and tells a busy camera from a missing
//! one by the error the open posts. PAUSED starts the frames, READY stops them, NULL closes the
//! device and waits for it, so a flip of facing can open the other at once.
//!
//! Owns one open camera at a time and its session's token; frames, their repacking and errors
//! reaching it mid-call are `session.rs`'s, the Kotlin calls `host.rs`'s.

use super::{
    host::{self, OpenFailure},
    session::{self, Session},
};
use gst::{glib, prelude::*};
use gstreamer as gst;
use gstreamer_app as gst_app;
use std::sync::{LazyLock, Mutex, PoisonError};

/// The rate declared for the camera's frames: the engine captures at 30 a second.
const FRAMES_PER_SECOND: i32 = 30;

/// Frames held for a slow consumer before the oldest goes: the camera thread never waits.
const QUEUED_FRAMES: u64 = 2;

glib::wrapper! {
    /// The phone's camera as a call source (`papocamerasrc`).
    pub struct CameraSource(ObjectSubclass<imp::CameraSource>)
        @extends gst::Bin, gst::Element, gst::Object,
        @implements gst::ChildProxy;
}

/// Registers `papocamerasrc` with this image's `GStreamer`; false when it can't be.
pub(crate) fn register() -> bool {
    gst::Element::register(
        None,
        "papocamerasrc",
        gst::Rank::NONE,
        CameraSource::static_type(),
    )
    .is_ok()
}

mod imp {
    use super::{
        FRAMES_PER_SECOND, LazyLock, Mutex, OpenFailure, PoisonError, QUEUED_FRAMES, Session, glib,
        gst, gst_app, host, session,
    };
    use gst::{prelude::*, subclass::prelude::*};

    #[derive(Default)]
    pub struct CameraSource {
        /// Which camera it opens: the front one unless told otherwise.
        front: Mutex<Option<bool>>,
        /// The live source frames are pushed into, made with the bin.
        appsrc: std::sync::OnceLock<gst_app::AppSrc>,
        /// Holds the opened size on the bin's pad: `appsrc` answers a caps query only with what
        /// it has streamed, and the engine reads the size before anything streams.
        shape: std::sync::OnceLock<gst::Element>,
        /// The open camera's session, from READY until NULL.
        session: Mutex<Option<std::sync::Arc<Session>>>,
    }

    #[glib::object_subclass]
    impl ObjectSubclass for CameraSource {
        const NAME: &'static str = "PapoCameraSource";
        type Type = super::CameraSource;
        type ParentType = gst::Bin;
    }

    impl ObjectImpl for CameraSource {
        fn properties() -> &'static [glib::ParamSpec] {
            static PROPERTIES: LazyLock<Vec<glib::ParamSpec>> = LazyLock::new(|| {
                vec![
                    glib::ParamSpecString::builder("facing")
                        .nick("Facing")
                        .blurb("The camera opened: front or back")
                        .default_value(Some("front"))
                        .build(),
                ]
            });
            PROPERTIES.as_ref()
        }

        fn set_property(&self, _id: usize, value: &glib::Value, spec: &glib::ParamSpec) {
            if spec.name() == "facing" {
                let back = value.get::<Option<String>>().ok().flatten().as_deref() == Some("back");
                *lock(&self.front) = Some(!back);
            }
        }

        fn property(&self, _id: usize, spec: &glib::ParamSpec) -> glib::Value {
            if spec.name() == "facing" {
                let front = lock(&self.front).unwrap_or(true);
                return if front { "front" } else { "back" }.to_value();
            }
            glib::Value::from_type(spec.value_type())
        }

        fn constructed(&self) {
            self.parent_constructed();
            let appsrc = gst_app::AppSrc::builder()
                .is_live(true)
                .format(gst::Format::Time)
                .do_timestamp(true)
                .block(false)
                .max_buffers(QUEUED_FRAMES)
                .leaky_type(gst_app::AppLeakyType::Downstream)
                .build();
            let Ok(shape) = gst::ElementFactory::make("capsfilter").build() else {
                return;
            };
            let bin = self.obj();
            let linked = bin
                .add_many([appsrc.upcast_ref::<gst::Element>(), &shape])
                .is_ok()
                && appsrc.link(&shape).is_ok()
                && shape.static_pad("src").is_some_and(|target| {
                    let template = bin.pad_template("src");
                    template.is_some_and(|template| {
                        gst::GhostPad::builder_from_template_with_target(&template, &target)
                            .is_ok_and(|ghost| bin.add_pad(&ghost.build()).is_ok())
                    })
                });
            if linked {
                let _ = self.appsrc.set(appsrc);
                let _ = self.shape.set(shape);
            }
        }

        fn dispose(&self) {
            // A source dropped while open still closes its camera, without waiting: the last
            // reference may go on the camera's own thread, which reports the close.
            if let Some(open) = lock(&self.session).take() {
                session::end(open.token());
                host::close(open.token(), false);
            }
        }
    }

    impl GstObjectImpl for CameraSource {}

    impl ElementImpl for CameraSource {
        fn metadata() -> Option<&'static gst::subclass::ElementMetadata> {
            static METADATA: LazyLock<gst::subclass::ElementMetadata> = LazyLock::new(|| {
                gst::subclass::ElementMetadata::new(
                    "Papo camera source",
                    "Source/Video",
                    "The phone's camera through Camera2, as upright I420",
                    "Papo",
                )
            });
            Some(&*METADATA)
        }

        fn pad_templates() -> &'static [gst::PadTemplate] {
            static TEMPLATES: LazyLock<Vec<gst::PadTemplate>> = LazyLock::new(|| {
                let caps = gst::Caps::builder("video/x-raw")
                    .field("format", "I420")
                    .build();
                gst::PadTemplate::new(
                    "src",
                    gst::PadDirection::Src,
                    gst::PadPresence::Always,
                    &caps,
                )
                .into_iter()
                .collect()
            });
            TEMPLATES.as_ref()
        }

        fn change_state(
            &self,
            transition: gst::StateChange,
        ) -> Result<gst::StateChangeSuccess, gst::StateChangeError> {
            if transition == gst::StateChange::NullToReady {
                self.open()?;
            }
            if transition == gst::StateChange::PausedToReady {
                self.stop();
            }
            let changed = self.parent_change_state(transition);
            match (transition, &changed) {
                (gst::StateChange::NullToReady, Err(_)) | (gst::StateChange::ReadyToNull, _) => {
                    self.close();
                }
                (gst::StateChange::ReadyToPaused, Ok(_)) => self.start()?,
                _ => {}
            }
            changed
        }
    }

    impl BinImpl for CameraSource {}

    impl CameraSource {
        /// Opens the camera and fixes the caps to its upright size; a failure posts the error
        /// that tells busy from missing.
        fn open(&self) -> Result<(), gst::StateChangeError> {
            let (Some(appsrc), Some(shape)) = (self.appsrc.get(), self.shape.get()) else {
                self.post(OpenFailure::Unavailable);
                return Err(gst::StateChangeError);
            };
            let front = lock(&self.front).unwrap_or(true);
            let token = session::next_token();
            let opened = match host::open(token, front) {
                Ok(opened) => opened,
                Err(failure) => {
                    session::end(token);
                    self.post(failure);
                    return Err(gst::StateChangeError);
                }
            };
            let (width, height) = opened.rotation.turned(opened.width, opened.height);
            let caps = gst::Caps::builder("video/x-raw")
                .field("format", "I420")
                .field("width", i32::try_from(width).unwrap_or(i32::MAX))
                .field("height", i32::try_from(height).unwrap_or(i32::MAX))
                .field("framerate", gst::Fraction::new(FRAMES_PER_SECOND, 1))
                .build();
            appsrc.set_caps(Some(&caps));
            shape.set_property("caps", &caps);
            let element: gst::Element = self.obj().clone().upcast();
            let opened_session = Session::new(token, appsrc.clone(), element.downgrade(), &opened);
            // A camera lost between the host's open and now was reported before its session
            // existed: it counts as this open's failure.
            if let Some(lost) = session::begin(&opened_session) {
                session::end(token);
                host::close(token, true);
                self.post(lost);
                return Err(gst::StateChangeError);
            }
            *lock(&self.session) = Some(opened_session);
            Ok(())
        }

        /// Starts the frames of the open camera.
        fn start(&self) -> Result<(), gst::StateChangeError> {
            let Some(token) = lock(&self.session).as_ref().map(|open| open.token()) else {
                return Err(gst::StateChangeError);
            };
            if host::start(token) {
                Ok(())
            } else {
                self.post(OpenFailure::Unavailable);
                Err(gst::StateChangeError)
            }
        }

        fn stop(&self) {
            if let Some(open) = lock(&self.session).as_ref() {
                host::stop(open.token());
            }
        }

        /// Closes the open camera, if any, and waits for the device to be let go.
        fn close(&self) {
            let Some(open) = lock(&self.session).take() else {
                return;
            };
            session::end(open.token());
            host::close(open.token(), true);
        }

        /// Posts why the camera can't be had: busy (in use elsewhere) or unavailable.
        fn post(&self, failure: OpenFailure) {
            self.obj().post_error_message(failure.message());
        }
    }

    fn lock<T>(mutex: &Mutex<T>) -> std::sync::MutexGuard<'_, T> {
        mutex.lock().unwrap_or_else(PoisonError::into_inner)
    }
}
