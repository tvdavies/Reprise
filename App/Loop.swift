import Foundation

struct Loop {
    enum Mode { case live, recording, playing }
    private(set) var mode: Mode = .live
    private var frames: [(time: Double, data: Data)] = []
    private var start = 0.0
    private var bytes = 0
    private(set) var position = 0.0
    var duration: Double { frames.last?.time ?? 0 }
    var ready: Bool { frames.count >= 2 }
    var canAppend: Bool { mode == .recording }

    mutating func click() {
        switch mode {
        case .live: mode = .recording
        case .recording:
            guard ready else { return }
            mode = .playing
            start += duration
        case .playing: self = Loop()
        }
    }

    mutating func append(_ data: Data, at time: Double) {
        guard canAppend else { return }
        if frames.isEmpty { start = time }
        let offset = time - start
        guard offset > (frames.last?.time ?? -1) else { return }
        if offset >= 30 && !ready {
            self = Loop()
            return
        }
        if offset < 30 {
            frames.append((offset, data))
            bytes += data.count
            position = offset
        }
        if offset >= 30 - 1.0 / 30 - 0.00001 || bytes >= 256 * 1024 * 1024 || frames.count >= 900 {
            click()
        }
    }

    // Fold elapsed time into a triangle and pick the closest captured timestamp.
    mutating func playback(at time: Double) -> Data? {
        guard mode == .playing else { return nil }
        position = abs(duration - max(0, time - start).truncatingRemainder(dividingBy: 2 * duration))
        var lo = 0, hi = frames.count - 1
        while lo < hi {
            let mid = (lo + hi) / 2
            if (frames[mid].time + frames[mid + 1].time) / 2 < position { lo = mid + 1 }
            else { hi = mid }
        }
        return frames[lo].data
    }
}
