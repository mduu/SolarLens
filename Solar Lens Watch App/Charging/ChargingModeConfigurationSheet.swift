import Combine
import SwiftUI

struct ChargingModeConfigurationSheet: View {
    var chargingModeConfiguration: ChargingModeConfiguration
    var isAriaAvailable: Bool

    var body: some View {
        ScrollView {
            
            VStack(alignment: .leading) {
                
                Text("Personalize")
                    .font(.headline)
                    .foregroundColor(.accent)
                Divider()
                
                VStack(spacing: 15) {
                    
                    ForEach(
                        ChargingMode.selectableCases(
                            isAriaAvailable: isAriaAvailable),
                        id: \.self
                    ) { mode in
                        
                        ModeToggle(
                            chargingModeConfiguration: chargingModeConfiguration,
                            chargingMode: mode)
                        
                    }  // :ForEach
                }  // :VStack
            } // :VStack
        }  // :ScrollView
    }  // :View
}

struct ModeToggle: View {
    var chargingModeConfiguration: ChargingModeConfiguration
    var chargingMode: ChargingMode

    var body: some View {
        Toggle(
            isOn: Binding(
                get: {
                    chargingModeConfiguration.chargingModeVisibillity[
                        chargingMode] ?? true
                },
                set: {
                    chargingModeConfiguration.changeChargingModeVisibillity(
                        mode: chargingMode, newValue: $0)
                }
            )
        ) {
            ChargingModelLabelView(chargingMode: chargingMode)
        }
    }
}

#Preview {
    ChargingModeConfigurationSheet(
        chargingModeConfiguration: ChargingModeConfiguration(),
        isAriaAvailable: true
    )
}
