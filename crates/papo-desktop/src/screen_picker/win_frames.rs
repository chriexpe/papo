//! Reads the selected window's BGRA texture on the capture worker. Only
//! that thread touches the immediate context. A CPU-readable staging texture
//! is reused until the window changes size. Mapped memory is borrowed only
//! while the feed packs a copy and never leaves the worker.

#![expect(unsafe_code, reason = "D3D11 device creation, texture copy and map")]

use papo_call::{BgraFrame, ScreenFrames};
use windows::Graphics::Capture::Direct3D11CaptureFrame;
use windows::Graphics::DirectX::Direct3D11::IDirect3DDevice;
use windows::Win32::Foundation::{E_FAIL, HMODULE};
use windows::Win32::Graphics::Direct3D::{D3D_DRIVER_TYPE_HARDWARE, D3D_DRIVER_TYPE_WARP};
use windows::Win32::Graphics::Direct3D11::{
    D3D11_CPU_ACCESS_READ, D3D11_CREATE_DEVICE_BGRA_SUPPORT, D3D11_MAP_READ,
    D3D11_MAPPED_SUBRESOURCE, D3D11_SDK_VERSION, D3D11_TEXTURE2D_DESC, D3D11_USAGE_STAGING,
    D3D11CreateDevice, ID3D11Device, ID3D11DeviceContext, ID3D11Texture2D,
};
use windows::Win32::Graphics::Dxgi::IDXGIDevice;
use windows::Win32::System::WinRT::Direct3D11::{
    CreateDirect3D11DeviceFromDXGIDevice, IDirect3DDxgiInterfaceAccess,
};
use windows::core::{Interface, Result};

pub(super) struct Reader {
    pub(super) device: IDirect3DDevice,
    d3d: ID3D11Device,
    context: ID3D11DeviceContext,
    staging: Option<(u32, u32, ID3D11Texture2D)>,
    packed: Vec<u8>,
}

impl Reader {
    pub(super) fn new() -> Result<Self> {
        let mut device = None;
        for driver in [D3D_DRIVER_TYPE_HARDWARE, D3D_DRIVER_TYPE_WARP] {
            // SAFETY: default adapter, no borrowed device inputs, valid output slot.
            let result = unsafe {
                D3D11CreateDevice(
                    None,
                    driver,
                    HMODULE::default(),
                    D3D11_CREATE_DEVICE_BGRA_SUPPORT,
                    None,
                    D3D11_SDK_VERSION,
                    Some(&raw mut device),
                    None,
                    None,
                )
            };
            if result.is_ok() {
                break;
            }
        }
        let d3d = device.ok_or(E_FAIL)?;
        let dxgi: IDXGIDevice = d3d.cast()?;
        // SAFETY: both interfaces refer to this worker's live device.
        let device = unsafe { CreateDirect3D11DeviceFromDXGIDevice(&dxgi)? }.cast()?;
        // SAFETY: only this worker uses the device’s immediate context.
        let context = unsafe { d3d.GetImmediateContext()? };
        Ok(Self {
            device,
            d3d,
            context,
            staging: None,
            packed: Vec::new(),
        })
    }

    /// Returns whether a complete frame was delivered to the feed.
    pub(super) fn push(
        &mut self,
        frame: &Direct3D11CaptureFrame,
        feed: &ScreenFrames,
    ) -> Result<bool> {
        let surface: IDirect3DDxgiInterfaceAccess = frame.Surface()?.cast()?;
        // SAFETY: the frame owns the surface through the copy. The interface
        // and its description come directly from this device's frame pool.
        let source: ID3D11Texture2D = unsafe { surface.GetInterface()? };
        let mut desc = D3D11_TEXTURE2D_DESC::default();
        // SAFETY: desc is writable for the duration of the call.
        unsafe { source.GetDesc(&raw mut desc) };
        let texture = (desc.Width, desc.Height);
        let content = frame.ContentSize()?;
        let Some((width, height)) = visible_size(content.Width, content.Height, texture) else {
            // The current pool has clipped an enlarged window. Wait for
            // a complete frame from the resized pool.
            return Ok(false);
        };
        if self
            .staging
            .as_ref()
            .is_none_or(|(w, h, _)| (*w, *h) != texture)
        {
            desc.Usage = D3D11_USAGE_STAGING;
            desc.BindFlags = 0;
            desc.MiscFlags = 0;
            desc.CPUAccessFlags = D3D11_CPU_ACCESS_READ.0 as u32;
            let mut staging = None;
            // SAFETY: same texture geometry, with staging flags and no initial data.
            unsafe {
                self.d3d
                    .CreateTexture2D(&raw const desc, None, Some(&raw mut staging))?;
            }
            self.staging = Some((texture.0, texture.1, staging.ok_or(E_FAIL)?));
        }
        let (_, _, staging) = self.staging.as_ref().ok_or(E_FAIL)?;
        let mut mapped = D3D11_MAPPED_SUBRESOURCE::default();
        // SAFETY: identical BGRA geometry, same device, the staging resource
        // is unmapped between copies. Map waits for the GPU copy to finish.
        unsafe {
            self.context.CopyResource(staging, &source);
            self.context
                .Map(staging, 0, D3D11_MAP_READ, 0, Some(&raw mut mapped))?;
        }
        let row = width as usize * 4;
        // SAFETY: the BGRA staging texture is mapped for reading until
        // Unmap. D3D guarantees the actual pixels in each row, not the padding.
        let pixels = unsafe { packed_pixels(&mapped, row, height as usize, &mut self.packed) };
        let complete = pixels.is_some();
        if let Some(pixels) = pixels {
            feed.push(BgraFrame {
                width,
                height,
                bytes_per_row: row,
                pixels,
            });
        }
        // SAFETY: one successful Map of subresource zero. The feed copied the pixels.
        unsafe { self.context.Unmap(staging, 0) };
        Ok(complete)
    }
}

/// A smaller window leaves undefined pixels at the right and bottom
/// of the old texture. Only the content rectangle is readable.
fn visible_size(width: i32, height: i32, texture: (u32, u32)) -> Option<(u32, u32)> {
    let (w, h) = (u32::try_from(width).ok()?, u32::try_from(height).ok()?);
    (w > 0 && h > 0 && w <= texture.0 && h <= texture.1).then_some((w, h))
}

/// Returns just the initialized bytes, reusing scratch space for padded rows.
///
/// # Safety
/// The mapping must expose `height` readable rows with `row` initialized bytes
/// each at the specified pitch, disjoint from the scratch buffer.
unsafe fn packed_pixels<'a>(
    mapped: &'a D3D11_MAPPED_SUBRESOURCE,
    row: usize,
    height: usize,
    scratch: &'a mut Vec<u8>,
) -> Option<&'a [u8]> {
    let stride = mapped.RowPitch as usize;
    let data = mapped.pData.cast::<u8>();
    if data.is_null() || row == 0 || height == 0 || stride < row {
        return None;
    }
    let length = row.checked_mul(height)?;
    if stride == row {
        // SAFETY: these rows are consecutive without any padding.
        return Some(unsafe { std::slice::from_raw_parts(data, length) });
    }
    scratch.resize(length, 0);
    for (y, output) in scratch.chunks_exact_mut(row).enumerate() {
        // SAFETY: each row is readable for exactly row bytes. Padding
        // after the last row need not be mapped.
        let pixels = unsafe { std::slice::from_raw_parts(data.add(y * stride), row) };
        output.copy_from_slice(pixels);
    }
    Some(scratch)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_shrinking_window_uses_its_new_size_but_a_clipped_frame_waits() {
        let texture = (640, 480);
        assert_eq!(visible_size(640, 480, texture), Some(texture));
        assert_eq!(visible_size(400, 240, texture), Some((400, 240)));
        for (w, h) in [(641, 480), (400, 481), (0, 12), (16, -1)] {
            assert_eq!(visible_size(w, h, texture), None);
        }
    }

    #[test]
    fn a_mapped_frame_never_reads_padding_after_the_last_row() {
        let mut data = [1_u8, 2, 3, 4, 99, 99, 99, 99, 5, 6, 7, 8];
        let mapped = D3D11_MAPPED_SUBRESOURCE {
            pData: data.as_mut_ptr().cast(),
            RowPitch: 8,
            DepthPitch: 12,
        };
        let mut scratch = Vec::new();
        // SAFETY: two four-byte rows begin at offsets zero and eight.
        let packed = unsafe { packed_pixels(&mapped, 4, 2, &mut scratch) };
        assert_eq!(packed, Some([1, 2, 3, 4, 5, 6, 7, 8].as_slice()));
        // SAFETY: a single eight-byte row is contiguous.
        let direct = unsafe { packed_pixels(&mapped, 8, 1, &mut scratch) }.unwrap();
        assert_eq!(direct.as_ptr(), data.as_ptr());
    }
}
