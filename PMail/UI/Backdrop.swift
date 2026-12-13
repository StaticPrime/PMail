import SwiftUI

// The deep backdrops PMail's sections sit on, the colours of what's drawn on them, and the colours of its paw buttons:
// the look PMail shares with GuardDog, TidyPaws and HealthyPaws. Every pair is measured: white words read at 7.8:1 or
// better on every section's own backdrop, and at 6.4:1 or better on a card on one; on the colours to choose from
// (BackdropColor) at 5.8:1 and 5:1 or better.

/// The deep gradient behind a section. Its colour is the one chosen in Settings ▸ General ▸ Background color; with
/// Rotating colors on, it goes by what the section is about.
enum Backdrop: CaseIterable {
    /// Mail, and the welcome before any account is added: PMail's deep blue.
    case mail
    /// The calendar: a deep red, as the calendar in PMail's logo.
    case calendar
    /// Contacts: a deep teal.
    case contacts

    /// Top to bottom.
    var colors: (top: Color, bottom: Color) {
        let choice = BackdropChoice.shared
        let pair = choice.rotating ? own : choice.color.pair
        return (Theme.hex(pair.0), Theme.hex(pair.1))
    }

    /// The section's own colours, for Rotating colors.
    private var own: (UInt32, UInt32) {
        switch self {
        case .mail: (0x1A4A9E, 0x06142E)
        case .calendar: (0x8A1F2B, 0x2A070B)
        case .contacts: (0x0F5C52, 0x052320)
        }
    }
}

extension Theme {
    /// The light behind the pug: PMail's blue.
    static let glow = hex(0x6FA8FF)

    /// Words on a backdrop, or on a card on one.
    static let onBackdrop = Color.white
    /// Quieter words on a backdrop, and on a card on it: 5.4:1 or better.
    static let onBackdropSecondary = Color.white.opacity(0.88)
    /// What cards on a backdrop are filled with.
    static let cardFill = Color.white.opacity(0.08)
    /// PMail's blue for words on any backdrop or a card on one (4.8:1 or better).
    static let onBackdropAccent = hex(0xCFE0FF)
    /// Something that needs attention, on any backdrop or a card on one (4.6:1 or better).
    static let onBackdropCaution = hex(0xFFD48A)
    /// The symbol beside something that failed, on a backdrop or a card on it (3:1 or better). Never for words: they
    /// stay white.
    static let onBackdropAlarm = hex(0xFFA99E)
    /// The symbol beside something that went well, on a backdrop or a card on it (3:1 or better). Never for words.
    static let onBackdropGood = hex(0x9BE89A)

    /// What a white paw button's words are written in (17:1 on it), and its paw in PMail's blue (5.9:1).
    static let pawInk = hex(0x0B1A33)
    static let pawPrint = hex(0x1557E8)
    /// PMail's blue paw button, top to bottom: white words on it read at 5.6:1 or better.
    static let blueButtonTop = hex(0x1A5FE0)
    static let blueButtonBottom = hex(0x0E43B0)
    /// A green paw button, for Accept: white words on it read at 4.7:1 or better.
    static let greenButtonTop = hex(0x23861A)
    static let greenButtonBottom = hex(0x136609)
    /// A red paw button, for Decline or Delete: white words on it read at 5.6:1 or better.
    static let redButtonTop = hex(0xC8262A)
    static let redButtonBottom = hex(0x9E1A1D)

    /// What a tick box is filled with: the white tick reads at 4.6:1, and the box stands out at 3:1 or better from a
    /// light or a dark panel.
    static let tickFill = hex(0x2F6FEB)
}
