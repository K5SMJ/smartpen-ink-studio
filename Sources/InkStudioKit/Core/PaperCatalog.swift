import Foundation

/// Paper sizes for each notebook page, keyed by "section-owner-note".
public enum PaperCatalog {
    /// Plain pages of the measured size, used when no paper has been imported. No artwork is included.
    public static var generic: [String: [PaperPageDefinition]] {
        let origin = 5.48369
        func pages(_ count: UInt32, width: Double, height: Double) -> [PaperPageDefinition] {
            let geometry = PaperGeometry(widthPoints: width, heightPoints: height,
                                         originDotX: origin, originDotY: origin)
            return (1...count).map { PaperPageDefinition(page: $0, geometry: geometry, backgroundFileName: nil) }
        }
        return ["3-27-601": pages(64, width: 235.2742, height: 419.5262),
                "3-27-617": pages(200, width: 612.283, height: 793.7)]
    }

    /// Reads `catalog.json` from a folder of locally imported paper. Nil when there is none.
    public static func imported(from folder: URL) throws -> [String: [PaperPageDefinition]]? {
        let file = folder.appendingPathComponent("catalog.json")
        guard FileManager.default.fileExists(atPath: file.path) else { return nil }
        let catalog = try JSONDecoder().decode([String: [PaperPageDefinition]].self, from: Data(contentsOf: file))
        for (key, definitions) in catalog {
            var pages: Set<UInt32> = []
            for definition in definitions {
                try definition.geometry.validate()
                if let name = definition.backgroundFileName, name != "\(key)-1.jpg", name != "\(key)-2.jpg" {
                    throw LegacyError.invalidData("Unexpected paper background filename")
                }
                guard pages.insert(definition.page).inserted else {
                    throw LegacyError.invalidData("Duplicate page in paper catalog")
                }
            }
        }
        return catalog
    }
}
