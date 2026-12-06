internal import Foundation

/// Decides whether Solar Lens offers the Aria charging mode for an
/// installation.
///
/// Solar Manager has no explicit "Aria enabled" flag and is rolling Aria out
/// gradually, so this is a best guess from two signals:
/// - The installation qualifies: Aria needs a Premium license and the energy
///   assistant. Some qualifying installations may not have Aria yet.
/// - A charger of this installation has been seen in Aria mode. This is
///   certain, and remembered per installation so Aria stays offered after the
///   user switches to another mode.
enum AriaAvailability {
    private static let seenKeyPrefix = "ariaSeen."

    static func isAvailable(
        smId: String,
        license: String?,
        energyAssistantEnabled: Bool,
        currentChargingModes: [ChargingMode],
        defaults: UserDefaults = .standard
    ) -> Bool {
        let seenKey = seenKeyPrefix + smId

        if currentChargingModes.contains(.aria) {
            defaults.set(true, forKey: seenKey)
            return true
        }

        if defaults.bool(forKey: seenKey) {
            return true
        }

        let isPremium =
            license?.localizedCaseInsensitiveContains("premium") ?? false
        return isPremium && energyAssistantEnabled
    }
}

extension ChargingMode {
    /// `allCases` without `.aria` when the installation doesn't offer it.
    static func selectableCases(isAriaAvailable: Bool) -> [ChargingMode] {
        isAriaAvailable ? allCases : allCases.filter { $0 != .aria }
    }
}
