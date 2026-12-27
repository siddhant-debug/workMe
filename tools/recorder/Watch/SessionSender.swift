import Foundation
import WatchConnectivity

/// Sends a finished session folder to the iPhone with WatchConnectivity transferFile.
/// Status: sent, queued or failed. Failed or queued sessions can be retried.
final class SessionSender: NSObject, WCSessionDelegate, ObservableObject {
    enum Status: String {
        case none, queued, sent, failed
    }

    @Published private(set) var status: Status = .none
    @Published private(set) var lastSessionId: String?
    @Published private(set) var log: [String] = []

    /// One line per stored file: session, name, size on the watch.
    func storedFiles() -> [String] {
        let fm = FileManager.default
        let folders = (try? fm.contentsOfDirectory(at: SessionStore.sessionsRoot, includingPropertiesForKeys: nil)) ?? []
        return folders.sorted { $0.lastPathComponent < $1.lastPathComponent }.flatMap { folder in
            RecorderKeys.allNames.filter { fm.fileExists(atPath: folder.appendingPathComponent($0).path) }.map { name in
                let size = (try? fm.attributesOfItem(atPath: folder.appendingPathComponent(name).path)[.size] as? Int) ?? nil
                return "\(folder.lastPathComponent.suffix(9)) \(name): \(size.map { "\($0 / 1024) KB" } ?? "MISSING")"
            }
        }
    }

    /// Percent sent for each file still in flight for the last session.
    func progressText() -> String {
        guard WCSession.isSupported(), let id = lastSessionId else { return "" }
        return WCSession.default.outstandingFileTransfers
            .filter { $0.file.metadata?[RecorderKeys.sessionId] as? String == id }
            .map { "\($0.file.metadata?[RecorderKeys.fileName] as? String ?? "?") \(Int($0.progress.fractionCompleted * 100)) %" }
            .sorted()
            .joined(separator: "\n")
    }

    private var remaining: Set<String> = []  // file names still in flight for lastSessionId
    private var hadError = false
    private var deliveredNames: Set<String> = []  // files confirmed delivered without error, this attempt
    private var attempt = ""  // id of the current send attempt
    private var waitingForActivation = false

    override init() {
        super.init()
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    /// The files to send (RecorderKeys.filesPerSession): samples.csv.z if it exists, otherwise samples.csv.
    private func filesToSend(_ sessionId: String) -> [String] {
        let dir = SessionStore.sessionsRoot.appendingPathComponent(sessionId, isDirectory: true)
        let present = Set(RecorderKeys.allNames.filter {
            FileManager.default.fileExists(atPath: dir.appendingPathComponent($0).path)
        })
        return RecorderKeys.filesToSend(present: present)
    }

    /// Sends the files of a session folder.
    func send(sessionId: String) {
        lastSessionId = sessionId
        remaining = Set(filesToSend(sessionId))
        hadError = false
        deliveredNames = []
        attempt = UUID().uuidString
        setStatus(.queued)

        guard WCSession.isSupported() else { setStatus(.failed); return }
        guard WCSession.default.activationState == .activated else {
            waitingForActivation = true
            return
        }
        transferFiles(sessionId: sessionId)
    }

    /// Cancels anything outstanding for the last session and sends again.
    func retry() {
        guard let id = lastSessionId else { return }
        for transfer in WCSession.default.outstandingFileTransfers
        where transfer.file.metadata?[RecorderKeys.sessionId] as? String == id {
            transfer.cancel()
        }
        send(sessionId: id)
    }

    /// Sends every session folder stored on the watch. The phone overwrites files it already has.
    func resendAll() {
        guard WCSession.isSupported(), WCSession.default.activationState == .activated else { return }
        let fm = FileManager.default
        let folders = (try? fm.contentsOfDirectory(at: SessionStore.sessionsRoot, includingPropertiesForKeys: nil)) ?? []
        for folder in folders {
            let id = folder.lastPathComponent
            for name in filesToSend(id) {
                let url = folder.appendingPathComponent(name)
                guard fm.fileExists(atPath: url.path) else { continue }
                WCSession.default.transferFile(url, metadata: [
                    RecorderKeys.sessionId: id,
                    RecorderKeys.fileName: name,
                    RecorderKeys.attempt: "resend",  // never changes the status shown for the last session
                ])
            }
        }
    }

    private func transferFiles(sessionId: String) {
        let directory = SessionStore.sessionsRoot.appendingPathComponent(sessionId, isDirectory: true)
        for name in filesToSend(sessionId) {
            let url = directory.appendingPathComponent(name)
            guard FileManager.default.fileExists(atPath: url.path) else {
                remaining.remove(name)
                hadError = true
                continue
            }
            WCSession.default.transferFile(url, metadata: [
                RecorderKeys.sessionId: sessionId,
                RecorderKeys.fileName: name,
                RecorderKeys.attempt: attempt,
            ])
        }
        finishIfDone()
    }

    private func setStatus(_ new: Status) {
        if Thread.isMainThread { status = new } else { DispatchQueue.main.async { self.status = new } }
    }

    private func finishIfDone() {
        guard remaining.isEmpty else { return }
        // Sent only if every file was delivered. Counting them catches a file that silently went missing.
        let all = deliveredNames.count == RecorderKeys.filesPerSession
        let line = "\(lastSessionId?.suffix(9) ?? "?") count: \(deliveredNames.count)/\(RecorderKeys.filesPerSession)"
        DispatchQueue.main.async { self.log.append(line) }
        setStatus(hadError || !all ? .failed : .sent)
    }

    // MARK: WCSessionDelegate

    func session(_ session: WCSession,
                 activationDidCompleteWith activationState: WCSessionActivationState,
                 error: Error?) {
        guard activationState == .activated, waitingForActivation, let id = lastSessionId else { return }
        waitingForActivation = false
        transferFiles(sessionId: id)
    }

    func session(_ session: WCSession, didFinish fileTransfer: WCSessionFileTransfer, error: Error?) {
        let meta = fileTransfer.file.metadata
        let current = meta?[RecorderKeys.attempt] as? String == attempt
        let line = "\((meta?[RecorderKeys.sessionId] as? String)?.suffix(9) ?? "?") "
            + "\(meta?[RecorderKeys.fileName] as? String ?? "?"): "
            + (error.map { "ERR \($0.localizedDescription)" } ?? "ok")
            + (current ? "" : " (older attempt, ignored for status)")
        DispatchQueue.main.async { self.log.append(line) }
        // Cancelled or repeated transfers from an earlier attempt must not change the status.
        guard current, let id = meta?[RecorderKeys.sessionId] as? String, id == lastSessionId,
              let name = meta?[RecorderKeys.fileName] as? String else { return }
        if error != nil { hadError = true } else { deliveredNames.insert(name) }
        remaining.remove(name)
        finishIfDone()
    }
}
