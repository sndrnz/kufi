import AppKit
import KufiCore
import SwiftUI

// What each user can change under Settings → Appearance (and per coffee buddy). The raw values are stored in the
// user defaults, so don't rename the cases.

// MARK: - Accent color

/// The color of buttons, badges and avatars, also for a single buddy. Muted on purpose: the badges for answers
/// keep their own, brighter colors, since those carry a meaning.
enum AccentTheme: String, CaseIterable {
    case coffee
    case matcha
    case blueberry
    case raspberry
    case ube
    case graphite

    var name: String { rawValue.capitalized }

    /// The main color, e.g. for switches.
    var base: Color {
        switch self {
        case .coffee: Color(red: 0.55, green: 0.33, blue: 0.20)
        case .matcha: Color(red: 0.31, green: 0.45, blue: 0.20)
        case .blueberry: Color(red: 0.20, green: 0.33, blue: 0.62)
        case .raspberry: Color(red: 0.62, green: 0.15, blue: 0.34)
        case .ube: Color(red: 0.42, green: 0.26, blue: 0.62)
        case .graphite: Color(red: 0.29, green: 0.31, blue: 0.35)
        }
    }

    /// The lighter end of the gradient.
    var highlight: Color {
        switch self {
        case .coffee: Color(red: 0.87, green: 0.63, blue: 0.40)
        case .matcha: Color(red: 0.61, green: 0.73, blue: 0.41)
        case .blueberry: Color(red: 0.47, green: 0.64, blue: 0.89)
        case .raspberry: Color(red: 0.90, green: 0.47, blue: 0.59)
        case .ube: Color(red: 0.70, green: 0.56, blue: 0.89)
        case .graphite: Color(red: 0.58, green: 0.61, blue: 0.66)
        }
    }

    var gradientColors: [Color] { [highlight, base] }
}

extension Buddy {
    /// The color picked for this buddy; `nil` for the accent color.
    var theme: AccentTheme? {
        get { color.flatMap(AccentTheme.init) }
        set { color = newValue?.rawValue }
    }
}

extension EnvironmentValues {
    @Entry var accentTheme = AccentTheme.coffee
}

/// The gradient in the chosen accent color.
struct AccentGradient: ShapeStyle {
    func resolve(in environment: EnvironmentValues) -> LinearGradient {
        LinearGradient(colors: environment.accentTheme.gradientColors,
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

extension ShapeStyle where Self == AccentGradient {
    static var accentGradient: AccentGradient { AccentGradient() }
}

private struct AccentFromSettings: ViewModifier {
    let settings: AppSettings

    func body(content: Content) -> some View {
        content.environment(\.accentTheme, settings.accentTheme)
    }
}

private struct PopupThemeFromSettings: ViewModifier {
    let settings: AppSettings
    let buddyID: Buddy.ID?

    func body(content: Content) -> some View {
        content.environment(\.accentTheme, settings.popupTheme(for: buddyID))
    }
}

private struct AccentTint: ViewModifier {
    @Environment(\.accentTheme) private var accentTheme

    func body(content: Content) -> some View {
        content.tint(accentTheme.base)
    }
}

extension View {
    /// Uses the accent color from the settings, also when it changes while the view is open.
    func accentTheme(from settings: AppSettings) -> some View {
        modifier(AccentFromSettings(settings: settings))
    }

    /// Uses the color for a popup about a buddy: theirs or the accent color, depending on
    /// the settings.
    func popupTheme(for buddyID: Buddy.ID?, from settings: AppSettings) -> some View {
        modifier(PopupThemeFromSettings(settings: settings, buddyID: buddyID))
    }

    /// Tints a control with the accent color.
    func accentTint() -> some View {
        modifier(AccentTint())
    }
}

// MARK: - Menu bar icon

enum MenuBarSymbol: String, CaseIterable {
    case cup
    case mug
    case steaming
    case takeaway

    var name: String {
        switch self {
        case .cup: "Cup and saucer"
        case .mug: "Mug"
        case .steaming: "Steaming cup"
        case .takeaway: "Takeaway"
        }
    }

    /// Outlined while offline.
    func symbol(connected: Bool) -> String {
        let outline = switch self {
        case .cup: "cup.and.saucer"
        case .mug: "mug"
        case .steaming: "cup.and.heat.waves"
        case .takeaway: "takeoutbag.and.cup.and.straw"
        }
        return connected ? "\(outline).fill" : outline
    }
}

/// Next to the time left until a coffee. No hourglass: that one means waiting for an answer.
enum CountdownSymbol: String, CaseIterable {
    case timer
    case clock
    case stopwatch
    case none

    var name: String { rawValue.capitalized }

    var symbol: String? { self == .none ? nil : rawValue }
}

// MARK: - Popups

/// Where requests and answers pop up. Short notices always show in the lower third.
enum PopupPosition: String, CaseIterable {
    case center
    case top
    case topRight

    var name: String {
        switch self {
        case .center: "Center"
        case .top: "Top"
        case .topRight: "Top Right"
        }
    }
}

enum ShakeStyle: String, CaseIterable {
    case off
    case gentle
    case normal
    case wild

    var name: String { rawValue.capitalized }

    struct Motion {
        /// How far it moves to each side.
        let distance: CGFloat
        /// How far it moves up and down on the way.
        var bounce: CGFloat = 0
        let swings: Int
        let duration: TimeInterval
    }

    var motion: Motion? {
        switch self {
        case .off: nil
        case .gentle: Motion(distance: 6, swings: 2, duration: 0.4)
        case .normal: Motion(distance: 14, swings: 4, duration: 0.5)
        case .wild: Motion(distance: 34, bounce: 12, swings: 9, duration: 1)
        }
    }
}

/// The sounds that come with macOS.
enum PopupSound: String, CaseIterable {
    case none
    case basso, blow, bottle, frog, funk, glass, hero, morse, ping, pop, purr, sosumi, submarine, tink

    var name: String { rawValue.capitalized }

    @MainActor func play() {
        guard self != .none, let sound = NSSound(named: name) else { return }
        // Start over if it's still playing, e.g. when trying out sounds in the settings.
        sound.stop()
        sound.play()
    }
}
