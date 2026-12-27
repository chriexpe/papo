//! The pictures of this iPhone's screen on their way into a call: at most as many as a call sends, each
//! handed over as iOS has it in memory. Runs on a queue of its own. When capturing begins and ends is
//! `ScreenCapturing`'s.

#if HAS_SCREEN_CAPTURE
    import AVFoundation
    import ImageIO
    import PapoFFI
    import PapoNative
    import ScreenCaptureKit

    @available(iOS 27, *)
    nonisolated final class ScreenFrames: NSObject, SCStreamOutput, @unchecked Sendable {
        /// iOS hands the pictures over here, and nothing but `source` is used anywhere else.
        let queue = DispatchQueue(label: "papo.screen", qos: .userInitiated)
        /// Tells it from every other, also after it is gone.
        let id = UUID()
        /// What the call takes.
        let source: FfiScreenSource

        /// No call sends more pictures than this.
        private static let shortestGap = Duration.seconds(1) / 30

        private let frames: UnsafeMutableRawPointer
        private var next = ContinuousClock.now
        /// Came too early. It goes when it is time, unless a newer one comes: it can be the last one for
        /// long, and has to be seen.
        private var early: Picture?

        private struct Picture {
            let pixels: CVPixelBuffer
            let quarterTurns: UInt32
        }

        /// `letGo` is called once, when nobody holds the source any more. Nil when there is no screen to be
        /// had from the SDK.
        init?(letGo: @escaping @MainActor (UUID) -> Void) {
            let ending = Ending(id, letGo)
            let shared = papo_ios_share_screen(
                PapoScreenHost(
                    context: Unmanaged.passRetained(ending).toOpaque(),
                    released: { context in
                        guard let context else { return }
                        Unmanaged<Ending>.fromOpaque(context).takeRetainedValue().tell()
                    }))
            guard let frames = shared.frames,
                let source = try? FfiConverterTypeFfiScreenSource_lift(shared.source)
            else {
                papo_ios_end_screen(shared.frames)
                return nil
            }
            (self.frames, self.source) = (frames, source)
            super.init()
        }

        deinit { papo_ios_end_screen(frames) }

        /// Tells the main thread that the screen was let go of, from whatever thread that was on.
        private final class Ending: Sendable {
            private let id: UUID
            private let letGo: @MainActor (UUID) -> Void

            init(_ id: UUID, _ letGo: @escaping @MainActor (UUID) -> Void) {
                (self.id, self.letGo) = (id, letGo)
            }

            func tell() { Task { @MainActor [id, letGo] in letGo(id) } }
        }

        func stream(
            _ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer,
            of type: SCStreamOutputType
        ) {
            // There is none when nothing changed on the screen. The call repeats the last one then.
            guard type == .screen, let pixels = CMSampleBufferGetImageBuffer(sampleBuffer) else {
                return
            }
            take(Picture(pixels: pixels, quarterTurns: Self.quarterTurns(of: sampleBuffer)))
        }

        private func take(_ picture: Picture) {
            let wait = next - .now
            if wait <= .zero {
                early = nil
                return push(picture)
            }
            if early == nil {
                queue.asyncAfter(deadline: .now() + wait / .seconds(1)) { [weak self] in
                    self?.pushEarly()
                }
            }
            early = picture
        }

        private func pushEarly() {
            guard let early else { return }
            self.early = nil
            push(early)
        }

        /// Turns to the right that make it upright.
        private static func quarterTurns(of sample: CMSampleBuffer) -> UInt32 {
            let all = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false)
            let facts = (all as? [[SCStreamFrameInfo: Any]])?.first
            let number = facts?[.videoOrientation] as? UInt32
            return switch number.flatMap({ CGImagePropertyOrientation(rawValue: $0) }) {
            case .right, .rightMirrored: 1
            case .down, .downMirrored: 2
            case .left, .leftMirrored: 3
            default: 0
            }
        }

        private func push(_ picture: Picture) {
            next = .now + Self.shortestGap
            let pixels = picture.pixels
            guard CVPixelBufferLockBaseAddress(pixels, .readOnly) == kCVReturnSuccess else {
                return
            }
            defer { CVPixelBufferUnlockBaseAddress(pixels, .readOnly) }
            guard let frame = PapoScreenFrame(pixels, quarterTurns: picture.quarterTurns) else {
                return
            }
            _ = papo_ios_push_screen(frames, frame)
        }
    }

    nonisolated extension PapoScreenFrame {
        /// `pixels` as they are, open for reading. Nil for a kind that a call cannot take, which an iPhone
        /// has no reason to give for its screen: ten bits for each colour, say.
        fileprivate init?(_ pixels: CVPixelBuffer, quarterTurns: UInt32) {
            let kind = CVPixelBufferGetPixelFormatType(pixels)
            let picture = PapoPicture(
                width_px: UInt32(CVPixelBufferGetWidth(pixels)),
                height_px: UInt32(CVPixelBufferGetHeight(pixels)), matrix: pixels.matrix,
                full_range: kind == kCVPixelFormatType_420YpCbCr8BiPlanarFullRange)
            switch kind {
            case kCVPixelFormatType_32BGRA:
                guard let start = CVPixelBufferGetBaseAddress(pixels) else { return nil }
                self.init(
                    picture: picture, quarter_turns: quarterTurns,
                    pixels: start.assumingMemoryBound(to: UInt8.self),
                    stride_bytes: CVPixelBufferGetBytesPerRow(pixels), chroma: nil,
                    chroma_stride_bytes: 0)
            case kCVPixelFormatType_420YpCbCr8BiPlanarFullRange,
                kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange:
                guard let luma = CVPixelBufferGetBaseAddressOfPlane(pixels, 0),
                    let chroma = CVPixelBufferGetBaseAddressOfPlane(pixels, 1)
                else { return nil }
                self.init(
                    picture: picture, quarter_turns: quarterTurns,
                    pixels: luma.assumingMemoryBound(to: UInt8.self),
                    stride_bytes: CVPixelBufferGetBytesPerRowOfPlane(pixels, 0),
                    chroma: chroma.assumingMemoryBound(to: UInt8.self),
                    chroma_stride_bytes: CVPixelBufferGetBytesPerRowOfPlane(pixels, 1))
            default: return nil
            }
        }
    }

    nonisolated extension CVPixelBuffer {
        /// The ITU-R recommendation whose matrix its colours have. Most screens are 709.
        fileprivate var matrix: UInt32 {
            let name = CVBufferCopyAttachment(self, kCVImageBufferYCbCrMatrixKey, nil) as? String
            if name == kCVImageBufferYCbCrMatrix_ITU_R_601_4 as String { return 601 }
            if name == kCVImageBufferYCbCrMatrix_ITU_R_2020 as String { return 2020 }
            return 709
        }
    }
#endif
