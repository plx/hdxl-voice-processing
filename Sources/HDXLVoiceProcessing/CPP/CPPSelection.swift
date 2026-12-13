/// Independent deterministic order-statistic selection. Three-way partitions
/// collapse ties. A finite partition budget falls back to in-place heapsort,
/// bounding worst-case work by O(n log n) and requiring no allocation or RNG.
enum CPPSelection {
    static func median(_ data: UnsafeMutableBufferPointer<Double>, count: Int) -> Double {
        precondition(count > 0 && count <= data.count)
        let middle = count / 2
        let upper = select(data, count: count, rank: middle)
        if count % 2 == 1 { return upper }
        var lower = data[0]
        if middle > 1 {
            for i in 1..<middle { lower = max(lower, data[i]) }
        }
        return lower + (upper - lower) * 0.5
    }

    /// Pointwise slope rows borrow the disjoint background and residual buffers.
    /// Scatter the two strict partitions from opposite ends so each element takes
    /// the same two stores, even for unordered slopes. The original row stays available as a fallback.
    static func slopeMedian(
        _ data: UnsafeMutableBufferPointer<Double>, count: Int,
        background: UnsafeMutableBufferPointer<Double>, residual: UnsafeMutableBufferPointer<Double>
    ) -> Double {
        precondition(
            count > 0 && count <= data.count && count <= background.count && count <= residual.count
        )
        let lowerRank = (count - 1) / 2
        let upperRank = count / 2
        var source = data
        var target = background
        var spare = residual
        var left = 0
        var right = count
        var budget = 2 * (Int.bitWidth - count.leadingZeroBitCount)
        while budget > 0 {
            budget -= 1
            let a = source[left]
            let b = source[left + (right - left) / 2]
            let c = source[right - 1]
            let pivot = max(min(a, b), min(max(a, b), c))
            // A different partition order can change which signed zero wins.
            // Keep the original selection rule whenever zero is the pivot.
            if pivot == 0 { break }
            var low = left
            var high = right
            // Before each pair of stores high - low is at least the number
            // of inputs remaining. Only the strict sides are read afterwards.
            // Explicit indexing avoids the range iterator in unoptimized builds.
            var index = left
            while index < right {
                let value = source[index]
                target[low] = value
                target[high - 1] = value
                low += value < pivot ? 1 : 0
                high -= value > pivot ? 1 : 0
                index += 1
            }
            if upperRank < low {
                right = low
            } else if lowerRank >= high {
                left = high
            } else {
                // The pivot occupies [low, high), which contains at least one
                // central rank. At most one adjacent rank needs an extremum.
                if lowerRank < low {
                    var lower = target[left]
                    for i in (left + 1)..<low { lower = max(lower, target[i]) }
                    return lower + (pivot - lower) * 0.5
                }
                if upperRank >= high {
                    var upper = target[high]
                    for i in (high + 1)..<right { upper = min(upper, target[i]) }
                    return pivot + (upper - pivot) * 0.5
                }
                return pivot
            }
            source = target
            swap(&target, &spare)
        }
        return median(data, count: count)
    }

    private static func select(_ data: UnsafeMutableBufferPointer<Double>, count: Int, rank: Int)
        -> Double
    {
        var left = 0
        var right = count
        var budget = 2 * (Int.bitWidth - count.leadingZeroBitCount)
        while right - left > 1 {
            if budget == 0 {
                heapSort(data, start: left, count: right - left)
                return data[rank]
            }
            budget -= 1
            let a = data[left]
            let b = data[left + (right - left) / 2]
            let c = data[right - 1]
            let pivot = max(min(a, b), min(max(a, b), c))
            var lower = left
            var cursor = left
            var upper = right
            while cursor < upper {
                if data[cursor] < pivot {
                    data.swapAt(cursor, lower)
                    cursor += 1
                    lower += 1
                } else if data[cursor] > pivot {
                    upper -= 1
                    data.swapAt(cursor, upper)
                } else {
                    cursor += 1
                }
            }
            if rank < lower {
                right = lower
            } else if rank >= upper {
                left = upper
            } else {
                return pivot
            }
        }
        return data[rank]
    }

    private static func heapSort(_ data: UnsafeMutableBufferPointer<Double>, start: Int, count: Int)
    {
        func sift(_ root: Int, _ end: Int) {
            var parent = root
            while parent < end / 2 {
                var child = 2 * parent + 1
                if child + 1 < end && data[start + child] < data[start + child + 1] { child += 1 }
                if data[start + parent] >= data[start + child] { return }
                data.swapAt(start + parent, start + child)
                parent = child
            }
        }
        for root in stride(from: count / 2 - 1, through: 0, by: -1) { sift(root, count) }
        for end in stride(from: count - 1, through: 1, by: -1) {
            data.swapAt(start, start + end)
            sift(0, end)
        }
    }
}
