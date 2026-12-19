import SwiftUI

struct CurrentWeekWdiget: View {
    @Environment(DashboardHistory.self) private var history

    var body: some View {
        SwitchableWidget(slot: .week) { display in
            WidgetBase(title: DashboardSlot.week.title) {
                HistoryDisplayCaption(slot: .week)

                chart(display)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(maxHeight: 500)
        .task { await keepFresh(history.loadWeek) }
    }

    @ViewBuilder
    private func chart(_ display: HistoryDisplay) -> some View {
        if let metric = display.metric {
            FittedHeatMap(
                rows: EfficiencyHeatMap.weekByHour(history.weekHours, week: history.week),
                columnLabels: EfficiencyHeatMap.hourColumnLabels,
                metric: metric
            )
        } else if display == .flow {
            FittedHeight { height in
                EnergyFlowDiagram(
                    totals: history.weekTotals, height: height, useAlternativeColors: true
                )
            }
        } else if display == .balance {
            FittedHeight { height in
                EnergyBalanceChart(
                    data: history.weekDays,
                    xUnit: .day,
                    xLabelFormat: .weekday,
                    // Room for the total underneath.
                    chartHeight: max(height - 55, 100),
                    visibleUnitCount: 7
                )
            }
        } else {
            FittedHeight { height in
                WeekOverviewChartView(
                    weekData: history.weekDays, chartHeight: max(height - 35, 100)
                )
            }
        }
    }
}

#Preview {
    CurrentWeekWdiget()
        .environment(DashboardControl())
        .environment(DashboardHistory(energyManager: FakeEnergyManager.instance()))
}
