// Still photos of a swing at address, top, impact and follow-through, for sharing: both angles side by side,
// lined up and framed as on the review screen, with the body tracking lines drawn on.
import AVFoundation
import SwiftUI
import UIKit

/// One moment to photograph, in each clip's own timeline.
struct SwingMoment: Sendable, Equatable {
    let phase: SwingAnalysis.PhaseName
    let clipTimes: [Double]

    var title: String {
        switch phase {
        case .address: "Address"
        case .top: "Top"
        case .impact: "Impact"
        case .finish: "Follow-through"
        }
    }
}

enum SwingStills {
    static let order: [SwingAnalysis.PhaseName] = [.address, .top, .impact, .finish]
    /// Each angle's picture in a photo is this tall, in pixels.
    static let paneHeight = 1280.0
    static let titleHeight = 90.0

    /// Each moment from the first clip where it was found, carried to the other clip through the same lining
    /// up the review screen uses (nudges included). A moment found in neither clip is left out.
    static func moments(tracks: [SwingAnalysis.Track], clipFileNames: [String],
                        timeline: PlaybackTimeline) -> [SwingMoment] {
        order.compactMap { phase in
            for (index, fileName) in clipFileNames.enumerated() {
                guard let phases = tracks.first(where: { $0.fileName == fileName })?.phases,
                      let time = Self.time(of: phase, in: phases) else { continue }
                let master = timeline.masterTime(index, clipTime: time)
                return SwingMoment(phase: phase, clipTimes: clipFileNames.indices.map { timeline.clipTime($0, at: master) })
            }
            return nil
        }
    }

    static func time(of phase: SwingAnalysis.PhaseName, in phases: SwingPhases) -> Double? {
        switch phase {
        case .address: phases.address
        case .top: phases.top
        case .impact: phases.impact
        case .finish: phases.finish
        }
    }

    /// The upright frame at exactly `time` seconds into the clip.
    @concurrent
    static func frame(of url: URL, at time: Double) async throws -> CGImage {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        return try await generator.image(at: CMTime(seconds: max(0, time), preferredTimescale: 60_000)).image
    }

    /// One photo: the camera angles side by side under a title, each framed like the review screen, labelled
    /// with its view, with the tracking lines and the body angles drawn on.
    static func photo(title: String, frames: [CGImage], poses: [PoseSample?], framings: [GolferFraming?],
                      labels: [String], angles: [[BodyAngle]]) -> UIImage {
        let pane = CGSize(width: (paneHeight * 9 / 16).rounded(), height: paneHeight)
        let gap = 8.0
        let size = CGSize(width: pane.width * Double(frames.count) + gap * Double(max(frames.count - 1, 0)),
                          height: titleHeight + pane.height)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { renderer in
            let context = renderer.cgContext
            UIColor.black.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            let titleFont = UIFont.systemFont(ofSize: 52, weight: .bold)
            NSAttributedString(string: title, attributes: [.font: titleFont, .foregroundColor: UIColor.white])
                .draw(at: CGPoint(x: 24, y: (titleHeight - titleFont.lineHeight) / 2))
            for (index, frame) in frames.enumerated() {
                let paneRect = CGRect(x: Double(index) * (pane.width + gap), y: titleHeight,
                                      width: pane.width, height: pane.height)
                let aspect = Double(frame.width) / Double(max(frame.height, 1))
                let framing = index < framings.count ? framings[index] : nil
                let placed = SkeletonOverlay.pictureRect(in: pane, aspect: aspect, framing: framing)
                    .offsetBy(dx: paneRect.minX, dy: paneRect.minY)
                context.saveGState()
                context.clip(to: paneRect)
                UIImage(cgImage: frame).draw(in: placed)
                if index < poses.count, let pose = poses[index] {
                    drawLines(for: pose, on: placed, in: context)
                }
                if index < angles.count { BodyAngleDrawing.draw(angles[index], on: placed, in: context) }
                if index < labels.count { drawLabel(labels[index], in: paneRect) }
                context.restoreGState()
            }
        }
    }

    private static func drawLabel(_ text: String, in pane: CGRect) {
        let font = UIFont.systemFont(ofSize: 38, weight: .semibold)
        let label = NSAttributedString(string: " \(text) ", attributes: [.font: font, .foregroundColor: UIColor.white,
                                                                         .backgroundColor: UIColor.black.withAlphaComponent(0.6)])
        label.draw(at: CGPoint(x: pane.minX + 16, y: pane.minY + 16))
    }

    private static func drawLines(for pose: PoseSample, on picture: CGRect, in context: CGContext) {
        let skeleton = SkeletonOverlay.skeleton(pose, in: picture)
        let width = picture.height / 250
        context.setLineCap(.round)
        for (colour, lineWidth) in [(UIColor.black.withAlphaComponent(0.5), width * 2), (UIColor.yellow, width)] {
            context.addPath(skeleton.lines.cgPath)
            context.setStrokeColor(colour.cgColor)
            context.setLineWidth(lineWidth)
            context.strokePath()
        }
        if let head = skeleton.head {
            let radius = width * 3
            context.setStrokeColor(UIColor.yellow.cgColor)
            context.strokeEllipse(in: CGRect(x: head.x - radius, y: head.y - radius, width: radius * 2, height: radius * 2))
        }
    }
}
