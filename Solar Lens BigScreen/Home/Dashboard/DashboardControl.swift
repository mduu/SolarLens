internal import Foundation
import SwiftUI

/// What the dashboard shows right now, as opposed to what the settings say it
/// shows by default: the page, and the displays switched with the remote.
///
/// Switching is temporary. A dashboard mostly hangs on a wall untouched, so
/// after a while it returns to the defaults — or, if the user asked for it,
/// starts a tour through all displays, for a screen at a trade fair.
@MainActor
@Observable
final class DashboardControl {

    enum Page {
        case now
        case years
    }

    static let autoSwitchKey = "dashboard.autoSwitch"

    private static let highlightDuration = Duration.seconds(8)
    private static let resetDelay = Duration.seconds(300)
    private static let resetDelayBeforeTour = Duration.seconds(60)
    private static let tourStepDuration = Duration.seconds(20)

    private(set) var page = Page.now
    /// Whether the focus ring and the hints are visible. tvOS always focuses
    /// something; marking it all day would disturb the picture.
    private(set) var isHighlighted = true
    /// Restarts the countdown in `runIdleCycle()`.
    private(set) var interactionCount = 0

    /// How far each slot was switched on from its default.
    private var offsets: [DashboardSlot: Int] = [:]
    private var focusedSlot: DashboardSlot?
    private var tourStep = 0

    func display(for slot: DashboardSlot) -> HistoryDisplay {
        slot.displays[displayIndex(for: slot)]
    }

    func displayIndex(for slot: DashboardSlot) -> Int {
        let stored = UserDefaults.standard.string(forKey: slot.storageKey)
        let start = slot.displays.firstIndex { $0.rawValue == stored } ?? 0
        return (start + offsets[slot, default: 0]) % slot.displays.count
    }

    // MARK: - Remote

    func showNextDisplay(in slot: DashboardSlot) {
        offsets[slot, default: 0] += 1
        interact()
    }

    func togglePage() {
        page = page == .now ? .years : .now
        interact()
    }

    /// The focus also moves by itself when a page replaces the other one.
    /// Only a move between two widgets of the first page is the user's.
    func focusMoved(to slot: DashboardSlot) {
        let previous = focusedSlot
        focusedSlot = slot
        if let previous, previous != slot, previous != .years, slot != .years {
            interact()
        }
    }

    private func interact() {
        isHighlighted = true
        interactionCount += 1
    }

    // MARK: - Left alone

    /// Runs from one interaction to the next; the caller restarts it whenever
    /// `interactionCount` changes.
    func runIdleCycle() async {
        let tours = UserDefaults.standard.bool(forKey: Self.autoSwitchKey)
        do {
            isHighlighted = true
            try await Task.sleep(for: Self.highlightDuration)
            withAnimation { isHighlighted = false }

            try await Task.sleep(for: tours ? Self.resetDelayBeforeTour : Self.resetDelay)
            withAnimation { reset() }

            while tours {
                try await Task.sleep(for: Self.tourStepDuration)
                withAnimation { advanceTour() }
            }
        } catch {
            // Cancelled by the next interaction, or the dashboard is gone.
        }
    }

    func reset() {
        page = .now
        offsets = [:]
        tourStep = 0
    }

    /// The first page until the week has shown everything, then the years.
    private func advanceTour() {
        let nowSteps = DashboardSlot.week.displays.count
        tourStep = (tourStep + 1) % (nowSteps + DashboardSlot.years.displays.count)

        if tourStep < nowSteps {
            page = .now
            offsets = [.week: tourStep, .allTime: tourStep]
        } else {
            page = .years
            offsets = [.years: tourStep - nowSteps]
        }
    }
}
