/// How the notebook is physically held while presenting. Only the live view turns.
public enum PresentationHold: String, CaseIterable, Sendable {
    case bindingLeft, bindingRight, bindingTop, bindingBottom

    public var title: String {
        switch self {
        case .bindingLeft: return "Portrait — Binding Left"
        case .bindingRight: return "Portrait — Binding Right"
        case .bindingTop: return "Landscape — Binding Top"
        case .bindingBottom: return "Landscape — Binding Bottom"
        }
    }

    /// Degrees clockwise to turn every page, named by where a front (odd) page has its binding.
    public var degrees: Double {
        switch self {
        case .bindingLeft: return 0
        case .bindingRight: return 180
        case .bindingTop: return 90
        case .bindingBottom: return -90
        }
    }

    /// The picture for this turn with `page` on screen. Backs (even pages) are bound on the opposite
    /// side, so the picture switches while the writing stays put. A spread is pictured by its front page.
    /// Applying it again converts a picture picked on that page back.
    public func pictured(onPage page: UInt32, spread: Bool) -> PresentationHold {
        guard !spread, page % 2 == 0 else { return self }
        switch self {
        case .bindingLeft: return .bindingRight
        case .bindingRight: return .bindingLeft
        case .bindingTop: return .bindingBottom
        case .bindingBottom: return .bindingTop
        }
    }
}
