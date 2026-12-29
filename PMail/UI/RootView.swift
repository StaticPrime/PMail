import AppKit
import PMailKit
import SwiftUI

/// Everything in the main window: the part showing in its frame (the sidebar panel, the header and the part's panel,
/// over the part's deep backdrop), or the welcome page before any account is added; compose windows docked at the
/// bottom right and notes at the bottom left.
struct RootView: View {
    @Bindable var app: AppModel
    let chrome: WindowChrome

    private var backdrop: Backdrop { app.current == nil ? .mail : app.module.backdrop }

    var body: some View {
        let floor = backdrop.colors.bottom
        Group {
            if let session = app.current {
                module(for: session)
                    .id(session.id)
                    .onChange(of: app.sync?.totalUnread ?? session.mail.unreadInbox, initial: true) { _, unread in
                        // Unread mail in every account's inbox.
                        NSApp.dockTile.badgeLabel = unread > 0 ? (unread > 999 ? "999+" : "\(unread)") : nil
                    }
            } else {
                WelcomeView(app: app)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // The band along the top moves the window wherever nothing in it takes the click, as a title bar does.
        .background(alignment: .top) { WindowDragArea().frame(height: FrameMetrics.panelTop) }
        .background { WindowBackdrop(backdrop: backdrop) }
        // The window's own colour, seen for a moment as it grows, goes with the backdrop's.
        .onChange(of: floor, initial: true) { chrome.window?.backgroundColor = NSColor(floor) }
        .ignoresSafeArea(.container, edges: .top)
        .environment(\.windowIsFullScreen, chrome.isFullScreen)
        .overlay(alignment: .bottomTrailing) { ComposeDock(app: app) }
        .overlay(alignment: .bottomLeading) { ToastView(app: app) }
        .sheet(item: $app.sheet) { sheet in sheetContent(sheet) }
        .onChange(of: app.accounts.currentID) { app.current?.activate() }
    }

    @ViewBuilder
    private func module(for session: AccountSession) -> some View {
        switch app.module {
        case .mail: MailScreen(app: app, session: session, mail: session.mail)
        case .calendar: CalendarScreen(app: app, session: session, model: session.calendar)
        case .contacts: ContactsScreen(app: app, session: session, model: session.contacts)
        }
    }

    @ViewBuilder
    private func sheetContent(_ sheet: AppModel.Sheet) -> some View {
        switch sheet {
        case let .addAccount(kind):
            AddAccountView(app: app, initialKind: kind)
        case let .accountSettings(id):
            if let session = app.accounts.session(for: id) { AccountSettingsView(app: app, account: session.account) }
        case let .eventEditor(draft):
            if let session = app.current { EventEditor(app: app, model: session.calendar, contacts: session.contacts, draft: draft) }
        case let .contactEditor(contact):
            if let session = app.current { ContactEditor(app: app, model: session.contacts, contact: contact) }
        case let .addPeople(account, people):
            // One person in the contact editor, filled in; several in a list.
            if let session = app.accounts.sessions[account] {
                if people.count == 1, let person = people.first {
                    ContactEditor(app: app, model: session.contacts, contact: ContactsViewModel.newContact(for: person))
                } else {
                    AddPeopleSheet(model: session.contacts, people: people)
                }
            }
        case let .subscribeToCalendar(kind):
            if let session = app.current { SubscribeCalendarSheet(app: app, model: session.calendar, kind: kind) }
        case let .importEvents(file):
            if let session = app.current { ImportEventsSheet(app: app, model: session.calendar, file: file) }
        case .shortcuts:
            ShortcutsView()
        case let .chooseSender(message):
            SenderQuestion(app: app, message: message)
        case .healthyPaws:
            HealthyPawsQuestion(app: app)
        }
    }
}

/// The header's search field, frosted on the backdrop: the part's prompt in white at 0.88 (4.7:1 or better on every
/// backdrop, focused or not), white words as they're typed. `compact`, short of room: a frosted magnifier until it's clicked
/// (or ⌘F or / asks for it), then the field until it's left empty.
struct SearchField: View {
    @Bindable var app: AppModel
    var compact = false
    @FocusState private var focused: Bool
    /// Opened from the magnifier, and not yet left.
    @State private var opened = false

    /// The narrowest the field is drawn, room for the prompt.
    static let narrowest: CGFloat = 140

    var body: some View {
        Group {
            if compact && !opened && !focused && app.searchText.isEmpty {
                FrostedIconButton(symbol: "magnifyingglass", help: app.module.searchPrompt) { open() }
            } else {
                field
                    .frame(minWidth: compact ? Self.narrowest : nil)
            }
        }
        .onChange(of: app.searchFocusRequest) { open() }
        .onChange(of: focused) { _, now in if !now { opened = false } }
        .onChange(of: app.searchText) { _, text in
            // Calendars and contacts filter as you type; mail searches the server when you press Return.
            if text.isEmpty, app.module == .mail { app.clearMailSearch() }
        }
    }

    private var field: some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        return HStack(spacing: 6) {
            Button(action: submit) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.onBackdropSecondary)
                    .frame(width: 20, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Search")
            .accessibilityLabel("Search")
            TextField("", text: $app.searchText)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .foregroundStyle(Theme.onBackdrop)
                .focused($focused)
                .onSubmit(submit)
                .onKeyPress(.escape) {
                    clear()
                    focused = false
                    return .handled
                }
                // The prompt, drawn here so it reads on the frosting (a plain field's own is too faint there).
                .background(alignment: .leading) {
                    if app.searchText.isEmpty {
                        Text(app.module.searchPrompt)
                            .font(.system(size: 13))
                            .foregroundStyle(Theme.onBackdropSecondary)
                            .lineLimit(1)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
                .accessibilityLabel(app.module.searchPrompt)
                .onAppear {
                    // Opened from the magnifier: the keyboard goes to it once it's there.
                    if opened { DispatchQueue.main.async { focused = true } }
                }
            if !app.searchText.isEmpty {
                Button(action: clear) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.onBackdropSecondary)
                        .frame(width: 20, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Clear search")
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.leading, 8)
        .padding(.trailing, 6)
        .frame(height: 34)
        .background {
            shape.fill(.white.opacity(focused ? 0.12 : 0.1))
            shape.strokeBorder(.white.opacity(focused ? 0.5 : 0.22), lineWidth: focused ? 1.5 : 1)
        }
        .contentShape(shape)
        .textCursor()
    }

    /// Gives the field the keyboard, opening it first if it's folded.
    private func open() {
        if compact, !focused, app.searchText.isEmpty, !opened {
            opened = true
        } else {
            focused = true
        }
    }

    private func submit() {
        if app.module == .mail { app.searchMail(app.searchText) }
        if app.module == .calendar, !app.searchText.isEmpty { app.current?.calendar.mode = .schedule }
    }

    private func clear() {
        app.searchText = ""
        if app.module == .mail { app.clearMailSearch() }
    }
}

/// The account's picture at the header's end, on a frosted ring, which opens the account switcher.
struct AccountButton: View {
    @Bindable var app: AppModel
    @State private var showsMenu = false
    @State private var hovering = false

    var body: some View {
        if let account = app.current?.account {
            Button { showsMenu.toggle() } label: {
                AccountAvatar(account: account, size: 30)
                    .padding(3)
                    .background {
                        Circle().fill(.white.opacity(hovering || showsMenu ? 0.22 : 0.1))
                        Circle().strokeBorder(.white.opacity(0.22))
                    }
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .onHover { hovering = $0 }
            .help("\(account.name)\n\(account.email)")
            .accessibilityLabel("Account: \(account.email)")
            .popover(isPresented: $showsMenu, arrowEdge: .bottom) {
                AccountMenu(app: app) { showsMenu = false }
            }
            .onChange(of: app.accountMenuRequest) { showsMenu = true }
        }
    }
}

/// The first thing someone sees with no accounts: on Mail's backdrop, the pug on its disc, a welcome, and the ways to add
/// an account on a card.
struct WelcomeView: View {
    let app: AppModel

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                WindowButtons(app: app)
            }
            .padding(.horizontal, FrameMetrics.edge)
            .frame(height: FrameMetrics.headerHeight)
            .padding(.top, FrameMetrics.headerTop)
            UpdateBannerView(banner: UpdateController.shared.banner)
            GeometryReader { proxy in
                ScrollView {
                    VStack(spacing: 0) {
                        PugDisc(size: 196)
                            .padding(.bottom, 26)
                        Text("Welcome to PMail")
                            .font(.system(size: 46, weight: .bold, design: .rounded))
                            .foregroundStyle(Theme.onBackdrop)
                            .multilineTextAlignment(.center)
                            .accessibilityAddTraits(.isHeader)
                        Text("Your mail, calendar and contacts together. Add an account to get started.")
                            .font(.system(size: 15))
                            .foregroundStyle(Theme.onBackdropSecondary)
                            .multilineTextAlignment(.center)
                            .padding(.top, 8)
                        ProviderGrid(app: app) { kind in app.sheet = .addAccount(kind) }
                            .padding(18)
                            .backdropCard()
                            .frame(maxWidth: 600)
                            .padding(.top, 30)
                    }
                    .padding(.horizontal, 40)
                    .padding(.bottom, 40)
                    .frame(maxWidth: .infinity, minHeight: proxy.size.height)
                }
                .scrollIndicators(.automatic)
            }
        }
        .onBackdrop()
    }
}

/// The note along the bottom left of the part's panel ("Conversation archived. Undo"), dark whatever's under it: white
/// words on it at 17:1, and its action as a frosted pill.
struct ToastView: View {
    let app: AppModel

    var body: some View {
        if let toast = app.toast {
            let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
            HStack(spacing: 16) {
                Text(toast.text)
                    .font(.pm(13, .medium))
                    .foregroundStyle(Theme.onToast)
                    .lineLimit(3)
                if let title = toast.actionTitle, let action = toast.action {
                    Button(title) {
                        action()
                        if app.toast?.id == toast.id { app.dismissToast() }
                    }
                    .buttonStyle(PillButtonStyle(compact: true))
                }
                Button { app.dismissToast() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Theme.onToast.opacity(0.88))
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Dismiss")
                .accessibilityLabel("Dismiss")
            }
            .padding(.leading, 18)
            .padding(.trailing, 10)
            .padding(.vertical, 8)
            .frame(minHeight: 48)
            .background {
                shape.fill(Theme.toast)
                shape.strokeBorder(.white.opacity(0.14))
            }
            .shadow(color: .black.opacity(0.3), radius: 12, y: 5)
            .onBackdrop()
            .padding(.leading, leading)
            .padding(.bottom, 24)
            .frame(maxWidth: leading + 560, alignment: .leading)
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .id(toast.id)
            .accessibilityElement(children: .contain)
        }
    }

    /// Over the part's panel, clear of the sidebar panel.
    private var leading: CGFloat {
        guard app.current != nil else { return 24 }
        let sidebar = app.isSidebarExpanded ? FrameMetrics.sidebarWidth : FrameMetrics.railWidth
        return FrameMetrics.edge * 2 + sidebar + 16
    }
}

/// Empty space along the top of the window that moves it, and double-clicks the way the title bar does.
struct WindowDragArea: NSViewRepresentable {
    final class DragView: NSView {
        override var mouseDownCanMoveWindow: Bool { true }

        override func mouseDown(with event: NSEvent) {
            if event.clickCount == 2 {
                let action = UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick") ?? "Maximize"
                if action == "Minimize" { window?.performMiniaturize(nil) } else if action != "None" { window?.performZoom(nil) }
                return
            }
            window?.performDrag(with: event)
        }
    }

    func makeNSView(context: Context) -> DragView { DragView() }
    func updateNSView(_ nsView: DragView, context: Context) {}
}
