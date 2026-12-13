import Foundation

/// Two independent golden-section refinements on the same complete lag curve.
/// Each lane follows its own bracket and preserves the scalar term order.
/// Fall back to HNRNumerics.maximum for partial or undefined support.
enum HNRPairedSearch {
    typealias Pair = SIMD2<Double>
    private static let depth = HNRNumerics.refinementDepth

    static func maxima(
        _ values: UnsafeBufferPointer<Double>, valid: UnsafeBufferPointer<Bool>,
        integerLags: SIMD2<Int>
    ) -> (lag: Pair, correlation: Pair)? {
        // Each position stays in [lag - 1, lag + 1]. The lowest mirrored
        // index has magnitude at most depth - 1. Include the upper endpoint
        // even when only one lane lands on an integer and bypasses the sum.
        let last = integerLags.max()
        guard valid.count == values.count, integerLags.min() >= 1,
            last < values.count - depth - 1,
            !valid[...(last + 1 + depth)].contains(false)
        else { return nil }

        let original = Pair(integerLags)
        var a = original - 1
        var b = original + 1
        let ratio = HNRNumerics.searchRatio
        var left = b - ratio * (b - a)
        var right = a + ratio * (b - a)
        guard var low = sinc(values, left), var high = sinc(values, right) else { return nil }
        for _ in 0..<HNRNumerics.searchIterations {
            let towardLeft = low .> high
            a = left.replacing(with: a, where: towardLeft)
            b = b.replacing(with: right, where: towardLeft)
            let offset = ratio * (b - a)
            let position = (a + offset).replacing(with: b - offset, where: towardLeft)
            guard let value = sinc(values, position) else { return nil }
            let oldLeft = left
            let oldLow = low
            left = right.replacing(with: position, where: towardLeft)
            low = high.replacing(with: value, where: towardLeft)
            right = position.replacing(with: oldLeft, where: towardLeft)
            high = value.replacing(with: oldLow, where: towardLeft)
        }
        let center = (a + b) / 2
        guard let middle = sinc(values, center) else { return nil }
        var bestLag = original
        var best = gather(values, integerLags)
        func choose(_ lag: Pair, _ value: Pair) {
            let pick = (value .> best) .| ((value .== best) .& (lag .> bestLag))
            bestLag = bestLag.replacing(with: lag, where: pick)
            best = best.replacing(with: value, where: pick)
        }
        choose(left, low)
        choose(right, high)
        choose(center, middle)
        return (bestLag, best)
    }

    private static func gather(_ values: UnsafeBufferPointer<Double>, _ i: SIMD2<Int>) -> Pair {
        Pair(values[abs(i[0])], values[abs(i[1])])
    }

    private static func sinc(_ values: UnsafeBufferPointer<Double>, _ position: Pair) -> Pair? {
        let left = SIMD2<Int>(position)
        let distance = position - Pair(left)
        let integral = distance .== 0
        // Keep both denominators positive. An integer lane returns its
        // original sample, irrespective of the work in the other lane.
        let fraction = distance.replacing(with: 0.5, where: integral)
        let step = Double.pi / (Double(depth) + 0.5)
        let stepCosine = cos(step)
        let stepSine = sin(step)
        func cosine(_ t: Pair) -> Pair { Pair(cos(t[0]), cos(t[1])) }
        func sine(_ t: Pair) -> Pair { Pair(sin(t[0]), sin(t[1])) }
        var lowCosine = cosine(step * fraction)
        var lowSine = sine(step * fraction)
        var highCosine = cosine(step * (1 - fraction))
        var highSine = sine(step * (1 - fraction))
        let nearer = fraction.replacing(with: 1 - fraction, where: fraction .> 1 - fraction)
        var numerator = sine(Double.pi * nearer) / Double.pi
        var sum = Pair.zero
        var correction = Pair.zero
        func magnitude(_ x: Pair) -> Pair { Pair(abs(x[0]), abs(x[1])) }
        func add(_ term: Pair) {
            let next = sum + term
            correction += ((term - next) + sum).replacing(
                with: (sum - next) + term, where: magnitude(sum) .>= magnitude(term))
            sum = next
        }
        for k in 0..<depth {
            let a = gather(values, left &- k)
            let b = gather(values, left &+ (k + 1))
            add(a * numerator / (fraction + Double(k)) * (1 + lowCosine) / 2)
            add(b * numerator / (1 - fraction + Double(k)) * (1 + highCosine) / 2)
            let nextLowCosine = lowCosine * stepCosine - lowSine * stepSine
            lowSine = lowSine * stepCosine + lowCosine * stepSine
            lowCosine = nextLowCosine
            let nextHighCosine = highCosine * stepCosine - highSine * stepSine
            highSine = highSine * stepCosine + highCosine * stepSine
            highCosine = nextHighCosine
            numerator = -numerator
        }
        let result = (sum + correction).replacing(with: gather(values, left), where: integral)
        return result[0].isFinite && result[1].isFinite ? result : nil
    }
}
