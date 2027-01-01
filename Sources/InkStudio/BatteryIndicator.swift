import InkStudioKit
import SwiftUI

/// Filled to the reported percentage; SF battery symbols only step in quarters.
struct BatteryIndicator: View {
    let status: PenStatus

    private var color: Color {
        guard let percent = status.batteryPercent else { return .green }
        if percent <= 10 { return .red }
        return percent <= 20 ? .orange : .primary
    }

    var body: some View {
        HStack(spacing: 5) {
            HStack(spacing: 1) {
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 3).stroke(Color.secondary, lineWidth: 1)
                    RoundedRectangle(cornerRadius: 1.5).fill(color)
                        .frame(width: 22 * CGFloat(status.batteryPercent ?? 100) / 100, height: 8)
                        .padding(.leading, 2)
                    if status.batteryPercent == nil {
                        Image(systemName: "bolt.fill").font(.system(size: 9))
                            .foregroundColor(.white).frame(width: 26)
                    }
                }
                .frame(width: 26, height: 12)
                RoundedRectangle(cornerRadius: 1).fill(Color.secondary).frame(width: 2, height: 5)
            }
            Text(status.batteryText).monospacedDigit().lineLimit(1)
        }
        .fixedSize()
        .help("Pen battery as reported by the pen, refreshed every minute")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Pen battery \(status.batteryText)")
    }
}
