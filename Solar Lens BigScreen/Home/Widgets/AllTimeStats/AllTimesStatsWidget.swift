import SwiftUI

struct AllTimesStatsWidget: View {
    @Environment(CurrentBuildingState.self) var buildings: CurrentBuildingState
    @Environment(DashboardHistory.self) private var history
    @State private var refreshTimer: Timer?
    @State private var alltimesStats: Statistics?
    @State private var lastSuccessfulUpdate: Date?

    let refreshIntervalInSeconds = 4 * 60 * 60  // 4h

    var body: some View {
        SwitchableWidget(slot: .allTime) { display in
            WidgetBase(title: DashboardSlot.allTime.title) {
                HistoryDisplayCaption(slot: .allTime)

                content(display)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .task(id: display.metric != nil) {
                // Nobody looking at the totals should pay for years of days.
                if display.metric != nil { await keepFresh(history.loadAllYears) }
            }
        }
        .onAppear {

            Task {
                await fetch()
            }

            if refreshTimer == nil {
                refreshTimer = Timer.scheduledTimer(
                    withTimeInterval: 15,
                    repeats: true
                ) {
                    _ in
                    if lastSuccessfulUpdate.isOlderThen(secondsSinceNow: refreshIntervalInSeconds) {
                        Task {
                            await fetch()
                        }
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

    @ViewBuilder
    private func content(_ display: HistoryDisplay) -> some View {
        if let metric = display.metric {
            FittedHeatMap(
                rows: EfficiencyHeatMap.yearsByMonth(history.allDays),
                columnLabels: EfficiencyHeatMap.monthColumnLabels,
                metric: metric,
                showsValues: true,
                balanceInMWh: true
            )
        } else if display == .flow {
            FittedHeight { height in
                EnergyFlowDiagram(totals: totals, height: height, useAlternativeColors: true)
            }
        } else {
            overview
        }
    }

    private var totals: DayStatistic {
        let production = alltimesStats?.production ?? 0
        let consumption = alltimesStats?.consumption ?? 0
        let ownSupply = alltimesStats?.selfConsumption ?? 0
        return DayStatistic(
            day: Date(),
            consumption: consumption,
            production: production,
            imported: max(0, consumption - ownSupply),
            exported: max(0, production - ownSupply)
        )
    }

    private var overview: some View {
        VStack {

            HStack {
                Label("Production", systemImage: "sun.max")

                Spacer()

                let totalProduction =
                    alltimesStats?.production != nil
                    ? alltimesStats!.production!.formatWattHoursAsMegaWattsHours(widthUnit: true)
                    : "-"

                Text(totalProduction)
                    .font(.system(size: 32))
            }

            HStack {
                Label("Consumption", systemImage: "powerplug")

                Spacer()

                let totalConsumption =
                alltimesStats?.consumption != nil
                ? alltimesStats!.consumption!.formatWattHoursAsMegaWattsHours(widthUnit: true)
                : "-"

                Text(totalConsumption)
                    .font(.system(size: 32))
            }

            HStack {
                let totalSelfConsumptionRate = alltimesStats?.selfConsumptionRate ?? 0
                SelfConsumptionDonut(selfConsumptionPercent: totalSelfConsumptionRate)

                let totalAutarky = alltimesStats?.autarchyDegree ?? 0
                AutarkyDonut(autarkyPercent: totalAutarky)

                let totalSoluarProduction = alltimesStats?.production ?? 0
                EcoMeter(totalSolarProduction: totalSoluarProduction)
            }

            Spacer()
        }
    }

    private func fetch() async {
        let newAlltimesStats = await buildings.fetchAllimeStatistics()

        // A failed request arrives as empty statistics, not as nil. Accepting
        // it would keep the widget blank until the next refresh in 4 hours.
        guard let newAlltimesStats, newAlltimesStats.production != nil else {
            return
        }

        alltimesStats = newAlltimesStats
        lastSuccessfulUpdate = Date()
    }
}

#Preview {
    HStack {
        VStack {
            AllTimesStatsWidget()
                .environment(CurrentBuildingState.fake())
                .environment(DashboardControl())
                .environment(DashboardHistory(energyManager: FakeEnergyManager.instance()))

            Spacer()
        }
        .frame(width: 600, height: 600)

        Spacer()
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(.blue.gradient)
}
