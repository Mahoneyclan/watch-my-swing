// Reads a clip's sound as mono samples for the impact finder.
// Behind a protocol so tests (and later live input) can supply sound without real files.
import AVFoundation

struct AudioSamples: Sendable {
    let sampleRate: Double
    /// Time of the first sample in the clip's own timeline, in seconds.
    let startTime: Double
    let samples: [Float]
}

protocol AudioSampleSource: Sendable {
    /// Returns nil when the file has no sound track.
    func monoSamples(from url: URL) async throws -> AudioSamples?
}

enum AudioReadError: Error {
    case unreadable
}

struct AssetAudioSampleReader: AudioSampleSource {
    var sampleRate: Double = 44_100

    @concurrent
    func monoSamples(from url: URL) async throws -> AudioSamples? {
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .audio).first else { return nil }
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsNonInterleaved: false,
            AVLinearPCMIsBigEndianKey: false,
            AVNumberOfChannelsKey: 1,
            AVSampleRateKey: sampleRate,
        ])
        reader.add(output)
        guard reader.startReading() else { throw reader.error ?? AudioReadError.unreadable }

        var samples: [Float] = []
        var firstTime: Double?
        while let buffer = output.copyNextSampleBuffer() {
            try Task.checkCancellation()
            if firstTime == nil { firstTime = CMSampleBufferGetPresentationTimeStamp(buffer).seconds }
            guard let block = CMSampleBufferGetDataBuffer(buffer) else { continue }
            let count = CMBlockBufferGetDataLength(block) / MemoryLayout<Float>.size
            guard count > 0 else { continue }
            let start = samples.count
            samples.append(contentsOf: repeatElement(0, count: count))
            let status = samples.withUnsafeMutableBytes { raw -> OSStatus in
                guard let base = raw.baseAddress else { return kCMBlockBufferBadPointerParameterErr }
                return CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: count * MemoryLayout<Float>.size,
                                                  destination: base.advanced(by: start * MemoryLayout<Float>.size))
            }
            guard status == kCMBlockBufferNoErr else { throw AudioReadError.unreadable }
        }
        if reader.status == .failed { throw reader.error ?? AudioReadError.unreadable }
        return AudioSamples(sampleRate: sampleRate, startTime: firstTime ?? 0, samples: samples)
    }
}
