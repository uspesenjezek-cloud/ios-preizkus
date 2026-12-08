import SwiftUI

/// The app's live waveform: the newest loudness enters on the right and older bars glide to the left.
struct Waveform: View {
    /// Current loudness of the microphone (RMS).
    let loudness: () -> Double

    private final class History {
        var bars: [Double] = []
        var last = Date.now
        var level = 0.0
    }
    @State private var history = History()

    private let step = 0.08, width = 3.0, pitch = 6.0

    var body: some View {
        TimelineView(.animation) { time in
            Canvas { context, size in
                let count = Int(size.width / pitch) + 2
                advance(to: time.date, count: count)
                let slide = min(1, max(0, time.date.timeIntervalSince(history.last) / step))
                for i in 0..<count {
                    // i = 0 is the newest bar.
                    let x = size.width - (Double(i) + slide) * pitch
                    let value = i < history.bars.count ? history.bars[history.bars.count - 1 - i] : 0
                    let grow = i == 0 ? slide : 1   // the newest bar rises instead of jumping in
                    let height = 4 + (size.height - 4) * value * grow
                    let fade = min(1, max(0, x / (size.width * 0.35)))   // the old end fades out
                    context.opacity = fade * (0.45 + 0.55 * value)
                    context.fill(Path(roundedRect: CGRect(x: x, y: (size.height - height) / 2, width: width, height: height),
                                      cornerRadius: width / 2), with: .color(Color(red: 0.06, green: 0.47, blue: 0.49)))
                }
            }
        }
        .frame(height: 96)
        .accessibilityHidden(true)
    }

    private func advance(to now: Date, count: Int) {
        let rms = loudness()
        // -60 dBFS (room noise) is flat, -30 dBFS (close speech) is full height, as in the app.
        let target = rms > 0 ? min(1, max(0, (20 * log10(rms) + 60) / 30)) : 0
        history.level += (target - history.level) * (target > history.level ? 0.5 : 0.15)
        if now.timeIntervalSince(history.last) > 1 { history.last = now }   // first frame or a pause
        while now.timeIntervalSince(history.last) >= step {
            history.last += step
            history.bars.append(history.level)
        }
        if history.bars.count > count { history.bars.removeFirst(history.bars.count - count) }
    }
}
