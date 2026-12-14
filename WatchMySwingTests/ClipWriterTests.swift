// Checks a saved clip keeps the turn that makes it play upright (owner, 13 Dec 2026: clips played sideways
// or upside down). Uses the app's own encoder on made-up frames, then reads the file back.
import AVFoundation
import CoreVideo
import Synchronization
import Testing
@testable import WatchMySwing

struct ClipWriterTests {
    /// Ten grey frames, compressed the way the camera's frames are.
    private func compressedFrames() async throws -> [CMSampleBuffer] {
        let encoder = try VideoEncoder(width: 320, height: 180, frameRate: 30)
        let frames = Mutex<[SampleBox]>([])
        for index in 0..<10 {
            var buffer: CVPixelBuffer?
            CVPixelBufferCreate(nil, 320, 180, kCVPixelFormatType_32BGRA,
                                [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &buffer)
            let image = try #require(buffer)
            encoder.encode(image, time: CMTime(value: CMTimeValue(index), timescale: 30),
                           duration: CMTime(value: 1, timescale: 30)) { result in
                if case .compressed(let sample) = result { frames.withLock { $0.append(SampleBox(sample: sample)) } }
            }
        }
        encoder.finish()
        return frames.withLock { $0.map(\.sample) }
    }

    @Test(arguments: [90.0, 180, 270])
    func theTurnIsSavedInTheClip(angle: Double) async throws {
        let video = try await compressedFrames()
        try #require(!video.isEmpty)
        let url = FileManager.default.temporaryDirectory.appending(path: "turn-\(Int(angle)).mov")
        try? FileManager.default.removeItem(at: url)   // Left from an earlier run, if any.
        try await ClipWriter.write(video: video, audio: [], to: url, rotationAngle: angle)

        let track = try #require(try await AVURLAsset(url: url).loadTracks(withMediaType: .video).first)
        let saved = try await track.load(.preferredTransform)
        #expect(saved == ClipWriter.transform(rotationAngle: angle, size: CMVideoDimensions(width: 320, height: 180)))
    }

    /// A save that fails part-way must not leave a broken file behind (the iPad was left with unplayable
    /// part-files that used up storage, 13 Dec 2026). The same frame twice makes the writer fail.
    @Test func aFailedSaveLeavesNoFileBehind() async throws {
        var video = try await compressedFrames()
        try #require(video.count > 2)
        video.insert(video[1], at: 1)
        let url = FileManager.default.temporaryDirectory.appending(path: "failed-save.mov")
        try? FileManager.default.removeItem(at: url)   // Left from an earlier run, if any.
        await #expect(throws: CameraError.self) {
            try await ClipWriter.write(video: video, audio: [], to: url, rotationAngle: 0)
        }
        #expect(!FileManager.default.fileExists(atPath: url.path(percentEncoded: false)))
    }

    /// Running out of storage is named as such, so the app can say so plainly (the writer wraps the
    /// system's "no space left" error inside its own).
    @Test func aFullDeviceIsToldApartFromOtherFailures() {
        let noSpace = NSError(domain: NSPOSIXErrorDomain, code: Int(ENOSPC))
        let wrapped = NSError(domain: AVFoundationErrorDomain, code: AVError.Code.unknown.rawValue,
                              userInfo: [NSUnderlyingErrorKey: noSpace])
        #expect(ClipWriter.cameraError(for: wrapped) == .storageFull(String(describing: Optional(wrapped as Error))))
        let other = NSError(domain: AVFoundationErrorDomain, code: AVError.Code.unknown.rawValue)
        #expect(ClipWriter.cameraError(for: other) == .writeFailed(String(describing: Optional(other as Error))))
    }
}

private struct SampleBox: @unchecked Sendable {
    let sample: CMSampleBuffer
}
