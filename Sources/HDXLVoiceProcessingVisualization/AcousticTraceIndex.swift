import Foundation
import HDXLVoiceProcessing

/// Aligned power-of-two blocks let adjacent viewports share the same summaries.
/// The two clipped edge blocks are always restricted to the visible source.
struct PlotPartition {
    let range: Range<Int>
    let shift: Int

    init(_ range: Range<Int>, limit: Int) {
        self.range = range
        var shift = 0
        while !range.isEmpty,
            ((range.upperBound - 1) >> shift) - (range.lowerBound >> shift) + 1 > max(1, limit)
        {
            shift += 1
        }
        self.shift = shift
    }

    static func density(_ width: Double) -> Int {
        width.isFinite ? Int(min(4096, max(1, width))) : 1
    }

    func blocks(_ body: (Range<Int>) -> Void) {
        var start = range.lowerBound
        while start < range.upperBound {
            let end = min(((start >> shift) + 1) << shift, range.upperBound)
            body(start..<end)
            start = end
        }
    }
}

struct TraceSample {
    let value: Double?
    var warning = false
}

/// Store original indices, including one representative of each exceptional
/// state. The value of a displayed extreme always comes from the original array.
struct TraceExtrema: Sendable, Hashable {
    private(set) var low = -1
    private(set) var high = -1
    private(set) var missing = -1
    private(set) var warned = -1

    var indices: [Int] {
        if low == -1 { return [] }
        if low == high { return [low] }
        return low < high ? [low, high] : [high, low]
    }

    mutating func include(_ i: Int, sample: (Int) -> TraceSample) {
        let item = sample(i)
        guard let value = item.value else {
            if missing < 0 { missing = i }
            return
        }
        if item.warning && warned < 0 { warned = i }
        if low < 0 || value < (sample(low).value ?? value) { low = i }
        if high < 0 || value > (sample(high).value ?? value) { high = i }
    }

    mutating func merge(_ other: Self, sample: (Int) -> TraceSample) {
        if other.missing >= 0 && missing < 0 { missing = other.missing }
        if other.warned >= 0 && warned < 0 { warned = other.warned }
        if other.low >= 0 { include(other.low, sample: sample) }
        if other.high >= 0 { include(other.high, sample: sample) }
    }
}

struct AcousticTraceIndex: Sendable, Hashable {
    // Start at 16 elements so the complete index needs about four bytes
    // per retained value. Finer inspection reads at most 15 values at a time.
    private static let base = 4
    private let levels: [[TraceExtrema]]

    init(count: Int, sample: (Int) -> TraceSample) {
        var result: [[TraceExtrema]] = []
        var shift = Self.base
        while (1 << shift) <= count {
            var row: [TraceExtrema] = []
            row.reserveCapacity(count >> shift)
            for block in 0..<(count >> shift) {
                var summary = TraceExtrema()
                if let previous = result.last {
                    summary = previous[2 * block]
                    summary.merge(previous[2 * block + 1], sample: sample)
                } else {
                    for i in (block << shift)..<((block + 1) << shift) {
                        summary.include(i, sample: sample)
                    }
                }
                row.append(summary)
            }
            result.append(row)
            shift += 1
        }
        levels = result
    }

    var blockCount: Int { levels.reduce(0) { $0 + $1.count } }

    func summary(_ range: Range<Int>, sample: (Int) -> TraceSample) -> TraceExtrema {
        var answer = TraceExtrema()
        var start = range.lowerBound
        while start < range.upperBound {
            let remaining = range.upperBound - start
            let shift = min(
                start.trailingZeroBitCount, Int.bitWidth - remaining.leadingZeroBitCount - 1)
            if shift < Self.base {
                answer.include(start, sample: sample)
                start += 1
            } else {
                answer.merge(levels[shift - Self.base][start >> shift], sample: sample)
                start += 1 << shift
            }
        }
        return answer
    }
}

extension Array {
    /// First index satisfying a monotone predicate, or endIndex.
    func plotLowerBound(_ predicate: (Element) -> Bool) -> Int {
        var low = 0
        var high = count
        while low < high {
            let mid = low + (high - low) / 2
            if predicate(self[mid]) { high = mid } else { low = mid + 1 }
        }
        return low
    }
}

extension AcousticPlotData {
    func traceIndex(_ i: Int) -> AcousticPlotIndex {
        if case .metric = kind { return .init(column: i, bin: 0) }
        return .init(column: 0, bin: i)
    }

    func traceSample(_ i: Int) -> TraceSample {
        let index = traceIndex(i)
        let column = columns[index.column]
        if case .metric(let point) = column {
            let estimate = point.measurement.result.outcome.estimate
            return TraceSample(value: estimate?.value, warning: estimate?.warnings.isEmpty == false)
        }
        return TraceSample(value: column.value(at: index.bin))
    }

    func tracePartition(_ bounds: ClosedRange<Double>, limit: Int) -> PlotPartition {
        guard !columns.isEmpty, !kind.isImage else { return .init(0..<0, limit: limit) }
        if case .metric = kind {
            let start = centers.plotLowerBound { $0 >= bounds.lowerBound }
            let end = centers.plotLowerBound { $0 > bounds.upperBound }
            return .init(start..<end, limit: limit)
        }
        // Binary search the actual displayed coordinates. Rounding the viewport
        // outwards would import a peak that lies just outside the requested zoom.
        func boundary(_ test: (Double) -> Bool) -> Int {
            var low = 0
            var high = binCount
            while low < high {
                let i = low + (high - low) / 2
                if let x = coordinate(of: traceIndex(i)), test(x) { high = i } else { low = i + 1 }
            }
            return low
        }
        let start = boundary { $0 >= bounds.lowerBound }
        let end = boundary { $0 > bounds.upperBound }
        return .init(start..<end, limit: limit)
    }
}
