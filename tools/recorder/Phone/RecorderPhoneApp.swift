import SwiftUI

@main
struct RecorderPhoneApp: App {
    @StateObject private var receiver = PhoneReceiver()

    var body: some Scene {
        WindowGroup {
            NavigationStack {
                List {
                    if receiver.sessions.isEmpty {
                        Text("No sessions received yet. End a session on the watch.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(receiver.sessions) { session in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(session.id).font(.headline)
                                Text(session.status)
                                    .font(.subheadline)
                                    .foregroundStyle(session.allFiles && session.complete ? .green : .orange)
                            }
                            Spacer()
                            ShareLink(item: SessionArchive(session: session),
                                      preview: SharePreview("\(session.id).zip")) {
                                Image(systemName: "square.and.arrow.up")
                            }
                        }
                    }
                }
                .navigationTitle("Recorder")
                .refreshable { receiver.refresh() }
            }
        }
    }
}
