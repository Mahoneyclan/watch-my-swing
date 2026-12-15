// Checks the swing report for sharing: the moments are photographed at the same instant in both angles (as
// lined up on screen), the report's heading comes from the clip's name, and the PDF holds the feedback.
import Foundation
import PDFKit
import Testing
import UIKit
@testable import WatchMySwing

struct SwingSharingTests {
    private func track(_ fileName: String, _ phases: SwingPhases?) -> SwingAnalysis.Track {
        SwingAnalysis.Track(fileName: fileName, view: nil, aspect: 9.0 / 16, phases: phases, poses: [])
    }

    /// Clip 2's picture runs 0.25 s ahead of clip 1's (offset), as lined up on the review screen.
    private let timeline = PlaybackTimeline(clips: [.init(duration: 4.5, frameRate: 120, offset: 0),
                                                     .init(duration: 4.5, frameRate: 60, offset: 0.25)])

    @Test func momentsAreTheSameInstantInBothAngles() throws {
        let timeline = try #require(timeline)
        let tracks = [track("a.mov", SwingPhases(address: 2.0, top: 2.7, impact: 3.06, finish: 3.9)),
                      track("b.mov", SwingPhases(address: 9, top: 9, impact: 9))]
        let moments = SwingStills.moments(tracks: tracks, clipFileNames: ["a.mov", "b.mov"], timeline: timeline)
        #expect(moments.map(\.title) == ["Address", "Top", "Impact", "Follow-through"])
        #expect(moments[2].clipTimes == [3.06, 3.31])
    }

    /// The swing was only found in clip 2: its moments are carried back to clip 1; no follow-through found.
    @Test func momentsFoundInTheOtherAngleAreCarriedAcross() throws {
        let timeline = try #require(timeline)
        let tracks = [track("a.mov", nil), track("b.mov", SwingPhases(address: 2.25, top: 2.95, impact: 3.25))]
        let moments = SwingStills.moments(tracks: tracks, clipFileNames: ["a.mov", "b.mov"], timeline: timeline)
        #expect(moments.map(\.phase) == [.address, .top, .impact])
        #expect(moments[0].clipTimes == [2.0, 2.25])
    }

    @Test func headingComesFromTheClipName() {
        let heading = SwingShare.heading(for: "20261215-150301-longIron-front-heard-3-A4A9CA2B-62E9-497C-BA85-285BA99C9208.mov")
        #expect(heading.title == "Swing 3 · Long iron")
        #expect(heading.subtitle.hasPrefix("Filmed "))
        #expect(SwingShare.heading(for: "IMG_4414.mov").title == "Swing")
    }

    @Test func reportHoldsThePhotosAndEveryNoteOverflowingOntoANewPage() throws {
        let photo = UIGraphicsImageRenderer(size: CGSize(width: 145, height: 137)).image { _ in }
        let notes = (1...12).map {
            MeasureNote(id: "\($0)", title: "Measure \($0)", reading: "Reading \($0)",
                        tip: "A tip long enough to wrap across the page width a couple of times, as real tips do.",
                        evidence: "Research", worthAWatch: $0 == 1)
        }
        let data = SwingReport.pdf(title: "Swing 3 · Long iron", subtitle: "Filmed 15 Dec", headline: "Tempo: 1.8 to 1",
                                   photos: Array(repeating: ("Top", photo), count: 4),
                                   angles: AngleTable(columns: ["Address", "Top"], clips: [
                                       ("Down-the-line", [[BodyAngle(name: "Spine tilt", degrees: 38, kind: .fromUpright,
                                                                     points: [.zero, CGPoint(x: 0, y: 1)])], []]),
                                   ]), notes: notes)
        let pdf = try #require(PDFDocument(data: data))
        #expect(pdf.pageCount >= 2)
        let text = pdf.string ?? ""
        #expect(text.contains("Tempo: 1.8 to 1"))
        #expect(text.contains("Measure 1 (worth a look)"))
        #expect(text.contains("Measure 12"))
        #expect(text.contains("Body angles"))
        #expect(text.contains("Spine tilt"))
        #expect(text.contains("38°"))
    }
}
