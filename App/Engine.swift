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
    private var finals: [Piece] = [], drafts: [Piece] = []
    private var cutAt = 0, windowAt = 0
    private var encode = 0.0, decode = 0.0
    private var chain: Task<Void, Never>?
    private var stopTimer: Task<Void, Never>?

    // MARK: Model

    func load() async {
        guard model == nil else { return }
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
        finals = []
        drafts = []
        cutAt = 0
        windowAt = 0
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
                    if let length = Speech.cut(recorder.read(cutAt, .max)) { cut(at: cutAt + length) }
                }
            }
        } catch {
            recorder = nil
            self.error = error.localizedDescription
        }
    }

    /// Ends the current live piece and, when long enough, the window it belongs to.
    private func cut(at end: Int) {
        transcribe(from: cutAt, to: end, final: false)
        cutAt = end
        if end - windowAt >= Speech.rate * Speech.window {
            transcribe(from: windowAt, to: end, final: true)
            windowAt = end
        }
    }

    /// Transcribes a stretch together with the 2 s before it, after the work already waiting.
    private func transcribe(from start: Int, to end: Int, final: Bool) {
        guard let recorder, let model else { return }
        let from = max(0, start - Speech.rate * Speech.overlap)
        let pcm = recorder.read(from, end)
        let rate = Double(Speech.rate)
        let empty = Piece(start: Double(start) / rate, end: Double(end) / rate, audioStart: Double(from) / rate, text: "")
        let before = chain
        chain = Task {
            await before?.value
            if !final && state != .recording { return }   // the final pass covers it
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
            } catch {
                self.error = "\(error)"
                // Keep the live text of this stretch instead of losing it.
                if final { piece.text = text(drafts.filter { $0.start >= piece.start && $0.end <= piece.end }) }
                if piece.text.isEmpty { piece.text = "[napaka]" }
            }
            if final {
                if !finals.isEmpty { Speech.join(&finals[finals.count - 1], &piece) }
                finals.append(piece)
            } else {
                if !drafts.isEmpty { Speech.join(&drafts[drafts.count - 1], &piece) }
                drafts.append(piece)
            }
            let done = finals.last?.end ?? 0
            live = Numbers.dimensions(text(finals + drafts.filter { $0.start >= done }))
        }
    }

    private func text(_ pieces: [Piece]) -> String {
        pieces.map(\.text).filter { !$0.isEmpty }.joined(separator: " ")
    }

    func stop() {
        guard state == .recording, let recorder else { return }
        let start = Date()
        stopTimer?.cancel()
        recorder.stop()
        state = .working
        let count = recorder.count
        if Double(count - windowAt) > Double(Speech.rate) * 0.3 { transcribe(from: windowAt, to: count, final: true) }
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
