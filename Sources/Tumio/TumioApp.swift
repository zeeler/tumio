import SwiftUI

@main
struct TumioApp: App {
    init() {
        AppDefaults.register()
    }

    var body: some Scene {
        WindowGroup("Tumio") {
            ContentView()
        }
        .defaultSize(width: 1220, height: 1000)
        .windowResizability(.contentMinSize)
    }
}

extension Color {
    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var value: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&value)
        let red, green, blue: Double
        switch cleaned.count {
        case 6:
            red = Double((value >> 16) & 0xFF) / 255
            green = Double((value >> 8) & 0xFF) / 255
            blue = Double(value & 0xFF) / 255
        default:
            red = 0.1
            green = 0.7
            blue = 0.6
        }
        self.init(red: red, green: green, blue: blue)
    }
}

private struct TumioCardModifier: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(.regularMaterial)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(Color.primary.opacity(0.08), lineWidth: 1)
            )
    }
}

extension View {
    func tumioCard() -> some View {
        modifier(TumioCardModifier())
    }
}
