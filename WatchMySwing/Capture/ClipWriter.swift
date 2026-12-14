// Writes a saved swing to a movie file. The video is copied as it was compressed (no re-compressing, so
// it's quick and loses nothing); the sound is compressed to AAC.
import AVFoundation

enum ClipWriter {
    static func write(video: [CMSampleBuffer], audio: [CMSampleBuffer], to url: URL,
                      rotationAngle: Double) async throws {
        guard let first = video.first, let last = video.last, let hint = first.formatDescription else {
            throw CameraError.nothingFilmed
        }
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: nil, sourceFormatHint: hint)
        videoInput.transform = transform(rotationAngle: rotationAngle,
                                         size: CMVideoFormatDescriptionGetDimensions(hint))
        writer.add(videoInput)
        var feeders = [Feeder(input: videoInput, samples: video)]
        if let sampleRate = audio.first?.formatDescription?.audioStreamBasicDescription?.mSampleRate {
            let audioInput = AVAssetWriterInput(mediaType: .audio, outputSettings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: sampleRate,
                AVNumberOfChannelsKey: 1,
                AVEncoderBitRateKey: 128_000,
            ])
            writer.add(audioInput)
            feeders.append(Feeder(input: audioInput, samples: audio))
        }
        guard writer.startWriting() else { throw failure(writer.error, removing: url) }
        writer.startSession(atSourceTime: first.presentationTimeStamp)
        // Both inputs are fed at once: the writer interleaves sound and picture and waits for both.
        await withTaskGroup(of: Void.self) { group in
            for feeder in feeders { group.addTask { await feeder.run() } }
        }
        let duration = last.duration.isValid ? last.duration : .zero
        writer.endSession(atSourceTime: last.presentationTimeStamp + duration)
        await writer.finishWriting()
        guard writer.status == .completed else { throw failure(writer.error, removing: url) }
    }

    /// A failed save leaves a part-written file that can't be played: remove it so it doesn't use up storage
    /// (the iPad ran out of space and each failed save left up to 14 MB behind, 13 Dec 2026).
    private static func failure(_ error: Error?, removing url: URL) -> CameraError {
        try? FileManager.default.removeItem(at: url)   // Best effort: the save has already failed.
        return cameraError(for: error)
    }

    static func cameraError(for error: Error?) -> CameraError {
        let detail = String(describing: error)
        return isOutOfStorage(error) ? .storageFull(detail) : .writeFailed(detail)
    }

    /// True if the error, or the one underneath it, says the device has no storage space left.
    private static func isOutOfStorage(_ error: Error?) -> Bool {
        guard let error = error as NSError? else { return false }
        switch (error.domain, error.code) {
        case (AVFoundationErrorDomain, AVError.Code.diskFull.rawValue), (NSPOSIXErrorDomain, Int(ENOSPC)),
             (NSCocoaErrorDomain, NSFileWriteOutOfSpaceError):
            return true
        default:
            return isOutOfStorage(error.userInfo[NSUnderlyingErrorKey] as? Error)
        }
    }

    /// Turns the picture upright when played, the same way the Camera app marks portrait videos.
    static func transform(rotationAngle: Double, size: CMVideoDimensions) -> CGAffineTransform {
        let width = CGFloat(size.width), height = CGFloat(size.height)
        switch Int(rotationAngle.rounded()) {
        case 90: return CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: height, ty: 0)
        case 180: return CGAffineTransform(a: -1, b: 0, c: 0, d: -1, tx: width, ty: height)
        case 270: return CGAffineTransform(a: 0, b: -1, c: 1, d: 0, tx: 0, ty: width)
        default: return .identity
        }
    }
}

/// Hands one input its samples whenever the writer is ready for more.
private final class Feeder: @unchecked Sendable {
    // @unchecked: `next` and `finished` are only touched on `queue`, where the writer calls back.
    private let input: AVAssetWriterInput
    private let samples: [CMSampleBuffer]
    private let queue = DispatchQueue(label: "com.mahoney.watchmyswing.clipwriter")
    private var next = 0
    private var finished = false

    init(input: AVAssetWriterInput, samples: [CMSampleBuffer]) {
        self.input = input
        self.samples = samples
    }

    func run() async {
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            input.requestMediaDataWhenReady(on: queue) { [self] in
                while !finished && input.isReadyForMoreMediaData {
                    // A failed append means the writer itself has failed; its status is checked afterwards.
                    if next == samples.count || !input.append(samples[next]) {
                        finished = true
                        input.markAsFinished()
                        done.resume()
                        return
                    }
                    next += 1
                }
            }
        }
    }
}

/// A finished media buffer handed between queues.
/// @unchecked: compressed frames and copied sound are never changed after they're made.
struct SampleBox: @unchecked Sendable {
    let sample: CMSampleBuffer
}
