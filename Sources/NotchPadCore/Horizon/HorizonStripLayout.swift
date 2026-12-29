import Foundation

public struct HorizonStripLayout {
    public let width: Double
    public let count: Int
    public let gap: Double
    public var stride: Double { (width + gap) / Double(max(1, count)) }
    public var binWidth: Double { stride - gap }

    public init(width: Double, count: Int) {
        self.width = max(width, 0)
        self.count = count
        let preferred = count <= 14 ? 4.0 : count <= 45 ? 2.0 : count <= 120 ? 1.0 : 0.0
        gap = min(preferred, self.width / Double(max(1, count)) / 2)
    }

    public func binIndex(at x: Double) -> Int? {
        guard width > 0, count > 0, x >= 0, x <= width else { return nil }
        return min(count - 1, Int((x + gap / 2) / stride))
    }
}
