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
