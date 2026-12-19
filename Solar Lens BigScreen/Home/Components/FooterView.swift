import SwiftUI

struct FooterView: View {
    var isLoading: Bool
    var lastUpdate: Date?
    /// Where Play/Pause leads, shown while the remote is in use.
    var otherPage: LocalizedStringResource

    @Environment(DashboardControl.self) private var control

    var body: some View {
        VStack {
            Spacer()

            HStack {
                HStack(spacing: 10) {
                    if lastUpdate != nil {
                        Image(systemName: "timer")

                        Text(lastUpdate!.formatted(date: .omitted, time: .standard))

                    } else {
                        Text("N/A")
                    }

                    if isLoading {
                        ProgressView()
                            .font(.footnote)
                    }
                }
                .font(.footnote)

                Spacer()

                if control.isHighlighted {
                    Label {
                        Text(otherPage)
                    } icon: {
                        Image(systemName: "playpause.fill")
                    }
                    .font(.footnote)

                    Spacer()
                }

                HStack(spacing: 10) {
                    PoweredBySolarLens()
                }
            }
        }
        .foregroundColor(.white.opacity(0.95))
    }
}

#Preview {
    VStack {

        FooterView(
            isLoading: true,
            lastUpdate: Date(),
            otherPage: "Years"
        )

        FooterView(
            isLoading: false,
            lastUpdate: Date(),
            otherPage: "Years"
        )

        FooterView(
            isLoading: true,
            lastUpdate: nil,
            otherPage: "Years"
        )

        FooterView(
            isLoading: false,
            lastUpdate: nil,
            otherPage: "Years"
        )
    }
    .environment(DashboardControl())
}
