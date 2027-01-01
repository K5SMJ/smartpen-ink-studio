import Foundation

public enum BookDisplayStyle: String, CaseIterable {
    case single = "Single page"
    case spread = "Two-page spread"
}

public struct BookSpread: Identifiable, Equatable {
    public let left: UInt32?
    public let right: UInt32?
    public init(left: UInt32?, right: UInt32?) {
        self.left = left
        self.right = right
    }
    public var id: UInt32 { left ?? right ?? 0 }
    public var pages: [UInt32] { [left, right].compactMap { $0 } }
}

public struct BookPageLayout {
    public let pages: [UInt32]
    public let spreads: [BookSpread]

    public init(catalogPages: [UInt32]) {
        pages = Set(catalogPages).sorted()
        let available = Set(pages)
        var seen = Set<UInt32>()
        var result: [BookSpread] = []
        for page in pages {
            let left = page % 2 == 0 ? page : page - 1
            guard seen.insert(left).inserted else { continue }
            let next = left.addingReportingOverflow(1)
            result.append(BookSpread(left: available.contains(left) ? left : nil,
                                     right: !next.overflow && available.contains(next.partialValue) ? next.partialValue : nil))
        }
        spreads = result
    }

    public func spread(containing page: UInt32) -> BookSpread? {
        spreads.first { $0.pages.contains(page) }
    }

    public func position(of page: UInt32) -> Double? {
        guard let index = pages.firstIndex(of: page) else { return nil }
        return Double(index + 1) / Double(pages.count)
    }
}
