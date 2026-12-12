import Foundation

public enum ReplayRate: Double, Sendable, Hashable, CaseIterable {
    case half = 0.5
    case normal = 1
    case double = 2
}

public enum ReplayCommand: Sendable, Hashable {
    case play, pause, stop, restart
    case seek(SourceInterval)
    case rate(ReplayRate)
}

public enum ReplayPhase: Sendable, Hashable {
    case stopped, playing, paused, finished
}

/// Output of a player control path. The profile may change independently.
public struct ReplayPlayback: Sendable, Hashable {
    public let clip: ReplayClip
    public let position: SourceInterval
    public let phase: ReplayPhase
    public let rate: ReplayRate

    public init(
        clip: ReplayClip, position: SourceInterval, phase: ReplayPhase,
        rate: ReplayRate = .normal
    ) throws {
        _ = try clip.offset(of: position)
        guard phase != .finished || position == clip.end else { throw ReplayError.invalidPosition }
        self.clip = clip
        self.position = position
        self.phase = phase
        self.rate = rate
    }

    public init(stoppedAtStartOf clip: ReplayClip) {
        self.clip = clip
        position = clip.start
        phase = .stopped
        rate = .normal
    }
}

/// One scheduling generation. A seek, restart or new schedule needs a fresh
/// clock. Sample positions are consumed player frames (before a rate effect).
/// Optional monotonic host ticks order paired observations. There is no
/// extrapolation on a stalled or missing sample clock.
public struct ReplayRenderClock: Sendable {
    public let clip: ReplayClip
    public let start: SourceInterval
    public let firstPlayerSample: Int64
    public private(set) var position: SourceInterval
    public private(set) var hostTicks: UInt64?
    private var lastPlayerSample: Int64
    private var playerRate: Double?

    public init(clip: ReplayClip, start: SourceInterval, firstPlayerSample: Int64 = 0) throws {
        _ = try clip.offset(of: start)
        guard firstPlayerSample >= 0 else { throw ReplayError.invalidPosition }
        self.clip = clip
        self.start = start
        self.firstPlayerSample = firstPlayerSample
        lastPlayerSample = firstPlayerSample
        position = start
    }

    /// Returns false for stale, invalid or different-timebase observations.
    @discardableResult
    public mutating func observe(sample: Int64, sampleRate: Double, hostTicks: UInt64?) -> Bool {
        guard sample >= lastPlayerSample, sampleRate.isFinite, sampleRate > 0,
            playerRate == nil || playerRate == sampleRate,
            (hostTicks ?? UInt64.max) >= (self.hostTicks ?? 0)
        else { return false }
        let delta = Double(sample - firstPlayerSample) * clip.source.sampleRate / sampleRate
        let remaining = clip.source.endSample - start.startSample
        guard delta.isFinite,
            let cursor = try? clip.cursor(
                atOffset: start.startSample - clip.source.startSample
                    + Int64(min(Double(remaining), delta.rounded())))
        else { return false }
        position = cursor
        lastPlayerSample = sample
        playerRate = sampleRate
        if let hostTicks { self.hostTicks = hostTicks }
        return true
    }
}
