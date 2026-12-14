// Compresses camera frames as they arrive (HEVC, the iPhone's own slo-mo format), with a key frame at least
// every half second: the points a clip can start from, so a clip starts at most half a second earlier than
// asked (owner, 13 Dec 2026). Uses the hardware encoder.
import CoreMedia
import VideoToolbox

final class VideoEncoder: @unchecked Sendable {
    // @unchecked: the compression session is thread-safe; nothing else here changes after init.
    private let session: VTCompressionSession

    /// About Apple's own size for 1080p slo-mo in HEVC; plenty for a swing.
    private static let bitRate = 30_000_000
    static let keyFrameSeconds = 0.5

    init(width: Int32, height: Int32, frameRate: Double) throws {
        var created: VTCompressionSession?
        let status = VTCompressionSessionCreate(
            allocator: kCFAllocatorDefault, width: width, height: height, codecType: kCMVideoCodecType_HEVC,
            encoderSpecification: [kVTVideoEncoderSpecification_RequireHardwareAcceleratedVideoEncoder: true] as CFDictionary,
            imageBufferAttributes: nil, compressedDataAllocator: nil, outputCallback: nil, refcon: nil,
            compressionSessionOut: &created)
        guard status == noErr, let created else { throw CameraError.cannotConfigure }
        session = created
        VTSessionSetProperty(session, key: kVTCompressionPropertyKey_RealTime, value: kCFBooleanTrue)
        VTSessionSetProperty(session, key: kVTCompressionPropertyKey_ProfileLevel, value: kVTProfileLevel_HEVC_Main_AutoLevel)
        // Frames come out in the order they went in, so the dashcam buffer stays in time order.
        VTSessionSetProperty(session, key: kVTCompressionPropertyKey_AllowFrameReordering, value: kCFBooleanFalse)
        VTSessionSetProperty(session, key: kVTCompressionPropertyKey_MaxKeyFrameIntervalDuration, value: Self.keyFrameSeconds as CFNumber)
        VTSessionSetProperty(session, key: kVTCompressionPropertyKey_AverageBitRate, value: Self.bitRate as CFNumber)
        setFrameRate(frameRate)
        VTCompressionSessionPrepareToEncodeFrames(session)
    }

    func setFrameRate(_ frameRate: Double) {
        VTSessionSetProperty(session, key: kVTCompressionPropertyKey_ExpectedFrameRate, value: frameRate as CFNumber)
    }

    enum Result: @unchecked Sendable {
        // @unchecked: a compressed frame is never changed after it's made.
        case compressed(CMSampleBuffer)
        /// The encoder skipped this frame to keep up; the next one is fine.
        case dropped
        /// The encoder has stopped working (it does after the app leaves the screen) and must be rebuilt.
        case failed(OSStatus)
    }

    func encode(_ image: CVImageBuffer, time: CMTime, duration: CMTime,
                done: @escaping @Sendable (Result) -> Void) {
        let status = VTCompressionSessionEncodeFrame(session, imageBuffer: image, presentationTimeStamp: time,
                                                     duration: duration, frameProperties: nil, infoFlagsOut: nil) {
            status, _, sample in
            if status != noErr { done(.failed(status)) } else if let sample { done(.compressed(sample)) } else { done(.dropped) }
        }
        if status != noErr { done(.failed(status)) }
    }

    func finish() {
        VTCompressionSessionCompleteFrames(session, untilPresentationTimeStamp: .invalid)
        VTCompressionSessionInvalidate(session)
    }

    static func isKeyFrame(_ sample: CMSampleBuffer) -> Bool {
        guard let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false) as? [[CFString: Any]],
              let first = attachments.first else { return true }
        // A frame is a key frame unless it's marked as depending on others.
        return (first[kCMSampleAttachmentKey_NotSync] as? Bool) != true
    }
}
