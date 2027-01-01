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

    /// Degrees clockwise to turn a recorded page so writing on it reads upright.
    ///
    /// Odd pages are front faces, bound on their left edge; even pages are backs, bound on their right.
    /// A single page is folded back with the binding kept on the chosen side, so backs turn half a
    /// circle further. A spread is open flat and both its pages turn together.
    public func degrees(page: UInt32, spread: Bool) -> Double {
        let front: Double
        switch self {
        case .bindingLeft: front = 0
        case .bindingRight: front = 180
        case .bindingTop: front = 90
        case .bindingBottom: front = -90
        }
        if spread || page % 2 == 1 { return front }
        return front > 0 ? front - 180 : front + 180
    }
}
