import AppKit
import PMailKit
import SwiftUI

/// All Inboxes' list: the toolbar, and a row per conversation from every account's inbox, newest first, each with its
/// account's picture.
struct AllInboxesList: View {
    let app: AppModel

    var body: some View {
        let list = app.allInboxes
        let entries = list.entries
        VStack(spacing: 0) {
            AllInboxesToolbar(app: app, entries: entries)
            Divider().overlay(Theme.divider)
            if entries.isEmpty, !list.isLoading {
                EmptyListNote(symbol: list.activeSearch == nil ? "tray.full" : "magnifyingglass",
                              message: list.activeSearch == nil ? "Your inboxes are empty. Nice work!" : "No messages matched your search.")
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(entries) { entry in
                            if let session = app.accounts.session(for: entry.accountID) {
                                MessageRow(app: app, mail: session.mail, conversation: entry.conversation, entry: entry)
                            }
                        }
                    }
                    .padding(.vertical, 6)
                }
                .overlay(alignment: .top) {
                    if list.isLoading, entries.isEmpty { ProgressView().controlSize(.small).padding(.top, 14) }
                }
            }
        }
    }
}

/// Select-all, refresh and more on the left, or actions for the ticked rows; the arrows to the next and last pages on the
/// right. The actions are the ones every account has: labels and folders are each account's own, from a row's menu.
private struct AllInboxesToolbar: View {
    let app: AppModel
    let entries: [CombinedInbox.Entry]

    var body: some View {
        let list = app.allInboxes
        let ticked = list.checkedEntries
        HStack(spacing: 2) {
            HStack(spacing: 0) {
                CheckBox(isOn: !ticked.isEmpty && ticked.count == entries.count, help: ticked.isEmpty ? "Select all" : "Select none") {
                    list.check(ticked.isEmpty ? .all : .none)
                }
                Menu {
                    Button("All") { list.check(.all) }
                    Button("None") { list.check(.none) }
                    Button("Read") { list.check(.read) }
                    Button("Unread") { list.check(.unread) }
                    Button("Starred") { list.check(.starred) }
                    Button("Unstarred") { list.check(.unstarred) }
                } label: {
                    Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .frame(width: 18)
                .help("Select")
            }
            .padding(.leading, 12)
            if ticked.isEmpty {
                IconButton(symbol: "arrow.clockwise", help: "Refresh") { list.refresh() }
                Menu {
                    Button("Mark all as read") { list.perform(.markRead, on: entries) }
                } label: {
                    Image(systemName: "ellipsis").rotationEffect(.degrees(90)).foregroundStyle(Theme.icon)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .frame(width: 36, height: 36)
                .help("More")
            } else {
                actions(on: ticked)
            }
            Spacer()
            IconButton(symbol: "chevron.left", help: help("Newer"), isDisabled: !list.canGoBack) { list.previousPage() }
            IconButton(symbol: "chevron.right", help: help("Older"), isDisabled: !list.canGoForward) { list.nextPage() }
                .padding(.trailing, 12)
        }
        .frame(height: 52)
    }

    @ViewBuilder private func actions(on ticked: [CombinedInbox.Entry]) -> some View {
        let list = app.allInboxes
        let anyUnread = ticked.contains(where: \.conversation.isUnread)
        IconButton(symbol: "archivebox", help: "Archive (E)") { list.perform(.archive, on: ticked) }
        IconButton(symbol: "exclamationmark.octagon", help: "Report spam (!)") { list.reportSpam(ticked) }
        IconButton(symbol: "trash", help: "Delete (#)") { list.perform(.trash, on: ticked) }
        Divider().frame(height: 20).padding(.horizontal, 6)
        IconButton(symbol: anyUnread ? "envelope.open" : "envelope.badge", help: anyUnread ? "Mark as read" : "Mark as unread") {
            list.perform(anyUnread ? .markRead : .markUnread, on: ticked)
        }
        LaterPicker(help: "Snooze", heading: "Snooze until…", choices: { LaterTimes.snooze(now: AppClock.now()) }) { date in
            list.snooze(ticked, until: date)
        } label: {
            Image(systemName: "clock").foregroundStyle(Theme.icon).frame(width: 36, height: 36)
        }
        .frame(width: 36, height: 36)
    }

    /// An arrow's help, with which conversations the page shows.
    private func help(_ title: String) -> String {
        app.allInboxes.rangeText.isEmpty ? title : "\(title) (showing \(app.allInboxes.rangeText))"
    }
}

/// The right-click menu on a ticked row when rows from several accounts are ticked: what every account can do.
struct CombinedRowMenu: View {
    let app: AppModel
    let entry: CombinedInbox.Entry

    var body: some View {
        let list = app.allInboxes
        let ticked = list.checkedEntries
        let anyUnread = ticked.contains(where: \.conversation.isUnread)
        let allStarred = ticked.allSatisfy(\.conversation.isStarred)
        Button("Open") { list.open(entry) }
        Divider()
        Menu("Snooze until") {
            ForEach(LaterTimes.snooze(now: AppClock.now()), id: \.title) { choice in
                Button("\(choice.title)   \(AppClock.formatting.laterDate(choice.date))") { list.snooze(ticked, until: choice.date) }
            }
        }
        Button("Archive") { list.perform(.archive, on: ticked) }
        Button("Delete") { list.perform(.trash, on: ticked) }
        Button(anyUnread ? "Mark as read" : "Mark as unread") { list.perform(anyUnread ? .markRead : .markUnread, on: ticked) }
        Button(allStarred ? "Remove star" : "Add star") { list.perform(allStarred ? .unstar : .star, on: ticked) }
        Divider()
        Button("Report spam…") { list.reportSpam(ticked) }
    }
}

/// Over All Inboxes, which accounts it's missing the latest from: offline altogether, or one that needs signing in again
/// or can't be reached.
struct AllInboxesBanners: View {
    let app: AppModel

    var body: some View {
        if app.sync?.isOnline == false {
            OfflineBanner()
        } else {
            ForEach(app.accounts.accounts) { account in
                switch app.allInboxes.problems[account.id] {
                case .needsSignIn?:
                    Banner(text: "\(account.email) needs to be signed in again.", symbol: "person.crop.circle.badge.exclamationmark",
                           actionTitle: "Sign In…") { app.sheet = .addAccount(account.kind) }
                case .unreachable?:
                    Banner(text: "PMail can’t reach \(account.email). Its newest mail may be missing here.", symbol: "wifi.exclamationmark",
                           actionTitle: "Try Again") { app.allInboxes.loadAll() }
                case let .other(reason)?:
                    Banner(text: "\(account.email): \(reason)", actionTitle: "Try Again") { app.allInboxes.loadAll() }
                case nil:
                    EmptyView()
                }
            }
        }
    }
}

/// "Which account should this be from?", asked as a new message starts while All Inboxes is on, since no one account is
/// the obvious one. The answer can be kept, and changed in Settings ▸ Mail.
struct SenderQuestion: View {
    let app: AppModel
    let message: AppModel.NewMessage
    @State private var chosen: UUID?
    @State private var remembers = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 14) {
                IconTile(symbol: "paperplane.fill", palette: .blue, size: 42)
                VStack(alignment: .leading, spacing: 6) {
                    Text("Which account should this be from?")
                        .font(.system(size: 20, weight: .bold, design: .rounded))
                        .foregroundStyle(Theme.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                    Text("Replies always go from the account the message came to.")
                        .font(.pm(13)).foregroundStyle(Theme.textSecondary)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 24)
            .padding(.top, 22)
            .padding(.bottom, 16)
            ScrollView {
                VStack(spacing: 4) {
                    ForEach(app.accounts.accounts) { account in
                        SenderRow(account: account, isChosen: account.id == selection) { chosen = account.id }
                    }
                }
                .padding(.horizontal, 16)
            }
            .frame(height: min(CGFloat(app.accounts.accounts.count) * 58, 290))
            Toggle("Don’t ask again", isOn: $remembers)
                .font(.pm(13))
                .padding(.horizontal, 28)
                .padding(.top, 14)
            Text(remembers ? "New messages will go from this account. Change it in Settings ▸ Mail." : " ")
                .font(.pm(11.5)).foregroundStyle(Theme.textSecondary)
                .padding(.horizontal, 28)
                .padding(.top, 4)
                .padding(.bottom, 14)
            Rectangle().fill(Theme.divider).frame(height: 1)
            HStack(spacing: 10) {
                Spacer()
                OutlinePillButton(title: "Cancel", height: 34) { app.sheet = nil }
                PawButton("Continue", look: .blue, compact: true, action: write)
                    .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 14)
        }
        .frame(width: 460)
        .background(Theme.surface)
        .onExitCommand { app.sheet = nil }
    }

    /// The account picked, or the one showing until one is.
    private var selection: UUID? { chosen ?? app.accounts.currentID }

    private func write() {
        guard let id = selection, let session = app.accounts.session(for: id) else { return }
        if remembers { app.allInboxes.rememberSender(id) }
        app.sheet = nil
        app.compose(message, from: session)
    }
}

/// An account to send from.
private struct SenderRow: View {
    let account: Account
    let isChosen: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                AccountAvatar(account: account, size: 32)
                VStack(alignment: .leading, spacing: 1) {
                    Text(account.name.isEmpty ? account.email : account.name).font(.pm(13, .medium)).foregroundStyle(Theme.textPrimary)
                    Text(account.email).font(.pm(12)).foregroundStyle(Theme.textSecondary)
                }
                .lineLimit(1)
                Spacer()
                Image(systemName: isChosen ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 17))
                    .foregroundStyle(isChosen ? Theme.accent : Theme.textTertiary)
            }
            .padding(.horizontal, 12)
            .frame(height: 54)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(isChosen ? Theme.accent.opacity(0.12) : hovering ? Theme.hover : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityLabel(account.email)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}
