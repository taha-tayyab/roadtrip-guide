import RoadtripCore
import SwiftUI

/// Colors for the driving screen. Every text/background pair is at least 7:1 (WCAG AAA):
/// white on sign green 8.2:1, ink on asphalt 16:1, dim on asphalt 9.1:1, ink on paper 18:1,
/// dim on paper 10:1, amber on asphalt 12:1, brown on paper 7.5:1.
enum Palette {
    static let sign = Color(hex: 0x095A41)
    static let signBorder = Color.white

    static func background(_ scheme: ColorScheme) -> Color { scheme == .dark ? Color(hex: 0x15171A) : .white }
    static func panel(_ scheme: ColorScheme) -> Color { scheme == .dark ? Color(hex: 0x1F2226) : Color(hex: 0xF1F2EF) }
    static func ink(_ scheme: ColorScheme) -> Color { scheme == .dark ? Color(hex: 0xF4F5F2) : Color(hex: 0x15171A) }
    static func dim(_ scheme: ColorScheme) -> Color { scheme == .dark ? Color(hex: 0xB4B9BE) : Color(hex: 0x3D4148) }
    static func caution(_ scheme: ColorScheme) -> Color { scheme == .dark ? Color(hex: 0xFFD23F) : Color(hex: 0x7A4A00) }
    /// The one accent: the side badge, the main button, progress. Dark text on mint 12:1;
    /// white on forest 7.6:1.
    static func accent(_ scheme: ColorScheme) -> Color { scheme == .dark ? Color(hex: 0x3DDC84) : Color(hex: 0x07603A) }
    static func onAccent(_ scheme: ColorScheme) -> Color { scheme == .dark ? Color(hex: 0x04140B) : .white }
}

// MARK: - Liquid Glass

extension View {
    /// Liquid Glass on iOS 26 and later; a frosted material before that. With Reduce Transparency
    /// on, the system makes both nearly opaque, so text stays readable over the map.
    @ViewBuilder
    func glass(_ shape: some Shape, interactive: Bool = false) -> some View {
        if #available(iOS 26, *) {
            glassEffect(interactive ? Glass.regular.interactive() : Glass.regular, in: shape)
        } else {
            background(.regularMaterial, in: shape)
                .overlay(shape.stroke(Color.primary.opacity(0.12), lineWidth: 1))
        }
    }
}

/// Glass pieces near each other share one container so they render and animate together. The
/// spacing is small on purpose: pieces with a normal gap between them stay apart.
struct GlassGroup<Content: View>: View {
    var spacing: CGFloat = 4
    @ViewBuilder var content: Content

    var body: some View {
        if #available(iOS 26, *) {
            GlassEffectContainer(spacing: spacing) { content }
        } else {
            content
        }
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }
}

/// A screen's big title, in ink. (Kept under its old name; it used to be a green highway sign.)
struct HighwaySign<Content: View>: View {
    @Environment(\.colorScheme) private var scheme
    @ViewBuilder var content: Content

    var body: some View {
        content
            .foregroundStyle(Palette.ink(scheme))
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The big arrow and its words: "ON YOUR LEFT", "AHEAD", "COMING UP". Never an arrow alone.
struct SideArrow: View {
    let side: Side?
    let isCrossing: Bool

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 56, weight: .black))
                .accessibilityHidden(true)
            Text(words)
                .font(.system(size: 22, weight: .heavy))
                .textCase(.uppercase)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(words)
    }

    var words: String { Self.words(side: side, isCrossing: isCrossing) }

    static func words(side: Side?, isCrossing: Bool) -> String {
        if isCrossing { return "Coming up" }
        switch side {
        case .left: return "On your left"
        case .right: return "On your right"
        case .ahead: return "Ahead"
        case .behind: return "Just passed"
        case .around, nil: return "Nearby"
        }
    }

    private var symbol: String { Self.symbol(side: side, isCrossing: isCrossing) }

    static func symbol(side: Side?, isCrossing: Bool) -> String {
        if isCrossing { return "arrow.up" }
        switch side {
        case .left: return "arrow.left"
        case .right: return "arrow.right"
        case .ahead: return "arrow.up"
        case .behind: return "arrow.down"
        case .around, nil: return "mappin.and.ellipse"
        }
    }
}

/// The four controls you can use while moving: at least 76 pt, icon plus a word. Glass that
/// reacts to touch; the prominent one is solid accent.
struct DrivingButtonStyle: ButtonStyle {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.isEnabled) private var isEnabled
    var prominent = false
    /// For buttons inside a glass card (glass on glass looks muddy): a light ink fill instead.
    var tinted = false

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        let label = configuration.label
            .font(.system(size: 17, weight: .bold))
            .labelStyle(StackedLabelStyle())
            .frame(maxWidth: .infinity, minHeight: 76)
            .foregroundStyle(prominent ? Palette.onAccent(scheme) : Palette.ink(scheme))
            .opacity(isEnabled ? 1 : 0.4)
            .contentShape(shape)
        Group {
            if prominent {
                label.background(Palette.accent(scheme), in: shape)
            } else if tinted {
                label.background(Palette.ink(scheme).opacity(0.07), in: shape)
            } else {
                label.glass(shape, interactive: true)
            }
        }
        .scaleEffect(configuration.isPressed ? 0.96 : 1)
        .animation(.spring(duration: 0.2), value: configuration.isPressed)
    }
}

struct StackedLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        VStack(spacing: 6) {
            configuration.icon.font(.system(size: 26, weight: .semibold))
            configuration.title.lineLimit(1).minimumScaleFactor(0.7)
        }
    }
}

/// Screen changes: one fade of 300 ms, or none at all with Reduce Motion.
extension View {
    func drivingTransition(value: some Equatable, reduceMotion: Bool) -> some View {
        animation(reduceMotion ? nil : .easeInOut(duration: 0.3), value: value)
    }
}

enum Format {
    static func speed(_ metersPerSecond: Double, units: DistanceUnits) -> String {
        let speed = max(0, metersPerSecond)
        return units == .imperial ? "\(Int((speed * 2.23694).rounded())) mph" : "\(Int((speed * 3.6).rounded())) km/h"
    }

    static func time(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }

    /// Apple Maps link for a place.
    static func mapsURL(title: String, at c: Coordinate) -> URL? {
        var parts = URLComponents(string: "http://maps.apple.com/")
        parts?.queryItems = [URLQueryItem(name: "ll", value: "\(c.latitude),\(c.longitude)"),
                             URLQueryItem(name: "q", value: title)]
        return parts?.url
    }
}
