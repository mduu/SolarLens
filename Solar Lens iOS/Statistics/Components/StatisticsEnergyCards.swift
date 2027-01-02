import SwiftUI

struct StatisticsEnergyCards: View {
    let statistics: Statistics
    /// `nil` while the figures are not known yet; the tile then shows a dash.
    var batteryCharged: Double? = nil
    var batteryDischarged: Double? = nil
    var carCharged: Double? = nil
    var heatpumpConsumed: Double? = nil
    var boilerConsumed: Double? = nil
    var isCurrentlyCharging: Bool = false
    var hasBattery: Bool = false
    var hasCarChargingStation: Bool = false
    var hasHeatpump: Bool = false
    var hasBoiler: Bool = false

    /// Whether the chart above draws in the intraday chart's colours — the
    /// intraday chart itself, the balance chart and the calendar do — rather
    /// than in the classic bar chart's. The tiles take their colours from
    /// whichever chart is showing.
    var isIntraday: Bool = false

    /// Measured grid figures, where the caller has them. Summed samples beat
    /// deriving import/export from the self-consumption rate.
    var gridImportOverride: Double?
    var gridExportOverride: Double?

    private var consumption: Double { statistics.consumption ?? 0 }
    private var production: Double { statistics.production ?? 0 }
    private var selfConsumption: Double { statistics.selfConsumption ?? 0 }
    private var gridImport: Double {
        gridImportOverride ?? max(0, consumption - selfConsumption)
    }
    private var gridExport: Double {
        gridExportOverride ?? max(0, production - selfConsumption)
    }
    private var showCarCharging: Bool { hasCarChargingStation && carCharged != nil }
    private var showHeatpump: Bool { hasHeatpump && heatpumpConsumed != nil }
    private var showBoiler: Bool { hasBoiler && boilerConsumed != nil }

    private var consumptionColor: Color {
        isIntraday
            ? SerieColors.consumptionColor(useAlternativeColors: false)
            : StatisticsSeries.consumption.color
    }

    /// The tile leads with grid import, so it borrows the import series'
    /// colour. The intraday chart has no grid series to match.
    private var gridColor: Color { StatisticsSeries.imported.color }

    /// The tile leads with energy charged, matching the intraday "Charged"
    /// series. The bar chart draws no battery series.
    private var batteryColor: Color { isIntraday ? .purple : .green }

    private var useMWh: Bool {
        let maxValue = [
            production, consumption, gridImport, gridExport,
            batteryCharged ?? 0,
            batteryDischarged ?? 0,
            carCharged ?? 0,
            heatpumpConsumed ?? 0,
            boilerConsumed ?? 0,
        ].map { abs($0) }.max() ?? 0
        return maxValue / 1000 >= 1000
    }

    private func format(_ value: Double) -> String {
        value.formatWattHours(asMWh: useMWh, withUnit: true)
    }

    @Environment(\.layoutWidth) private var layoutWidth

    /// Two columns on the iPhone. Wider windows fit as many as have room, so
    /// five cards do not leave one alone in a half-empty row.
    private var columns: [GridItem] {
        if layoutWidth == .compact {
            return [GridItem(.flexible()), GridItem(.flexible())]
        }
        return [GridItem(.adaptive(minimum: 190), spacing: 12)]
    }

    var body: some View {
        LazyVGrid(columns: columns, spacing: 12) {
            EnergyCard(
                icon: "sun.max.fill",
                iconColor: StatisticsSeries.production.color,
                label: "Production",
                value: format(production),
                detail: selfConsumptionDetail
            )

            EnergyCard(
                icon: "network",
                iconColor: gridColor,
                label: "Grid",
                value: format(gridImport),
                detail: gridExportDetail
            )

            if hasBattery {
                EnergyCard(
                    icon: "battery.100",
                    iconColor: .green,
                    label: "Battery",
                    value: batteryCharged.map(format) ?? "–",
                    detail: batteryDischargedDetail
                )
            }

            // Car charging moves to battery slot when no battery present
            if !hasBattery && showCarCharging {
                EnergyCard(
                    icon: "ev.charger",
                    iconColor: .green,
                    label: "Car Charging",
                    value: format(carCharged ?? 0),
                    detail: carChargingDetail
                )
            }

            EnergyCard(
                icon: "house.fill",
                iconColor: consumptionColor,
                label: "Consumption",
                value: format(consumption),
                detail: autarkyDetail
            )

            // Car charging in its own row when battery is present
            if hasBattery && showCarCharging {
                // The spacer keeps Car Charging under Consumption in the
                // iPhone's two columns; a wider grid just flows on.
                if layoutWidth == .compact {
                    Color.clear
                        .cardStyle()
                        .hidden()
                }

                EnergyCard(
                    icon: "ev.charger",
                    iconColor: .green,
                    label: "Car Charging",
                    value: format(carCharged ?? 0),
                    detail: carChargingDetail
                )
            }

            // Heat pump and boiler tiles, in addition to Car Charging.
            // They pair up naturally in the next 2-column grid row;
            // each is shown whenever the device exists, even at 0 kWh, so
            // the tiles stay the same from period to period.
            if showHeatpump {
                EnergyCard(
                    icon: "air.conditioner.horizontal",
                    iconColor: .red,
                    label: "Heat pump",
                    value: format(heatpumpConsumed ?? 0),
                    detail: heatpumpDetail
                )
            }
            if showBoiler {
                EnergyCard(
                    icon: "drop.halffull",
                    iconColor: .indigo,
                    label: "Boiler",
                    value: format(boilerConsumed ?? 0),
                    detail: boilerDetail
                )
            }
        }
        .padding(.horizontal)
    }

    private var selfConsumptionDetail: LocalizedStringKey? {
        guard let rate = statistics.selfConsumptionRate else { return nil }
        let formatted = rate.localized(decimals: 0)
        return "\(formatted)% self-consumed"
    }

    private var gridExportDetail: LocalizedStringKey {
        "\(format(gridExport)) exported"
    }

    private var batteryDischargedDetail: LocalizedStringKey? {
        guard let batteryDischarged else { return nil }
        return "\(format(batteryDischarged)) discharged"
    }

    private var carChargingDetail: LocalizedStringKey? {
        guard let carCharged, consumption > 0 else { return nil }
        let percentage = (carCharged / consumption * 100).localized(decimals: 0)
        return "\(percentage)% of consumption"
    }

    private var heatpumpDetail: LocalizedStringKey? {
        guard let heatpumpConsumed, consumption > 0 else { return nil }
        let percentage = String(
            format: "%.0f", heatpumpConsumed / consumption * 100
        )
        return "\(percentage)% of consumption"
    }

    private var boilerDetail: LocalizedStringKey? {
        guard let boilerConsumed, consumption > 0 else { return nil }
        let percentage = String(
            format: "%.0f", boilerConsumed / consumption * 100
        )
        return "\(percentage)% of consumption"
    }

    private var autarkyDetail: LocalizedStringKey? {
        guard let autarky = statistics.autarchyDegree else { return nil }
        let formatted = autarky.localized(decimals: 0)
        return "\(formatted)% Autarky"
    }
}

#Preview("With Battery") {
    StatisticsEnergyCards(
        statistics: Statistics(
            consumption: 450_000,
            production: 620_000,
            selfConsumption: 320_000,
            selfConsumptionRate: 51.6,
            autarchyDegree: 71.1
        ),
        batteryCharged: 125_000,
        batteryDischarged: 83_000,
        carCharged: 45_000,
        heatpumpConsumed: 64_000,
        boilerConsumed: 0,
        hasBattery: true,
        hasCarChargingStation: true,
        hasHeatpump: true,
        hasBoiler: true
    )
}

#Preview("No Battery") {
    StatisticsEnergyCards(
        statistics: Statistics(
            consumption: 450_000,
            production: 620_000,
            selfConsumption: 320_000,
            selfConsumptionRate: 51.6,
            autarchyDegree: 71.1
        ),
        hasBattery: false,
        hasCarChargingStation: false
    )
}
