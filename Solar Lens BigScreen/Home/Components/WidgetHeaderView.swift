import SwiftUI

struct WidgetHeaderView: View {
    var title: LocalizedStringResource?

    var body: some View {
        Group {
            if let title {
                HStack {
                    Text(title)
                        .font(.headline)
                        // Some backgrounds have the sun right behind a title.
                        .shadow(color: .black.opacity(0.45), radius: 8)
                }
            }
        }
    }
}

#Preview {
    VStack {
        WidgetHeaderView(title: "Now")
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(.blue.gradient)
}
