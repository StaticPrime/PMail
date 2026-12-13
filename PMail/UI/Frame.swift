import AppKit
import PMailKit
import SwiftUI

// PMail's window, drawn as GuardDog's, TidyPaws' and HealthyPaws' are: the part's deep backdrop behind everything, a
// floating dark sidebar panel down the left with PMail's name, the way between Mail, Calendar and Contacts and the
// part's own sidebar, the part's header across the top of the rest, and a solid panel under it for the part. The title
// bar is hidden and there's no toolbar.

/// Whether a view sits on the deep backdrop (the sidebar panel, the header, cards on the backdrop) rather than on a
/// surface panel, so the shared controls draw the version that reads there.
extension EnvironmentValues {
    @Entry var isOnBackdrop = false
    /// Whether the window is full screen, where its own buttons are hidden and the sidebar panel can rise to the top.
    @Entry var windowIsFullScreen = false
}

extension View {
    /// Marks a view as sitting on the deep backdrop: white words, and the dark look whatever the Mac's own.
    func onBackdrop() -> some View {
        environment(\.isOnBackdrop, true).environment(\.colorScheme, .dark)
    }
}

extension AppModel.Module {
    /// The deep gradient each part of the app sits on.
    var backdrop: Backdrop {
        switch self {
        case .mail: .mail
        case .calendar: .calendar
        case .contacts: .contacts
        }
    }
}

/// Where the window's panels sit: from its edges, from one another, and from its header.
enum FrameMetrics {
    /// From the window's left, right and bottom edges, and between the sidebar panel and the part's column.
    static let edge: CGFloat = 10
    /// The sidebar panel's top: below the window's close, minimize and zoom buttons.
    static let sidebarTop: CGFloat = 40
    /// The header's top, in the title bar's band (its controls still take clicks there), and its height.
    static let headerTop: CGFloat = 12
    static let headerHeight: CGFloat = 50
    /// The top of the panel a part sits on: under the header.
    static let panelTop: CGFloat = headerTop + headerHeight + 8
    /// The sidebar panel's width, and the rail's while it's collapsed. The part's own sidebar is given the same.
    static let sidebarWidth: CGFloat = 256
    static let railWidth: CGFloat = 80
    /// The corners of the sidebar panel and of the part's panel.
    static let sidebarRadius: CGFloat = 20
    static let panelRadius: CGFloat = 16
}

/// One part of the app (Mail, Calendar or Contacts) in the window's frame: its sidebar in the floating sidebar panel,
/// under PMail's name and the way between the parts; its title and controls in the header on the backdrop; and its
/// content on a solid surface panel.
struct ModuleFrame<Sidebar: View, Controls: View, Content: View>: View {
    let app: AppModel
    /// The page's title in the header: the folder, the dates showing, the group of contacts.
    let title: String
    /// Given the sidebar panel's width (`FrameMetrics.sidebarWidth`, or `railWidth` collapsed) and drawn on the backdrop.
    @ViewBuilder var sidebar: () -> Sidebar
    /// The page's own controls in the header, beside its title (on the backdrop).
    @ViewBuilder var controls: () -> Controls
    /// On the surface panel, in `Theme`'s usual colours.
    @ViewBuilder var content: () -> Content

    var body: some View {
        HStack(spacing: FrameMetrics.edge) {
            SidebarPanel(app: app) { sidebar() }
            VStack(spacing: 0) {
                WindowHeader(app: app, title: title) { controls() }
                UpdateBannerView(banner: UpdateController.shared.banner, backdrop: app.module.backdrop)
                Panel { content() }
            }
        }
        .padding([.leading, .trailing, .bottom], FrameMetrics.edge)
    }
}

extension ModuleFrame where Controls == EmptyView {
    init(app: AppModel, title: String, @ViewBuilder sidebar: @escaping () -> Sidebar, @ViewBuilder content: @escaping () -> Content) {
        self.init(app: app, title: title, sidebar: sidebar, controls: { EmptyView() }, content: content)
    }
}

// MARK: - The sidebar panel

/// The floating dark panel down the window's left: PMail's name, the way between the parts, and the part's own sidebar.
/// Collapsed, a narrow rail of icon tiles.
private struct SidebarPanel<Content: View>: View {
    let app: AppModel
    @ViewBuilder var content: () -> Content
    @Environment(\.windowIsFullScreen) private var isFullScreen

    var body: some View {
        let expanded = app.isSidebarExpanded
        let width = expanded ? FrameMetrics.sidebarWidth : FrameMetrics.railWidth
        let shape = RoundedRectangle(cornerRadius: FrameMetrics.sidebarRadius, style: .continuous)
        VStack(alignment: .leading, spacing: 0) {
            if expanded {
                SidebarTitle()
            }
            ModuleSwitcher(app: app, expanded: expanded)
            Rectangle()
                .fill(.white.opacity(0.12))
                .frame(height: 1)
                .padding(.horizontal, expanded ? 16 : 18)
                .padding(.top, 10)
                .padding(.bottom, 12)
                .accessibilityHidden(true)
            content()
                .frame(width: width)
                .frame(maxHeight: .infinity, alignment: .top)
        }
        .frame(width: width)
        .frame(maxHeight: .infinity, alignment: .top)
        .background {
            // Dark whatever the Mac's look, as TidyPaws' is: white words on it read at 8.6:1 or better.
            shape.fill(.black.opacity(0.2))
            shape.strokeBorder(.white.opacity(0.1))
        }
        .clipShape(shape)
        .onBackdrop()
        // Below the window's own buttons, which stay clear of it.
        .padding(.top, isFullScreen ? FrameMetrics.edge : FrameMetrics.sidebarTop)
    }
}

/// PMail's name at the top of the sidebar, big and rounded, as large as fits.
private struct SidebarTitle: View {
    var body: some View {
        Text("PMail")
            .font(.system(size: 46, weight: .bold, design: .rounded))
            .foregroundStyle(Theme.onBackdrop)
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 12)
            .accessibilityAddTraits(.isHeader)
    }
}

/// The way between Mail, Calendar and Contacts: a row for each with its frosted icon, the one showing lit, and the
/// inbox's unread mail on Mail's in a white capsule. On the rail, the icons alone.
private struct ModuleSwitcher: View {
    let app: AppModel
    let expanded: Bool

    var body: some View {
        VStack(spacing: expanded ? 4 : 8) {
            ForEach(AppModel.Module.allCases) { module in
                ModuleRow(module: module, isSelected: app.module == module, expanded: expanded,
                          badge: module == .mail ? app.current?.mail.unreadInbox ?? 0 : 0) {
                    app.show(module)
                }
            }
        }
        .padding(.horizontal, expanded ? 10 : 0)
        .padding(.top, expanded ? 0 : 12)
        .frame(maxWidth: .infinity)
    }
}

private struct ModuleRow: View {
    let module: AppModel.Module
    let isSelected: Bool
    let expanded: Bool
    let badge: Int
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        Button(action: action) {
            Group {
                if expanded {
                    HStack(spacing: 11) {
                        SectionIcon(symbol: module.symbol, selected: isSelected, size: 30)
                        Text(module.title)
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(Theme.onBackdrop)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        if badge > 0 { BadgeCapsule(count: badge) }
                    }
                    .padding(6)
                } else {
                    SectionIcon(symbol: module.symbol, selected: isSelected, size: 34)
                        .padding(7)
                        .overlay(alignment: .topTrailing) {
                            if badge > 0 { BadgeCapsule(count: badge, small: true).offset(x: 4, y: -2) }
                        }
                        // On the rail the part's name shows only as a tip.
                        .help(module.title)
                }
            }
            .background {
                // White on the lit row reads at 6:1 or better on every backdrop.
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
        .onHover { hovering = $0 }
        .accessibilityLabel(badge > 0 ? "\(module.title), \(badge) unread" : module.title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// A count in a white capsule, as the sidebar's rows show what's waiting: PMail's ink on white (17:1).
private struct BadgeCapsule: View {
    let count: Int
    var small = false

    var body: some View {
        Text(count > 999 ? "999+" : count.formatted())
            .font(.system(size: small ? 10 : 11.5, weight: .bold))
            .monospacedDigit()
            .lineLimit(1)
            .fixedSize()
            .foregroundStyle(Theme.pawInk)
            .padding(.horizontal, small ? 5 : 7)
            .padding(.vertical, small ? 1.5 : 2.5)
            .background(Capsule().fill(.white).shadow(color: .black.opacity(small ? 0.3 : 0), radius: 2, y: 1))
            .accessibilityHidden(true)
    }
}

// MARK: - The header

/// The header across the top of the part's column, on the backdrop: the sidebar's button, the page's title big and
/// rounded, the part's controls, then search, Keyboard Shortcuts, Settings and the account's picture. Empty space in it
/// moves the window, as a title bar does. Short of room, Keyboard Shortcuts goes first (it's in the Help menu too), then
/// search folds to a button that opens the field; it never makes the window's frame wider than the window.
private struct WindowHeader<Controls: View>: View {
    let app: AppModel
    let title: String
    @ViewBuilder var controls: () -> Controls
    @State private var width: CGFloat = 0
    @State private var controlsWidth: CGFloat = 0

    /// What the header holds besides the title and the part's controls, with the gaps between: the sidebar's button,
    /// the narrowest search field, Settings and the account's picture (and Keyboard Shortcuts, `shortcuts` more).
    private static var others: CGFloat { 34 + 10 + 10 + 12 + 10 + SearchField.narrowest + 10 + 34 + 10 + 36 }
    private static var shortcuts: CGFloat { 34 + 8 }

    var body: some View {
        let fit = fit
        HStack(spacing: 10) {
            HStack(spacing: 10) {
                FrostedIconButton(symbol: "sidebar.left", help: app.isSidebarExpanded ? "Hide the sidebar" : "Show the sidebar") {
                    withAnimation(.easeInOut(duration: 0.2)) { app.isSidebarExpanded.toggle() }
                }
                PageTitle(title, size: 30)
                    .layoutPriority(1)
                if Controls.self != EmptyView.self {
                    controls()
                        .fixedSize()
                        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { controlsWidth = $0 }
                }
                Spacer(minLength: 12)
                SearchField(app: app, compact: fit == .compact)
                    .frame(minWidth: fit == .compact ? nil : SearchField.narrowest, maxWidth: fit == .compact ? nil : 280)
                HStack(spacing: 8) {
                    if fit == .roomy {
                        FrostedIconButton(symbol: "keyboard", help: "Keyboard shortcuts") { app.sheet = .shortcuts }
                    }
                    SettingsButton()
                }
            }
            .onBackdrop()
            // Not marked as on the backdrop: the account menu it opens is drawn in the Mac's own light or dark.
            AccountButton(app: app)
        }
        .frame(height: FrameMetrics.headerHeight)
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .padding(.top, FrameMetrics.headerTop)
        .padding(.bottom, FrameMetrics.panelTop - FrameMetrics.headerTop - FrameMetrics.headerHeight)
        .background(WindowDragArea())
    }

    private enum Fit { case roomy, noShortcuts, compact }

    /// Whether everything fits beside the title (as wide as it is, up to the room a long date needs), without Keyboard
    /// Shortcuts, or only with search folded.
    private var fit: Fit {
        guard width > 0 else { return .roomy }
        let room = width - controlsWidth - (Controls.self == EmptyView.self ? 0 : 10) - Self.others
        let title = min(PageTitle.width(of: title, size: 30), 200)
        if room >= title + Self.shortcuts { return .roomy }
        if room >= title { return .noShortcuts }
        return .compact
    }
}

/// Keyboard Shortcuts and Settings, as frosted buttons on the welcome page.
struct WindowButtons: View {
    let app: AppModel

    var body: some View {
        HStack(spacing: 8) {
            FrostedIconButton(symbol: "keyboard", help: "Keyboard shortcuts") { app.sheet = .shortcuts }
            SettingsButton()
        }
    }
}

/// Settings, as a frosted button on the backdrop.
private struct SettingsButton: View {
    var body: some View {
        FrostedIconButton(symbol: "gearshape", help: "Settings") {
            (NSApp.delegate as? AppDelegate)?.showSettings(nil)
        }
    }
}

extension PageTitle {
    /// How wide a title is at a size, unscaled.
    static func width(of text: String, size: CGFloat) -> CGFloat {
        let bold = NSFont.systemFont(ofSize: size, weight: .bold)
        let font = bold.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: size) } ?? bold
        return ceil((text as NSString).size(withAttributes: [.font: font]).width)
    }
}

// MARK: - The backdrop

/// The window's backdrop: the part's deep gradient, crossfading to the next part's colour (at once with Reduce Motion).
/// Parts of one colour share one backdrop: two of the same fading past each other would flash.
struct WindowBackdrop: View {
    let backdrop: Backdrop
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let colors = backdrop.colors
        ZStack {
            // The part's darkest, under the crossfade.
            colors.bottom
            SceneBackdrop(backdrop)
                .id([colors.top, colors.bottom])
                .transition(.opacity)
        }
        .ignoresSafeArea()
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.4), value: [colors.top, colors.bottom])
        .accessibilityHidden(true)
    }
}
