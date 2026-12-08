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

    static let maxSeconds = 30.0

    @Published var state: State = .loading
    @Published var status = "Nalagam motor …"
    @Published var error: String?
    @Published var results: [Measurement] = []

    private var model: Model?
    private var recorder: AVAudioRecorder?
    private var stopTimer: Task<Void, Never>?
    private let file = FileManager.default.temporaryDirectory.appendingPathComponent("posnetek.wav")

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
        do {
            let audio = AVAudioSession.sharedInstance()
            try audio.setCategory(.record, mode: .default)
            try audio.setActive(true)
            let recorder = try AVAudioRecorder(url: file, settings: [
                AVFormatIDKey: kAudioFormatLinearPCM,
                AVSampleRateKey: 16_000,
                AVNumberOfChannelsKey: 1,
                AVLinearPCMBitDepthKey: 16,
                AVLinearPCMIsFloatKey: false,
                AVLinearPCMIsBigEndianKey: false,
            ])
            guard recorder.record() else { throw TestError("Snemanje se ni začelo.") }
            self.recorder = recorder
            state = .recording
            stopTimer = Task {
                try? await Task.sleep(nanoseconds: UInt64(Self.maxSeconds * 1_000_000_000))
                if !Task.isCancelled, state == .recording { stop() }
            }
        } catch {
            self.error = "\(error.localizedDescription)"
        }
    }

    private func stop() {
        guard state == .recording, let recorder, let model else { return }
        let start = Date()
        stopTimer?.cancel()
        recorder.stop()
        self.recorder = nil
        state = .working
        let file = self.file
        Task {
            do {
                let result = try await Task.detached(priority: .userInitiated) {
                    let pcm = try Self.read(file)
                    let session = try model.session()
                    let transcript = try session.run(pcm, options: RunOptions(language: "sl"))
                    return Measurement(
                        text: transcript.text.trimmingCharacters(in: .whitespacesAndNewlines),
                        audio: Double(pcm.count) / 16_000,
                        wait: Date().timeIntervalSince(start),
                        encode: Double(transcript.timings.encodeMs) / 1000,
                        decode: Double(transcript.timings.decodeMs) / 1000,
                        memoryMB: Self.memoryMB())
                }.value
                results.insert(result, at: 0)
            } catch {
                self.error = "\(error)"
            }
            try? FileManager.default.removeItem(at: file)
            state = .ready
        }
    }

    private nonisolated static func read(_ url: URL) throws -> [Float] {
        let audio = try AVAudioFile(forReading: url, commonFormat: .pcmFormatFloat32, interleaved: false)
        guard audio.length > 0, audio.processingFormat.sampleRate == 16_000,
              let buffer = AVAudioPCMBuffer(pcmFormat: audio.processingFormat,
                                            frameCapacity: AVAudioFrameCount(audio.length)) else {
            throw TestError("Posnetek je prazen.")
        }
        try audio.read(into: buffer)
        guard let data = buffer.floatChannelData else { throw TestError("Posnetek je prazen.") }
        return Array(UnsafeBufferPointer(start: data[0], count: Int(buffer.frameLength)))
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
