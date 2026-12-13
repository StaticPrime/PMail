import Observation
import SwiftUI

/// The background colours to choose from in Settings ▸ General, the same in all of PuggleSoft's apps. White words, and
/// the words in colour, read on each of them and on a card on it at 4.5:1 or better.
enum BackdropColor: String, CaseIterable, Identifiable {
    case green, teal, aqua, blue, indigo, violet, plum, berry, red, orange, slate

    var id: Self { self }
    var name: String { rawValue.capitalized }

    /// Top to bottom.
    var pair: (top: UInt32, bottom: UInt32) {
        switch self {
        case .green: (0x2E5A2A, 0x0C1F0B)
        case .teal: (0x0F5C52, 0x052320)
        case .aqua: (0x0E5566, 0x06232B)
        case .blue: (0x1A4A9E, 0x06142E)
        case .indigo: (0x2F3F8F, 0x0C1233)
        case .violet: (0x41307E, 0x140D2B)
        case .plum: (0x5B2C6F, 0x1F0B27)
        case .berry: (0x7A1E45, 0x290818)
        case .red: (0x8A1F2B, 0x2A070B)
        case .orange: (0x7A3E12, 0x2B1205)
        case .slate: (0x34485C, 0x101820)
        }
    }

    /// PMail's own, until another is chosen.
    static let standard = BackdropColor.blue
    /// Where the choices are kept: the colour, and whether Rotating colors is on instead.
    static let key = "BackgroundColor"
    static let rotatingKey = "RotatingColors"
}

/// The background colour chosen in Settings ▸ General. What's drawn with `Backdrop`'s colours is drawn again as soon as
/// it changes.
@Observable
final class BackdropChoice {
    static let shared = BackdropChoice()

    var color: BackdropColor {
        didSet { UserDefaults.standard.set(color.rawValue, forKey: BackdropColor.key) }
    }
    var rotating: Bool {
        didSet { UserDefaults.standard.set(rotating, forKey: BackdropColor.rotatingKey) }
    }

    private init() {
        color = UserDefaults.standard.string(forKey: BackdropColor.key).flatMap(BackdropColor.init) ?? .standard
        rotating = UserDefaults.standard.bool(forKey: BackdropColor.rotatingKey)
    }
}

/// Settings' choice of background colour: one for every section, or rotating colours, where each section has its own.
struct BackdropColorSettings: View {
    @Bindable private var choice = BackdropChoice.shared
    private var chosen: BackdropColor { choice.color }
    private var rotating: Bool { choice.rotating }

    var body: some View {
        Section("Background color") {
            HStack(spacing: 6) {
                ForEach(BackdropColor.allCases) { swatch($0) }
            }
            .frame(maxWidth: .infinity)
            .disabled(rotating)
            .opacity(rotating ? 0.35 : 1)
            Toggle(isOn: $choice.rotating) {
                Text("Rotating colors")
                Text("Each section has its own color.")
            }
        }
    }

    private func swatch(_ color: BackdropColor) -> some View {
        let selected = color == chosen && !rotating
        return Button { choice.color = color } label: {
            Circle()
                .fill(Theme.hex(color.pair.top))
                .frame(width: 22, height: 22)
                .overlay(Circle().strokeBorder(.primary.opacity(0.2)))
                .overlay {
                    if selected {
                        Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
                    }
                }
                .padding(3)
                .overlay { if selected { Circle().strokeBorder(.primary.opacity(0.7), lineWidth: 2) } }
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(color.name)
        .accessibilityLabel(color.name)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
