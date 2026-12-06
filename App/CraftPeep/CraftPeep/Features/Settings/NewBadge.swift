import Domain
import SwiftUI

/// A small "New" capsule beside a feature that shipped in this release. It disappears once the feature
/// has been used, and with the next release series.
struct NewBadge: View {
    let feature: NewFeature
    let model: AppModel

    var body: some View {
        if model.isNew(feature) {
            Text("NEW")
                .font(.system(size: 9, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .padding(.horizontal, 5)
                .padding(.vertical, 2)
                .background(Color.accentColor, in: Capsule())
                .fixedSize()
                .accessibilityLabel("New in this version")
        }
    }
}

/// A label with a New badge after it, for toggles and buttons.
struct NewLabel: View {
    let title: String
    let feature: NewFeature
    let model: AppModel

    var body: some View {
        HStack(spacing: 6) {
            Text(title)
            NewBadge(feature: feature, model: model)
        }
    }
}
