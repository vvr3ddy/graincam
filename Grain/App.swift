import SwiftUI


extension Color {
    static let signal = Color(red: 0.54, green: 0.84, blue: 1)
    static let charcoal = Color(white: 0.075)
}

struct Icon: View {
    let title: String
    let symbol: String
    let action: () -> Void
    init(_ title: String, _ symbol: String, action: @escaping () -> Void) {
        self.title = title
        self.symbol = symbol
        self.action = action
    }
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).frame(minWidth: 44, minHeight: 44)
        }.accessibilityLabel(title)
    }
}

@main struct GrainApp: App {
    var body: some Scene {
        WindowGroup {
            #if DEBUG
                if ProcessInfo.processInfo.arguments.contains("--render-checks") {
                    ProgressView().task {
                        do { try await RenderChecks.run() } catch { print("GRAIN_CHECKS_FAILED", error) }
                        exit(0)
                    }
                } else {
                    Finder().tint(.signal).preferredColorScheme(.dark)
                }
            #else
                Finder().tint(.signal).preferredColorScheme(.dark)
            #endif
        }
    }
}

