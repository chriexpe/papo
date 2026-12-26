//! The pictures of one person in a call on their way from the engine to the screen: memory for each
//! frame, and the frame as iOS wants it. Runs on the engine's thread. Where they show is
//! `CallPicture`'s.

import AVFoundation
import PapoNative
import Synchronization

nonisolated final class CallFrames: @unchecked Sendable {
    // Only the engine's thread gets here once it has them, and it asks for one thing at a time.
    private var kind: PapoPicture?
    private var pool: CVPixelBufferPool?
    private var format: CMVideoFormatDescription?
    /// The frame that is being filled, open for writing.
    private var filling: CVPixelBuffer?

    /// How many pictures were shown so far.
    let shown = Atomic<Int>(0)

    private let renderer: AVSampleBufferVideoRenderer
    private let tell: @Sendable (_ size: CGSize) -> Void

    /// `tell` hears the size of the first picture, and of one that has another than before.
    init(renderer: AVSampleBufferVideoRenderer, tell: @escaping @Sendable (_ size: CGSize) -> Void)
    {
        self.renderer = renderer
        self.tell = tell
    }

    /// What the engine gets. It keeps the frames until it calls `release`.
    var screen: PapoScreen {
        PapoScreen(
            context: Unmanaged.passRetained(self).toOpaque(),
            prepare: { context, picture, planes in
                guard let context, let planes,
                    let place = CallFrames.of(context).prepare(picture)
                else { return false }
                planes.pointee = place
                return true
            },
            show: { context in context.map { CallFrames.of($0).show() } },
            release: { context in
                context.map { Unmanaged<CallFrames>.fromOpaque($0).release() }
            })
    }

    private static func of(_ context: UnsafeMutableRawPointer) -> CallFrames {
        Unmanaged<CallFrames>.fromOpaque(context).takeUnretainedValue()
    }

    private func prepare(_ picture: PapoPicture) -> PapoPlanes? {
        close()
        if kind.map({ $0.isLike(picture) }) != true { change(to: picture) }
        guard let pool else { return nil }
        var frame: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, pool, &frame)
        guard let frame, CVPixelBufferLockBaseAddress(frame, []) == kCVReturnSuccess else {
            return nil
        }
        filling = frame
        guard let luma = CVPixelBufferGetBaseAddressOfPlane(frame, 0),
            let chroma = CVPixelBufferGetBaseAddressOfPlane(frame, 1)
        else { return nil }
        return PapoPlanes(
            luma: luma.assumingMemoryBound(to: UInt8.self),
            luma_stride_bytes: CVPixelBufferGetBytesPerRowOfPlane(frame, 0),
            chroma: chroma.assumingMemoryBound(to: UInt8.self),
            chroma_stride_bytes: CVPixelBufferGetBytesPerRowOfPlane(frame, 1))
    }

    private func change(to picture: PapoPicture) {
        (kind, format) = (picture, nil)
        let attributes: [CFString: Any] = [
            kCVPixelBufferPixelFormatTypeKey: picture.full_range
                ? kCVPixelFormatType_420YpCbCr8BiPlanarFullRange
                : kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
            kCVPixelBufferWidthKey: Int(picture.width_px),
            kCVPixelBufferHeightKey: Int(picture.height_px),
            // The screen reads it where it is.
            kCVPixelBufferIOSurfacePropertiesKey: [CFString: Any](),
        ]
        pool = nil
        CVPixelBufferPoolCreate(nil, nil, attributes as CFDictionary, &pool)
        tell(CGSize(width: Int(picture.width_px), height: Int(picture.height_px)))
    }

    private func show() {
        guard let frame = filling, let kind else { return }
        close()
        CVBufferSetAttachment(
            frame, kCVImageBufferYCbCrMatrixKey, kind.matrixName, .shouldPropagate)
        if format == nil { format = try? CMVideoFormatDescription(imageBuffer: frame) }
        guard let format,
            let sample = try? CMSampleBuffer(
                imageBuffer: frame, formatDescription: format,
                sampleTiming: CMSampleTimingInfo(
                    duration: .invalid, presentationTimeStamp: .zero, decodeTimeStamp: .invalid))
        else { return }
        // The engine has already waited for the right moment.
        sample.sampleAttachments[0][.displayImmediately] = true
        // iOS throws away what it had when the app was in the background, and waits for this then.
        if renderer.status == .failed || renderer.requiresFlushToResumeDecoding { renderer.flush() }
        renderer.enqueue(sample)
        shown.add(1, ordering: .relaxed)
    }

    /// Ends writing to the frame, also to one that the engine left half full.
    private func close() {
        if let filling { CVPixelBufferUnlockBaseAddress(filling, []) }
        filling = nil
    }
}

nonisolated extension PapoPicture {
    fileprivate func isLike(_ other: PapoPicture) -> Bool {
        (width_px, height_px, matrix, full_range)
            == (other.width_px, other.height_px, other.matrix, other.full_range)
    }

    fileprivate var matrixName: CFString {
        switch matrix {
        case 709: kCVImageBufferYCbCrMatrix_ITU_R_709_2
        case 2020: kCVImageBufferYCbCrMatrix_ITU_R_2020
        default: kCVImageBufferYCbCrMatrix_ITU_R_601_4
        }
    }
}
