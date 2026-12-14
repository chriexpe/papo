//! Exercise negotiated matrix, range and plane layout through blur and a codec round trip.

use super::*;
use gstreamer_video::{VideoColorRange, VideoColorimetry, VideoInfo};

fn colour_caps(format: &str, base: &str, full: bool) -> gst::Caps {
    let mut caps = caps(format, 64, base);
    if full {
        let c = base.parse::<VideoColorimetry>().unwrap();
        let colour = VideoColorimetry::new(
            VideoColorRange::Range0_255,
            c.matrix(),
            c.transfer(),
            c.primaries(),
        );
        caps.make_mut().set("colorimetry", colour.to_string());
    }
    caps
}

fn solid(caps: &gst::Caps, [y, u, v]: [u8; 3]) -> gst::Buffer {
    let mut data = vec![y; 6144];
    if VideoInfo::from_caps(caps).unwrap().format() == VideoFormat::Nv12 {
        for pair in data[4096..].as_chunks_mut::<2>().0 {
            *pair = [u, v];
        }
    } else {
        data[4096..5120].fill(u);
        data[5120..].fill(v);
    }
    let mut buffer = gst::Buffer::from_mut_slice(data);
    buffer.make_mut().set_pts(gst::ClockTime::ZERO);
    buffer
}

fn check_colour(buffer: &gst::BufferRef, caps: &gst::CapsRef, expected: [u8; 3]) {
    let info = VideoInfo::from_caps(caps).unwrap();
    let video = gstreamer_video::VideoFrameRef::from_buffer_ref_readable(buffer, &info).unwrap();
    let y = video.plane_data(0).unwrap()[0];
    let uv = video.plane_data(1).unwrap();
    let v = if info.format() == VideoFormat::Nv12 {
        uv[1]
    } else {
        video.plane_data(2).unwrap()[0]
    };
    for (got, want) in [y, uv[0], v].into_iter().zip(expected) {
        assert!(got.abs_diff(want) <= 5, "{caps} {got} expected {want}");
    }
}

#[test]
fn uniform_chroma_survives_blur_in_both_formats_matrices_and_ranges() {
    let dir = tempfile::tempdir().unwrap();
    let (client, effects) = open(dir.path());
    select(&client, CameraBackground::Blur(75));
    let state = effects.open().current().unwrap();
    let mut processor = Processor::default();
    for format in ["I420", "NV12"] {
        for base in ["bt601", "bt709"] {
            for full in [false, true] {
                let caps = colour_caps(format, base, full);
                let expected = [112, 97, 173];
                let mut input = solid(&caps, expected);
                processor.frame(&state, &caps, &mut input).unwrap();
                check_colour(&input, &caps, expected);
            }
        }
    }
}

#[test]
#[ignore = "requires x264enc and avdec_h264"]
fn preview_and_h264_preserve_negotiated_colour() {
    let dir = tempfile::tempdir().unwrap();
    let (client, effects) = open(dir.path());
    select(&client, CameraBackground::Blur(75));
    let state = effects.open().current().unwrap();
    for format in ["NV12", "I420"] {
        for base in ["bt601", "bt709"] {
            for full in [false, true] {
                let caps = colour_caps(format, base, full);
                let expected = [112, 97, 173];
                let mut buffer = solid(&caps, expected);
                Processor::default()
                    .frame(&state, &caps, &mut buffer)
                    .unwrap();
                let graph = gst::parse::launch(
                    "appsrc name=src format=time ! tee name=t \
                    t. ! queue ! videoconvert ! video/x-raw,format=NV12 ! appsink name=preview sync=false async=false \
                    t. ! queue ! x264enc speed-preset=ultrafast tune=zerolatency ! avdec_h264 ! video/x-raw,format=I420 ! appsink name=decoded sync=false async=false"
                ).unwrap().downcast::<gst::Pipeline>().unwrap();
                let src = graph.by_name("src").unwrap().downcast::<AppSrc>().unwrap();
                src.set_caps(Some(&caps));
                graph.set_state(gst::State::Playing).unwrap();
                src.push_buffer(buffer).unwrap();
                src.end_of_stream().unwrap();
                let samples = ["preview", "decoded"].map(|name| {
                    graph
                        .by_name(name)
                        .unwrap()
                        .downcast::<AppSink>()
                        .unwrap()
                        .try_pull_sample(gst::ClockTime::from_seconds(4))
                });
                graph.set_state(gst::State::Null).unwrap();
                for sample in samples {
                    let sample = sample.unwrap();
                    let output = sample.caps().unwrap();
                    let actual = VideoInfo::from_caps(output).unwrap().colorimetry();
                    let wanted = VideoInfo::from_caps(&caps).unwrap().colorimetry();
                    assert_eq!(actual.range(), wanted.range(), "{output}");
                    assert_eq!(actual.matrix(), wanted.matrix(), "{output}");
                    check_colour(sample.buffer().unwrap(), output, expected);
                }
            }
        }
    }
}
