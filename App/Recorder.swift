import AVFoundation

/// Records 16 kHz mono with the phone's own sound processing switched off, as the app does.
final class Recorder {
    private let engine = AVAudioEngine()
    private let lock = NSLock()
    private var samples: [Float] = []
    private var converter: AVAudioConverter?
    private var rms = 0.0
    private let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false)!

    func start() throws {
        let audio = AVAudioSession.sharedInstance()
        try audio.setCategory(.record, mode: .measurement)
        try audio.setActive(true)
        let input = engine.inputNode.outputFormat(forBus: 0)
        guard input.sampleRate > 0, let converter = AVAudioConverter(from: input, to: format) else {
            throw TestError("Mikrofon ni na voljo.")
        }
        self.converter = converter
        engine.inputNode.installTap(onBus: 0, bufferSize: 4096, format: input) { [weak self] buffer, _ in
            self?.append(buffer)
        }
        engine.prepare()
        try engine.start()
    }

    func stop() {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        append(nil)
        try? AVAudioSession.sharedInstance().setActive(false)
    }

    var loudness: Double { lock.withLock { rms } }

    var count: Int { lock.withLock { samples.count } }

    func read(_ from: Int, _ to: Int) -> [Float] {
        lock.withLock { Array(samples[from..<min(to, samples.count)]) }
    }

    /// nil ends the stream and takes the last samples out of the converter.
    private func append(_ buffer: AVAudioPCMBuffer?) {
        guard let converter else { return }
        let frames = buffer.map { Double($0.frameLength) * 16_000 / $0.format.sampleRate } ?? 0
        guard let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames) + 1024) else { return }
        var given = false
        var failure: NSError?
        converter.convert(to: out, error: &failure) { _, status in
            guard let buffer else { status.pointee = .endOfStream; return nil }
            if given { status.pointee = .noDataNow; return nil }
            given = true
            status.pointee = .haveData
            return buffer
        }
        guard failure == nil, let data = out.floatChannelData, out.frameLength > 0 else { return }
        let new = UnsafeBufferPointer(start: data[0], count: Int(out.frameLength))
        let energy = new.reduce(0.0) { $0 + Double($1) * Double($1) }
        lock.withLock {
            samples.append(contentsOf: new)
            rms = (energy / Double(new.count)).squareRoot()
        }
    }
}
