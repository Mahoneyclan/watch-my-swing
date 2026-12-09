// Copies a video chosen in the Photos picker into the app's own folder, so it can be read and played.
// Imports are working copies: the folder is emptied each time new swings are chosen.
import CoreTransferable
import Foundation
import UniformTypeIdentifiers

struct ImportedMovie: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .movie) { received in
            let destination = try ImportFolder.newFile(extension: received.file.pathExtension)
            try FileManager.default.copyItem(at: received.file, to: destination)
            return ImportedMovie(url: destination)
        }
    }
}

enum ImportFolder {
    static func url() throws -> URL {
        try FileManager.default.url(for: .cachesDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appending(path: "Imports", directoryHint: .isDirectory)
    }

    static func clear() throws {
        let folder = try url()
        if FileManager.default.fileExists(atPath: folder.path()) {
            try FileManager.default.removeItem(at: folder)
        }
    }

    static func newFile(extension fileExtension: String) throws -> URL {
        let folder = try url()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appending(path: UUID().uuidString).appendingPathExtension(fileExtension.isEmpty ? "mov" : fileExtension)
    }
}
