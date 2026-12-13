//! Repacking reads every layout Camera2 hands out, turns frames the right way, and refuses
//! planes that lie about their sizes.

use super::*;

/// A planar 4 × 2 frame whose luma bytes name their position (row * 10 + column) and whose
/// chroma is 100 + position for U and 200 + position for V, with `padding` bytes after each row.
fn planar(padding: usize) -> (Vec<u8>, Vec<u8>, Vec<u8>) {
    let row = |width: usize, rows: usize, base: u8| {
        let mut bytes = Vec::new();
        for y in 0..rows {
            for x in 0..width {
                bytes.push(base + u8::try_from(y * 10 + x).unwrap());
            }
            bytes.extend(std::iter::repeat_n(0xEE, padding));
        }
        bytes
    };
    (row(4, 2, 0), row(2, 1, 100), row(2, 1, 200))
}

fn frame<'a>(y: &'a [u8], u: &'a [u8], v: &'a [u8], stride: usize) -> Yuv420<'a> {
    Yuv420 {
        width: 4,
        height: 2,
        y: Plane {
            bytes: y,
            row_stride: 4 + stride,
            pixel_stride: 1,
        },
        u: Plane {
            bytes: u,
            row_stride: 2 + stride,
            pixel_stride: 1,
        },
        v: Plane {
            bytes: v,
            row_stride: 2 + stride,
            pixel_stride: 1,
        },
    }
}

#[test]
fn a_padded_planar_frame_is_packed_as_it_is() {
    let (y, u, v) = planar(3);
    let mut out = vec![0; i420_bytes(4, 2)];
    write_i420(&frame(&y, &u, &v, 3), Rotation::Upright, &mut out).unwrap();
    assert_eq!(out, [0, 1, 2, 3, 10, 11, 12, 13, 100, 101, 200, 201]);
}

#[test]
fn interleaved_chroma_is_read_through_its_pixel_stride() {
    // NV21 as Camera2 hands it: V and U share one buffer, a pixel stride of 2 apart.
    let y: Vec<u8> = vec![0, 1, 2, 3, 10, 11, 12, 13];
    let vu = [200, 100, 201, 101];
    let frame = Yuv420 {
        width: 4,
        height: 2,
        y: Plane {
            bytes: &y,
            row_stride: 4,
            pixel_stride: 1,
        },
        u: Plane {
            bytes: &vu[1..],
            row_stride: 4,
            pixel_stride: 2,
        },
        v: Plane {
            bytes: &vu[..3],
            row_stride: 4,
            pixel_stride: 2,
        },
    };
    let mut out = vec![0; i420_bytes(4, 2)];
    write_i420(&frame, Rotation::Upright, &mut out).unwrap();
    assert_eq!(&out[8..], [100, 101, 200, 201]);
}

#[test]
fn a_quarter_turn_stands_a_landscape_frame_up() {
    let (y, u, v) = planar(0);
    let mut out = vec![0; i420_bytes(2, 4)];
    write_i420(&frame(&y, &u, &v, 0), Rotation::Quarter, &mut out).unwrap();
    // Turned clockwise, the bottom row becomes the left column.
    assert_eq!(&out[..8], [10, 0, 11, 1, 12, 2, 13, 3]);
    assert_eq!(&out[8..], [100, 101, 200, 201]);
}

#[test]
fn every_turn_puts_the_top_left_corner_where_it_belongs() {
    let (y, u, v) = planar(0);
    let corner = |rotation| {
        let (width, height) = rotation_size(rotation);
        let mut out = vec![0; i420_bytes(width, height)];
        write_i420(&frame(&y, &u, &v, 0), rotation, &mut out).unwrap();
        let at = out.iter().position(|byte| *byte == 0).unwrap();
        (at % width, at / width)
    };
    assert_eq!(corner(Rotation::Upright), (0, 0));
    assert_eq!(corner(Rotation::Quarter), (1, 0));
    assert_eq!(corner(Rotation::Half), (3, 1));
    assert_eq!(corner(Rotation::ThreeQuarters), (0, 3));
}

fn rotation_size(rotation: Rotation) -> (usize, usize) {
    rotation.turned(4, 2)
}

#[test]
fn planes_shorter_than_they_claim_are_refused() {
    let (y, u, v) = planar(0);
    let short = &y[..7];
    let mut out = vec![0; i420_bytes(4, 2)];
    assert_eq!(
        write_i420(&frame(short, &u, &v, 0), Rotation::Upright, &mut out),
        Err(FrameError::ShortPlane)
    );
    let mut odd = frame(&y, &u, &v, 0);
    odd.width = 3;
    assert_eq!(
        write_i420(&odd, Rotation::Upright, &mut out),
        Err(FrameError::Shape)
    );
    let mut small = vec![0; 3];
    assert_eq!(
        write_i420(&frame(&y, &u, &v, 0), Rotation::Upright, &mut small),
        Err(FrameError::Output)
    );
}

#[test]
fn only_right_angles_are_turns() {
    assert_eq!(Rotation::from_degrees(270), Some(Rotation::ThreeQuarters));
    assert_eq!(Rotation::from_degrees(45), None);
}
