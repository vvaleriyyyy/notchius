import SwiftUI

/// Текстовая кнопка, которая подсвечивается при наведении.
struct HoverButtonStyle: ButtonStyle {
    var destructive = false

    func makeBody(configuration: Configuration) -> some View {
        HoverBody(configuration: configuration, destructive: destructive)
    }

    private struct HoverBody: View {
        let configuration: Configuration
        let destructive: Bool
        @State private var hover = false
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                .padding(.horizontal, 8)
                .frame(height: 22)
                .foregroundStyle(destructive ? Color.red : Color.white)
                .background(
                    Capsule().fill(destructive ? Color.red.opacity(hover ? 0.2 : 0) : (hover ? Theme.hover : .clear))
                )
                .opacity(isEnabled ? (configuration.isPressed ? 0.6 : 1) : 0.4)
                .contentShape(Capsule())
                .onHover { hover = $0 && isEnabled }
                .animation(.easeOut(duration: 0.12), value: hover)
        }
    }
}
