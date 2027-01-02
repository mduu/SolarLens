import SwiftUI

/// The mode has no settings here: its price limits are edited in the Solar
/// Manager app, Solar Lens only switches to it.
struct TariffOptimizedOptionsView: View {
    var body: some View {
        VStack(alignment: .leading) {
            Text("Info:")
                .font(.footnote)
                .fontWeight(.bold)
                .foregroundColor(.purple)

            Text(
                "The battery is charged and discharged based on electricity prices. The price limits set in the Solar Manager app apply."
            )
            .font(.footnote)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

#Preview {
    TariffOptimizedOptionsView()
        .padding()
}
