import SwiftUI

/// Dark + lime design matching the reference mockup.
enum Theme {
    static let background = Color(red: 0.043, green: 0.051, blue: 0.047) // #0B0D0C
    static let card = Color(red: 0.102, green: 0.118, blue: 0.106)       // #1A1E1B
    static let cardLight = Color(red: 0.145, green: 0.165, blue: 0.149)
    static let lime = Color(red: 0.776, green: 0.945, blue: 0.208)       // #C6F135
    static let limeText = Color(red: 0.043, green: 0.051, blue: 0.047)
    static let secondaryText = Color.white.opacity(0.65)
}

/// Big lime pill button used for the primary action on each screen.
struct LimePillButton: View {
    let title: String
    var systemImage: String? = nil
    var isEnabled: Bool = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.headline)
                }
                Text(title)
                    .font(.headline)
            }
            .foregroundStyle(Theme.limeText)
            .frame(maxWidth: .infinity)
            .frame(height: 56)
            .background(Theme.lime.opacity(isEnabled ? 1 : 0.35))
            .clipShape(Capsule())
        }
        .disabled(!isEnabled)
    }
}
