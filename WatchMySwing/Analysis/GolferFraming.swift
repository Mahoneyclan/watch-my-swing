// Frames the golfer the same way in both views of a swing: the same height in each (about half the
// view), feet always visible with space below them, and centred. Worked out from body tracking at
// address, in the first second of the clip.
import AVFoundation
import CoreGraphics

struct GolferFraming: Sendable, Equatable {
    /// The upright picture's size in pixels.
    let picture: CGSize
    /// Where the golfer stands across the picture, 0–1 from the left.
    let centreX: Double
    /// Where the feet are, 0–1 from the top.
    let feetY: Double
    /// Head to feet, as a share of the picture's height.
    let golferHeight: Double

    /// The view shows twice the golfer's height: room above for the club, below for the feet.
    static let viewHeightInGolfers = 2.0
    /// The feet sit this far up from the bottom of the view.
    static let feetFromBottom = 0.14
    static let minConfidence = 0.3

    /// Uses the middle reading of several frames, so one bad frame doesn't move the framing.
    /// Positions in `samples` are Vision's: 0–1 from the bottom-left.
    static func find(in samples: [PoseSample], picture: CGSize) -> GolferFraming? {
        var heights: [Double] = [], feet: [Double] = [], centres: [Double] = []
        for sample in samples {
            let seen = sample.joints.filter { $0.value.confidence >= minConfidence }
            let ankles = [seen[.leftAnkle], seen[.rightAnkle]].compactMap { $0?.y }
            guard let head = seen[.nose] ?? seen[.neck], let lowest = ankles.min(),
                  let middle = seen[.root] ?? seen[.neck] else { continue }
            let height = head.y - lowest
            guard height > 0.1 else { continue }   // Too small to be the golfer standing at the ball.
            heights.append(height)
            feet.append(1 - lowest)
            centres.append(middle.x)
        }
        guard !heights.isEmpty, picture.width > 0, picture.height > 0 else { return nil }
        return GolferFraming(picture: picture, centreX: median(centres), feetY: median(feet),
                             golferHeight: median(heights))
    }

    /// The part of the picture to show in a view of `pane`'s shape, in picture pixels. The golfer's size and
    /// the feet's level come first (the same in both views, owner 13 Dec 2026): when the camera didn't film
    /// enough around the golfer, the crop reaches past the picture's edge and that strip shows black.
    func crop(for pane: CGSize) -> CGRect {
        guard pane.width > 0, pane.height > 0 else { return CGRect(origin: .zero, size: picture) }
        let height = golferHeight * Self.viewHeightInGolfers * picture.height
        let width = height * pane.width / pane.height
        let x = Self.fit(centreX * picture.width - width / 2, length: width, within: picture.width)
        // Not slid to stay inside the picture: the feet sit at the same level in both views. If the camera
        // didn't film enough below the feet, a black strip shows there (the framing check warns about it).
        let y = feetY * picture.height - (1 - Self.feetFromBottom) * height
        return CGRect(x: x, y: y, width: width, height: height)
    }

    /// Where the whole picture goes in a view of `pane`'s size: scaled so the crop fills the view, then slid
    /// so the crop is what shows. The tracking lines are drawn in the same place.
    func pictureRect(in pane: CGSize) -> CGRect {
        let crop = crop(for: pane)
        guard crop.width > 0 else { return CGRect(origin: .zero, size: pane) }
        let scale = pane.width / crop.width
        return CGRect(x: -crop.minX * scale, y: -crop.minY * scale,
                      width: picture.width * scale, height: picture.height * scale)
    }

    /// Slides the crop to stay inside the picture where it fits; where it's bigger than the picture it
    /// stays where the golfer puts it.
    private static func fit(_ start: Double, length: Double, within total: Double) -> Double {
        length >= total ? start : min(max(start, 0), total - length)
    }

    private static func median(_ values: [Double]) -> Double {
        let sorted = values.sorted()
        return sorted[sorted.count / 2]
    }

    // MARK: Reading a clip

    /// Body tracking on the first second of the clip, where the golfer is standing at the ball.
    @concurrent
    static func read(from url: URL, poses: VisionBodyPoseReader = VisionBodyPoseReader()) async -> GolferFraming? {
        do {
            let asset = AVURLAsset(url: url)
            guard let video = try await asset.loadTracks(withMediaType: .video).first else { return nil }
            let (size, turn) = try await video.load(.naturalSize, .preferredTransform)
            let upright = size.applying(turn)
            let samples = try await poses.poses(in: url, every: 0.2, from: 0, until: 1.0)
            return find(in: samples, picture: CGSize(width: abs(upright.width), height: abs(upright.height)))
        } catch {
            // Without a reading the view simply shows the whole picture, as it did before.
            return nil
        }
    }
}
