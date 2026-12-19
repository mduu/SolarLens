import SwiftUI

/// One year of the years page.
struct YearWidget: View {
    @Environment(DashboardHistory.self) private var history

    var year: Int
    var display: HistoryDisplay
    /// The strongest day of all years on the page, so they share one scale.
    var commonStrongest: Double

    var body: some View {
        WidgetBase(title: LocalizedStringResource(stringLiteral: String(year))) {
            if let metric = display.metric {
                FittedHeatMap(
                    rows: EfficiencyHeatMap.yearByDay(
                        history.days(ofYear: year), year: firstDay
                    ),
                    columnLabels: EfficiencyHeatMap.dayColumnLabels,
                    metric: metric,
                    commonStrongest: commonStrongest
                )
            } else {
                FittedHeight { height in
                    EnergyFlowDiagram(
                        totals: history.totals(ofYear: year),
                        height: min(height, 420),
                        useAlternativeColors: true
                    )
                }
            }
        }
    }

    private var firstDay: Date {
        Calendar.current.date(from: DateComponents(year: year)) ?? Date()
    }
}
