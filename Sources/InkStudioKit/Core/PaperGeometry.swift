import Foundation

public struct PaperGeometry: Codable, Equatable, Sendable {
    // The V1 SDK's NPROJ conversion: 600 / 72 / 56 dot units per PDF point.
    public static let pointsPerDot = 72.0 * 56 / 600
    public let widthPoints: Double
    public let heightPoints: Double
    public let originDotX: Double
    public let originDotY: Double
    public var widthMM: Double { widthPoints * 25.4 / 72 }
    public var heightMM: Double { heightPoints * 25.4 / 72 }

    public func validate() throws {
        guard widthPoints.isFinite, heightPoints.isFinite, widthPoints > 0, heightPoints > 0,
              widthPoints < 10000, heightPoints < 10000, originDotX.isFinite, originDotY.isFinite else {
            throw LegacyError.invalidData("Invalid notebook paper dimensions or coordinate origin")
        }
    }

    public func location(dotX: Double, dotY: Double, zoom: Double) -> CGPoint {
        CGPoint(x: (dotX - originDotX) * Self.pointsPerDot * zoom,
                y: (dotY - originDotY) * Self.pointsPerDot * zoom)
    }

    /// The inverse of `location(dotX:dotY:zoom:)`.
    public func dot(at point: CGPoint, zoom: Double) -> CGPoint {
        CGPoint(x: point.x / (Self.pointsPerDot * zoom) + originDotX,
                y: point.y / (Self.pointsPerDot * zoom) + originDotY)
    }

    public func fitZoom(in viewport: CGSize) -> Double {
        max(0.01, min(viewport.width / widthPoints, viewport.height / heightPoints))
    }
}

public struct PaperPageDefinition: Decodable {
    public let page: UInt32
    public let geometry: PaperGeometry
    public let backgroundFileName: String?

    public init(page: UInt32, geometry: PaperGeometry, backgroundFileName: String?) {
        self.page = page
        self.geometry = geometry
        self.backgroundFileName = backgroundFileName
    }
}
