import SwiftUI

/// The ways a history widget can draw its period.
enum HistoryDisplay: String, Identifiable {
    /// Totals, rates and tree equivalent. Only the all-time widget has it.
    case overview
    case mapBalance
    case mapAutarky
    case mapSelfConsumption
    case flow
    /// Production minus consumption, one bar per day.
    case balance
    /// The four series side by side.
    case bars

    var id: String { rawValue }

    /// What a map tints its tiles by, `nil` for the other displays.
    var metric: MapMetric? {
        switch self {
        case .mapBalance: .balance
        case .mapAutarky: .autarky
        case .mapSelfConsumption: .selfConsumption
        case .overview, .flow, .balance, .bars: nil
        }
    }

    /// What is drawn, without how: "Autarky", not "Map: Autarky".
    var subject: LocalizedStringResource {
        switch self {
        case .overview: "Overview"
        case .mapBalance, .balance: "Balance"
        case .mapAutarky: "Autarky"
        case .mapSelfConsumption: "Self-consumption"
        case .flow: "Flow"
        case .bars: "Bars"
        }
    }

    var name: Text {
        if let metric {
            return Text("Map") + Text(verbatim: ": ") + Text(metric.label)
        }
        return switch self {
        case .overview: Text("Overview")
        case .balance: Text("Bars") + Text(verbatim: ": ") + Text("Balance")
        case .bars: Text("Bars")
        default: Text("Flow")
        }
    }
}

/// A place on the dashboard whose display can be switched.
enum DashboardSlot: String, CaseIterable {
    case week
    case allTime
    case years

    /// What the slot can show, in switching order. The first one is what it
    /// shows until the user picks another default in the settings.
    var displays: [HistoryDisplay] {
        let maps: [HistoryDisplay] = [.mapBalance, .mapAutarky, .mapSelfConsumption]
        return switch self {
        case .week: maps + [.flow, .balance, .bars]
        case .allTime: [.overview] + maps + [.flow]
        case .years: maps + [.flow]
        }
    }

    var storageKey: String { "dashboard.\(rawValue).display" }

    var title: LocalizedStringResource {
        switch self {
        case .week: "Week"
        case .allTime: "All times"
        case .years: "Years"
        }
    }
}
