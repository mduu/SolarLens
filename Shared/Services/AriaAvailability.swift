internal import Foundation

/// Decides whether Solar Lens offers the Aria mode, for chargers and
/// batteries, in an installation.
///
/// Solar Manager has no explicit "Aria enabled" flag and is rolling Aria out
/// gradually, so this is a best guess from two signals:
/// - The installation has a Premium license. Solar Manager says Premium will
///   mean Aria-enabled; during the rollout some may not have it yet.
///   (`energy_assistant_enable` does not matter for Aria.)
/// - A charger or battery of this installation has been seen in Aria mode. This is
///   certain, and remembered per installation so Aria stays offered after the
///   user switches to another mode.
enum AriaAvailability {
    private static let seenKeyPrefix = "ariaSeen."

    static func isAvailable(
        smId: String,
        license: String?,
        currentChargingModes: [ChargingMode],
        currentBatteryModes: [BatteryMode],
        defaults: UserDefaults = .standard
    ) -> Bool {
        let seenKey = seenKeyPrefix + smId

        if currentChargingModes.contains(.aria) || currentBatteryModes.contains(.Aria) {
            defaults.set(true, forKey: seenKey)
            return true
        }

        if defaults.bool(forKey: seenKey) {
            return true
        }

        return license?.localizedCaseInsensitiveContains("premium") ?? false
    }
}

extension ChargingMode {
    /// `allCases` without `.aria` when the installation doesn't offer it.
    static func selectableCases(isAriaAvailable: Bool) -> [ChargingMode] {
        isAriaAvailable ? allCases : allCases.filter { $0 != .aria }
    }
}
