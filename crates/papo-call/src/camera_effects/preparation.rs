//! One in-flight photo preparation per capture. No camera frame or capture lease crosses
//! to the worker. The streaming thread polls the result and decides whether it still applies.

use super::{
    Background, BackgroundImage, CameraBackground, CameraEffectState, Pipeline, Status,
    decode_background, pixels::PipelineFormat,
};
use std::sync::{
    Arc,
    atomic::{AtomicBool, Ordering},
    mpsc::{self, TryRecvError},
};

#[derive(Default)]
pub(super) struct Preparation {
    job: Option<Job>,
}

struct Job {
    revision: u64,
    format: PipelineFormat,
    cancelled: Arc<AtomicBool>,
    result: mpsc::Receiver<Result<Pipeline, Status>>,
}

impl Drop for Job {
    fn drop(&mut self) {
        self.cancelled.store(true, Ordering::Release);
    }
}

impl Preparation {
    /// A running decoder cannot be interrupted. Hold its one slot until it exits, even
    /// across an Off/On toggle, so rapid selections never queue photos or spawn a backlog.
    pub(super) fn cancel(&mut self) {
        if let Some(job) = &self.job {
            job.cancelled.store(true, Ordering::Release);
            if !matches!(job.result.try_recv(), Err(TryRecvError::Empty)) {
                self.job = None;
            }
        }
    }

    pub(super) fn photo(
        &mut self,
        state: &CameraEffectState,
        format: PipelineFormat,
        pipeline: &mut Option<Pipeline>,
        same_image: bool,
    ) -> Result<(), Status> {
        if let Some(job) = &self.job {
            if job.cancelled.load(Ordering::Acquire)
                || job.revision != state.revision()
                || job.format != format
            {
                self.cancel();
                if self.job.is_some() {
                    return Err(Status::Loading);
                }
            } else {
                let result = match job.result.try_recv() {
                    Ok(result) => result,
                    Err(TryRecvError::Empty) => return Err(Status::Loading),
                    Err(TryRecvError::Disconnected) => Err(Status::Failed),
                };
                self.job = None;
                *pipeline = Some(result?);
                return Ok(());
            }
        }

        let (sender, result) = mpsc::sync_channel(1);
        let cancelled = Arc::new(AtomicBool::new(false));
        let stop = cancelled.clone();
        let selection = state.background.clone();
        let previous = pipeline.take();
        std::thread::Builder::new()
            .name("camera-photo".into())
            .spawn(move || {
                let prepared = prepare(previous, format, same_image, &selection, &stop);
                if !stop.load(Ordering::Acquire) {
                    let _ = sender.send(prepared);
                }
            })
            .map_err(|_| Status::Failed)?;
        self.job = Some(Job {
            revision: state.revision(),
            format,
            cancelled,
            result,
        });
        Err(Status::Loading)
    }
}

fn prepare(
    mut previous: Option<Pipeline>,
    format: PipelineFormat,
    same_image: bool,
    selection: &CameraBackground,
    stop: &AtomicBool,
) -> Result<Pipeline, Status> {
    let retained = previous
        .as_ref()
        .filter(|_| same_image)
        .map(|p| p.background().clone());
    // Release the previous full-resolution photo before decoding another one.
    if let Some(pipeline) = &mut previous {
        pipeline.set_background(Background::None);
    }
    if stop.load(Ordering::Acquire) {
        return Err(Status::Loading);
    }
    let image = match retained {
        Some(Background::Image(image)) => image,
        _ => Arc::new(BackgroundImage::from_rgb(
            decode_background(selection)?.into_rgb8(),
        )),
    };
    if stop.load(Ordering::Acquire) {
        return Err(Status::Loading);
    }
    let background = Background::Image(image);
    if let Some(mut pipeline) = previous.filter(|p| format.matches(p)) {
        pipeline.set_background(background);
        Ok(pipeline)
    } else {
        format.pipeline(background)
    }
}
