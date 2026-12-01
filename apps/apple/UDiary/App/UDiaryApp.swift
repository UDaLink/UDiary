import SwiftUI

@main
struct UDiaryApp: App {
    var body: some Scene {
        WindowGroup {
            BootstrapView()
        }
    }
}

struct BootstrapView: View {
    @State private var model: AppModel?
    @State private var errorMessage: String?

    var body: some View {
        Group {
            if let model {
                RootView()
                    .environment(model)
            } else if let errorMessage {
                ZStack {
                    PaperBackground()
                    VStack(spacing: 14) {
                        Image(systemName: "exclamationmark.triangle")
                            .font(.system(size: 30, weight: .light))
                            .foregroundStyle(Theme.secondaryInk)
                        Text(localized("bootstrap.failed", "无法打开日记库"))
                            .font(Theme.bodyMedium(18))
                        Text(errorMessage)
                            .font(Theme.ui(13))
                            .foregroundStyle(Theme.secondaryInk)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 32)
                    }
                }
            } else {
                ZStack {
                    PaperBackground()
                    ProgressView().tint(Theme.accent)
                }
            }
        }
        .task {
            guard model == nil, errorMessage == nil else { return }
            do {
                model = try AppModel()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}
