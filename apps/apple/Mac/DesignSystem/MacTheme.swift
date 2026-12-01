import SwiftUI

/// The Mac build follows the native macOS look: system materials, system text
/// colours, and only a restrained ink-green accent from the UDiary identity.
enum MacTheme {
    static let accent = Color("AccentColor")
    static let editorBackground = Color(nsColor: .textBackgroundColor)
    static let secondaryText = Color(nsColor: .secondaryLabelColor)
    static let tertiaryText = Color(nsColor: .tertiaryLabelColor)
    static let separator = Color(nsColor: .separatorColor)

    static let editorFontSize: CGFloat = 16
    static let editorLineSpacing: CGFloat = 5
}
