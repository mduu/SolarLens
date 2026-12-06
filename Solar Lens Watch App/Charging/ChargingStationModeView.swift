import SwiftUI

struct ChargingStationModeView: View {
    var isTheOnlyOne: Bool
    var chargingStation: ChargingStation
    var chargingModeConfiguration: ChargingModeConfiguration
    var isAriaAvailable: Bool

    var body: some View {
        VStack {
            if !isTheOnlyOne {
                Text("\(chargingStation.name)")
                    .font(.subheadline)
            }  // :if

            ForEach(
                ChargingMode.selectableCases(isAriaAvailable: isAriaAvailable),
                id: \.self
            ) {
                chargingMode in

                if chargingModeConfiguration.chargingModeVisibillity[chargingMode] ?? true {

                    ChargingButtonView(
                        chargingMode: chargingMode,
                        chargingStation: chargingStation
                    )  // :ChargingButtonView

                }  // :if
            }  // :ForEach
        }  // :VStack
    }
}
