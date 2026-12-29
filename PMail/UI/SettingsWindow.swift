import AppKit
import PMailKit
import SwiftUI

/// PMail ▸ Settings, in panes along a toolbar so none grows taller than the screen: General (new mail, the keyboard,
/// updates), Mail (Undo Send, inbox categories), Calendar (each calendar's settings), Junk Mail
/// (junk and blocked senders' mail), Privacy (remote content), Integrations (HealthyPaws), Accounts (each account's settings, blocked senders and
/// sender categories) and Signing In.
final class SettingsWindowController: NSWindowController {
    private static var shared: SettingsWindowController?

    enum Pane: Int, CaseIterable {
        case general, mail, calendar, junk, privacy, integrations, accounts, signingIn

        var title: String {
            switch self {
            case .general: "General"
            case .mail: "Mail"
            case .calendar: "Calendar"
            case .junk: "Junk Mail"
            case .privacy: "Privacy"
            case .integrations: "Integrations"
            case .accounts: "Accounts"
            case .signingIn: "Signing In"
            }
        }

        var symbol: String {
            switch self {
            case .general: "gearshape"
            case .mail: "envelope"
            case .calendar: "calendar"
            case .junk: "xmark.bin"
            case .privacy: "hand.raised"
            case .integrations: "puzzlepiece.extension"
            case .accounts: "person.crop.circle"
            case .signingIn: "key"
            }
        }

        @MainActor func view(_ app: AppModel) -> AnyView {
            switch self {
            case .general: AnyView(GeneralSettings(app: app))
            case .mail: AnyView(MailSettings(app: app))
            case .calendar: AnyView(CalendarSettingsPane(app: app))
            case .junk: AnyView(JunkMailSettingsPane(app: app))
            case .privacy: AnyView(PrivacySettingsPane())
            case .integrations: AnyView(IntegrationsSettingsPane())
            case .accounts: AnyView(AccountSettings(app: app))
            case .signingIn: AnyView(SigningInSettings(app: app))
            }
        }
    }

    private let tabs = NSTabViewController()

    static func show(_ app: AppModel, pane: Pane? = nil) {
        let controller = shared ?? SettingsWindowController(app: app)
        shared = controller
        if let pane { controller.tabs.selectedTabViewItemIndex = pane.rawValue }
        if controller.window?.isVisible != true { controller.window?.center() }
        controller.showWindow(nil)
        controller.window?.makeKeyAndOrderFront(nil)
    }

    private init(app: AppModel) {
        tabs.tabStyle = .toolbar
        for pane in Pane.allCases {
            let host = NSHostingController(rootView: pane.view(app))
            // Each pane sizes the window to fit it, and follows it as it grows (someone blocked while it's open).
            host.sizingOptions = .preferredContentSize
            host.title = pane.title
            let item = NSTabViewItem(viewController: host)
            item.label = pane.title
            item.image = NSImage(systemSymbolName: pane.symbol, accessibilityDescription: pane.title)
            tabs.addTabViewItem(item)
        }
        let window = NSWindow(contentViewController: tabs)
        window.styleMask = [.titled, .closable]
        window.toolbarStyle = .preference
        window.identifier = NSUserInterfaceItemIdentifier("PMailSettings")
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        super.init(window: window)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
}

extension View {
    /// A settings pane: grouped sections at a fixed width, as tall as they need up to what fits on the screen, and
    /// scrolling past that. The window follows the pane's height as it changes.
    func settingsPane() -> some View {
        SettingsPaneHeight { formStyle(.grouped).frame(width: 520) }
    }
}

/// Sizes a settings pane to its content's height, up to `tallest`, in one pass: a short pane gets a window that fits
/// it exactly, and a tall one a window that stays on the screen, with its sections scrolling inside.
private struct SettingsPaneHeight: Layout {
    /// The tallest a pane gets: what fits on the screen below the window's title and toolbar, and no taller than a
    /// settings window usually is.
    static var tallest: CGFloat { min(720, max(360, (NSScreen.main?.visibleFrame.height ?? 900) - 160)) }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let pane = subviews.first else { return .zero }
        let content = pane.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
        return CGSize(width: proposal.width ?? content.width, height: min(content.height, Self.tallest))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}

/// General: new mail, the keyboard, and updates.
private struct GeneralSettings: View {
    let app: AppModel
    @AppStorage("NotifyNewMail") private var notifyNewMail = true
    @AppStorage("CheckMinutes") private var checkMinutes = 2
    @AppStorage("SingleKeyShortcuts") private var singleKeys = true
    /// Kept where the update check reads it: PMail's own settings, or the sample accounts' in sample runs.
    @AppStorage(UpdateController.automaticUpdatesKey, store: UpdateController.shared.defaults) private var automaticUpdates = true

    var body: some View {
        Form {
            BackdropColorSettings()
            Section("New mail") {
                Toggle("Show a notification when new mail arrives", isOn: $notifyNewMail)
                Picker("Check for new mail", selection: $checkMinutes) {
                    Text("Every minute").tag(1)
                    Text("Every 2 minutes").tag(2)
                    Text("Every 5 minutes").tag(5)
                    Text("Every 15 minutes").tag(15)
                }
            }
            Section("Keyboard") {
                Toggle(isOn: $singleKeys) {
                    Text("Single-key shortcuts")
                    Text("C to compose, E to archive, J and K to move…")
                }
                Button("Show All Shortcuts") { app.sheet = .shortcuts }
            }
            Section {
                updates
            } header: {
                Text("Updates")
            } footer: {
                Text(AboutView.version)
                    .font(.pm(11.5))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .settingsPane()
    }

    /// Automatic Updates, or what keeps this copy up to date instead.
    @ViewBuilder private var updates: some View {
        switch UpdateController.shared.capability {
        case .appStore:
            Text("The App Store keeps PMail up to date.").foregroundStyle(.secondary)
        case let .none(reason):
            automaticToggle
            Text(reason).font(.pm(11.5)).foregroundStyle(.secondary)
        case .updatesItself:
            automaticToggle
        }
    }

    private var automaticToggle: some View {
        Toggle("Automatic Updates", isOn: $automaticUpdates)
    }
}

/// Mail: Undo Send, adding the people written to to contacts, the combined inbox and who new messages are from while it's
/// on, and sorting inboxes into categories.
private struct MailSettings: View {
    let app: AppModel
    @AppStorage(UndoSend.key) private var undoSeconds = UndoSend.standard
    @AppStorage(ContactsViewModel.addsPeopleKey) private var addsPeople = true
    @AppStorage("SortInboxCategories") private var sortsCategories = true

    var body: some View {
        Form {
            Section("Sending") {
                Picker("Undo Send", selection: $undoSeconds) {
                    ForEach(UndoSend.choices, id: \.self) { Text($0 == 1 ? "1 second" : "\($0) seconds").tag($0) }
                }
                Toggle("Add people I write to to Contacts", isOn: $addsPeople)
            }
            combinedInbox
            Section("Inbox categories") {
                Toggle("Sort the inbox into categories", isOn: Binding(get: { sortsCategories }, set: { on in
                    sortsCategories = on
                    for session in app.accounts.sessions.values { session.mail.categoriesSettingChanged() }
                }))
            }
        }
        .settingsPane()
    }

    /// The combined inbox's switch, and the account new messages go from while it's on: asked for each time, or one, which
    /// "Don't ask again" also sets.
    private var combinedInbox: some View {
        let list = app.allInboxes
        return Section {
            Toggle(isOn: Binding(get: { list.isEnabled }, set: { list.setEnabled($0) })) {
                Text("Show all inboxes together")
                Text("Adds All Inboxes to the top of the sidebar, with every account’s mail in one list.")
            }
            if list.isAvailable {
                Picker("Send new messages from", selection: Binding(get: { list.rememberedSender }, set: { list.rememberSender($0) })) {
                    Text("Ask every time").tag(UUID?.none)
                    ForEach(app.accounts.accounts) { account in Text(account.email).tag(Optional(account.id)) }
                }
            }
        } header: {
            Text("Combined inbox")
        } footer: {
            if list.isEnabled {
                Text(list.isAvailable ? "Replies always go from the account the message came to." : "All Inboxes appears once PMail has two accounts.")
                    .font(.pm(11.5))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

/// Accounts: everything about the account picked — the settings its account menu also offers (the name on sent mail,
/// the signature, its servers, signing in again, removing it), and its own blocked senders and senders put in a
/// category. Every account keeps its own; changing the picker shows another account's.
private struct AccountSettings: View {
    let app: AppModel
    @State private var accountID: UUID?
    /// The picked account as edited here, saved a moment after each change.
    @State private var draft: Account?
    @State private var saving: Task<Void, Never>?

    /// The account showing: the one picked (while it's still there), else the one in the window.
    private var account: UUID? {
        if let accountID, app.accounts.accounts.contains(where: { $0.id == accountID }) { return accountID }
        return app.accounts.currentID ?? app.accounts.accounts.first?.id
    }

    var body: some View {
        let mail = account.flatMap { app.accounts.session(for: $0) }?.mail
        Form {
            if app.accounts.accounts.isEmpty {
                Text("Add an account to see its settings here.").foregroundStyle(.secondary)
            } else {
                Section {
                    Picker("Account", selection: Binding(get: { account }, set: { accountID = $0 })) {
                        ForEach(app.accounts.accounts) { account in Text(account.email).tag(Optional(account.id)) }
                    }
                    if let draft { AccountHeader(account: draft).padding(.vertical, 4) }
                }
                if draft != nil {
                    AccountSettingsSections(app: app, account: Binding(get: { draft ?? Account(kind: .other, name: "", email: "") }, set: save))
                }
                blockedSection(mail)
                categoriesSection(mail)
            }
        }
        .settingsPane()
        .task(id: account) {
            saving?.cancel()
            draft = account.flatMap { id in app.accounts.accounts.first { $0.id == id } }
            await mail?.loadBlockedSenders()
            await mail?.loadSenderCategories()
        }
    }

    /// Keeps an edit and saves it once typing pauses.
    private func save(_ edited: Account) {
        draft = edited
        saving?.cancel()
        saving = Task {
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            app.accounts.update(edited)
        }
    }

    /// Senders blocked from Report spam, each with Unblock; hidden while no one is.
    @ViewBuilder private func blockedSection(_ mail: MailViewModel?) -> some View {
        let blocked = mail?.blockedSenders ?? []
        if !blocked.isEmpty {
            Section("Blocked senders") {
                ScrollView {
                    VStack(spacing: 6) {
                        ForEach(blocked) { sender in
                            HStack {
                                Text(sender.kind == .domain ? "Everything from \(sender.value)" : sender.value).textSelection(.enabled)
                                Spacer()
                                Button("Unblock") { mail?.unblock(sender) }
                            }
                        }
                    }
                }
                .frame(height: min(CGFloat(blocked.count) * 28, 168))
            }
        }
    }

    /// Senders put in an inbox category by hand, each with its category and Sort Automatically; hidden while there are
    /// none.
    @ViewBuilder private func categoriesSection(_ mail: MailViewModel?) -> some View {
        let choices = (mail?.senderCategories ?? [:]).sorted { $0.key < $1.key }
        if let mail, !choices.isEmpty {
            Section("Senders in categories") {
                ScrollView {
                    VStack(spacing: 6) {
                        ForEach(choices, id: \.key) { sender, category in
                            HStack {
                                Text(sender).textSelection(.enabled).lineLimit(1)
                                Spacer()
                                Picker("", selection: Binding(get: { category }, set: { mail.setCategory($0, forSender: sender) })) {
                                    ForEach(InboxCategory.allCases, id: \.self) { Text($0.name).tag($0) }
                                }
                                .labelsHidden()
                                .fixedSize()
                                Button("Sort Automatically") { mail.setCategory(nil, forSender: sender) }
                            }
                        }
                    }
                }
                .frame(height: min(CGFloat(choices.count) * 30, 180))
            }
        }
    }
}

/// Privacy: pictures and other content from the internet in messages. Loading them privately ahead of time, blocking
/// them, and hiding the IP address by sending them through the Tor client built into PMail or a proxy of the person's
/// own, so senders see its address instead of theirs. And whether event locations are looked up in Apple Maps.
private struct PrivacySettingsPane: View {
    @Bindable private var privacy = PrivacySettings.shared
    private var tor: BuiltInTor { BuiltInTor.shared }
    @State private var password = ""
    @State private var savingPassword: Task<Void, Never>?
    @State private var checking = false
    @State private var check: (passed: Bool, text: String)?

    var body: some View {
        Form {
            Section("Mail activity") {
                Toggle(isOn: $privacy.protectsMailActivity) {
                    Text("Protect mail activity")
                    Text("New mail’s pictures load in the background as it arrives, so senders can’t tell whether or when you read it.")
                }
                Toggle("Block all remote content", isOn: Binding(get: { !privacy.protectsMailActivity && privacy.blocksRemoteContent },
                                                               set: { privacy.blocksRemoteContent = $0 }))
                    .disabled(privacy.protectsMailActivity)
            }
            Section("Hide IP address") {
                Toggle("Hide my IP address from senders", isOn: $privacy.hidesIPAddress)
                if privacy.hidesIPAddress {
                    Picker("Through", selection: $privacy.ipRoute) {
                        Text("Tor, built into PMail").tag(PrivacySettings.IPRoute.tor)
                        Text("My own proxy").tag(PrivacySettings.IPRoute.proxy)
                    }
                }
                if privacy.hidesIPAddress, privacy.ipRoute == .tor {
                    torStatus
                } else if privacy.hidesIPAddress {
                    Picker("Type", selection: Binding(get: { privacy.proxy.kind }, set: changeKind)) {
                        ForEach(RemoteContentProxy.Kind.allCases, id: \.self) { Text($0.name).tag($0) }
                    }
                    TextField("Server", text: $privacy.proxy.host, prompt: Text("127.0.0.1"))
                    TextField("Port", value: $privacy.proxy.port, format: .number.grouping(.never), prompt: Text(String(privacy.proxy.kind.usualPort)))
                    TextField("User name", text: $privacy.proxy.username, prompt: Text("Optional"))
                    SecureField("Password", text: $password, prompt: Text("Optional"))
                        .onChange(of: password) { savePassword(after: .milliseconds(600)) }
                    HStack(spacing: 10) {
                        // The one thing to do once the proxy is filled in.
                        PawButton("Test Proxy", look: .blue, busy: checking, compact: true, action: test)
                            .disabled(checking || !privacy.proxy.isComplete)
                        if let check {
                            Image(systemName: check.passed ? "checkmark.circle.fill" : "exclamationmark.circle").foregroundStyle(check.passed ? .green : .orange)
                            Text(check.text).font(.pm(11.5)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
            Section("Event locations") {
                Toggle(isOn: $privacy.suggestsPlaces) {
                    Text("Suggest places from Apple Maps")
                    Text("As you type an event’s location, what you’ve typed goes to Apple to find matching places and addresses.")
                }
            }
            if !privacy.trustedImageSenders.isEmpty {
                Section("Senders whose pictures always show") {
                    ForEach(privacy.trustedImageSenders.sorted(), id: \.self) { sender in
                        HStack {
                            Text(sender).textSelection(.enabled).lineLimit(1)
                            Spacer()
                            Button("Remove") { privacy.trustedImageSenders.remove(sender) }
                        }
                    }
                }
            }
        }
        .settingsPane()
        .onAppear { password = privacy.proxyPassword }
        .onDisappear { savePassword(after: .zero) }
        .onChange(of: privacy.proxy) { check = nil }
    }

    /// How the built-in Tor is getting on.
    @ViewBuilder private var torStatus: some View {
        switch tor.state {
        case .off:
            EmptyView()
        case let .connecting(percent, _):
            VStack(alignment: .leading, spacing: 4) {
                ProgressView(value: Double(percent), total: 100)
                Text("Connecting to Tor…").font(.pm(11.5)).foregroundStyle(.secondary)
            }
        case .connected:
            HStack(spacing: 6) {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                Text("Connected to Tor")
            }
        case let .failed(reason):
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.circle").foregroundStyle(.orange)
                Text(reason).font(.pm(11.5)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Spacer()
                PawButton("Try Again", look: .blue, compact: true) { tor.retry() }
            }
        }
    }

    /// A new type of proxy, moving the port to that type's usual one if it was the old type's.
    private func changeKind(_ kind: RemoteContentProxy.Kind) {
        let old = privacy.proxy.kind
        privacy.proxy.kind = kind
        if privacy.proxy.port == old.usualPort { privacy.proxy.port = kind.usualPort }
    }

    /// Keeps the password once typing pauses.
    private func savePassword(after delay: Duration) {
        savingPassword?.cancel()
        let password = password
        savingPassword = Task {
            if delay > .zero { try? await Task.sleep(for: delay) }
            guard !Task.isCancelled else { return }
            privacy.setProxyPassword(password)
        }
    }

    /// Asks the proxy whether it's there, without loading anything from the internet.
    private func test() {
        checking = true
        check = nil
        let proxy = privacy.proxy
        let password = password
        Task {
            do {
                try await ProxyCheck.check(proxy, password: proxy.username.isEmpty ? nil : password)
                check = (true, "PMail reached the proxy.")
            } catch {
                check = (false, error.localizedDescription)
            }
            checking = false
        }
    }
}

/// Signing In: whether this copy can sign in to Google and Microsoft, and what the others use.
private struct SigningInSettings: View {
    let app: AppModel

    var body: some View {
        Form {
            Section("Signing in") {
                LabeledContent("Google") { status(app.oauth.google != nil, variable: "PMAIL_GOOGLE_CLIENT_ID") }
                LabeledContent("Microsoft") { status(app.oauth.microsoft != nil, variable: "PMAIL_MICROSOFT_CLIENT_ID") }
                LabeledContent("iCloud") { Text("App-specific password").foregroundStyle(.secondary) }
                LabeledContent("Other mail accounts") { Text("Password").foregroundStyle(.secondary) }
            }
        }
        .settingsPane()
    }

    /// Set up or not; what a copy built without it is missing is in the help.
    @ViewBuilder private func status(_ ready: Bool, variable: String) -> some View {
        let label = HStack(spacing: 6) {
            Image(systemName: ready ? "checkmark.circle.fill" : "exclamationmark.circle").foregroundStyle(ready ? .green : .orange)
            Text(ready ? "Set up" : "Not set up").foregroundStyle(.secondary)
        }
        if ready { label } else { label.help(variable) }
    }
}

/// Help ▸ Keyboard Shortcuts, as a sheet in the shared look: an icon tile and a rounded title across the top, and the
/// shortcuts in groups, each key on a key cap.
struct ShortcutsView: View {
    @Environment(\.dismiss) private var dismiss

    private struct ShortcutGroup {
        let name: String
        let symbol: String
        let palette: TilePalette
        let shortcuts: [(keys: String, action: String)]
    }

    private let groups: [ShortcutGroup] = [
        ShortcutGroup(name: "Anywhere", symbol: "command", palette: .violet, shortcuts: [
            ("⌘N", "New message"), ("⌥⌘N", "New event"), ("⌘1  ⌘2  ⌘3", "Mail, Calendar, Contacts"), ("⌘F or /", "Search"),
            ("⌃⌘1…9", "Switch account"), ("⌃⌘0", "All Inboxes, if it’s on"), ("⌃⌘S", "Hide or show the sidebar"), ("⇧⌘N", "Refresh"),
        ]),
        ShortcutGroup(name: "Mail", symbol: "envelope.fill", palette: .blue, shortcuts: [
            ("C", "Compose"), ("E", "Archive"), ("#", "Delete"), ("!", "Report spam"), ("S", "Star or unstar"), ("R", "Reply"),
            ("A", "Reply all"), ("F", "Forward"), ("J  K", "Older or newer conversation"), ("U", "Back to the list"),
            ("⇧I  ⇧U", "Mark read or unread"), ("⌘Return", "Send"),
        ]),
        ShortcutGroup(name: "Calendar", symbol: "calendar", palette: .coral, shortcuts: [
            ("C", "Create an event"), ("D  W  M  A", "Day, week, month or schedule"), ("T", "Today"), ("J  K", "Next or previous"),
        ]),
        ShortcutGroup(name: "Writing", symbol: "pencil", palette: .amber, shortcuts: [
            ("⌘B  ⌘I  ⌘U", "Bold, italic, underline"), ("⌘K", "Insert link"),
        ]),
    ]

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                IconTile(symbol: "keyboard", palette: .blue, size: 42)
                Text("Keyboard shortcuts")
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                IconButton(symbol: "xmark", help: "Close") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            .padding(.leading, 24)
            .padding(.trailing, 16)
            .padding(.top, 18)
            .padding(.bottom, 16)
            ScrollView {
                // Two columns, each as tall as its own groups.
                HStack(alignment: .top, spacing: 16) {
                    VStack(spacing: 16) {
                        card(groups[0])
                        card(groups[2])
                    }
                    VStack(spacing: 16) {
                        card(groups[1])
                        card(groups[3])
                    }
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 24)
            }
        }
        // As tall as the groups, and no taller than the main window at its smallest.
        .frame(width: 760, height: 600)
        .background(Theme.surface)
    }

    /// A group of shortcuts on its own card: its tile and name, then a key or keys beside what each does.
    private func card(_ group: ShortcutGroup) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                IconTile(symbol: group.symbol, palette: group.palette, size: 22)
                Text(group.name)
                    .font(.pm(14, .semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .accessibilityAddTraits(.isHeader)
            }
            .padding(.bottom, 2)
            ForEach(group.shortcuts, id: \.action) { shortcut in
                HStack(spacing: 10) {
                    keys(shortcut.keys).frame(width: 104, alignment: .leading)
                    Text(shortcut.action).font(.pm(12.5)).foregroundStyle(Theme.textSecondary)
                    Spacer(minLength: 0)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.canvas))
    }

    /// Keys two spaces apart each get a cap, and "or" stays a word between them.
    private func keys(_ text: String) -> some View {
        let words = text.components(separatedBy: "  ").flatMap { $0.components(separatedBy: " or ").enumerated().flatMap { index, key in
            index == 0 ? [key] : ["or", key]
        } }
        return HStack(spacing: 4) {
            ForEach(Array(words.enumerated()), id: \.offset) { _, word in
                if word == "or" {
                    Text("or").font(.pm(12)).foregroundStyle(Theme.textSecondary)
                } else {
                    KeyCap(text: word)
                }
            }
        }
    }
}

/// A key on the keyboard, as the shortcuts sheet draws it: its symbol on a small raised cap, which reads at 10:1 or
/// better on its card in light and dark.
private struct KeyCap: View {
    let text: String

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 5, style: .continuous)
        Text(text)
            .font(.system(size: 11.5, weight: .medium, design: .rounded))
            .foregroundStyle(Theme.textPrimary)
            .padding(.horizontal, 5)
            .frame(minWidth: 20, minHeight: 20)
            .background {
                shape.fill(Theme.surface).shadow(color: .black.opacity(0.12), radius: 0.5, y: 1)
                shape.strokeBorder(Theme.divider)
            }
    }
}
