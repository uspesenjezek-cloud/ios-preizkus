import AVFAudio
import SwiftUI

struct ContentView: View {
    @StateObject private var engine = Engine()

    private var canPress: Bool { engine.state == .ready || engine.state == .recording }

    private var label: String {
        switch engine.state {
        case .recording: return "Ustavi"
        case .working: return "Prepisujem …"
        default: return "Začni govoriti"
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text(engine.status).font(.footnote).foregroundStyle(.secondary)

                    if engine.state == .noModel {
                        Text("V aplikaciji Datoteke kopirajte motor (.gguf) v mapo Govor preizkus.")
                        Button("Preveri znova") { Task { await engine.load() } }
                    }

                    if engine.state == .recording {
                        Waveform { engine.loudness }
                            .transition(.opacity.combined(with: .scale(scale: 0.6, anchor: .center)))
                    }

                    Button { engine.toggle() } label: {
                        Text(label).font(.title3.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 56)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(engine.state == .recording ? .red : .teal)
                    .disabled(!canPress)

                    Text("Besedilo se izpisuje sproti, približno vsakih 10 sekund.")
                        .font(.footnote).foregroundStyle(.secondary)

                    if let error = engine.error {
                        Text(error).foregroundStyle(.red).textSelection(.enabled)
                    }

                    if !engine.live.isEmpty {
                        Text(engine.live).font(.title3).textSelection(.enabled).contentTransition(.opacity)
                    }

                    ForEach(engine.results) { result in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(String(format: "Čakanje %.2f s", result.wait)).font(.title2.weight(.bold))
                            Text(result.text.isEmpty ? "(brez besedila)" : result.text).textSelection(.enabled)
                            Text(String(format: "Govor %.1f s · poslušanje %.2f s · pisanje %.2f s · %.0f MB",
                                        result.audio, result.encode, result.decode, result.memoryMB))
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                        Divider()
                    }
                }
                .padding()
                .animation(.easeInOut(duration: 0.35), value: engine.state)
                .animation(.easeOut(duration: 0.4), value: engine.live)
            }
            .navigationTitle("Govor preizkus")
        }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)
            .receive(on: RunLoop.main)) { _ in engine.stop() }
        .task {
            UIApplication.shared.isIdleTimerDisabled = true
            await engine.load()
        }
    }
}
