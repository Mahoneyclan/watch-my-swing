// The app's working folders: imported videos, and the current session's swings. Each is emptied when it's
// started afresh (new swings chosen, or a new session), so nothing builds up on the device.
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

    func newFile(extension fileExtension: String) throws -> URL {
        let folder = try url()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appending(path: UUID().uuidString).appendingPathExtension(fileExtension.isEmpty ? "mov" : fileExtension)
    }
}
