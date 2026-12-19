import SwiftUI

struct TodayWidget: View {
    @Environment(CurrentBuildingState.self) var buildings: CurrentBuildingState

    @State private var todayConsumption: MainData? = nil
    @State private var todayTotals: DayStatistic?
    @State private var refreshTimer: Timer?

    var body: some View {
        WidgetBase(title: "Today") {

            if let todayConsumption {

                OverviewChart(
                    consumption: todayConsumption,
                    showBatteryCharge: false,
                    showBatteryDischange: false,
                    useAlternativeColors: true
                )
                .frame(height: 350)

            } else {
                ProgressView()
            }

            Divider()
                .padding(.top, 30)

            Spacer()

            if let todayTotals {
                EnergyFlowDiagram(
                    totals: todayTotals,
                    height: 360,
                    useAlternativeColors: true
                )
            } else {
                ProgressView()
            }

            Spacer()
        }
        .onChange(of: currentTotals, initial: true) { _, newTotals in
            // Every refresh clears the statistics until they arrive a moment
            // later; keeping the last ones stops the diagram from flickering.
            if let newTotals { todayTotals = newTotals }
        }
        .onAppear {

            Task {
                await fetch()
            }

            if refreshTimer == nil {
                refreshTimer = Timer.scheduledTimer(
                    withTimeInterval: 120,
                    repeats: true
                ) {
                    _ in
                    Task {
                        await fetch()
                    }
                }

            }

        }
        .onDisappear {
            if let refreshTimer {
                refreshTimer.invalidate()
                self.refreshTimer = nil
            }
        }

    }

    private var currentTotals: DayStatistic? {
        let overview = buildings.overviewData
        guard let consumption = overview.todayConsumption,
            let production = overview.todayProduction,
            let imported = overview.todayGridImported
        else { return nil }

        return DayStatistic(
            day: Date.todayStartOfDay(),
            consumption: consumption,
            production: production,
            imported: Double(imported),
            exported: Double(overview.todayGridExported)
        )
    }

    private func fetch() async {
        let newConsumptionData = await buildings.fetchMainDataForToday()

        guard let newConsumptionData else {
            return
        }

        self.todayConsumption = newConsumptionData
    }

}

#Preview {
    VStack(alignment: .leading) {

        HStack(alignment: .top) {
            TodayWidget()

            Spacer()
        }
        .frame(width: 550, height: .infinity)

        Spacer()
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(.blue.opacity(0.4))
    .environment(CurrentBuildingState.fake())
}
