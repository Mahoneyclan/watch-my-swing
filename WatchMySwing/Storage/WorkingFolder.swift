// The app's working folders: imported videos, and captured swings. Imports are emptied when new swings are
// chosen. Session swings are kept across sessions for now, so range recordings can be copied off for tuning
// (decision 2026-12-13); the slice 4 delete feature will clear them.
import Foundation

struct WorkingFolder: Sendable {
    let name: String

    static let imports = WorkingFolder(name: "Imports")
    static let session = WorkingFolder(name: "Session")

    func url() throws -> URL {
        try FileManager.default.url(for: .cachesDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appending(path: name, directoryHint: .isDirectory)
    }

    /// Bytes used by the files in the folder; 0 when it doesn't exist yet (nothing saved).
    func bytesUsed() throws -> Int64 {
        let folder = try url()
        guard FileManager.default.fileExists(atPath: folder.path()) else { return 0 }
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.fileSizeKey])
        // Only files have a size; anything else (a folder) counts as nothing.
        return try files.reduce(0) { $0 + Int64(try $1.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) }
    }

    func clear() throws {
        let folder = try url()
        if FileManager.default.fileExists(atPath: folder.path()) {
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
