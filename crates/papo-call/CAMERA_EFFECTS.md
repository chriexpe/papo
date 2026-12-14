# Camera background effects — engineering ledger

Draft for review, December 2026. The camera stays open when the effect changes.
There are no new call messages, permissions, servers or screen processing steps.

## Ownership and failure policy

- The SDK restores the device-local effect and remembers the last blur strength.
  Desktop has a 0–100 slider, with Off separate because the minimum still blurs.
  Compose retains its three presets. Both clients offer Hills, Dusk and custom
  JPEG, PNG or WebP images. There is no cloud sync or image data in UniFFI events.
- The desktop picker saves up to eight distinct local images (8 MiB each) by
  content. Switching modes preserves saved copies. Select another effect to remove
  an inactive image. The active preference keeps a separate copy for compatibility.
  Desktop imports the previously active image on upgrade. Thumbnails share the
  capture decoder, orientation, transparency handling and image bounds. Only the
  thumbnails stay in the gallery in memory. Android has no saved gallery UI yet.
- The camera queue already drops its oldest buffers under pressure. Its streaming
  thread runs a synchronous probe on the tee sink, once for both consumers.
  No worker backlog, call-loop inference, additional encoder or bandwidth policy.
  With effects off the probe does no pixel mapping, copying, conversion or model
  initialization. The existing send handoff adds a small metadata ticket.
- A capture lease and selection revision fence processing, status updates, preview
  delivery and the output of the raw send queue. Revoked pictures are dropped.
  Frames already encoded or handed to transport cannot be recalled. A new
  selection, device or caps change starts a fresh processor. A discontinuity,
  repeated or backward timestamp, or gap over 250 ms clears the prior mask and
  forces fresh inference. The model, thread pool, quality controller, prepared
  background and conversion buffers survive these timing changes. bgmatte 0.1
  exposes this reset through a level change, so Papo restores the original
  level before processing the frame. Stopping the graph releases the local model.
- [bgmatte 0.1.0](https://github.com/Mumcord/bgmatte/tree/8364fddc47c3eebedbb89b7413b352829b52e575)
  leaves failed inputs untouched. Its high-level `Effects` can return success on
  later calls after reporting `Unavailable` once. Papo uses `Pipeline` directly
  with a custom `Segmenter` and `LevelController`. A failure latches a visible
  error. A freshly allocated black picture preserves timing and keeps the encoder
  watchdog alive. Drop the frame if even that fails. Reselect or reopen to retry.
  Normal segmentation errors can still reveal surroundings.
- Direct path for tightly packed limited-range BT.601 NV12. GStreamer maps actual
  strides and offsets for padded NV12 and I420, converts other matrices/ranges
  and scales to multiples of eight and back using reusable scratch. Retain the
  negotiated caps across appsink/appsrc. Camera capture tops out at 1280×720
  (or portrait) at 30 fps. The downstream send ladder can still scale or suspend.

## Inference decision

Isolated release comparison on the same clip, queue, tee, x264 and bgmatte CPU
pipeline. First 90 frames blur 70, then 90 replacement. Full runs the 256² model
180 times. Light runs the 256×144 model 90 times, reusing the mask at intermediate
timestamps. Values in ms, median / p95 / p99. Initialization is model construction,
excluding first inference. Mask MAE compares raw probabilities against ORT.

| CPU backend | Init | Full inference | Full blur | Full image | Light blur p95 | Full MAE | Stripped Linux probe MiB |
|---|---:|---|---|---|---:|---:|---:|
| ORT 1.23.2, one thread | 14.06 | 4.28 / 4.89 / 5.41 | 8.50 / 9.61 / 10.57 | 8.01 / 8.83 / 9.75 | 4.80 | reference | 2.35 + 21.29 runtime |
| RTen 0.28, four threads | 1.62 | 3.09 / 3.98 / 4.77 | 7.28 / 8.48 / 10.73 | 6.64 / 7.52 / 9.27 | 5.49 | 6.83e-8 | 6.56 |
| Tract ONNX 0.23.11 | 45.80 | 8.03 / 8.76 / 9.25 | 17.89 / 19.41 / 20.17 | 15.04 / 16.01 / 17.60 | 11.84 | 4.68e-7 | 24.16 |

Each probe included the two [unchanged models and their provenance](models/README.md).
Probe sizes exclude installed GStreamer. The Tract adapter copied the input tensor
and called the runnable plan per inference. Symbolic `batch_size` failed in Resize.
Fixing the input alone conflicted with Conv shape facts. Ignoring output shapes
and value info and specifying a fixed 1×3×H×W input worked for both models.
RTen loaded both directly. Light MAE was 1.96e-8 for RTen and 4.50e-7 for Tract.
These results describe these adapters and weights only.

RTen at one and two threads measured 14.85 and 10.49 ms full blur p95. Use a
capture-local pool of up to four desktop threads. Android conservatively starts
Light on two or fewer threads. The battery flag stays set on Android, so there
is no automatic promotion there. Desktop Auto uses bgmatte's 60% frame budget
and hysteresis. RTen still allocates model outputs. The pipeline reuses mask,
blur and conversion buffers. Retry, switching and resizing incur fresh setup.

bgmatte and RTen are MIT OR Apache-2.0. Google's models and their ONNX Community
conversions are Apache-2.0. The illustrations are original. Package notices
are in `notices/licenses/camera-effects`. The published bgmatte still compiles
dynamic ORT bindings, but this path never initializes them or ships a runtime.
A separate default-on optional `onnx` feature patch passed upstream tests with
and without ORT, Clippy and docs. No fork dependency or upstream submission.

## Quality and alternatives

The [Meet pipeline](https://research.google/blog/background-features-in-google-meet-powered-by-web-ml/)
and [MediaPipe](https://ai.google.dev/edge/mediapipe/solutions/vision/image_segmenter)
informed the model and edge checks. Reviewed Jitsi's BackgroundFrameProcessor,
LinuxBroadcast's temporal smoothing, OBS's MaskCompositor and GStreamer Rust's
segmentation overlay. Retained bgmatte's guided refinement, motion-weighted
temporal smoothing, foreground-aware reduced-resolution blur, light wrap and
cover crop. No code incorporated from those references. PaddleSeg's replacement
example, multiclass models and RVM's four recurrent outputs provided no clear
reason to add a second model family or recurrent state. No performance claims
for those alternatives.

Inspected real signing footage with hair, moving hands and a busy background.
The face stayed distinct, with some arm and hand fringing. A second clip of a
person approaching under simulated changing illumination showed soft hair and
lost outline detail on a distant dark subject. No ground-truth quality score.

The existing camera exposes ordinary raw system memory. A VA encoder downstream
still needs an upload. DMA-BUF/EGL/Vulkan, D3D11, CoreVideo/Metal and
AHardwareBuffer/EGL would require different capture negotiation, synchronization
and preview handling. No portable GPU-resident path was established. Keep CPU
compositing until measurements justify that extra interop.

## Reproduction

CachyOS Linux 7.3.8 x86-64, Ryzen 9 7900X, 61 GiB RAM, Radeon RX 7900 XTX,
GStreamer 1.28.9, Rust 1.99.1. Use the [Xiph silent CIF clip](https://media.xiph.org/video/derf/y4m/silent_cif.y4m)
(SHA-256 `69f28af5b3700f87078137967fb414d681c7fb587822af4d839dbe3ada2473dc`).
The source is upscaled to test processing cost. Do not commit clips.

```sh
ffmpeg -i silent_cif.y4m -vf 'fps=30,scale=1280:1048,crop=1280:720,setsar=1,format=nv12' \
  -frames:v 180 -f rawvideo silent.nv12
export PAPO_CAMERA_NV12="$PWD/silent.nv12"
export CARGO_PROFILE_RELEASE_LTO=false CARGO_PROFILE_RELEASE_CODEGEN_UNITS=8
for mode in off blur image; do
  PAPO_EFFECT="$mode" cargo test --release --locked --offline -p papo-call --lib camera_clip -- --ignored --nocapture
done
```

Default x264 ultrafast zerolatency. Set `PAPO_ENCODER=va` for vah264enc without
B-frames or `vp8` for realtime VP8. For `PAPO_COLOR=bt709` append
`:in_color_matrix=bt601:out_color_matrix=bt709` to the scale filter.
The second source was [Intel face-demographics-walking](https://github.com/intel-iot-devkit/sample-videos/blob/master/face-demographics-walking.mp4),
starting at 4 s, with `fps=30,scale=1280:720,eq=brightness='-0.16*(1+sin(t*2))':eval=frame,format=nv12`.

The benchmark clocks six seconds through capture pacing, leaky queue, converter,
scaler, videorate, production probe, preview and guarded encoder queue, with a
concurrent synthetic 48 kHz Opus stream. Sinks discard output. It excludes UI
painting, physical camera latency, the appsrc bridge, WebRTC and network.
The separate I420 integration test exercises the real bridge and preview.
Use the printed test executable directly with `camera_clip --ignored --nocapture`
for resource sampling, excluding Cargo. CPU is process user + system time divided
by wall time (100% = one logical core). RSS is the median after 1 s and sampled
high-water mark from Linux procfs at 50 ms intervals. First frame includes setup.
Processing excludes that frame. Capture-to-encoded includes videorate buffering.

## Measurements

Desktop runs, ms unless indicated. Full quality at 30 inferences/s. Each row
delivered 180 preview frames, 180 encoded frames and 301 Opus buffers including
drain. All rows had 180 distinct inputs with zero videorate drops or
duplicates. The first seven rows ran after builds finished. Short samples on a development host are sensitive to concurrent builds.

| 720p30 | Processing median / p95 / p99 | First | Capture to encoded median / p95 / p99 | CPU % | RSS MiB median / peak | Opus gap p99 |
|---|---|---:|---|---:|---|---:|
| x264 off | 0.001 / 0.002 / 0.011 | 0.001 | 34.03 / 34.20 / 34.42 | 12.5 | 72.4 / 72.4 | 20.06 |
| x264 blur | 7.18 / 8.56 / 8.96 | 12.95 | 41.20 / 42.51 / 44.31 | 59.1 | 91.0 / 91.0 | 20.04 |
| x264 Hills | 6.73 / 8.28 / 9.42 | 39.98 | 40.80 / 42.59 / 49.15 | 59.1 | 97.6 / 97.6 | 20.05 |
| x264 BT.709 blur | 16.29 / 18.21 / 19.09 | 23.23 | 50.38 / 52.32 / 53.34 | 104.0 | 95.0 / 95.0 | 20.06 |
| VA off | <0.001 / 0.002 / 0.002 | 0.002 | 36.37 / 36.47 / 36.51 | 3.6 | 88.6 / 88.6 | 20.07 |
| VA blur | 7.20 / 8.51 / 9.18 | 13.60 | 43.55 / 44.84 / 45.59 | 50.8 | 107.9 / 107.9 | 20.05 |
| VA Hills | 6.74 / 8.12 / 9.24 | 38.94 | 43.10 / 44.62 / 47.62 | 49.8 | 113.9 / 115.4 | 20.06 |
| x264 dim walking, Hills | 6.92 / 8.54 / 8.91 | 40.18 | 40.97 / 42.60 / 50.19 | 68.6 | 98.5 / 98.5 | 20.06 |
| VA with Vulkan load, off | 0.002 / 0.003 / 0.004 | 0.002 | 36.47 / 37.68 / 67.02 | 4.9 | 89.6 / 89.6 | 20.09 |
| VA with Vulkan load, blur | 9.20 / 12.63 / 14.76 | 13.46 | 45.92 / 54.91 / 80.51 | 63.6 | 108.4 / 108.5 | 20.09 |

Off ran zero inferences. The first GstMemory pointer stayed identical across
the probe on 180/180 off frames. Writable mapping changed it on 180/180 enabled
frames in this graph (1,382,400 visible bytes/frame). BT.709 also takes two
full-frame conversions. Earlier x264 blur p95 was 9.70 ms for BT.601 and
19.73–27.92 ms for BT.709 during builds. The 10 ms target is conditional on format and load.

An offscreen FFmpeg 3840×2160 Vulkan average blur (12×12 settings) brought the
discrete card's busy counter to 98–99% from 8–10%. No dropped or duplicated
frames in the two loaded rows. VA process DRM fdinfo showed 28,432 KiB VRAM,
14,000 KiB GTT and ~0.46 s encode engine time per clip. Capture-to-encoded
includes any waits and uploads. Driver copies and synchronization timings
were not isolated. A separate VA blur run during compilation lost four of 180
inputs before videorate, which duplicated four, with 49.10 ms processing p95.
The corresponding off run lost none. Synthetic Opus cadence only measures output timing. Physical audio and
echo cancellation under load still need device tests.

### Repeated frame gaps

Run `cargo test --locked -p papo-call --lib slow_camera -- --ignored --nocapture`.
This desktop test feeds synthetic 720p NV12 frames with timestamps 333 ms apart
and a 3840×2160 custom JPEG generated from Hills. It times the shared processor
without capture pacing or encoding. The control drops the processor on each gap
to reproduce the previous behavior. Each run measures 100 frames after startup.

| Processing time in ms | Run 1 median / p95 / p99 | Run 2 median / p95 / p99 |
| --- | ---: | ---: |
| Rebuild on each gap | 215.85 / 315.78 / 339.45 | 182.22 / 194.38 / 195.23 |
| Reset history in place | 6.27 / 7.35 / 8.01 | 6.36 / 7.58 / 8.05 |

The first frame still loads the model and prepares the image (176 and 188 ms
with reuse enabled). Physical low-light camera behavior was not measured here.

## Distribution and verification

- SDK gate passed, including 2,194 Rust tests. Optional backend drift checks
  were skipped without PAPO_BACKEND. The desktop and shared workspace gate
  passed (4,158 passed, 51 ignored, overlaps SDK). The opt-in benchmark ran
  separately. Coverage includes startup cancellation, capture takeover, encoder
  recovery, publication suspension and resumption, device replacement, preview
  revocation and frame ownership. New tests exercise failed model/input, bad
  images, corrupt preferences, truncated frames, black output, reselection,
  stale tickets, strides, timing, resizing and concurrent preview and publishing.
  Device and call lifecycle suites mostly use synthetic cameras with effects off.
- Linux offline desktop build and staged license install passed. Cargo vendoring
  and locked metadata resolution succeeded offline with an empty Cargo home.
  Ran the host-built benchmark inside the Freedesktop 26.08 runtime (GStreamer
  1.28.6). VP8 blur and x264 Hills each took 180 distinct inputs through both
  arms. Processing p95 was 9.86 and 15.21 ms during builds. Full WebKit Flatpak
  bundle and sandboxed physical camera access remain unverified.
- Native Linux preview passed with Iriun Webcam while the camera portal reported
  no cameras. In that case Papo checks for virtual video nodes, asks for portal
  permission, then lists capture-capable V4L2 loopback devices through GStreamer.
  This fallback is disabled in Flatpak and when the portal reports a camera.
  The opt-in `live_loopback_preview` test selects the device named by
  `PAPO_TEST_LOOPBACK_CAMERA`, receives five local frames each with effects off,
  blur and Hills, and checks preview shutdown. It does not assess visual quality
  or send video to another participant.
- Android arm64-v8a, API 31 minimum, NDK 30. Rust/UniFFI, Compose formatting,
  lint and 74 JVM tests passed. Fresh debug artifacts compared with 22322092
  using the same ABI and flags. APK 160,608,756 → 166,093,426 bytes (+5.23 MiB),
  AAB 57,020,537 → 59,405,165 (+2.27 MiB). Stripped SDK library 65,780,344 →
  71,186,744 bytes. Notices present in both. All five APK libraries had 0x4000
  ELF LOAD alignment. APK zipalign -c -P 16 -v 4 passed. SDK dependencies are
  Android system libraries and packaged libc++_shared. No ORT shared object.
  Release signing, Play-delivered splits, a physical ARM64 30-minute run,
  battery, thermal throttling, foreground transitions, camera/audio and MediaCodec
  interaction remain open. Only an emulator was attached.
- Windows and macOS packaging scripts include notices. Native builds, signing,
  notarization, D3D11 and VideoToolbox were not exercised. There is no ARM64
  performance comparison. Desktop and Android hardware call smoke tests remain
  necessary before release. Android uses the existing call preview. Standalone
  Test camera is available on desktop.
