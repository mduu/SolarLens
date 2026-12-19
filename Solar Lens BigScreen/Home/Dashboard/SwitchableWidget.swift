import SwiftUI

/// Makes its content clickable with the remote: a click shows the slot's next
/// display.
struct SwitchableWidget<Content: View>: View {
    @Environment(DashboardControl.self) private var control
    @FocusState private var isFocused: Bool

    var slot: DashboardSlot
    var showsFocusRing = true
    @ViewBuilder var content: (HistoryDisplay) -> Content

    var body: some View {
        Button {
            withAnimation { control.showNextDisplay(in: slot) }
        } label: {
            content(control.display(for: slot))
        }
        .buttonStyle(QuietButtonStyle())
        .focused($isFocused)
        .overlay {
            if showsFocusRing && isFocused && control.isHighlighted {
                RoundedRectangle(cornerRadius: 30, style: .continuous)
                    .strokeBorder(.white, lineWidth: 5)
            }
        }
        .onChange(of: isFocused, initial: true) {
            if isFocused { control.focusMoved(to: slot) }
        }
    }
}

/// No lift and no halo: the system's focus look belongs to a button, not to a
/// third of the screen.
private struct QuietButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

/// Names the display on show. While the remote is in use, dots tell how many
/// there are.
struct HistoryDisplayCaption: View {
    @Environment(DashboardControl.self) private var control
    var slot: DashboardSlot
    var showsName = true

    var body: some View {
        let display = control.display(for: slot)
        // The overview speaks for itself and needs the room.
        let isNamed = showsName && display != .overview

        HStack(spacing: 16) {
            if isNamed {
                HStack(spacing: 8) {
                    display.name
                    if slot == .allTime && display.metric == .balance {
                        Text(verbatim: "(MWh)")
                    }
                }
                .font(.system(size: 22))
                .lineLimit(1)
            }

            if control.isHighlighted {
                HStack(spacing: 7) {
                    ForEach(slot.displays.indices, id: \.self) { index in
                        Circle()
                            .fill(.white.opacity(index == control.displayIndex(for: slot) ? 1 : 0.4))
                            .frame(width: 9, height: 9)
                    }
                }
                .accessibilityHidden(true)
            }

            Spacer(minLength: 0)

            if let metric = display.metric {
                MapMetricScale(metric: metric)
            }
        }
        .frame(height: isNamed ? 30 : 10)
    }
}

/// A map that fills the height it is given.
struct FittedHeatMap: View {
    var rows: [EfficiencyHeatMap.Row]
    var columnLabels: [Int: String]
    var metric: MapMetric
    var showsValues = false
    var balanceInMWh = false
    var commonStrongest: Double?

    var body: some View {
        FittedHeight { height in
            let count = CGFloat(max(rows.count, 1))
            let gaps = EfficiencyHeatMap.gap * count
            let available = height - EfficiencyHeatMap.labelRowHeight - gaps

            EfficiencyHeatMap(
                rows: rows,
                columnLabels: columnLabels,
                cellHeight: min(max(available / count, 6), 64),
                showsValues: showsValues,
                balanceInMWh: balanceInMWh,
                metric: .constant(metric),
                showsLegend: false,
                commonStrongest: commonStrongest
            )
        }
        .padding(10)
        // Pale tiles would vanish where the background is bright.
        .background(.black.opacity(0.22), in: .rect(cornerRadius: 14))
    }
}

/// Tells its content how much height there is. The charts want a fixed one,
/// and one too tall would push the whole dashboard off the screen.
struct FittedHeight<Content: View>: View {
    @ViewBuilder var content: (CGFloat) -> Content

    var body: some View {
        GeometryReader { geometry in
            content(geometry.size.height)
                .frame(width: geometry.size.width, height: geometry.size.height)
        }
    }
}
