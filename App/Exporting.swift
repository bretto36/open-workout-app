import Foundation
import OpenWorkoutKit

enum Exporting {
    private static let folder = FileManager.default.temporaryDirectory.appending(path: "Export", directoryHint: .isDirectory)

    static func removeTemporaryFiles() {
        try? FileManager.default.removeItem(at: folder)
    }

    private static func freshFolder(_ name: String) throws -> URL {
        let url = folder.appending(path: name, directoryHint: .isDirectory)
        try? FileManager.default.removeItem(at: url)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// The document's own name, reduced to characters that are safe in a file name.
    private static func fileName(_ text: String) -> String {
        let words = text.lowercased().split { !$0.isLetter && !$0.isNumber }
        return String(words.joined(separator: "-").prefix(60))
    }

    static func file(_ json: Data, named title: String) throws -> URL {
        let url = try freshFolder("Share").appending(path: "\(fileName(title)).json")
        try json.write(to: url, options: .completeFileProtection)
        return url
    }

    static func file(_ log: WorkoutLog) throws -> URL {
        try file(log.encoded(), named: "\(log.startedAt.prefix(10)) \(log.title ?? "workout")")
    }

    /// A zip with one JSON file per session.
    static func archive(_ logs: [WorkoutLog]) throws -> URL {
        let contents = try freshFolder("Open Workout History")
        for log in logs {
            let name = "\(log.startedAt.prefix(10))-\(fileName(log.title ?? "workout"))-\(log.id.prefix(8)).json"
            try log.encoded().write(to: contents.appending(path: name))
        }
        let destination = folder.appending(path: "Open Workout History.zip")
        try? FileManager.default.removeItem(at: destination)
        // Asking to read a folder "for uploading" makes the system zip it.
        var coordinationError: NSError?
        var copyError: Error?
        NSFileCoordinator().coordinate(readingItemAt: contents, options: .forUploading, error: &coordinationError) { zip in
            do { try FileManager.default.copyItem(at: zip, to: destination) } catch { copyError = error }
        }
        if let error = coordinationError ?? copyError { throw error }
        try? FileManager.default.removeItem(at: contents)
        return destination
    }
}
