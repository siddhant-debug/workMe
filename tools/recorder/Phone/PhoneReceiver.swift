import Foundation
import UniformTypeIdentifiers
import SwiftUI
import WatchConnectivity

struct ReceivedSession: Identifiable {
    let id: String
    let directory: URL
    let present: Set<String>
    let complete: Bool

    var allFiles: Bool { RecorderKeys.missing(present: present).isEmpty }
    var status: String { RecorderKeys.status(present: present, complete: complete) }
}

/// Receives session files from the watch and keeps them in Documents/<sessionId>/.
final class PhoneReceiver: NSObject, WCSessionDelegate, ObservableObject {
    @Published private(set) var sessions: [ReceivedSession] = []

    static var documents: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    override init() {
        super.init()
        refresh()
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func refresh() {
        let fm = FileManager.default
        let folders = (try? fm.contentsOfDirectory(at: Self.documents, includingPropertiesForKeys: [.isDirectoryKey])) ?? []
        let found = folders.compactMap { url -> ReceivedSession? in
            guard (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true else { return nil }
            let present = Set(RecorderKeys.allNames.filter { fm.fileExists(atPath: url.appendingPathComponent($0).path) })
            guard !present.isEmpty else { return nil }
            return ReceivedSession(id: url.lastPathComponent, directory: url,
                                   present: present, complete: Self.isComplete(url))
        }
        sessions = found.sorted { $0.id > $1.id }
    }

    private static func isComplete(_ directory: URL) -> Bool {
        guard let data = try? Data(contentsOf: directory.appendingPathComponent(RecorderKeys.headerFile)),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return false }
        return json["complete"] as? Bool == true
    }

    // MARK: WCSessionDelegate

    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {}
#if os(iOS)
    func sessionDidBecomeInactive(_ session: WCSession) {}
    func sessionDidDeactivate(_ session: WCSession) { WCSession.default.activate() }
#endif

    func session(_ session: WCSession, didReceive file: WCSessionFile) {
        guard let id = file.metadata?[RecorderKeys.sessionId] as? String,
              let name = file.metadata?[RecorderKeys.fileName] as? String,
              RecorderKeys.allNames.contains(name) else { return }
        let fm = FileManager.default
        let directory = Self.documents.appendingPathComponent(id, isDirectory: true)
        try? fm.createDirectory(at: directory, withIntermediateDirectories: true)
        let destination = directory.appendingPathComponent(name)
        try? fm.removeItem(at: destination)
        // The file must be moved before this method returns.
        do {
            try fm.moveItem(at: file.fileURL, to: destination)
        } catch {
            try? fm.copyItem(at: file.fileURL, to: destination)
        }
        DispatchQueue.main.async { self.refresh() }
    }
}

/// A session folder shared as one zip file.
struct SessionArchive: Transferable {
    let session: ReceivedSession

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .zip) { archive in
            SentTransferredFile(try archive.makeZip())
        }
    }

    private func makeZip() throws -> URL {
        var result: Result<URL, Error> = .failure(CocoaError(.fileWriteUnknown))
        var coordinationError: NSError?
        NSFileCoordinator().coordinate(readingItemAt: session.directory, options: .forUploading,
                                       error: &coordinationError) { zipped in
            do {
                let target = FileManager.default.temporaryDirectory
                    .appendingPathComponent("\(session.id).zip")
                try? FileManager.default.removeItem(at: target)
                try FileManager.default.copyItem(at: zipped, to: target)
                result = .success(target)
            } catch {
                result = .failure(error)
            }
        }
        if let coordinationError { throw coordinationError }
        return try result.get()
    }
}
