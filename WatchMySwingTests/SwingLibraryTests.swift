// Checks that saved swings outlast the app: records kept in step with the clip files, the one-off move from
// the old Caches folder, and records rebuilt from file names.
import Foundation
import SwiftData
import Testing
@testable import WatchMySwing

@MainActor
struct SwingLibraryTests {
    /// The owner's clap-test clips as they were on the iPad, 14 Dec 2026: two sessions, every swing with
    /// both angles (this device's clip and the other device's share a name up to the UUID).
    static let clapTestNames = [
        "20261214-172429-driver-front-heard-1-0796614E-3FA1-4E52-BB74-3CB035D649B0.mov",
        "20261214-172429-driver-front-heard-1-8B8AC933-B0FF-40BC-96E0-F93B8E94AA9C.mov",
        "20261214-191044-driver-front-heard-1-B1B7113E-832E-4189-A0E6-AA3685F2FAB7.mov",
        "20261214-191044-driver-front-heard-1-FF149744-09DD-4EEA-A21B-44922CB4ADEA.mov",
        "20261214-191054-driver-front-heard-2-26A0B6AA-0E36-4EDB-99C7-1DBFC9D19624.mov",
        "20261214-191054-driver-front-heard-2-7EC3475B-BB5C-4D88-83B8-50A734839187.mov",
        "20261214-191104-driver-front-heard-3-D0C10211-81D2-4922-BCC8-ABC4D603059B.mov",
        "20261214-191104-driver-front-heard-3-FEF89D8F-527E-4077-8515-AC0BB483286D.mov",
        "20261214-191111-driver-front-heard-4-4CED49E9-A41B-4E8D-8EAE-07F13997B6C5.mov",
        "20261214-191111-driver-front-heard-4-C183AB1D-AFFB-46C6-A2A4-DE72F640E115.mov",
        "20261214-191112-driver-front-heard-5-08A4FAD8-A912-4A35-8C96-2EEC87203463.mov",
        "20261214-191112-driver-front-heard-5-663B2815-DF7B-4DED-80D1-2E793AFC14C0.mov",
        "20261214-191118-driver-front-heard-6-79BF53A4-A652-494E-804B-12FFA51348CE.mov",
        "20261214-191118-driver-front-heard-6-D457DFB8-4E88-45A6-9E54-AB37E04EA032.mov",
        "20261214-191141-driver-front-heard-7-09C5174F-6E08-41D6-AB8B-0529025087B3.mov",
        "20261214-191141-driver-front-heard-7-E2A2E67C-FC59-457A-884B-6A2A4F7839EE.mov",
        "20261214-191154-driver-front-heard-8-4AA93902-B6E5-49BF-9C32-CBD2D38E5092.mov",
        "20261214-191154-driver-front-heard-8-B601E2AE-7E7D-4E8A-BA8F-9A68B98710C9.mov",
    ]

    private func folder(_ name: String) throws -> WorkingFolder {
        let folder = WorkingFolder(name: "SwingLibraryTests-" + name)
        try folder.clear()
        return folder
    }

    private func write(_ names: [String], in folder: WorkingFolder) throws {
        let url = try folder.url()
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        for name in names { try Data([1, 2, 3]).write(to: url.appending(path: name)) }
    }

    private func swing(_ name: String, in folder: WorkingFolder, number: Int) throws -> CapturedSwing {
        CapturedSwing(id: number, number: number, url: try folder.url().appending(path: name), club: .driver,
                      side: .back, kept: false, impactInClip: 3.1, bytes: 3, moment: 20, momentInClip: 3.1)
    }

    @Test func swingsSurviveClosingTheApp() async throws {
        let folder = try folder("survive")
        let store = try folder.url().deletingLastPathComponent().appending(path: "SwingLibraryTests-survive.store")
        // A store left by an earlier run may or may not be there.
        for suffix in ["", "-shm", "-wal"] { try? FileManager.default.removeItem(at: URL(filePath: store.path(percentEncoded: false) + suffix)) }
        let names = ["20261219-101500-driver-back-heard-1-A.mov", "20261219-101500-driver-back-heard-1-B.mov"]
        try write(names, in: folder)
        var filmed = try swing(names[0], in: folder, number: 1)
        filmed.facts = SwingFacts(view: .downTheLine, handedness: .left, deviceModel: "iPhone18,3",
                                  cameraLens: "AVCaptureDeviceTypeBuiltInWideAngleCamera", zoomFactor: 1,
                                  gravity: Gravity(x: 0.02, y: -0.98, z: -0.17), framing: .ok, golferHeightInFrame: 0.62,
                                  impactSource: .heardByOther, clockRoundTrip: 0.012, appBuild: "1.0 (1)")

        let before = SwingLibrary(container: try SwingSchemaV2.container(at: store),
                                  folder: folder)
        before.add(filmed, session: "s1")
        filmed.otherAngle = CapturedSwing.OtherAngle(url: try folder.url().appending(path: names[1]), momentInClip: 2.9)
        before.otherAngleArrived(for: filmed)

        let after = SwingLibrary(container: try SwingSchemaV2.container(at: store),
                                 folder: folder)
        await after.start(movingFrom: nil)
        let reopened = try #require(after.lastSession.first)
        #expect(after.lastSession.count == 1)
        #expect(reopened.url == filmed.url && reopened.impactInClip == 3.1 && reopened.momentInClip == 3.1)
        #expect(reopened.otherAngle == filmed.otherAngle)
        #expect(reopened.facts == filmed.facts)
        #expect(after.problem == nil)
    }

    @Test func oldSwingsAreMovedAndPairedFromTheirNames() async throws {
        let old = try folder("old")
        let new = try folder("new")
        try write(Self.clapTestNames, in: old)
        let library = SwingLibrary(container: SwingLibrary.inMemory(), folder: new)

        await library.start(movingFrom: old)

        #expect(library.problem == nil)
        #expect(!FileManager.default.fileExists(atPath: try old.url().path(percentEncoded: false)))
        #expect(try new.clips().count == Self.clapTestNames.count)
        // The last session is the 7:10 pm one; the 5:24 pm swing 1 is a session of its own.
        #expect(library.lastSession.map(\.number) == Array(1...8))
        #expect(library.lastSession.allSatisfy { $0.otherAngle != nil && $0.club == .driver && !$0.kept })
        // Every session for the Swings screen, newest first, each swing told apart from all the others.
        #expect(library.sessions.map(\.swings.count) == [8, 1])
        #expect(Set(library.sessions.flatMap(\.swings).map(\.id)).count == 9)
        // Nothing about how they were filmed can be read from a name: left unknown, never guessed.
        #expect(library.sessions.flatMap(\.swings).allSatisfy { $0.facts == SwingFacts() })

        await library.start(movingFrom: old)       // Again, as at the next launch: nothing changes.
        #expect(library.lastSession.map(\.number) == Array(1...8))
        #expect(try new.clips().count == Self.clapTestNames.count)
    }

    /// The app closed after a record was made but before (or while) its clip was written, or a clip was lost.
    @Test func recordsWhoseClipIsGoneAreDropped() async throws {
        let folder = try folder("gone")
        let name = "20261219-101500-driver-back-kept-1-A.mov"
        try write([name], in: folder)
        let library = SwingLibrary(container: SwingLibrary.inMemory(), folder: folder)
        library.add(try swing(name, in: folder, number: 1), session: "s1")
        #expect(library.lastSession.count == 1)

        try FileManager.default.removeItem(at: try folder.url().appending(path: name))
        await library.start(movingFrom: nil)
        #expect(library.lastSession.isEmpty)
    }

    /// Seen on both devices, 14 Dec 2026: "That swing couldn't be saved", with the error naming
    /// ".../Application%20Support/Swings/...": the space in the folder's path was written as %20, so the clip
    /// that had just been saved, and the folder itself, looked missing.
    @Test func clipsInTheSwingsFolderAreFoundDespiteTheSpaceInItsPath() throws {
        let folder = WorkingFolder(name: "SwingLibraryTests-space", place: .lasting)
        try folder.clear()
        #expect(try folder.url().path(percentEncoded: false).contains("Application Support"))
        try Data([1, 2, 3]).write(to: try folder.url().appending(path: "20261219-101500-driver-back-heard-1-A.mov"))
        #expect(try folder.clips().map(\.bytes) == [3])
        #expect(try folder.bytesUsed() == 3)
        try folder.clear()
        #expect(try folder.clips().isEmpty)
    }

    /// Records saved by the first release (no version, as on the owner's devices) open with the current
    /// version: nothing lost, the new fields unknown.
    @Test func recordsFromTheFirstReleaseOpenWithTheCurrentVersion() async throws {
        let folder = try folder("migrate")
        let name = "20261214-191154-driver-front-heard-8-A.mov"
        try write([name], in: folder)
        let store = try folder.url().deletingLastPathComponent().appending(path: "SwingLibraryTests-migrate.store")
        // A store left by an earlier run may or may not be there.
        for suffix in ["", "-shm", "-wal"] { try? FileManager.default.removeItem(at: URL(filePath: store.path(percentEncoded: false) + suffix)) }
        do {
            let first = try ModelContainer(for: SwingSchemaV1.SavedSwing.self, configurations: ModelConfiguration(url: store))
            let context = ModelContext(first)
            let old = SwingSchemaV1.SavedSwing(fileName: name, sessionID: "s1", savedAt: .now, clubRawValue: "driver",
                                               sideRawValue: "front", number: 8, kept: false, bytes: 3)
            old.impactInClip = 3.1
            context.insert(old)
            try context.save()
        }

        let library = SwingLibrary(container: try SwingSchemaV2.container(at: store), folder: folder)
        await library.start(movingFrom: nil)
        let swing = try #require(library.lastSession.first)
        #expect(library.problem == nil)
        #expect(swing.number == 8 && swing.club == .driver && swing.impactInClip == 3.1)
        #expect(swing.facts == SwingFacts())
    }

    /// TEST CLAP was removed (owner, 15 Dec 2026): swings saved with it are no longer listed, and don't stop
    /// the rest loading. Their clips stay until Delete All.
    @Test func swingsWithARemovedClubAreNotListed() async throws {
        let folder = try folder("removed-club")
        let names = ["20261214-191154-testClap-front-heard-8-A.mov", "20261215-090000-driver-back-heard-1-B.mov"]
        try write(names, in: folder)
        let library = SwingLibrary(container: SwingLibrary.inMemory(), folder: folder)
        await library.start(movingFrom: nil)
        #expect(library.sessions.flatMap(\.swings).map(\.url.lastPathComponent) == [names[1]])
        #expect(library.problem == nil)
    }

    @Test func swingsFolderIsLeftOutOfBackup() throws {
        let folder = WorkingFolder(name: "SwingLibraryTests-backup", place: .lasting)
        let url = try folder.url()
        #expect(try url.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
        try folder.clear()
    }
}
