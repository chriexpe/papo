//! MediaPipe Selfie inference only. bgmatte prepares planar RGB and refines the returned mask.

use bgmatte::{Error, ModelShape, Segmenter};
use rten::{Model, RunOptions, ThreadPool, ValueView};
use std::{sync::Arc, time::Duration};

pub(super) struct Selfie {
    shape: ModelShape,
    model: Model,
    pool: Arc<ThreadPool>,
    #[cfg(test)]
    pub(super) runs: usize,
}

impl Selfie {
    pub(super) fn new(shape: ModelShape) -> Result<Self, Error> {
        let max_threads = if cfg!(target_os = "android") { 2 } else { 4 };
        let threads = std::thread::available_parallelism()
            .map_or(1, usize::from)
            .min(max_threads);
        Ok(Self {
            shape,
            model: Self::load(shape)?,
            pool: Arc::new(ThreadPool::with_num_threads(threads)),
            #[cfg(test)]
            runs: 0,
        })
    }

    pub(super) fn set_shape(&mut self, shape: ModelShape) -> Result<(), Error> {
        if self.shape != shape {
            self.model = Self::load(shape)?;
            self.shape = shape;
        }
        Ok(())
    }

    fn load(shape: ModelShape) -> Result<Model, Error> {
        let weights = match shape {
            ModelShape::Square => {
                include_bytes!("../../models/selfie_segmenter_square.onnx").as_slice()
            }
            ModelShape::Landscape => {
                include_bytes!("../../models/selfie_segmenter_landscape.onnx").as_slice()
            }
        };
        Model::load_static_slice(weights).map_err(model_error)
    }
}

fn model_error(error: impl std::fmt::Display) -> Error {
    Error::Model(error.to_string())
}

impl Segmenter for Selfie {
    fn shape(&self) -> ModelShape {
        self.shape
    }

    fn segment(&mut self, rgb: &[f32], _: Duration, mask: &mut [f32]) -> Result<(), Error> {
        let (width, height) = self.shape.size();
        let input = ValueView::from_shape([1, 3, height, width], rgb).map_err(model_error)?;
        let options = RunOptions::default().with_thread_pool(Some(Arc::clone(&self.pool)));
        let output = self
            .model
            .run_one(input.into(), Some(options))
            .map_err(model_error)?;
        let (shape, values) = output.into_shape_vec::<f32, 4>().map_err(model_error)?;
        if shape != [1, 1, height, width]
            || values.len() != mask.len()
            || !values.iter().all(|x| x.is_finite())
        {
            return Err(model_error("invalid person mask"));
        }
        mask.copy_from_slice(&values);
        #[cfg(test)]
        {
            self.runs += 1;
            super::tests::benchmark::INFERENCES.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
        }
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn changing_model_shape_reuses_the_capture_pool() {
        let mut model = Selfie::new(ModelShape::Square).unwrap();
        let pool = model.pool.clone();
        model.set_shape(ModelShape::Landscape).unwrap();
        assert!(Arc::ptr_eq(&pool, &model.pool));
        assert_eq!(model.shape(), ModelShape::Landscape);
    }

    #[test]
    fn invalid_weights_and_inference_input_are_errors_before_compositing() {
        let shape = ModelShape::Square;
        assert!(Model::load_static_slice(b"invalid").is_err());
        let mut model = Selfie::new(shape).unwrap();
        let mut mask = vec![0.0; 256 * 256];
        assert!(model.segment(&[], Duration::ZERO, &mut mask).is_err());
        assert_eq!(model.runs, 0);
    }
}
