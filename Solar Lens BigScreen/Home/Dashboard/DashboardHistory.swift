internal import Foundation
import SwiftUI

/// The figures behind the week, all-time and years widgets. One store for all
/// of them, so a year loaded for one is there for the others.
@MainActor
@Observable
final class DashboardHistory {

    /// More would leave too little room for each on the years page.
    private static let maximumYears = 4

    private let energyManager: EnergyManager
    private let store: BucketStatisticsStore
    private let calendar = Calendar.current
    private var registrationDate: Date?

    private(set) var hasLoadedYears = false

    init(energyManager: EnergyManager = SolarManager.shared) {
        self.energyManager = energyManager
        self.store = BucketStatisticsStore(energyManager: energyManager)
    }

    // MARK: - Week

    /// The last seven days including today, so a Monday does not start empty.
    var week: Range<Date> {
        let today = calendar.startOfDay(for: Date())
        let start = calendar.date(byAdding: .day, value: -6, to: today) ?? today
        let end = calendar.date(byAdding: .day, value: 1, to: today) ?? Date()
        return start..<end
    }

    var weekHours: [DayStatistic] { store.buckets(in: week, bucket: .hour) }
    var weekDays: [DayStatistic] { store.buckets(in: week, bucket: .day) }
    var weekTotals: DayStatistic { store.total(in: week, bucket: .day) }

    func loadWeek() async {
        await store.ensureLoaded(week, bucket: .hour)
    }

    // MARK: - Years

    private var currentYear: Int { calendar.component(.year, from: Date()) }

    private func range(ofYear year: Int) -> Range<Date> {
        let start = calendar.date(from: DateComponents(year: year)) ?? Date()
        let end = calendar.date(from: DateComponents(year: year + 1)) ?? Date()
        return start..<max(start, end)
    }

    private var firstYear: Int {
        registrationDate.map { calendar.component(.year, from: $0) }
            ?? currentYear - Self.maximumYears + 1
    }

    /// The newest years that have figures, newest first.
    var years: [Int] {
        stride(from: currentYear, through: firstYear, by: -1)
            .prefix(Self.maximumYears)
            .filter { !days(ofYear: $0).isEmpty }
    }

    func days(ofYear year: Int) -> [DayStatistic] {
        store.buckets(in: range(ofYear: year), bucket: .day)
    }

    func totals(ofYear year: Int) -> DayStatistic {
        store.total(in: range(ofYear: year), bucket: .day)
    }

    var allDays: [DayStatistic] {
        store.buckets(
            in: range(ofYear: firstYear).lowerBound..<range(ofYear: currentYear).upperBound,
            bucket: .day
        )
    }

    func loadYears() async {
        await loadDays(since: max(firstYear, currentYear - Self.maximumYears + 1))
    }

    func loadAllYears() async {
        await loadRegistrationDate()
        await loadDays(since: firstYear)
    }

    private func loadDays(since year: Int) async {
        await loadRegistrationDate()
        // Newest first: the year people look for should not wait for the rest.
        for year in stride(from: currentYear, through: max(year, firstYear), by: -1) {
            await store.ensureLoaded(range(ofYear: year), bucket: .day)
        }
        if !Task.isCancelled { hasLoadedYears = true }
    }

    private func loadRegistrationDate() async {
        guard registrationDate == nil,
            let registered = try? await energyManager.fetchServerInfo().registrationDate
        else { return }
        registrationDate = registered
        store.earliest = registered
    }
}

/// Loads at once and again every few minutes, for as long as the calling
/// view's task lives.
@MainActor
func keepFresh(_ load: () async -> Void) async {
    while !Task.isCancelled {
        await load()
        try? await Task.sleep(for: .seconds(300))
    }
}
