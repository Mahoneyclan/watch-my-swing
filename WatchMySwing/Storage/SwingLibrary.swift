// Keeps a lasting record of every saved swing, in step with the clip files: a record when a swing is saved
// or its other angle arrives, removed when it's deleted. At launch it moves swings from the old Caches
// folder and checks records against files both ways (the app may have closed mid-save).
import Foundation
import Observation
import SwiftData

/// One filming session's saved swings.
struct SavedSession: Identifiable, Equatable {
    let id: String
    let startedAt: Date
    let swings: [CapturedSwing]
}

@MainActor
@Observable
final class SwingLibrary {
    /// Every saved session, newest first; each one's swings in the order they were filmed.
    private(set) var sessions: [SavedSession] = []
    /// The most recent session's swings.
    var lastSession: [CapturedSwing] { sessions.first?.swings ?? [] }
    /// Set when the records couldn't be read or saved; the swings' clips are still on the device.
    private(set) var problem: String?

    @ObservationIgnored private let context: ModelContext
    @ObservationIgnored private let folder: WorkingFolder

    init(container: ModelContainer, folder: WorkingFolder = .session) {
        context = ModelContext(container)
        self.folder = folder
    }

    /// The records on disk; in memory only (with a message) if the store can't be opened.
    static func onDevice() -> SwingLibrary {
        do {
            return SwingLibrary(container: try ModelContainer(for: SavedSwing.self))
        } catch {
            let library = SwingLibrary(container: inMemory())
            library.problem = "Saved swing details couldn't be opened, so swings won't be listed after the app closes. "
                + String(describing: error)
            return library
        }
    }

    static func inMemory() -> ModelContainer {
        // An in-memory store with one known model can only fail if SwiftData itself is broken.
        guard let container = try? ModelContainer(for: SavedSwing.self,
                                                  configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        else { fatalError("SwiftData couldn't make an in-memory store") }
        return container
    }

    /// At launch, before filming: move old swings over, then match records and files.
    func start(movingFrom old: WorkingFolder? = .oldSession) async {
        do {
            if let old { try await Self.move(from: old, to: folder) }
            try tidy(clips: try await Self.clips(in: folder))
        } catch {
            context.rollback()
            problem = "Saved swings couldn't be checked. " + String(describing: error)
        }
        reload()
    }

    func add(_ swing: CapturedSwing, session: String) {
        change {
            let record = try record(named: swing.url.lastPathComponent) ?? {
                let new = SavedSwing(fileName: swing.url.lastPathComponent, sessionID: session, savedAt: .now,
                                     club: swing.club, side: swing.side, number: swing.number, kept: swing.kept,
                                     bytes: swing.bytes)
                context.insert(new)
                return new
            }()
            record.sessionID = session
            record.impactInClip = swing.impactInClip
            record.momentInClip = swing.momentInClip
            setOtherAngle(of: record, to: swing.otherAngle)
        }
    }

    func otherAngleArrived(for swing: CapturedSwing) {
        change {
            guard let record = try record(named: swing.url.lastPathComponent) else { return }
            setOtherAngle(of: record, to: swing.otherAngle)
        }
    }

    func remove(_ swings: [CapturedSwing]) {
        change {
            for swing in swings {
                if let record = try record(named: swing.url.lastPathComponent) { context.delete(record) }
            }
        }
    }

    func removeAll() {
        change { try context.delete(model: SavedSwing.self) }
    }

    // MARK: Records and files

    private func setOtherAngle(of record: SavedSwing, to angle: CapturedSwing.OtherAngle?) {
        guard let angle else { return }
        record.otherFileName = angle.url.lastPathComponent
        record.otherMomentInClip = angle.momentInClip
    }

    /// Records whose clip has gone are dropped; clips with no record get one from their name.
    private func tidy(clips: [(name: String, bytes: Int64)]) throws {
        let present = Set(clips.map(\.name))
        var records = try context.fetch(FetchDescriptor<SavedSwing>())
        for record in records where !present.contains(record.fileName) { context.delete(record) }
        records.removeAll { !present.contains($0.fileName) }
        for record in records where record.otherFileName.map({ !present.contains($0) }) == true {
            record.otherFileName = nil
            record.otherMomentInClip = nil
        }
        let known = Set(records.map(\.fileName) + records.compactMap(\.otherFileName))
        // Rebuilt swings in name (time) order; a new session starts where the swing numbers start again.
        var rebuilt: (session: String, number: Int)?
        for clip in clips.sorted(by: { $0.name < $1.name }) where !known.contains(clip.name) {
            // Names the app didn't make stay on the device (Delete All clears them) but aren't listed.
            guard let name = SwingFileName(clip.name) else { continue }
            if let partner = records.first(where: {
                $0.otherFileName == nil && SwingFileName($0.fileName)?.swingKey == name.swingKey
            }) {
                partner.otherFileName = clip.name   // Lined up by the sound when opened: no clock reading.
                continue
            }
            let session = rebuilt.flatMap { $0.number < name.number ? $0.session : nil } ?? "rebuilt-" + name.swingKey
            rebuilt = (session, name.number)
            let record = SavedSwing(fileName: clip.name, sessionID: session, savedAt: name.savedAt,
                                    club: name.club, side: name.side, number: name.number, kept: name.kept,
                                    bytes: clip.bytes)
            context.insert(record)
            records.append(record)
        }
        try context.save()
    }

    private func reload() {
        do {
            let all = try context.fetch(FetchDescriptor<SavedSwing>(
                sortBy: [SortDescriptor(\.savedAt, order: .reverse), SortDescriptor(\.number, order: .reverse)]))
            let base = try folder.url()
            // Sessions in the order of their newest swing.
            var groups: [[SavedSwing]] = []
            var place: [String: Int] = [:]
            for record in all {
                if let index = place[record.sessionID] {
                    groups[index].append(record)
                } else {
                    place[record.sessionID] = groups.count
                    groups.append([record])
                }
            }
            var nextID = 0   // Unique across every session, so lists and choosing swings never mix two up.
            sessions = groups.compactMap { group in
                let records = group.sorted { ($0.number, $0.savedAt) < ($1.number, $1.savedAt) }
                let swings = records.compactMap { record in
                    defer { nextID += 1 }
                    return Self.swing(from: record, id: nextID, in: base)
                }
                guard let first = records.first, !swings.isEmpty else { return nil }
                return SavedSession(id: first.sessionID, startedAt: first.savedAt, swings: swings)
            }
        } catch {
            problem = "Saved swings couldn't be listed. " + String(describing: error)
        }
    }

    /// Makes a change and saves it, then refreshes the list.
    private func change(_ edit: () throws -> Void) {
        do {
            try edit()
            try context.save()
        } catch {
            context.rollback()
            problem = "Swing details couldn't be saved. " + String(describing: error)
        }
        reload()
    }

    private func record(named fileName: String) throws -> SavedSwing? {
        try context.fetch(FetchDescriptor<SavedSwing>(predicate: #Predicate { $0.fileName == fileName })).first
    }

    /// Nil for a club or camera that no longer exists in the app.
    private static func swing(from record: SavedSwing, id: Int, in folder: URL) -> CapturedSwing? {
        guard let club = ClubGroup(rawValue: record.clubRawValue),
              let side = CameraSide(rawValue: record.sideRawValue) else { return nil }
        let other = record.otherFileName.map {
            CapturedSwing.OtherAngle(url: folder.appending(path: $0), momentInClip: record.otherMomentInClip)
        }
        return CapturedSwing(id: id, number: record.number, url: folder.appending(path: record.fileName),
                             club: club, side: side, kept: record.kept, impactInClip: record.impactInClip,
                             bytes: record.bytes, moment: nil, momentInClip: record.momentInClip, otherAngle: other)
    }

    // MARK: File work, off the main thread

    @concurrent private static func clips(in folder: WorkingFolder) async throws -> [(name: String, bytes: Int64)] {
        try folder.clips()
    }

    /// Moves clips, never copies then deletes; a name already in the new folder is left where it is.
    /// The old folder goes only once it's empty.
    @concurrent private static func move(from old: WorkingFolder, to new: WorkingFolder) async throws {
        let oldURL = try old.url()
        guard FileManager.default.fileExists(atPath: oldURL.path(percentEncoded: false)) else { return }
        let newURL = try new.url()
        try FileManager.default.createDirectory(at: newURL, withIntermediateDirectories: true)
        for clip in try old.clips() where !FileManager.default.fileExists(atPath: newURL.appending(path: clip.name).path(percentEncoded: false)) {
            try FileManager.default.moveItem(at: oldURL.appending(path: clip.name), to: newURL.appending(path: clip.name))
        }
        if try FileManager.default.contentsOfDirectory(atPath: oldURL.path(percentEncoded: false)).isEmpty {
            try FileManager.default.removeItem(at: oldURL)
        }
    }
}
