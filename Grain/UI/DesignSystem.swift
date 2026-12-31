import SwiftUI

/// Single source of truth for Grain's darkroom palette, geometry, and shared controls.
enum GrainTheme {
    // Surfaces
    static let canvas = Color.black
    static let deck = Color.charcoal
    static let sheet = Color(white: 0.08)
    static let hud = Color.black.opacity(0.65)
    static let hudStrong = Color.black.opacity(0.78)

    // Fills & borders
    static let control = Color.white.opacity(0.08)
    static let controlStrong = Color.white.opacity(0.14)
    static let hairline = Color.white.opacity(0.10)

    // Text & accent
    static let accent = Color.signal
    static let textPrimary = Color.white
    static let textSecondary = Color.white.opacity(0.68)
    static let textTertiary = Color.white.opacity(0.48)

    // Geometry
    static let sheetRadius: CGFloat = 18
    static let cardRadius: CGFloat = 8
    static let controlRadius: CGFloat = 7
    static let inset: CGFloat = 14
    static let tapTarget: CGFloat = 44

    static let sheetShape = UnevenRoundedRectangle(
        topLeadingRadius: sheetRadius,
        bottomLeadingRadius: 0,
        bottomTrailingRadius: 0,
        topTrailingRadius: sheetRadius
    )
}

/// Hairline divider matching `GrainTheme.hairline`.
struct GrainDivider: View {
    var vertical = false
    var body: some View {
        Rectangle()
            .fill(GrainTheme.hairline)
            .frame(width: vertical ? 0.5 : nil, height: vertical ? nil : 0.5)
    }
}

/// Compact pill chip used for tabs and mode/assist toggles.
struct GrainChip: View {
    enum Style { case light, accent }
    let title: String
    let active: Bool
    var style: Style = .light
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(active ? .semibold : .medium))
                .foregroundStyle(active ? .black : GrainTheme.textSecondary)
                .padding(.horizontal, 10)
                .frame(height: 28)
                .background(
                    active
                        ? (style == .accent ? GrainTheme.accent : .white)
                        : GrainTheme.control,
                    in: Capsule()
                )
        }
    }
}

/// Subtle circular icon surface used for close, bookmark, menu, and delete controls.
struct GrainCircleIcon: View {
    let systemName: String
    var size: CGFloat = 28
    var tint: Color = GrainTheme.textSecondary
    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: size, height: size)
            .background(GrainTheme.control, in: Circle())
    }
}

/// Standard docked bottom-sheet grabber pill.
struct GrainGrabber: View {
    var body: some View {
        Capsule()
            .fill(.white.opacity(0.28))
            .frame(width: 34, height: 4)
    }
}

/// Unified slider row used for exposure/focus/temperature adjustments.
struct GrainDial: View {
    let title: String
    let value: Binding<Double>
    let range: ClosedRange<Double>
    var display: String?

    init(_ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double>, display: String? = nil) {
        self.title = title
        self.value = value
        self.range = range
        self.display = display
    }

    var body: some View {
        HStack(spacing: 8) {
            Text(title)
                .foregroundStyle(GrainTheme.textSecondary)
                .frame(width: 64, alignment: .leading)
            Slider(value: value, in: range).accessibilityLabel(title)
            Text(display ?? String(format: "%.2f", value.wrappedValue))
                .monospacedDigit()
                .foregroundStyle(GrainTheme.textPrimary)
                .frame(minWidth: 54, alignment: .trailing)
        }
    }
}

/// Docked bottom-sheet shell shared by CameraDrawer and PhotoInspector.
struct GrainSheet<Content: View>: View {
    let header: String?
    @ViewBuilder let content: () -> Content
    init(header: String? = nil, @ViewBuilder content: @escaping () -> Content) {
        self.header = header
        self.content = content
    }
    var body: some View {
        VStack(spacing: 0) {
            if let header {
                HStack {
                    Text(header).font(.caption.weight(.semibold)).foregroundStyle(GrainTheme.textPrimary)
                    Spacer()
                }.padding(.top, 2).padding(.bottom, 2)
            }
            content()
        }
        .padding(.horizontal, GrainTheme.inset)
        .padding(.top, 12)
        .padding(.bottom, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(GrainTheme.sheet, in: GrainTheme.sheetShape)
        .overlay(alignment: .top) {
            GrainTheme.sheetShape.stroke(GrainTheme.hairline, lineWidth: 0.5)
        }
    }
}
