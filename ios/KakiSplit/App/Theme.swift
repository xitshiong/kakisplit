import SwiftUI

/// "Thermal Neon": cream receipt cards on dark ink with neon accents, matching the web app.
enum Theme {
    static let paper = Color(hex: 0xF5F0E8)
    static let paperDark = Color(hex: 0xEDE8DC)
    static let ink = Color(hex: 0x1A1208)
    static let inkLight = Color(hex: 0x4A3F2F)
    static let inkFaint = Color(hex: 0x8C7B65)
    static let pink = Color(hex: 0xFF2D7A)
    static let lime = Color(hex: 0xB8FF00)
    static let cyan = Color(hex: 0x00FFD1)
    static let orange = Color(hex: 0xFF6B1A)

    static func display(_ size: CGFloat, black: Bool = false) -> Font {
        .custom(black ? "BarlowCondensed-Black" : "BarlowCondensed-ExtraBold", size: size, relativeTo: .title)
    }
    static func body(_ size: CGFloat = 16, weight: String = "Regular") -> Font { .custom("DMSans-\(weight)", size: size, relativeTo: .body) }
    static func mono(_ size: CGFloat = 14, medium: Bool = false) -> Font {
        .custom(medium ? "DMMono-Medium" : "DMMono-Regular", size: size, relativeTo: .body)
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

struct ReceiptCard<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 12) { content }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.paper)
            .foregroundStyle(Theme.ink)
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .overlay(alignment: .bottom) { ZigZag().fill(Theme.paper).frame(height: 8).offset(y: 7) }
            .padding(.bottom, 8)
    }
}

/// Torn receipt edge.
struct ZigZag: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let tooth: CGFloat = 10
        path.move(to: CGPoint(x: 0, y: 0))
        var x: CGFloat = 0
        while x < rect.width {
            path.addLine(to: CGPoint(x: min(x + tooth / 2, rect.width), y: rect.height))
            path.addLine(to: CGPoint(x: min(x + tooth, rect.width), y: 0))
            x += tooth
        }
        path.closeSubpath()
        return path
    }
}

struct NeonButtonStyle: ButtonStyle {
    var color: Color = Theme.lime
    var filled = true
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.display(20))
            .textCase(.uppercase)
            .frame(maxWidth: .infinity, minHeight: 52)
            .foregroundStyle(filled ? Theme.ink : color)
            .background(filled ? color : .clear)
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(color, lineWidth: 2))
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .opacity(isEnabled ? (configuration.isPressed ? 0.8 : 1) : 0.4)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .onChange(of: configuration.isPressed) { _, pressed in if pressed { Haptics.play(.light) } }
    }
}

struct ScreenHeader: View {
    var title: String
    var subtitle: String?
    var back: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let back {
                Button(action: back) { Label("Back", systemImage: "chevron.left").font(Theme.mono(13, medium: true)) }
                    .foregroundStyle(Theme.cyan)
                    .accessibilityIdentifier("back")
            }
            Text(title).font(Theme.display(40, black: true)).foregroundStyle(Theme.paper).textCase(.uppercase)
            if let subtitle { Text(subtitle).font(Theme.body(15)).foregroundStyle(Theme.inkFaint) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct ErrorText: View {
    var text: String
    var body: some View {
        if !text.isEmpty {
            Text(text).font(Theme.body(14, weight: "Medium")).foregroundStyle(Theme.pink).accessibilityIdentifier("error")
        }
    }
}
