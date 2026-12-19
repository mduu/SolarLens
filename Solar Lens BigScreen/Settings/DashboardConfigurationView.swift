import SwiftUI

/// The displays the dashboard starts with and returns to.
struct DashboardConfigurationView: View {
    @AppStorage(DashboardControl.autoSwitchKey) private var autoSwitch = false

    var body: some View {
        BorderBox {
            VStack(alignment: .leading, spacing: 8) {
                Text("Widgets")
                    .font(.title3)

                ForEach(DashboardSlot.allCases, id: \.self) { slot in
                    DisplayPicker(slot: slot)
                }

                HStack {
                    Text("Switch displays automatically")
                    Spacer()
                    Toggle("", isOn: $autoSwitch)
                        .labelsHidden()
                }

                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Image(systemName: "info.circle")
                    Text(
                        "Click a widget for its other displays, press Play/Pause for the years."
                    )
                    .fixedSize(horizontal: false, vertical: true)
                }
                .font(.system(size: 22))
                .padding(.top, 6)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct DisplayPicker: View {
    private let slot: DashboardSlot
    @AppStorage private var selection: String

    init(slot: DashboardSlot) {
        self.slot = slot
        _selection = AppStorage(
            wrappedValue: slot.displays[0].rawValue, slot.storageKey
        )
    }

    var body: some View {
        HStack {
            Text(slot.title)
            Spacer()
            Picker(selection: $selection) {
                ForEach(slot.displays) { display in
                    display.name.tag(display.rawValue)
                }
            } label: {
                Text(slot.title)
            }
            .labelsHidden()
            .pickerStyle(.menu)
        }
    }
}

#Preview {
    DashboardConfigurationView()
        .frame(width: 900)
}
