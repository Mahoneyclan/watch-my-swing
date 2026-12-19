// Checks the zoom arithmetic (Camera-app zoom: below 1× on the ultra-wide lens, 1× and up on the main one)
// and which cameras get the ultra-wide, using the frame rates measured on the owner's devices, 15 Dec 2026.
import Testing
@testable import WatchMySwing

struct CameraZoomTests {
    @Test(arguments: [
        (240.0, 240.0, true),   // iPhone 17 back: 106° instead of 71°, same speed.
        (60.0, 60.0, true),     // iPad Air front: 97° instead of 79°, same speed.
        (120.0, 30.0, false),   // iPhone 17 front: the ultra-wide only films at 30 fps.
    ])
    func ultraWideOnlyWhenItFilmsAsFast(main: Double, ultraWide: Double, offered: Bool) {
        #expect(CameraLens.offersUltraWide(mainFrameRate: main, ultraWideFrameRate: ultraWide) == offered)
    }

    @Test func zoomBelow1xUsesTheUltraWide() {
        let zoom = CameraZoom(hasUltraWide: true, mainMaxFactor: 123)
        #expect(zoom.range == 0.5...3)
        #expect(zoom.usesUltraWide(0.7) && !zoom.usesUltraWide(1) && zoom.usesUltraWide(0.1))
        #expect(zoom.deviceFactor(for: 0.5, onUltraWide: true) == 1)
        #expect(zoom.deviceFactor(for: 0.75, onUltraWide: true) == 1.5)
        #expect(zoom.deviceFactor(for: 2, onUltraWide: false) == 2)
        // Still on the other lens (a swap refused): as far as that lens goes, no further.
        #expect(zoom.deviceFactor(for: 0.5, onUltraWide: false) == 1)
        #expect(zoom.deviceFactor(for: 2, onUltraWide: true) == 2)
        #expect(zoom.zoom(forDeviceFactor: 1.5, onUltraWide: true) == 0.75)
    }

    @Test func withoutAnUltraWideZoomStartsAt1x() {
        let zoom = CameraZoom(hasUltraWide: false, mainMaxFactor: 2)
        #expect(zoom.range == 1...2)
        #expect(!zoom.usesUltraWide(0.5))
        #expect(zoom.clamped(10) == 2)
    }

    /// Which picture each camera films: Full HD at its fastest, or on a Mac camera without Full HD (older
    /// MacBooks film 720p) the biggest picture it has, never one bigger than Full HD.
    @Test(arguments: [
        ([(1920, 1080, 30.0), (1920, 1080, 240.0), (3840, 2160, 60.0), (1280, 720, 240.0)], 1),  // iPhone
        ([(1280, 720, 30.0), (640, 480, 30.0)], 0),                                              // older Mac
        ([(3840, 2160, 30.0)], nil),                                                             // too big
    ])
    func filmsFullHDOrTheBiggestBelowIt(sizes: [(Int, Int, Double)], chosen: Int?) {
        let formats = sizes.map { CameraLens.FormatSize(width: $0.0, height: $0.1, maxFrameRate: $0.2) }
        #expect(CameraLens.bestFormat(formats) == chosen)
    }
}
