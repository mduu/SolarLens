import SwiftUI

struct AriaOptionsView: View {
    @Binding var minPercentage: Int
    @Binding var maxPercentage: Int
    @Binding var chargingFromGrid: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Toggle(isOn: $chargingFromGrid) {
                Text("Allow charging from grid")
            }
            .padding(.bottom, 5)

            #if os(watchOS)

                Text("Min.:")
                    .padding(.top, 4)
                minPicker

                Text("Max.:")
                    .padding(.top, 4)
                maxPicker

            #else

                Grid(
                    alignment: .leadingFirstTextBaseline,
                    verticalSpacing: 3
                ) {
                    GridRow {
                        Text("Min.:")
                        Spacer()
                        minPicker
                    }

                    GridRow {
                        Text("Max.:")
                        Spacer()
                        maxPicker
                    }
                }

            #endif

            VStack(alignment: .leading) {
                Text("Info:")
                    .font(.footnote)
                    .fontWeight(.bold)
                    .foregroundColor(.purple)

                Text(
                    "Solar Manager's Aria optimization plans charging automatically based on forecasts and tariffs."
                )
                .font(.footnote)
            }

            Spacer()
        }
    }

    // Solar Manager requires the minimum to stay below the maximum.
    private var minPicker: some View {
        IntPicker(
            value: $minPercentage,
            step: 1,
            max: max(0, maxPercentage - 1),
            tintColor: .purple
        )
    }

    private var maxPicker: some View {
        IntPicker(
            value: $maxPercentage,
            min: min(100, minPercentage + 1),
            tintColor: .purple
        )
    }
}

#Preview {
    AriaOptionsView(
        minPercentage: .constant(10),
        maxPercentage: .constant(90),
        chargingFromGrid: .constant(true)
    )
    .padding()
}
