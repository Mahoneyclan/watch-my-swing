// Turns microphone sound into one channel of plain numbers for the impact finder, listens for strikes in it,
// and turns it back into sound buffers for saving with the clip.
import AVFoundation

/// Used only on the camera's queue.
final class MicrophoneConverter {
    private var converter: AVAudioConverter?
    private var inputFormat: AVAudioFormat?

    func monoSamples(from sample: CMSampleBuffer) -> (samples: [Float], sampleRate: Double)? {
        guard let description = sample.formatDescription else { return nil }
        let format = AVAudioFormat(cmAudioFormatDescription: description)
        let frames = AVAudioFrameCount(CMSampleBufferGetNumSamples(sample))
        guard frames > 0, let input = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames),
              let mono = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: format.sampleRate,
                                       channels: 1, interleaved: false),
              let output = AVAudioPCMBuffer(pcmFormat: mono, frameCapacity: frames) else { return nil }
        input.frameLength = frames
        let copied = CMSampleBufferCopyPCMDataIntoAudioBufferList(sample, at: 0, frameCount: Int32(frames),
                                                                  into: input.mutableAudioBufferList)
        guard copied == noErr, let converter = converter(from: format, to: mono) else { return nil }
        do { try converter.convert(to: output, from: input) } catch { return nil }
        guard let channel = output.floatChannelData?[0] else { return nil }
        return (Array(UnsafeBufferPointer(start: channel, count: Int(output.frameLength))), format.sampleRate)
    }

    private func converter(from input: AVAudioFormat, to output: AVAudioFormat) -> AVAudioConverter? {
        if let converter, inputFormat == input { return converter }
        let made = AVAudioConverter(from: input, to: output)
        made?.downmix = true
        converter = made
        inputFormat = input
        return made
    }
}

/// Hears strikes in live microphone sound and copies the sound for saving. Used only on the camera's queue.
final class ImpactListener {
    private let microphone = MicrophoneConverter()
    private var detector: ImpactDetector?
    private var expectedNextSound: Double?

    func reset() {
        detector = nil
        expectedNextSound = nil
    }

    /// The strikes heard in this buffer (camera-clock times) and a copy of its sound; nil if it couldn't be read.
    func listen(to sample: CMSampleBuffer) -> (impacts: [Double], copy: CMSampleBuffer?)? {
        guard let (samples, sampleRate) = microphone.monoSamples(from: sample) else { return nil }
        let time = sample.presentationTimeStamp.seconds
        // The impact finder counts samples to tell the time, so it restarts if the sound skips.
        if detector == nil || abs(time - (expectedNextSound ?? time)) > 0.005 {
            detector = ImpactDetector(sampleRate: sampleRate, startTime: time)
        }
        expectedNextSound = time + Double(samples.count) / sampleRate
        let impacts = detector?.process(samples).map(\.time) ?? []
        return (impacts, AudioBufferMaker.sampleBuffer(samples, sampleRate: sampleRate, time: sample.presentationTimeStamp))
    }
}

enum AudioBufferMaker {
    /// Wraps mono samples as a sound buffer starting at `time`, ready to be written into a clip.
    static func sampleBuffer(_ samples: [Float], sampleRate: Double, time: CMTime) -> CMSampleBuffer? {
        guard !samples.isEmpty else { return nil }
        var description = AudioStreamBasicDescription(
            mSampleRate: sampleRate, mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
            mBytesPerPacket: 4, mFramesPerPacket: 1, mBytesPerFrame: 4, mChannelsPerFrame: 1,
            mBitsPerChannel: 32, mReserved: 0)
        var format: CMAudioFormatDescription?
        guard CMAudioFormatDescriptionCreate(allocator: kCFAllocatorDefault, asbd: &description, layoutSize: 0,
                                             layout: nil, magicCookieSize: 0, magicCookie: nil, extensions: nil,
                                             formatDescriptionOut: &format) == noErr, let format else { return nil }
        let byteCount = samples.count * MemoryLayout<Float>.size
        var block: CMBlockBuffer?
        guard CMBlockBufferCreateWithMemoryBlock(allocator: kCFAllocatorDefault, memoryBlock: nil, blockLength: byteCount,
                                                 blockAllocator: kCFAllocatorDefault, customBlockSource: nil,
                                                 offsetToData: 0, dataLength: byteCount,
                                                 flags: kCMBlockBufferAssureMemoryNowFlag,
                                                 blockBufferOut: &block) == noErr, let block else { return nil }
        let copied = samples.withUnsafeBytes { bytes -> OSStatus in
            guard let base = bytes.baseAddress else { return -1 }
            return CMBlockBufferReplaceDataBytes(with: base, blockBuffer: block, offsetIntoDestination: 0,
                                                 dataLength: byteCount)
        }
        guard copied == noErr else { return nil }
        var sample: CMSampleBuffer?
        guard CMAudioSampleBufferCreateReadyWithPacketDescriptions(
            allocator: kCFAllocatorDefault, dataBuffer: block, formatDescription: format,
            sampleCount: samples.count, presentationTimeStamp: time, packetDescriptions: nil,
            sampleBufferOut: &sample) == noErr else { return nil }
        return sample
    }
}
