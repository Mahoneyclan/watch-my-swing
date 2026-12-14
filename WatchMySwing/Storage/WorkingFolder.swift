// The app's working folders: imported videos, and captured swings. Imports are emptied when new swings are
// chosen. Captured swings are kept until deleted, in the app's own storage: iOS may empty Caches when the
// device is low on space. They're left out of iCloud backup (about 17 MB a clip).
import Foundation

struct WorkingFolder: Sendable {
    enum Place: Sendable {
        /// iOS may empty it: only for things that can be made again.
        case caches
        /// Kept until the app deletes it; not backed up.
        case lasting
    }

    let name: String
    var place = Place.caches

    static let imports = WorkingFolder(name: "Imports")
    static let session = WorkingFolder(name: "Swings", place: .lasting)
    /// Where swings were kept before 14 Dec 2026; moved to `session` at launch.
    static let oldSession = WorkingFolder(name: "Session")

    func url() throws -> URL {
        let base: FileManager.SearchPathDirectory = place == .lasting ? .applicationSupportDirectory : .cachesDirectory
        var folder = try FileManager.default.url(for: base, in: .userDomainMask, appropriateFor: nil, create: true)
            .appending(path: name, directoryHint: .isDirectory)
        if place == .lasting {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try folder.setResourceValues(values)
        }
        return folder
    }

    /// The swing clips in the folder, with their sizes; none when it doesn't exist yet.
    func clips() throws -> [(name: String, bytes: Int64)] {
        let folder = try url()
        guard FileManager.default.fileExists(atPath: folder.path(percentEncoded: false)) else { return [] }
        return try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.fileSizeKey])
            .filter { $0.pathExtension == "mov" }
            .map { ($0.lastPathComponent, Int64(try $0.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0)) }
    }

    /// Bytes used by the files in the folder; 0 when it doesn't exist yet (nothing saved).
    func bytesUsed() throws -> Int64 {
        let folder = try url()
        guard FileManager.default.fileExists(atPath: folder.path(percentEncoded: false)) else { return 0 }
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.fileSizeKey])
        // Only files have a size; anything else (a folder) counts as nothing.
        return try files.reduce(0) { $0 + Int64(try $1.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) }
    }

    func clear() throws {
        let folder = try url()
        if FileManager.default.fileExists(atPath: folder.path(percentEncoded: false)) {
            try FileManager.default.removeItem(at: folder)
        }
    }

    /// `prefix` makes files readable once copied off the device; a UUID still keeps every name unique.
    func newFile(prefix: String = "", extension fileExtension: String) throws -> URL {
        let folder = try url()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appending(path: prefix + UUID().uuidString).appendingPathExtension(fileExtension.isEmpty ? "mov" : fileExtension)
    }
}
