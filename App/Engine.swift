import AVFoundation
import Darwin
import SwiftUI
import TranscribeCpp

struct Measurement: Identifiable {
    let id = UUID()
    let text: String
    let audio: Double
    let wait: Double
    let encode: Double
    let decode: Double
    let memoryMB: Double
}

struct TestError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

@MainActor
final class Engine: ObservableObject {
    enum State: Equatable { case loading, noModel, ready, recording, working, failed }

    static let maxSeconds = 600

    @Published var state: State = .loading
    @Published var status = "Nalagam motor …"
    @Published var error: String?
    @Published var results: [Measurement] = []

    private var model: Model?
    @Published var live = ""

    private var recorder: Recorder?
    private var pieces: [Piece] = []
    private var cutAt = 0
    private var encode = 0.0, decode = 0.0
    private var chain: Task<Void, Never>?
    private var stopTimer: Task<Void, Never>?

    var loudness: Double {
        #if DEBUG
        if demo {
            let t = Date.now.timeIntervalSinceReferenceDate
            return 0.02 * pow(abs(sin(t * 5) * sin(t * 1.3)), 2)
        }
        #endif
        return recorder?.loudness ?? 0
    }

    /// Seconds recorded so far.
    var seconds: Double { Double(recorder?.count ?? 0) / Double(Speech.rate) }

    #if DEBUG
    /// Shows the recording screen in the simulator, without a microphone or the engine.
    private let demo = ProcessInfo.processInfo.arguments.contains("-demo")
    #endif

    // MARK: Model

    func load() async {
        guard model == nil else { return }
        #if DEBUG
        if demo {
            status = "Pripravljeno"
            live = "Danes merimo sobo, ki je velika štiri krat štiri metre."
            state = .recording
            return
        }
        #endif
        state = .loading
        status = "Nalagam motor …"
        guard let path = Self.findModel() else {
            state = .noModel
            status = "Motorja ni na telefonu"
            return
        }
        do {
            let (loaded, loadTime, warmTime) = try await Task.detached(priority: .userInitiated) {
                let start = Date()
                let model = try Model(path: path, options: ModelOptions(backend: .metal))
                let loadTime = Date().timeIntervalSince(start)
                // The first run compiles the GPU programs, so do it before the user speaks.
                let warm = Date()
                let session = try model.session()
                _ = try? session.run([Float](repeating: 0, count: 32_000), options: RunOptions(language: "sl"))
                return (model, loadTime, Date().timeIntervalSince(warm))
            }.value
            model = loaded
            state = .ready
            status = String(format: "Pripravljeno · %@ · nalaganje %.1f s · ogrevanje %.1f s",
                            loaded.backend, loadTime, warmTime)
        } catch {
            state = .failed
            status = "Motor se ni naložil"
            self.error = "\(error)"
        }
    }

    private static func findModel() -> String? {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        for folder in [Bundle.main.bundleURL, documents] {
            let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
            if let found = files.first(where: { $0.pathExtension == "gguf" }) { return found.path }
        }
        return nil
    }

    // MARK: Recording

    func toggle() {
        if state == .recording { stop() } else if state == .ready { askAndStart() }
    }

    private func askAndStart() {
        AVAudioSession.sharedInstance().requestRecordPermission { allowed in
            Task { @MainActor in
                guard allowed else {
                    self.error = "Mikrofon ni dovoljen. Vklopite ga v Nastavitvah."
                    return
                }
                self.start()
            }
        }
    }

    private func start() {
        guard state == .ready else { return }
        error = nil
        live = ""
        pieces = []
        cutAt = 0
        encode = 0
        decode = 0
        chain = nil
        do {
            let recorder = Recorder()
            try recorder.start()
            self.recorder = recorder
            state = .recording
            stopTimer = Task {
                while !Task.isCancelled, state == .recording {
                    try? await Task.sleep(nanoseconds: 250_000_000)
                    guard !Task.isCancelled, state == .recording else { return }
                    if recorder.count >= Speech.rate * Self.maxSeconds { stop(); return }
                    if let cut = Speech.cut(recorder.read(cutAt, .max)) { send(to: cutAt + cut) }
                }
            }
        } catch {
            recorder = nil
            self.error = error.localizedDescription
        }
    }

    /// Transcribes the sound from the last cut to `end`, together with 2 s before it, after the pieces already waiting.
    private func send(to end: Int) {
        guard let recorder, let model else { return }
        let from = max(0, cutAt - Speech.rate * Speech.overlap)
        let pcm = recorder.read(from, end)
        let rate = Double(Speech.rate)
        let empty = Piece(start: Double(cutAt) / rate, end: Double(end) / rate, audioStart: Double(from) / rate, text: "")
        cutAt = end
        let before = chain
        chain = Task {
            await before?.value
            var piece = empty
            do {
                let result = try await Task.detached(priority: .userInitiated) { () -> (String, Double, Double) in
                    guard Speech.hasSpeech(pcm) else { return ("", 0, 0) }
                    let session = try model.session()
                    let t = try session.run(Speech.normalize(pcm), options: RunOptions(language: "sl"))
                    return (t.text.trimmingCharacters(in: .whitespacesAndNewlines),
                            Double(t.timings.encodeMs) / 1000, Double(t.timings.decodeMs) / 1000)
                }.value
                piece.text = result.0
                encode += result.1
                decode += result.2
                if !pieces.isEmpty { Speech.join(&pieces[pieces.count - 1], &piece) }
            } catch {
                piece.text = "[napaka]"
                self.error = "\(error)"
            }
            pieces.append(piece)
            live = Numbers.dimensions(pieces.map(\.text).filter { !$0.isEmpty }.joined(separator: " "))
        }
    }

    func stop() {
        guard state == .recording, let recorder else { return }
        let start = Date()
        stopTimer?.cancel()
        recorder.stop()
        state = .working
        let count = recorder.count
        if Double(count - cutAt) > Double(Speech.rate) * 0.3 { send(to: count) }
        Task {
            await chain?.value
            results.insert(Measurement(text: live, audio: Double(count) / Double(Speech.rate),
                                       wait: Date().timeIntervalSince(start),
                                       encode: encode, decode: decode, memoryMB: Self.memoryMB()), at: 0)
            self.recorder = nil
            live = ""
            state = .ready
        }
    }

    private nonisolated static func memoryMB() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let status = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return status == KERN_SUCCESS ? Double(info.phys_footprint) / 1_048_576 : 0
    }
}
