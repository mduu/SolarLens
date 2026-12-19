import SwiftUI

/// The second page: one widget per year, all in the same display so they can
/// be compared.
struct YearsLayout: View {
    @Environment(DashboardHistory.self) private var history
    @Environment(CurrentBuildingState.self) private var buildings

    var body: some View {
        VStack(spacing: 20) {
            SwitchableWidget(slot: .years, showsFocusRing: false) { display in
                VStack(spacing: 20) {
                    HStack(spacing: 30) {
                        Text(DashboardSlot.years.title)
                            .font(.headline)
                        HistoryDisplayCaption(slot: .years)
                    }
                    .shadow(color: .black.opacity(0.35), radius: 6)
                    .padding(.horizontal, 20)

                    widgets(display)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }

            FooterView(
                isLoading: buildings.isLoading,
                lastUpdate: buildings.overviewData.lastSuccessServerFetch,
                otherPage: "Now"
            )
            .frame(maxHeight: 50)
        }
        .task { await keepFresh(history.loadYears) }
    }

    @ViewBuilder
    private func widgets(_ display: HistoryDisplay) -> some View {
        let years = history.years

        if years.isEmpty {
            if history.hasLoadedYears {
                ContentUnavailableView(
                    "No Data Available",
                    systemImage: "chart.bar.xaxis",
                    description: Text("Statistics will appear here when data is available.")
                )
            } else {
                ProgressView()
            }
        } else {
            let strongest = strongest(of: years, display: display)

            VStack(spacing: 20) {
                ForEach(rows(of: years), id: \.self) { row in
                    HStack(spacing: 20) {
                        ForEach(row, id: \.self) { year in
                            YearWidget(
                                year: year, display: display, commonStrongest: strongest
                            )
                        }
                        // Keeps a lone year the size of the others.
                        if row.count < rows(of: years)[0].count {
                            Color.clear
                        }
                    }
                }
            }
        }
    }

    /// Two years go below each other, three or four in two columns.
    private func rows(of years: [Int]) -> [[Int]] {
        let columns = years.count > 2 ? 2 : 1
        return stride(from: 0, to: years.count, by: columns).map {
            Array(years[$0..<min($0 + columns, years.count)])
        }
    }

    private func strongest(of years: [Int], display: HistoryDisplay) -> Double {
        guard let metric = display.metric else { return 0 }
        return metric.strongest(
            among: years.flatMap(history.days(ofYear:)).compactMap(metric.value(of:))
        )
    }
}

#Preview {
    YearsLayout()
        .environment(CurrentBuildingState.fake())
        .environment(DashboardControl())
        .environment(DashboardHistory(energyManager: FakeEnergyManager.instance()))
        .background(.blue.gradient)
}
