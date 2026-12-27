import SwiftUI

struct ContentView: View {
    @StateObject private var model = RecorderModel()
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.isLuminanceReduced) private var luminanceReduced

    var body: some View {
        NavigationStack {
            Group {
                if model.phase == .idle {
                    IdleView(model: model)
                } else {
                    RecordingView(model: model)
                }
            }
        }
        .onChange(of: scenePhase) { _, new in model.logScenePhase("\(new)") }
        .onChange(of: luminanceReduced) { _, new in model.logLuminance(reduced: new) }
    }
}

private struct IdleView: View {
    @ObservedObject var model: RecorderModel

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                Button("Start session") { model.startSession() }
                    .tint(.green)
                if let message = model.errorMessage {
                    Text(message).font(.footnote).foregroundStyle(.red)
                }
                switch model.sender.status {
                case .none:
                    EmptyView()
                case .queued:
                    Text("Last session: sending").font(.footnote)
                    TimelineView(.periodic(from: .now, by: 2)) { _ in
                        Text(model.sender.progressText())
                            .font(.system(size: 11, design: .monospaced))
                    }
                case .sent:
                    Text("Last session: sent (all files)").font(.footnote).foregroundStyle(.green)
                case .failed:
                    Text("Last session: failed or files missing").font(.footnote).foregroundStyle(.red)
                }
                if model.sender.status == .queued || model.sender.status == .failed {
                    Button("Retry send") { model.sender.retry() }.font(.footnote)
                }
                Button("Resend all sessions") { model.sender.resendAll() }.font(.footnote)
                NavigationLink("Transfer log") {
                    ScrollView {
                        Text((["On watch:"] + model.sender.storedFiles() + ["Results:"] + model.sender.log)
                            .joined(separator: "\n"))
                            .font(.system(size: 10, design: .monospaced))
                    }
                }.font(.footnote)
            }
        }
    }
}

private struct RecordingView: View {
    @ObservedObject var model: RecorderModel
    @State private var confirmEnd = false

    var body: some View {
        VStack(spacing: 6) {
            Text(format(model.elapsed))
                .font(.title2.monospacedDigit())
            Text("Workout: \(model.workoutStatus)\nMotion: \(model.motionStatus)")
                .font(.footnote)
                .multilineTextAlignment(.center)
                .foregroundStyle(hasError ? .red : .secondary)
            Text(model.inSet ? "In set \(model.marks.count)"
                 : "Resting, \(model.marks.count) \(model.marks.count == 1 ? "set" : "sets") done")
                .font(.footnote)
            setButton
            Button("End session") { confirmEnd = true }
                .tint(.red)
                .disabled(model.phase != .recording)
        }
        .confirmationDialog("End the session?", isPresented: $confirmEnd) {
            Button("End session", role: .destructive) { model.endSession() }
        }
    }

    /// Start or end a set. The double tap (pinch) presses this button, never End session (decision 0010).
    @ViewBuilder private var setButton: some View {
        let button = Button(model.inSet ? "End set \(model.marks.count)" : "Start set \(model.marks.count + 1)") {
            model.toggleSet()
        }
        .tint(model.inSet ? .orange : .green)
        .disabled(model.phase != .recording)
        if #available(watchOS 11, *) {
            button.handGestureShortcut(.primaryAction)
        } else {
            button
        }
    }

    private var hasError: Bool {
        model.workoutStatus.hasPrefix("error") || model.motionStatus.hasPrefix("error")
    }

    private func format(_ seconds: TimeInterval) -> String {
        let total = Int(seconds)
        return String(format: "%d:%02d:%02d", total / 3600, (total % 3600) / 60, total % 60)
    }
}
