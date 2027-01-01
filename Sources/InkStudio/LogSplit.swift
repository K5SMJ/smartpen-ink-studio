import AppKit
import SwiftUI

private struct ContentHeight: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

/// Details above, a full-width log below. The details take only the height they need
/// until the divider between them is dragged.
struct LogSplit<Details: View, Log: View>: View {
    /// Told the available width.
    @ViewBuilder let details: (CGFloat) -> Details
    @ViewBuilder let log: Log
    /// Zero fits the details.
    @AppStorage("neoLegacyDetailsHeight") private var chosenHeight = 0.0
    @State private var contentHeight: CGFloat = 0
    @State private var dragStart: CGFloat?

    var body: some View {
        GeometryReader { proxy in
            let largest = max(80, proxy.size.height - 150)
            let height = min(max(80, chosenHeight > 0 ? CGFloat(chosenHeight) : contentHeight), largest)
            VStack(spacing: 0) {
                ScrollView {
                    details(proxy.size.width)
                        .background(GeometryReader { content in
                            Color.clear.preference(key: ContentHeight.self, value: content.size.height)
                        })
                }
                .frame(height: height)
                handle(height: height, largest: largest)
                log
            }
            .onPreferenceChange(ContentHeight.self) { contentHeight = $0 }
        }
    }

    private func handle(height: CGFloat, largest: CGFloat) -> some View {
        ZStack {
            Divider()
            Capsule().fill(Color.secondary).frame(width: 44, height: 5)
        }
        .frame(height: 11)
        .contentShape(Rectangle())
        .onHover { inside in
            if inside { NSCursor.resizeUpDown.push() } else { NSCursor.pop() }
        }
        // Measured on screen, because the handle moves while it is being dragged.
        .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
            .onChanged { drag in
                let start = dragStart ?? height
                dragStart = start
                chosenHeight = Double(min(max(80, start + drag.translation.height), largest))
            }
            .onEnded { _ in dragStart = nil })
        .onTapGesture(count: 2) { chosenHeight = 0 }
        .help("Drag to resize the log. Double-click to fit the details above.")
        .accessibilityElement()
        .accessibilityLabel("Log size")
        .accessibilityAdjustableAction { direction in
            let step: CGFloat = direction == .increment ? -40 : 40
            chosenHeight = Double(min(max(80, height + step), largest))
        }
    }
}
