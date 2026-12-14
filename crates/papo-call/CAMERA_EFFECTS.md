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
  thread runs one probe on the rate converter's input, after scaling and
  before duplication. The tee shares the result with both consumers. No frame
  backlog, call-loop inference, additional encoder or bandwidth policy.
  With effects off the probe does no pixel mapping, copying, conversion or model
  initialization. The existing send handoff adds a small metadata ticket.
- A capture lease and selection revision fence processing, status updates, preview
  delivery and the output of the raw send queue. Revoked pictures are dropped.
  Frames already encoded or handed to transport cannot be recalled. A new
  device starts a fresh processor. A selection or caps change, discontinuity,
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
Light on two or fewer threads. Desktop defaults to Auto. The SDK persists
Light, Auto or Full independently of the chosen background. Explicit Auto
uses bgmatte's 60% frame budget and hysteresis on both platforms. There is no
live battery or thermal signal. A future host policy could feed power changes
to the controller and cap Auto during thermal pressure after device testing.
The generated Kotlin API exposes `setCameraEffectQuality` and a `quality` field
on `FfiCameraEffectState`. Use `status` for the actual running level.

RTen still allocates model outputs. Changing blur strength updates the mixer.
Switching images reuses same-size pipeline storage when available. Resizing
keeps the selected decoded photo and rebuilds the size-dependent buffers.
Caps changes replace pixel conversion resources. A shape change loads only the
new model and reuses the capture-local pool. Off, terminal failure and capture
teardown release active processing resources.

bgmatte and RTen are MIT OR Apache-2.0. Google's models and their ONNX Community
conversions are Apache-2.0. The illustrations are original. Package notices
are in `notices/licenses/camera-effects`. The published bgmatte still compiles
dynamic ORT bindings, but this path never initializes them or ships a runtime.
A separate default-on optional `onnx` feature patch passed upstream tests with
and without ORT, Clippy and docs. See upstream status below.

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
scaler, production probe, videorate, preview and guarded encoder queue, with a
concurrent synthetic 48 kHz Opus stream. Sinks discard output. It excludes UI
painting, physical camera latency, the appsrc bridge, WebRTC and network.
The separate I420 integration test exercises the real bridge and preview.
Use the printed test executable directly with `camera_clip --ignored --nocapture`
for resource sampling, excluding Cargo. CPU is process user + system time divided
by wall time (100% = one logical core). RSS is the median after 1 s and sampled
high-water mark from Linux procfs at 50 ms intervals. First frame includes setup.
Processing excludes that frame. Capture-to-encoded includes videorate buffering.

## Original measurements before the cadence changes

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

### Repeated frame gaps before asynchronous preparation

Run `cargo test --locked -p papo-call --lib slow_camera -- --ignored --nocapture`.
This desktop test feeds synthetic 720p NV12 frames with timestamps 333 ms apart
and a 3840×2160 custom JPEG generated from Hills. It times the shared processor
without capture pacing or encoding. The control drops the processor on each gap
to reproduce the previous behavior. Each run measures 100 frames after startup.

| Processing time in ms | Run 1 median / p95 / p99 | Run 2 median / p95 / p99 |
| --- | ---: | ---: |
| Rebuild on each gap | 215.85 / 315.78 / 339.45 | 182.22 / 194.38 / 195.23 |
| Reset history in place | 6.27 / 7.35 / 8.01 | 6.36 / 7.58 / 8.05 |

The synchronous first frame loaded the model and prepared the image (176 and 188 ms
with reuse enabled). Physical low-light camera behavior was not measured here.

## Source cadence and ownership review

Four seconds of paced synthetic 1280×720 NV12 through `CameraCapture::open`,
including the real leaky queue, conversion, scaling and rate negotiation.
The low-light simulation advertises 30 fps with sparse capture timestamps.
A reference timestamp identifies each input without reading its pixels. The
benchmark observes output at the tee, before UI and encoder scheduling. Run
the test executable on its own to exclude Cargo from CPU and peak RSS.

```sh
PAPO_FPS=5 PAPO_EFFECT=blur cargo test --locked -p papo-call --lib camera_cadence -- --ignored --nocapture
```

Repeat with 3, 10, 15, 30 and 60 fps. The control used the same probes with
the processor from 44b4eb04 after rate conversion. Each pair is control → new
in the optimized test profile on the Linux desktop. CPU is user + system time
over wall time from wait4, with 100% equal to one core. RSS is process peak in
MiB. Each blur pass ran one inference and one composite at Full quality.

| Source fps | Unique inputs | Repeated outputs | Outputs | Passes | CPU % | Peak RSS |
|---:|---:|---:|---:|---:|---:|---:|
| 3 | 12 | 100 | 112 | 112 → 12 | 60.0 → 8.8 | 49.6 → 48.2 |
| 5 | 20 | 96 | 116 | 116 → 20 | 65.5 → 12.2 | 49.8 → 48.1 |
| 10 | 40 | 79 | 119 | 119 → 40 | 59.2 → 21.5 | 48.9 → 48.3 |
| 15 | 60 | 60 | 120 | 120 → 60 | 58.0 → 31.7 | 48.4 → 48.2 |
| 30 | 120 | 1 | 121 | 121 → 120 | 61.9 → 60.7 | 49.6 → 47.6 |

All source IDs arrived, zero rate drops. Output timestamps were spaced at
1/30 s, including repeats. These are finite streams. The last input and EOS
determine the tail length. Repeats count outputs minus unique IDs, including
the terminal repeat that the element's duplicate counter omits. The counters
alone were 99, 95, 78, 59 and 0 respectively. Pacing timestamps do not imply
uniform wall-clock arrival. A slow source still produces bursts.

| fps | Processing median / p95 / p99, ms | Submission to tee median / p95 / p99, ms |
|---:|---|---|
| 3 | 8.57 / 10.30 / 11.34 → 9.22 / 10.82 / 10.82 | 99.07 / 377.27 / 380.57 → 11.02 / 343.60 / 344.24 |
| 5 | 9.15 / 10.48 / 14.26 → 8.40 / 10.29 / 10.29 | 77.07 / 229.07 / 232.87 → 10.43 / 209.35 / 210.00 |
| 10 | 8.18 / 9.42 / 9.73 → 8.30 / 9.78 / 9.81 | 24.93 / 109.34 / 115.35 → 8.75 / 109.12 / 109.87 |
| 15 | 8.03 / 9.30 / 9.99 → 8.63 / 10.45 / 11.06 | 16.44 / 75.82 / 80.31 → 9.28 / 76.23 / 77.22 |
| 30 | 8.43 / 10.06 / 10.66 → 8.41 / 9.87 / 10.21 | 8.54 / 10.51 / 24.66 → 8.51 / 9.93 / 10.58 |

Processing excludes the first pass. The low-rate tails have very few samples.
Latency includes every repeated output, timed against its own source ID.
At 5 fps Off still produced 116 outputs, zero processing and 1.7% CPU.

An unrestricted pre-rate probe processed all 240 inputs of a 60 fps camera
and discarded 119 downstream. A drop-only limiter before conversion now takes
240 → 120 when the source offers only rates above 30. This produced 120
inferences, 120 composites, 121 outputs, 60.8% CPU and 48.3 MiB peak RSS.
Applying the limiter unconditionally discarded a 30 fps picture at 99,999,999 ns
due to rounding. Sources that offer 30 fps or below keep the original chain.
If a multi-mode device nevertheless negotiates a faster mode, it can still
incur extra work. The limiter decision is made at open.

**Memory traffic.** Downstream of videorate every blur input was shared and
every writable map replaced the GstMemory. Immediately upstream all the
synthetic NV12 buffers were writable and none changed memory. The tee had not
yet handed them to its arms in either case. Videorate retains a reference to
repeat or retime the input. At 5 fps this removed 116 copy-on-write payloads
of 1,382,400 bytes, about 153 MiB in four seconds. This measures buffer identity
and visible bytes, not bus transactions. Camera drivers, conversion scratch,
preview packing and encoder uploads may still copy. Black replacement allocates
a new buffer deliberately. No pixel hashes or GPU interop were added.

### Preparing photos and switching effects

One worker job per capture can own the pipeline during photo decoding, cropping,
scaling and preparation. It receives no camera buffer or capture lease. The probe
polls once per source frame and sends timed black while loading. The next
selection never waits for a result on the streaming thread. A running decode
cannot be interrupted inside the decoder. Cancellation checks between stages,
a single occupied slot, revision and dimension checks discard superseded work.
Stopping a capture can leave the current decode finishing in the background.
Image bounds cover both decoder output and expanded RGB, each at most 64 MiB.
These bounds do not cap total process RSS.

With `PAPO_FPS=30 PAPO_EFFECT=switch`, the test starts with a custom 3840×2160
JPEG, switches to blur after a second, requests the image at two seconds,
cancels it one frame later and selects it again at three seconds. The same
test on 44b4eb04 blocked the first pass for 177.85 ms, lost nine source frames
before videorate and ran 121 passes, one superseded before delivery. With the
worker the first pass returned in 2.59 ms and all 120 inputs reached videorate.
107 were composited and 13 safe black outputs covered startup, cancellation and
the final switch (6, 1 and 6 frames). The first visible replacement still takes
about 200 ms. No stale photo was allowed through on cancellation.

| Switch test | Processing median / p95 / p99, ms | Nonblank input to tee median / p95 / p99, ms | CPU % | Peak RSS MiB |
|---|---|---|---:|---:|
| Synchronous | 7.56 / 9.69 / 175.48 | 7.93 / 183.64 / 200.49 | 72.1 | 151.9 |
| Worker | 7.48 / 9.40 / 10.34 | 7.72 / 9.47 / 10.42 | 66.1 | 198.6 |

Worker processing time covers polling and compositing, excluding worker CPU and
the fallback fill. Process CPU and peak RSS include generating the JPEG and all
threads. Peak RSS rose by 46.7 MiB in this workload. Measure memory on phones
before increasing capture limits or retaining more than one decoded photo.

### Color and audio

The shipped path still uses GStreamer for other matrices and ranges. The
720p30 BT.709 control measured 16.78 / 18.52 / 19.04 ms. After moving the probe
it measured 16.89 / 18.69 / 19.62 ms and 93.3% CPU. The matrix conversion cost
remained. A separate local bgmatte prototype uses the negotiated encoding at
model resolution and when preparing the replacement. Its matching 120-frame
BT.709 blur run measured 8.79 / 10.36 / 10.81 ms and 63.1% CPU, versus
17.72 / 20.03 / 21.62 ms with GStreamer in the comparison run. A loaded
prototype run lost six source frames. Both are short desktop measurements.
Using the prototype in production would require carrying a fork until upstream
ships a compatible version. Keep the correct conversions and original caps.

The codec test `preview_and_h264_preserve_negotiated_colour` checks actual
samples, matrix and range through NV12 preview and x264 → avdec_h264 for
NV12 and I420, BT.601 and BT.709, full and limited. A padded NV12 test covers
custom strides and offsets. The upstream prototype separately tested red model
input and green replacement output for all four encodings and no allocations.

With `PAPO_CAMERA_DSP=1` the clip benchmark runs webrtcdsp noise suppression
and echo cancellation against a synthetic playback reference. Six seconds
of 720p30 FFmpeg testsrc2 with x264 produced 180 preview, 180 encoded and 301
Opus buffers in each run, without drops or duplicates. Blur ran 180 inferences
at 8.23 / 9.58 / 10.06 ms, Hills ran 178 after two black loading frames at
6.32 / 7.72 / 8.15 ms. Opus interval p99 was 20.10 and 20.08 ms. This checks
scheduling on Linux. It does not measure acoustic quality or Android behavior.

### Upstream status

- [Reset PR #4](https://github.com/Mumcord/bgmatte/pull/4) exposes the existing
  invalidations in one call. Until release, Papo restores the level immediately.
- [Proposal #5](https://github.com/Mumcord/bgmatte/issues/5) keeps ONNX enabled
  by default and permits custom segmenters to omit four normal dependencies.
- [Proposal #6](https://github.com/Mumcord/bgmatte/issues/6) covers matrix and
  range support. Both proposals await maintainer agreement before separate PRs.

Each isolated patch passed formatting, all-target Clippy, tests, allocation
checks and rustdoc on Linux. With ONNX Runtime 1.23.2 and ignored tests enabled,
the reset, optional backend and color variants passed 40, 39 and 40 tests
respectively. The optional backend also passed with default features disabled.
Papo still uses the published bgmatte 0.1.0.

## Distribution and verification

- SDK gate passed, including 2,196 Rust tests. Optional backend drift checks
  were skipped without PAPO_BACKEND. The desktop and shared workspace gate
  passed (4,180 passed, 55 ignored, overlaps SDK). The opt-in benchmark ran
  separately. Coverage includes startup cancellation, capture takeover, encoder
  recovery, publication suspension and resumption, device replacement, preview
  revocation and frame ownership. New tests exercise failed model/input, bad
  images, corrupt preferences, truncated frames, black output, reselection,
  stale tickets, strides, timing, resizing and concurrent preview and publishing.
  Added effects-on coverage for device takeover, restart, canceled resize,
  rapid switches, the Light cadence, persistent quality and duplicate tickets.
  The broader call lifecycle suites mostly use synthetic cameras with effects off.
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
- Earlier Android build before the quality API and cadence changes, arm64-v8a, API 31 minimum, NDK 30. Rust/UniFFI, Compose formatting,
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
