import SwiftUI

enum Theme {
    static let paper = Color(light: 0xF7F4EE, dark: 0x121211)
    static let card = Color(light: 0xFFFCF6, dark: 0x1C1B19)
    static let ink = Color(light: 0x1C1B19, dark: 0xEDE8DF)
    static let secondaryInk = Color(light: 0x6F6A61, dark: 0x9A948A)
    static let accent = Color(light: 0x3F5B54, dark: 0x86AC9F)
    static let separator = Color(light: 0xE4DED3, dark: 0x2C2A26)
    static let danger = Color(light: 0xA3463B, dark: 0xD98A80)

    static let cornerRadius: CGFloat = 18
    static let pagePadding: CGFloat = 20

    static func body(_ size: CGFloat = 17) -> Font {
        .system(size: size, weight: .regular, design: .serif)
    }

    static func bodyMedium(_ size: CGFloat = 17) -> Font {
        .system(size: size, weight: .medium, design: .serif)
    }

    static func ui(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight)
    }
}

extension Color {
    init(light: UInt32, dark: UInt32) {
        self.init(uiColor: UIColor { traits in
            let value = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(
                red: CGFloat((value >> 16) & 0xFF) / 255,
                green: CGFloat((value >> 8) & 0xFF) / 255,
                blue: CGFloat(value & 0xFF) / 255,
                alpha: 1
            )
        })
    }
}

struct PaperBackground: View {
    var body: some View {
        Theme.paper.ignoresSafeArea()
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    var filled = true

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.ui(16, weight: .medium))
            .foregroundStyle(filled ? Theme.paper : Theme.ink)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(filled ? Theme.accent : Theme.card)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(filled ? Color.clear : Theme.separator, lineWidth: 1)
            )
            .opacity(configuration.isPressed ? 0.75 : 1)
    }
}

struct TagChip: View {
    let text: String
    var selected = false

    var body: some View {
        Text(text)
            .font(Theme.ui(12, weight: .medium))
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .foregroundStyle(selected ? Theme.paper : Theme.secondaryInk)
            .background(
                Capsule().fill(selected ? Theme.accent : Theme.paper.opacity(0.7))
            )
            .overlay(
                Capsule().stroke(selected ? Color.clear : Theme.separator, lineWidth: 1)
            )
    }
}

struct SectionLabel: View {
    let text: String

    var body: some View {
        Text(text)
            .font(Theme.ui(12, weight: .semibold))
            .tracking(0.8)
            .foregroundStyle(Theme.secondaryInk)
            .textCase(.uppercase)
    }
}

struct EmptyStateView: View {
    let symbol: String
    let title: String
    let message: String

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 28, weight: .light))
                .foregroundStyle(Theme.secondaryInk)
            Text(title)
                .font(Theme.bodyMedium(17))
                .foregroundStyle(Theme.ink)
            Text(message)
                .font(Theme.ui(13))
                .foregroundStyle(Theme.secondaryInk)
                .multilineTextAlignment(.center)
        }
        .padding(32)
    }
}
