import AppKit
import PMailKit
import SwiftUI

/// A round icon button that shows a soft circle under the pointer, as every toolbar icon does. On the backdrop, its
/// symbol is white (or its own tint) on a frosted circle that brightens under the pointer.
struct IconButton: View {
    let symbol: String
    let help: String
    var size: CGFloat = 36
    var iconSize: CGFloat = 16
    var tint: Color = Theme.icon
    var isDisabled = false
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.isOnBackdrop) private var isOnBackdrop

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: iconSize, weight: isOnBackdrop ? .semibold : .regular))
                .foregroundStyle(symbolColor)
                .frame(width: size, height: size)
                .background(Circle().fill(ground))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .opacity(isDisabled ? 0.38 : 1)
        .onHover { hovering = $0 }
        .help(help)
        .accessibilityLabel(help)
    }

    /// On the backdrop the usual greys are white (3:1 or better on the frosting); a tint of the caller's own stays.
    private var symbolColor: Color {
        guard isOnBackdrop else { return tint }
        let greys = [Theme.icon, Theme.textPrimary, Theme.textSecondary, Theme.textTertiary, Theme.onSelection]
        return greys.contains(tint) ? Theme.onBackdrop : tint
    }

    private var ground: Color {
        let lit = hovering && !isDisabled
        if isOnBackdrop { return .white.opacity(lit ? 0.18 : 0.08) }
        return lit ? Theme.hover : .clear
    }
}

/// A square frosted button with a white symbol, for the window's header on the backdrop, brighter under the pointer.
/// `isOn` lights it.
struct FrostedIconButton: View {
    let symbol: String
    let help: String
    var isOn = false
    var size: CGFloat = 34
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size * 0.42, weight: .semibold))
                .frame(width: size, height: size)
        }
        .buttonStyle(FrostedButtonStyle(isOn: isOn))
        .help(help)
        .accessibilityLabel(help)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// The frosted look of a button on the backdrop, around whatever it shows: white on it reads at 5.8:1 or better on every
/// backdrop at rest, and 4.3:1 or better lit or pressed.
struct FrostedButtonStyle: ButtonStyle {
    var isOn = false

    func makeBody(configuration: Configuration) -> some View {
        FrostedButton(configuration: configuration, isOn: isOn)
    }
}

private struct FrostedButton: View {
    let configuration: ButtonStyleConfiguration
    let isOn: Bool
    @State private var hovering = false
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        configuration.label
            .foregroundStyle(Theme.onBackdrop)
            .background {
                shape.fill(.white.opacity(configuration.isPressed ? 0.22 : isOn ? 0.22 : hovering && isEnabled ? 0.16 : 0.1))
                shape.strokeBorder(.white.opacity(isOn ? 0.32 : 0.22))
            }
            .contentShape(shape)
            .opacity(isEnabled ? 1 : 0.45)
            .onHover { hovering = $0 }
    }
}

/// The big Compose / Create button at the top of the sidebar. On the backdrop (the sidebar panel), a white paw-button
/// capsule with the part's symbol in PMail's blue, or a white disc on the rail.
struct BigActionButton: View {
    let title: String
    let symbol: String
    var collapsed = false
    /// Whether it opens a menu (and shows a chevron to say so).
    var isMenu = false
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.isOnBackdrop) private var isOnBackdrop

    var body: some View {
        if isOnBackdrop {
            onBackdropBody
        } else {
            onSurfaceBody
        }
    }

    @ViewBuilder private var onBackdropBody: some View {
        if collapsed {
            Button(action: action) { EmptyView() }
                .buttonStyle(WhiteDiscStyle(symbol: symbol))
                .accessibilityLabel(title)
        } else {
            Button(action: action) {
                HStack(spacing: 6) {
                    Text(title)
                    if isMenu { Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold)) }
                }
            }
            .buttonStyle(PawButtonStyle(symbol: symbol, look: .white))
            .accessibilityLabel(title)
        }
    }

    private var onSurfaceBody: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: symbol).font(.system(size: 18, weight: .medium))
                if !collapsed {
                    Text(title).font(.pm(14, .medium))
                    if isMenu { Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold)).padding(.leading, -2) }
                }
            }
            .foregroundStyle(Theme.onCompose)
            .padding(.horizontal, collapsed ? 0 : 20)
            .frame(width: collapsed ? 56 : nil, height: 56)
            .glass(in: RoundedRectangle(cornerRadius: 20, style: .continuous), tint: Theme.compose, interactive: true)
            .shadow(color: .black.opacity(hovering ? 0.22 : 0), radius: hovering ? 3 : 0, y: hovering ? 1.5 : 0)
            .contentShape(RoundedRectangle(cornerRadius: 20))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityLabel(title)
    }
}

/// A collapsed big action button on the rail: a white disc with the symbol in PMail's blue (5.9:1), centred on the rail.
private struct WhiteDiscStyle: ButtonStyle {
    let symbol: String

    func makeBody(configuration: Configuration) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 17, weight: .bold))
            .foregroundStyle(Theme.pawPrint)
            .frame(width: 46, height: 46)
            .background(Circle().fill(.white.opacity(configuration.isPressed ? 0.85 : 1)).shadow(color: .black.opacity(0.25), radius: 8, y: 4))
            .contentShape(Circle())
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            // As wide as the rail's middle, from where the sidebars place it.
            .frame(width: 64, height: 56)
            .animation(.spring(duration: 0.2), value: configuration.isPressed)
    }
}

/// A menu that opens under a button, for buttons drawn as more than a SwiftUI menu draws on the Mac (it keeps only a
/// menu label's text and symbol). Give the button `.background(MenuAnchor(menu:))` and call `show` when it's clicked.
@MainActor
final class PopUpMenu: NSObject {
    struct Item {
        var title: String
        var symbol: String?
        /// A color swatch shown before the title.
        var swatch: Color?
        var isChecked = false
        /// A key shown at the right that picks the item while the menu is open.
        var key: String?
        var isSeparator = false
        var action: () -> Void = {}

        static var separator: Item { Item(title: "", isSeparator: true) }
    }

    enum Alignment { case leading, trailing }

    fileprivate weak var anchor: NSView?
    private var items: [Item] = []

    func show(_ items: [Item], alignment: Alignment = .leading) {
        guard let anchor else { return }
        self.items = items
        let menu = NSMenu()
        menu.autoenablesItems = false
        for (index, item) in items.enumerated() {
            if item.isSeparator {
                menu.addItem(.separator())
                continue
            }
            let menuItem = NSMenuItem(title: item.title, action: #selector(choose(_:)), keyEquivalent: item.key?.lowercased() ?? "")
            menuItem.keyEquivalentModifierMask = []
            menuItem.target = self
            menuItem.tag = index
            menuItem.state = item.isChecked ? .on : .off
            if let symbol = item.symbol {
                menuItem.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            } else if let swatch = item.swatch {
                menuItem.image = Self.swatch(NSColor(swatch))
            }
            menu.addItem(menuItem)
        }
        let x = alignment == .leading ? 0 : anchor.bounds.width - menu.size.width
        menu.popUp(positioning: nil, at: NSPoint(x: x, y: anchor.bounds.height + 4), in: anchor)
    }

    @objc private func choose(_ sender: NSMenuItem) {
        guard items.indices.contains(sender.tag) else { return }
        items[sender.tag].action()
    }

    private static func swatch(_ color: NSColor) -> NSImage {
        NSImage(size: NSSize(width: 12, height: 12), flipped: false) { rect in
            color.setFill()
            NSBezierPath(ovalIn: rect.insetBy(dx: 0.5, dy: 0.5)).fill()
            return true
        }
    }
}

/// Where a `PopUpMenu` opens: under the view this is the background of.
struct MenuAnchor: NSViewRepresentable {
    let menu: PopUpMenu

    func makeNSView(context: Context) -> NSView {
        let view = AnchorView()
        menu.anchor = view
        return view
    }

    func updateNSView(_ view: NSView, context: Context) { menu.anchor = view }

    private final class AnchorView: NSView {
        override var isFlipped: Bool { true }
        /// Clicks go to the button over it.
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}

/// A pill button with an outline (Reply, Today, the view picker). On the backdrop, a frosted pill with white words
/// (4.5:1 or better), as `PillButtonStyle` draws.
struct OutlinePillButton: View {
    let title: String
    var symbol: String?
    var height: CGFloat = 36
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.isOnBackdrop) private var isOnBackdrop

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let symbol { Image(systemName: symbol).font(.system(size: 14, weight: isOnBackdrop ? .semibold : .regular)) }
                Text(title).font(.pm(13, isOnBackdrop ? .semibold : .medium))
            }
            .foregroundStyle(isOnBackdrop ? Theme.onBackdrop : Theme.textSecondary)
            .padding(.horizontal, 16)
            .frame(height: height)
            .background { ground }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }

    @ViewBuilder private var ground: some View {
        if isOnBackdrop {
            let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
            shape.fill(.white.opacity(hovering ? 0.16 : 0.1))
            shape.strokeBorder(.white.opacity(0.22))
        } else {
            Capsule().fill(hovering ? Theme.hover : .clear)
            Capsule().strokeBorder(Theme.textTertiary.opacity(0.6), lineWidth: 1)
        }
    }
}

/// A filled pill in the accent color (Send, Save, Join). On the backdrop, white with PMail's ink (17:1), the thing to do.
struct FilledPillButton: View {
    let title: String
    var symbol: String?
    var height: CGFloat = 36
    var isDisabled = false
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.isOnBackdrop) private var isOnBackdrop

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let symbol { Image(systemName: symbol).font(.system(size: 14, weight: .medium)) }
                Text(title).font(.pm(13, .semibold))
            }
            .foregroundStyle(isOnBackdrop ? Theme.pawInk : Theme.onAccent)
            .padding(.horizontal, 20)
            .frame(height: height)
            .background(Capsule().fill(isOnBackdrop ? Color.white.opacity(hovering && !isDisabled ? 0.9 : 1) : Theme.accent))
            .shadow(color: .black.opacity(hovering ? 0.25 : 0), radius: 2, y: 1)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .opacity(isDisabled ? 0.45 : 1)
        .onHover { hovering = $0 }
    }
}

/// A circle with a person's initials on a color made from their name, or the account's picture.
struct Avatar: View {
    let name: String
    let email: String
    var size: CGFloat = 32
    var color: Color?
    var imageData: Data?

    var body: some View {
        ZStack {
            if let imageData, let image = NSImage(data: imageData) {
                Image(nsImage: image).resizable().scaledToFill()
            } else {
                Circle().fill(color ?? Theme.avatarColor(for: email.isEmpty ? name : email))
                Text(Account.initials(name: name, email: email))
                    .font(.system(size: size * (Account.initials(name: name, email: email).count > 1 ? 0.38 : 0.46), weight: .medium))
                    .foregroundStyle(.white)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .accessibilityHidden(true)
    }
}

/// An avatar for an account, in the account's own color.
struct AccountAvatar: View {
    let account: Account
    var size: CGFloat = 32

    var body: some View {
        let initials = Avatar(name: account.name, email: account.email, size: size,
                              color: Theme.avatarColors[abs(account.colorIndex) % Theme.avatarColors.count])
        // The provider's picture of the person, when it gave one; the initials until it loads, or if it can't.
        if let url = account.pictureURL {
            AsyncImage(url: url) { phase in
                if let image = phase.image {
                    image.resizable().scaledToFill().frame(width: size, height: size).clipShape(Circle())
                } else {
                    initials
                }
            }
            .frame(width: size, height: size)
        } else {
            initials
        }
    }
}

/// A small rounded label ("Inbox", "Work"), optionally with a remove button. On a colour of its own, its words are
/// white where white reads at 4.5:1 or better on it, and black where it doesn't (then 4.7:1 or better). On the backdrop,
/// an uncoloured one is frosted with white words.
struct Chip: View {
    let text: String
    var color: Color?
    var onRemove: (() -> Void)?
    @Environment(\.isOnBackdrop) private var isOnBackdrop
    @Environment(\.self) private var environment

    var body: some View {
        HStack(spacing: 4) {
            Text(text).font(.pm(12)).lineLimit(1)
            if let onRemove {
                Button(action: onRemove) { Image(systemName: "xmark").font(.system(size: 8, weight: .bold)) }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Remove \(text)")
            }
        }
        .foregroundStyle(ink)
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background(RoundedRectangle(cornerRadius: 4).fill(color ?? (isOnBackdrop ? Color.white.opacity(0.16) : Theme.chip)))
    }

    private var ink: Color {
        guard let color else { return isOnBackdrop ? Theme.onBackdrop : Theme.textSecondary }
        return Self.readsInWhite(color.resolve(in: environment)) ? .white : .black
    }

    /// Whether white words read at 4.5:1 or better on a colour; where they don't, black reads at 4.7:1 or better.
    static func readsInWhite(_ color: Color.Resolved) -> Bool {
        let luminance = 0.2126 * Double(color.linearRed) + 0.7152 * Double(color.linearGreen) + 0.0722 * Double(color.linearBlue)
        return 1.05 / (luminance + 0.05) >= 4.5
    }
}

/// A row with a pill highlight, for sidebars: folders, calendar views, contact groups. On the backdrop (the sidebar
/// panel), white words and symbol with a frosted rounded highlight, inset from the panel's sides, as the rows of
/// TidyPaws' and GuardDog's sidebars are: white reads at 6:1 or better on the lit row.
struct SidebarRow<Trailing: View>: View {
    let title: String
    let symbol: String
    var isSelected: Bool
    var isBold = false
    var symbolColor: Color?
    @ViewBuilder var trailing: () -> Trailing
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.isOnBackdrop) private var isOnBackdrop

    var body: some View {
        Group {
            if isOnBackdrop { onBackdropRow } else { onSurfaceRow }
        }
        .onHover { hovering = $0 }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var onBackdropRow: some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        let strong = isSelected || isBold
        return Button(action: action) {
            HStack(spacing: 0) {
                Image(systemName: symbol)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(symbolColor ?? Theme.onBackdrop)
                    .frame(width: 20)
                    .padding(.trailing, 12)
                Text(title)
                    .font(.pm(13.5, strong ? .semibold : .regular))
                    .foregroundStyle(Theme.onBackdrop)
                    .lineLimit(1)
                Spacer(minLength: 8)
                trailing()
                    .font(.pm(12, strong ? .bold : .medium))
                    .monospacedDigit()
                    .foregroundStyle(Theme.onBackdrop)
            }
            .padding(.horizontal, 10)
            .frame(height: 32)
            .background {
                if isSelected {
                    shape.fill(.white.opacity(0.14))
                    shape.strokeBorder(.white.opacity(0.14))
                } else if hovering {
                    shape.fill(.white.opacity(0.07))
                }
            }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 10)
    }

    private var onSurfaceRow: some View {
        Button(action: action) {
            HStack(spacing: 0) {
                Image(systemName: symbol)
                    .font(.system(size: 15, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(symbolColor ?? (isSelected ? Theme.onSelection : Theme.icon))
                    .frame(width: 20)
                    .padding(.trailing, 18)
                Text(title)
                    .font(.pm(13.5, isSelected || isBold ? .semibold : .regular))
                    .foregroundStyle(isSelected ? Theme.onSelection : Theme.textPrimary)
                    .lineLimit(1)
                Spacer(minLength: 8)
                trailing()
                    .font(.pm(12, isSelected || isBold ? .semibold : .regular))
                    .foregroundStyle(isSelected ? Theme.onSelection : Theme.textPrimary)
            }
            .padding(.leading, 26)
            .padding(.trailing, 16)
            .frame(height: 32)
            .background(UnevenRoundedRectangle(topLeadingRadius: 0, bottomLeadingRadius: 0, bottomTrailingRadius: 16,
                                               topTrailingRadius: 16, style: .continuous)
                .fill(isSelected ? Theme.selection : (hovering ? Theme.hover : .clear)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

extension SidebarRow where Trailing == EmptyView {
    init(title: String, symbol: String, isSelected: Bool, isBold: Bool = false, symbolColor: Color? = nil, action: @escaping () -> Void) {
        self.init(title: title, symbol: symbol, isSelected: isSelected, isBold: isBold, symbolColor: symbolColor,
                  trailing: { EmptyView() }, action: action)
    }
}

/// A checkbox drawn the same way in every row. On the backdrop, white.
struct CheckBox: View {
    let isOn: Bool
    let help: String
    let toggle: () -> Void
    @Environment(\.isOnBackdrop) private var isOnBackdrop

    var body: some View {
        Button(action: toggle) {
            Image(systemName: isOn ? "checkmark.square.fill" : "square")
                .font(.system(size: 16, weight: isOnBackdrop ? .medium : .regular))
                .foregroundStyle(isOnBackdrop ? (isOn ? Theme.onBackdrop : Theme.onBackdropSecondary)
                                              : (isOn ? Theme.textPrimary : Theme.textTertiary))
                .frame(width: 32, height: 32)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
        .accessibilityValue(isOn ? "checked" : "unchecked")
    }
}

/// The solid panel a part's lists and pages sit on, floating on the backdrop with rounded corners. It follows the Mac's
/// light or dark, and what's on it keeps `Theme`'s usual colours.
struct Panel<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: FrameMetrics.panelRadius, style: .continuous)
        content()
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Theme.surface)
            .clipShape(shape)
            .overlay(shape.strokeBorder(.white.opacity(0.12)))
            // The shadow is the panel's shape's alone, so what scrolls on the panel doesn't redraw it.
            .background(shape.fill(Theme.surface).shadow(color: .black.opacity(0.3), radius: 14, y: 6))
    }
}

/// A message across the top of a panel: an error, an offline note, a sign-in request. On the backdrop, a darker strip
/// as `BackdropNote` is, its symbol in the caution colour and its words white.
struct Banner: View {
    let text: String
    var symbol = "exclamationmark.triangle"
    var actionTitle: String?
    var action: (() -> Void)?
    var onDismiss: (() -> Void)?
    @Environment(\.isOnBackdrop) private var isOnBackdrop

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(isOnBackdrop ? .body.weight(.semibold) : nil)
                .foregroundStyle(isOnBackdrop ? Theme.onBackdropCaution : Theme.danger)
            Text(text)
                .font(.pm(12.5))
                .foregroundStyle(isOnBackdrop ? Theme.onBackdrop : Theme.textPrimary)
                .lineLimit(2)
                .textSelection(.enabled)
            Spacer()
            if let actionTitle, let action {
                if isOnBackdrop {
                    Button(actionTitle, action: action).buttonStyle(PillButtonStyle(compact: true))
                } else {
                    Button(actionTitle, action: action).buttonStyle(.link).font(.pm(12.5, .medium))
                }
            }
            if let onDismiss {
                IconButton(symbol: "xmark", help: "Dismiss", size: 24, iconSize: 10, action: onDismiss)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background { ground }
    }

    @ViewBuilder private var ground: some View {
        if isOnBackdrop {
            let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
            shape.fill(.black.opacity(0.24))
            shape.strokeBorder(.white.opacity(0.1))
        } else {
            Theme.danger.opacity(0.08)
        }
    }
}

/// Mouse-over tracking that also works inside buttons (onHover misses it in some nested layouts).
extension View {
    func hoverHighlight(_ hovering: Binding<Bool>) -> some View {
        onHover { hovering.wrappedValue = $0 }
    }
}

/// A pointer-shaped hand over links and clickable rows.
extension View {
    func pointingHand() -> some View {
        onHover { inside in
            if inside { NSCursor.pointingHand.push() } else { NSCursor.pop() }
        }
    }

    /// The pointing hand while the mouse is over a link inside an AppKit view (and, for a view of text alone, the text
    /// cursor over the rest). The view's own cursor doesn't last in a SwiftUI window, so SwiftUI is told too.
    @ViewBuilder func linkCursor(_ isOverLink: Bool, overText: Bool = false) -> some View {
        if #available(macOS 15.0, *) {
            pointerStyle(isOverLink ? .link : overText ? .horizontalText : nil)
        } else {
            self
        }
    }

    /// The text cursor over a place to type, before it's clicked into as well as after (a text field only shows it
    /// itself once it's being edited).
    @ViewBuilder func textCursor() -> some View {
        if #available(macOS 15.0, *) {
            pointerStyle(.horizontalText)
        } else {
            onHover { inside in
                if inside { NSCursor.iBeam.push() } else { NSCursor.pop() }
            }
        }
    }

    /// The ordinary arrow, over something clickable inside a place to type (an address's chip, say).
    @ViewBuilder func arrowCursor() -> some View {
        if #available(macOS 15.0, *) {
            pointerStyle(.default)
        } else {
            self
        }
    }
}
