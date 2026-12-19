// Which lens films each side, and zoom in the Camera app's terms: below 1× films with the ultra-wide lens
// (to fit the golfer in a tight space), 1× and up with the main lens. The ultra-wide is offered only where
// it films as fast as the main lens (measured 15 Dec 2026: iPhone 17 back 240 fps and iPad Air front 60 fps
// yes; iPhone 17 front no, 30 fps; iPad Air back has none). Plan: docs/plans/camera-zoom.md.
// On a Mac there's no front or back: it films with its own camera, or an iPhone used as its webcam.
import AVFoundation

struct CameraZoom: Sendable, Equatable {
    /// Beyond this it's digital and too soft to see a swing.
    static let maxShown = 3.0
    /// The ultra-wide's own zoom 1, in Camera-app terms.
    static let ultraWide = 0.5
    let hasUltraWide: Bool
    let range: ClosedRange<Double>

    init(hasUltraWide: Bool, mainMaxFactor: Double) {
        self.hasUltraWide = hasUltraWide
        range = (hasUltraWide ? Self.ultraWide : 1)...max(1, min(mainMaxFactor, Self.maxShown))
    }

    static let fixed = CameraZoom(hasUltraWide: false, mainMaxFactor: 1)

    func clamped(_ zoom: Double) -> Double { min(max(zoom, range.lowerBound), range.upperBound) }
    func usesUltraWide(_ zoom: Double) -> Bool { hasUltraWide && clamped(zoom) < 1 }

    /// The zoom factor to set on the lens that's filming, kept within that lens's share of the range.
    func deviceFactor(for zoom: Double, onUltraWide: Bool) -> Double {
        let zoom = clamped(zoom)
        return onUltraWide ? min(zoom, 1) / Self.ultraWide : max(zoom, 1)
    }

    func zoom(forDeviceFactor factor: Double, onUltraWide: Bool) -> Double {
        onUltraWide ? factor * Self.ultraWide : factor
    }
}

enum CameraLens {
    struct Lens {
        let device: AVCaptureDevice
        /// Full HD at the lens's fastest frame rate.
        let format: AVCaptureDevice.Format
    }

    struct Lenses {
        let main: Lens
        let ultraWide: Lens?
    }

    static func lenses(for side: CameraSide) -> Lenses? {
        guard let main = lens(.builtInWideAngleCamera, side) ?? macCamera() else { return nil }
        let ultraWide = lens(.builtInUltraWideCamera, side).flatMap { ultraWide in
            offersUltraWide(mainFrameRate: maxFrameRate(of: main.format),
                            ultraWideFrameRate: maxFrameRate(of: ultraWide.format)) ? ultraWide : nil
        }
        return Lenses(main: main, ultraWide: ultraWide)
    }

    /// Puts the lens in place of the old camera input, filming in its format. Call inside a configuration.
    static func swap(to lens: Lens, in session: AVCaptureSession, replacing old: AVCaptureDeviceInput?,
                     output: AVCaptureVideoDataOutput) throws -> AVCaptureDeviceInput {
        if let old { session.removeInput(old) }
        let input = try AVCaptureDeviceInput(device: lens.device)
        guard session.canAddInput(input) else { throw CameraError.cannotConfigure }
        session.addInput(input)
        // True left and right on both cameras (owner's choice): the front camera isn't mirrored.
        if let connection = output.connection(with: .video), connection.isVideoMirroringSupported {
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = false
        }
        try lens.device.lockForConfiguration()
        lens.device.activeFormat = lens.format
        lens.device.unlockForConfiguration()
        return input
    }

    /// Filming speed comes first: a wider view isn't worth a slower one.
    static func offersUltraWide(mainFrameRate: Double, ultraWideFrameRate: Double) -> Bool {
        ultraWideFrameRate >= mainFrameRate
    }

    static func maxFrameRate(of format: AVCaptureDevice.Format) -> Double {
        format.videoSupportedFrameRateRanges.map(\.maxFrameRate).max() ?? 0
    }

    struct FormatSize: Equatable {
        let width: Int
        let height: Int
        let maxFrameRate: Double
    }

    /// Full HD at its fastest. A camera without Full HD (older Mac cameras film 720p) gets its biggest
    /// picture below that, at its fastest; nothing bigger, which would only slow filming down.
    static func bestFormat(_ sizes: [FormatSize]) -> Int? {
        sizes.indices.filter { sizes[$0].width <= 1920 && sizes[$0].height <= 1080 }.max {
            let (a, b) = (sizes[$0], sizes[$1])
            return (a.width * a.height, a.maxFrameRate) < (b.width * b.height, b.maxFrameRate)
        }
    }

    private static func lens(_ type: AVCaptureDevice.DeviceType, _ side: CameraSide) -> Lens? {
        AVCaptureDevice.default(type, for: .video, position: side.position).flatMap(lens(on:))
    }

    /// The Mac's own camera first, then an iPhone used as its webcam, then any other plugged-in camera.
    private static func macCamera() -> Lens? {
        guard ProcessInfo.processInfo.isMacCatalystApp else { return nil }
        return AVCaptureDevice.DiscoverySession(deviceTypes: [.builtInWideAngleCamera, .continuityCamera, .external],
                                                mediaType: .video, position: .unspecified)
            .devices.lazy.compactMap(lens(on:)).first
    }

    private static func lens(on device: AVCaptureDevice) -> Lens? {
        let sizes = device.formats.map {
            let size = CMVideoFormatDescriptionGetDimensions($0.formatDescription)
            return FormatSize(width: Int(size.width), height: Int(size.height), maxFrameRate: maxFrameRate(of: $0))
        }
        return bestFormat(sizes).map { Lens(device: device, format: device.formats[$0]) }
    }
}
