import AppKit
import PMailKit
import SwiftUI

/// The list of conversations: the toolbar, the inbox tabs and a row per conversation, fifty to a page.
struct MessageList: View {
    let app: AppModel
    let mail: MailViewModel

    var body: some View {
        VStack(spacing: 0) {
            ListToolbar(app: app, mail: mail)
            if let progress = mail.downloadProgress, progress.isDownloading {
                DownloadStatus(progress: progress)
            }
            if mail.selectedTabID != nil, mail.activeSearch == nil, mail.currentFolder?.role == .inbox, !mail.inboxTabs.isEmpty {
                InboxTabs(mail: mail)
            }
            Divider().overlay(Theme.divider)
            if let error = mail.listError, mail.conversations.isEmpty {
                ErrorState(text: error) { mail.refresh() }
            } else if let progress = mail.downloadProgress, progress.isDownloading, mail.conversations.isEmpty, mail.activeSearch == nil {
                // Nothing of this list downloaded yet.
                VStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text(progress.downloaded == 0 ? "Downloading your mail…" : "Nothing in this list has downloaded yet.")
                        .font(.pm(13)).foregroundStyle(Theme.textSecondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if mail.conversations.isEmpty, !mail.isLoadingList, mail.foldersLoaded {
                EmptyListState(mail: mail)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(mail.conversations) { conversation in
                            MessageRow(app: app, mail: mail, conversation: conversation)
                        }
                    }
                    .padding(.vertical, 6)
                }
                .overlay(alignment: .top) {
                    if mail.isLoadingList { ProgressView().controlSize(.small).padding(.top, 14) }
                }
            }
        }
    }
}

/// How far downloading the account's mail to this Mac has got, while it's downloading: lists show what's here so far.
private struct DownloadStatus: View {
    let progress: MailDownloadProgress

    var body: some View {
        HStack(spacing: 10) {
            Text("Downloading mail…").font(.pm(12)).foregroundStyle(Theme.textSecondary).lineLimit(1)
            if let fraction = progress.fraction {
                ProgressView(value: fraction).progressViewStyle(.linear).frame(width: 120)
            } else {
                ProgressView().controlSize(.mini)
            }
            Spacer()
        }
        .padding(.horizontal, 20)
        .frame(height: 28)
    }
}

/// Select-all, refresh and more on the left; actions for ticked rows; the arrows to the next and last pages on the
/// right, which say where the page is in their help.
private struct ListToolbar: View {
    let app: AppModel
    let mail: MailViewModel

    var body: some View {
        HStack(spacing: 2) {
            HStack(spacing: 0) {
                CheckBox(isOn: !mail.checkedIDs.isEmpty && mail.checkedIDs.count == mail.conversations.count,
                         help: mail.checkedIDs.isEmpty ? "Select all" : "Select none") {
                    mail.check(mail.checkedIDs.isEmpty ? .all : .none)
                }
                Menu {
                    Button("All") { mail.check(.all) }
                    Button("None") { mail.check(.none) }
                    if !mail.showsDrafts {
                        Button("Read") { mail.check(.read) }
                        Button("Unread") { mail.check(.unread) }
                    }
                    if mail.capabilities.canStar, !mail.showsDrafts {
                        Button("Starred") { mail.check(.starred) }
                        Button("Unstarred") { mail.check(.unstarred) }
                    }
                } label: {
                    Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .frame(width: 18)
                .help("Select")
            }
            .padding(.leading, 12)
            if mail.checkedIDs.isEmpty {
                IconButton(symbol: "arrow.clockwise", help: "Refresh") { mail.refresh() }
                if !mail.showsDrafts {
                    Menu {
                        Button("Mark all as read") { mail.perform(.markRead, on: mail.conversations) }
                        if mail.currentFolder?.role == .inbox, mail.hasInboxCategories {
                            Divider()
                            Toggle("Show Categories", isOn: Binding(get: { mail.showsCategories }, set: { mail.setShowsCategories($0) }))
                        }
                    } label: {
                        Image(systemName: "ellipsis").rotationEffect(.degrees(90)).foregroundStyle(Theme.icon)
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .frame(width: 36, height: 36)
                    .help("More")
                }
            } else {
                ConversationActions(app: app, mail: mail, targets: mail.checkedConversations)
            }
            Spacer()
            IconButton(symbol: "chevron.left", help: help("Newer"), isDisabled: !mail.canGoBack) { mail.previousPage() }
            IconButton(symbol: "chevron.right", help: help("Older"), isDisabled: !mail.canGoForward) { mail.nextPage() }
                .padding(.trailing, 12)
        }
        .frame(height: 52)
    }

    /// An arrow's help, with which conversations the page shows.
    private func help(_ title: String) -> String {
        mail.rangeText.isEmpty ? title : "\(title) (showing \(mail.rangeText))"
    }
}

/// Archive, spam, delete, read and move for the ticked rows or the open conversation.
struct ConversationActions: View {
    let app: AppModel
    let mail: MailViewModel
    let targets: [Conversation]

    var body: some View {
        let role = mail.currentFolder?.role
        HStack(spacing: 2) {
            if MailViewModel.isLocal(mail.selectedFolderID) {
                LocalFolderActions(mail: mail, targets: targets)
            } else if mail.showsDrafts {
                // Drafts aren't mail yet: nothing to reply to, read, star or file away, only to throw away.
                Button { mail.discardDrafts(targets) } label: {
                    Text("Discard Drafts").font(.pm(13.5, .medium)).foregroundStyle(Theme.accent)
                        .padding(.horizontal, 10).frame(height: 32).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(targets.count == 1 ? "Throw this draft away" : "Throw these \(targets.count) drafts away")
            } else {
                standardActions(role: role)
            }
        }
    }

    @ViewBuilder
    private func standardActions(role: FolderRole?) -> some View {
        HStack(spacing: 2) {
            if mail.capabilities.canArchive, role != .archive, role != .trash {
                IconButton(symbol: "archivebox", help: "Archive (E)") { mail.perform(.archive, on: targets) }
            }
            if role == .spam {
                IconButton(symbol: "exclamationmark.octagon", help: "Not spam") { mail.perform(.notSpam, on: targets) }
            } else {
                if mail.canReportSpam {
                    IconButton(symbol: "exclamationmark.octagon", help: "Report spam (!)") { mail.reportSpam(targets) }
                }
            }
            if role == .trash || role == .spam {
                IconButton(symbol: "trash.slash", help: "Delete forever") { confirmDeleteForever() }
            } else {
                IconButton(symbol: "trash", help: "Delete (#)") { mail.perform(.trash, on: targets) }
            }
            Divider().frame(height: 20).padding(.horizontal, 6)
            let anyUnread = targets.contains(where: \.isUnread)
            IconButton(symbol: anyUnread ? "envelope.open" : "envelope.badge", help: anyUnread ? "Mark as read" : "Mark as unread") {
                mail.perform(anyUnread ? .markRead : .markUnread, on: targets)
                if !anyUnread, mail.openConversation != nil { mail.closeConversation() }
            }
            if mail.canSnooze {
                LaterPicker(help: "Snooze", heading: "Snooze until…", choices: { LaterTimes.snooze(now: AppClock.now()) }) { date in
                    mail.snooze(targets, until: date)
                } label: {
                    Image(systemName: "clock").foregroundStyle(Theme.icon).frame(width: 36, height: 36)
                }
                .frame(width: 36, height: 36)
            }
            if role == .trash || role == .archive || (role != .inbox && mail.capabilities.usesLabels && mail.selectedFolderID == nil) {
                IconButton(symbol: "tray.and.arrow.down", help: "Move to Inbox") { mail.perform(.moveToInbox, on: targets) }
            }
            if mail.capabilities.canMove {
                Menu {
                    ForEach(mail.moveTargets) { folder in
                        Button(mail.displayName(for: folder)) { mail.perform(.move(toFolderID: folder.id), on: targets) }
                    }
                } label: {
                    Image(systemName: "folder").foregroundStyle(Theme.icon)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .frame(width: 36, height: 36)
                .help("Move to")
            }
            if mail.sortsInboxOnMac, role == .inbox {
                Menu {
                    CategoryChoices(mail: mail, targets: targets)
                } label: {
                    Image(systemName: "rectangle.stack").foregroundStyle(Theme.icon)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .frame(width: 36, height: 36)
                .help("Move to category")
            }
            if mail.hasLabels, !mail.showsTrash {
                Menu {
                    LabelChoices(mail: mail, targets: targets)
                } label: {
                    Image(systemName: "tag").foregroundStyle(Theme.icon)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .frame(width: 36, height: 36)
                .help("Labels")
            }
        }
    }

    private func confirmDeleteForever() {
        let alert = NSAlert()
        alert.messageText = targets.count == 1 ? "Delete this conversation forever?" : "Delete \(targets.count) conversations forever?"
        alert.informativeText = "This can’t be undone."
        alert.addButton(withTitle: "Delete Forever")
        alert.addButton(withTitle: "Cancel")
        alert.buttons.first?.hasDestructiveAction = true
        if alert.runModal() == .alertFirstButtonReturn { mail.perform(.deleteForever, on: targets) }
    }
}

/// Primary, Promotions, Social… (or Focused and Other) across the top of the inbox, as pills.
private struct InboxTabs: View {
    let mail: MailViewModel

    var body: some View {
        HStack(spacing: 6) {
            ForEach(mail.inboxTabs) { tab in
                InboxTabButton(tab: tab, isSelected: mail.selectedTabID == tab.id) {
                    mail.select(tabID: tab.id)
                }
                    // A conversation dropped on a category tab goes there, its sender with it.
                    .dropDestination(for: String.self) { ids, _ in
                        guard let category = InboxCategory(tabID: tab.id), mail.sortsInboxOnMac else { return false }
                        let conversations = mail.conversations.filter { ids.contains($0.id) }
                        guard !conversations.isEmpty, category != mail.currentCategory else { return false }
                        mail.moveToCategory(conversations, category)
                        return true
                    }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 10)
    }
}

/// One inbox tab: the chosen one on a pill of PMail's blue (its words read at 4.7:1 or better on it, light or dark).
private struct InboxTabButton: View {
    let tab: InboxTab
    let isSelected: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: tab.symbol).font(.system(size: 13, weight: .medium))
                Text(tab.name).font(.pm(13, isSelected ? .semibold : .medium))
            }
            .foregroundStyle(isSelected ? Theme.accent : Theme.textSecondary)
            .padding(.horizontal, 14)
            .frame(height: 32)
            .background(Capsule().fill(isSelected ? Theme.accent.opacity(0.14) : hovering ? Theme.hover : .clear))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// One conversation: tick, star, who, subject and the start of the text, and when. Unread ones are in heavier, darker
/// type; read ones quieter. Hovering shows quick actions, on a soft highlight.
struct MessageRow: View {
    let app: AppModel
    /// The mail of the account the conversation is in.
    let mail: MailViewModel
    let conversation: Conversation
    /// The conversation's row in All Inboxes, when that's the list it's in: ticked and opened there, and marked with its
    /// account.
    var entry: CombinedInbox.Entry?
    @State private var hovering = false

    var body: some View {
        let checked = entry.map { app.allInboxes.checkedIDs.contains($0.id) } ?? mail.checkedIDs.contains(conversation.id)
        let unread = conversation.isUnread
        let weight: Font.Weight = unread ? .semibold : .regular
        let ink = unread ? Theme.textPrimary : Theme.textSecondary
        HStack(spacing: 0) {
            CheckBox(isOn: checked, help: checked ? "Deselect" : "Select") {
                if let entry { app.allInboxes.toggleChecked(entry.id) } else { mail.toggleChecked(conversation.id) }
            }
            .padding(.leading, 12)
            if mail.capabilities.canStar, !mail.showsDrafts, !mail.showsTrash {
                Button {
                    mail.perform(conversation.isStarred ? .unstar : .star, on: [conversation])
                } label: {
                    Image(systemName: conversation.isStarred ? "star.fill" : "star")
                        .font(.system(size: 15))
                        .foregroundStyle(conversation.isStarred ? Theme.star : Theme.textTertiary)
                        .frame(width: 30, height: 32)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(conversation.isStarred ? "Starred" : "Not starred")
                .accessibilityLabel(conversation.isStarred ? "Remove star" : "Add star")
            }
            if mail.capabilities.canMarkImportant || entry != nil && app.allInboxes.marksImportant {
                // Marked only when it's important. In All Inboxes, accounts without the marker leave its room, so the rows line up.
                ZStack {
                    if conversation.isImportant {
                        Image(systemName: "chevron.right.2")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(Theme.important)
                            .help("Important")
                    }
                }
                .frame(width: 22)
            }
            if entry != nil {
                AccountAvatar(account: mail.account, size: 20)
                    .padding(.leading, 6)
                    .help(mail.account.email)
                    .accessibilityHidden(true)
            }
            HStack(spacing: 4) {
                Text(senders)
                    .font(.pm(14, weight))
                    .lineLimit(1)
                if conversation.messageCount > 1 {
                    Text("\(conversation.messageCount)").font(.pm(12)).foregroundStyle(checked ? Theme.textSecondary : Theme.textTertiary)
                }
                if conversation.hasDraft {
                    Text("Draft").font(.pm(14)).foregroundStyle(Theme.danger)
                }
            }
            .foregroundStyle(ink)
            .frame(width: 200, alignment: .leading)
            .padding(.leading, 10)
            HStack(spacing: 0) {
                if let mark = mail.junkMark(for: conversation) {
                    Chip(text: mark == .junk ? "Junk" : "Blocked", color: mark == .junk ? Theme.junk : Theme.textTertiary)
                        .padding(.trailing, 4)
                        .help(mark == .junk ? "PMail thinks this is junk" : "From a sender you blocked")
                }
                if !labelChips.isEmpty {
                    ForEach(labelChips, id: \.id) { folder in
                        Chip(text: folder.name, color: Theme.color(hexString: folder.colorHex)).padding(.trailing, 4)
                    }
                }
                Text(conversation.subject.isEmpty ? "(no subject)" : conversation.subject)
                    .font(.pm(14, weight))
                    .foregroundStyle(ink)
                    .lineLimit(1)
                    .layoutPriority(1)
                if !conversation.snippet.isEmpty {
                    // A step darker on a ticked row, to read at 4.5:1 or better on its blue.
                    Text(" – " + conversation.snippet)
                        .font(.pm(14))
                        .foregroundStyle(checked ? Theme.textSecondary : Theme.textTertiary)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                if conversation.isInvitation {
                    Image(systemName: "calendar").font(.system(size: 13)).foregroundStyle(Theme.textTertiary).padding(.trailing, 8)
                        .help("Calendar invitation").accessibilityLabel("Calendar invitation")
                } else if conversation.hasAttachments {
                    Image(systemName: "paperclip").font(.system(size: 13)).foregroundStyle(Theme.textTertiary).padding(.trailing, 8)
                }
            }
            .padding(.leading, 12)
            ZStack(alignment: .trailing) {
                if hovering {
                    HoverActions(mail: mail, conversation: conversation)
                } else {
                    Text(mail.rowDate(for: conversation))
                        .font(.pm(12.5, unread ? .semibold : .regular))
                        .foregroundStyle(unread ? Theme.textPrimary : Theme.textSecondary)
                        .monospacedDigit()
                }
            }
            .frame(width: 150, alignment: .trailing)
            .padding(.trailing, 20)
        }
        .frame(height: 48)
        .background {
            // Ticked or under the pointer: a rounded highlight inside the panel's edges, clear of the lines between rows.
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(checked ? Theme.rowChecked : hovering ? Theme.hover : .clear)
                .padding(.horizontal, 8)
                .padding(.vertical, 1)
        }
        .overlay(alignment: .bottom) {
            Rectangle().fill(Theme.divider.opacity(0.6)).frame(height: 0.5).padding(.horizontal, 20)
        }
        .contentShape(Rectangle())
        .onTapGesture { open() }
        .onHover { hovering = $0 }
        // In All Inboxes, not an ID the sidebar's folders take: they're one account's, and this may be another's.
        .draggable(entry?.id ?? conversation.id)
        .contextMenu {
            if let entry, checked, app.allInboxes.byAccount(app.allInboxes.checkedEntries).count > 1 {
                CombinedRowMenu(app: app, entry: entry)
            } else {
                RowMenu(app: app, mail: mail, conversation: conversation, targets: targets(checked: checked), open: open)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(unread ? "Unread, " : "")\(senders), \(conversation.subject), \(conversation.snippet), \(mail.formatting.listDate(conversation.date))\(entry == nil ? "" : ", in \(mail.account.email)")")
        .accessibilityAddTraits(.isButton)
    }

    private func open() {
        if let entry { app.allInboxes.open(entry) } else { mail.open(conversation) }
    }

    /// What the right-click menu acts on: every ticked conversation from a ticked row, else this one.
    private func targets(checked: Bool) -> [Conversation] {
        guard checked else { return [conversation] }
        return entry == nil ? mail.checkedConversations : app.allInboxes.checkedEntries.map(\.conversation)
    }

    private var senders: String {
        let names = conversation.participants(me: mail.account.email, showRecipients: mail.listShowsRecipients)
        if mail.listShowsRecipients { return names.isEmpty ? "(no recipients)" : "To: " + names.joined(separator: ", ") }
        if names.count > 3 { return "\(names[0]) .. \(names[names.count - 2]), \(names[names.count - 1])" }
        return names.isEmpty ? "(unknown sender)" : names.joined(separator: ", ")
    }

    /// The user labels on the conversation, shown before the subject (not the one being listed).
    private var labelChips: [MailFolder] {
        guard mail.hasLabels else { return [] }
        return conversation.labelIDs.compactMap { id in mail.folder(id) }
            .filter { $0.role == nil && ($0.kind == .label || mail.capabilities.usesLabels) && $0.id != mail.selectedFolderID }
            .sorted { $0.name < $1.name }.prefix(3).map { $0 }
    }
}

/// Archive, delete, read/unread and star, shown on a row under the pointer in place of its date.
private struct HoverActions: View {
    let mail: MailViewModel
    let conversation: Conversation

    @ViewBuilder
    var body: some View {
        if MailViewModel.isLocal(mail.selectedFolderID) {
            if mail.selectedFolderID == Snooze.folderID {
                IconButton(symbol: "tray.and.arrow.down", help: "Unsnooze", size: 32, iconSize: 14) { mail.unsnooze(conversation) }
            } else {
                Text(mail.rowDate(for: conversation)).font(.pm(12.5)).foregroundStyle(Theme.textSecondary)
            }
        } else if mail.showsDrafts {
            IconButton(symbol: "trash", help: "Discard draft", size: 32, iconSize: 14) { mail.discardDrafts([conversation]) }
        } else {
            hoverButtons
        }
    }

    private var hoverButtons: some View {
        HStack(spacing: 0) {
            if mail.capabilities.canArchive, mail.currentFolder?.role != .archive, !mail.showsTrash {
                IconButton(symbol: "archivebox", help: "Archive", size: 32, iconSize: 14) { mail.perform(.archive, on: [conversation]) }
            }
            IconButton(symbol: "trash", help: "Delete", size: 32, iconSize: 14) { mail.perform(.trash, on: [conversation]) }
            IconButton(symbol: conversation.isUnread ? "envelope.open" : "envelope.badge",
                       help: conversation.isUnread ? "Mark as read" : "Mark as unread", size: 32, iconSize: 14) {
                mail.perform(conversation.isUnread ? .markRead : .markUnread, on: [conversation])
            }
            if mail.canSnooze {
                LaterPicker(help: "Snooze", heading: "Snooze until…", choices: { LaterTimes.snooze(now: AppClock.now()) }) { date in
                    mail.snooze([conversation], until: date)
                } label: {
                    Image(systemName: "clock").font(.system(size: 14)).foregroundStyle(Theme.icon).frame(width: 32, height: 32)
                }
                .frame(width: 32, height: 32)
            }
        }
    }
}

/// Buttons for Snoozed, Scheduled and Outbox rows, which PMail keeps on the Mac.
struct LocalFolderActions: View {
    let mail: MailViewModel
    let targets: [Conversation]

    var body: some View {
        HStack(spacing: 2) {
            if mail.selectedFolderID == Snooze.folderID {
                IconButton(symbol: "tray.and.arrow.down", help: "Unsnooze: back to the inbox now") {
                    for conversation in targets { mail.unsnooze(conversation) }
                }
            }
        }
    }
}

/// The right-click menu on a row.
private struct RowMenu: View {
    let app: AppModel
    let mail: MailViewModel
    let conversation: Conversation
    let targets: [Conversation]
    let open: () -> Void

    var body: some View {
        if mail.showsDrafts {
            Button("Edit Draft", action: open)
            Button(targets.count == 1 ? "Discard Draft" : "Discard \(targets.count) Drafts") { mail.discardDrafts(targets) }
        } else {
            Button("Open", action: open)
            Divider()
            if mail.selectedFolderID == Snooze.folderID {
                Button("Unsnooze") { for item in targets { mail.unsnooze(item) } }
            } else if !MailViewModel.isLocal(mail.selectedFolderID) {
                standardItems(targets)
            }
        }
    }

    @ViewBuilder
    private func standardItems(_ targets: [Conversation]) -> some View {
        if mail.canSnooze {
            Menu("Snooze until") {
                ForEach(LaterTimes.snooze(now: AppClock.now()), id: \.title) { choice in
                    Button("\(choice.title)   \(AppClock.formatting.laterDate(choice.date))") { mail.snooze(targets, until: choice.date) }
                }
            }
        }
        if mail.capabilities.canArchive, !mail.showsTrash { Button("Archive") { mail.perform(.archive, on: targets) } }
        Button("Delete") { mail.perform(.trash, on: targets) }
        Button(targets.contains(where: \.isUnread) ? "Mark as read" : "Mark as unread") {
            mail.perform(targets.contains(where: \.isUnread) ? .markRead : .markUnread, on: targets)
        }
        if mail.capabilities.canStar, !mail.showsTrash {
            Button(targets.allSatisfy(\.isStarred) ? "Remove star" : "Add star") {
                mail.perform(targets.allSatisfy(\.isStarred) ? .unstar : .star, on: targets)
            }
        }
        if mail.hasLabels, !mail.showsTrash {
            Menu("Label as") { LabelChoices(mail: mail, targets: targets) }
        }
        if mail.sortsInboxOnMac, mail.currentFolder?.role == .inbox {
            Menu("Move to category") { CategoryChoices(mail: mail, targets: targets) }
        }
        if mail.capabilities.canMove {
            Menu("Move to") {
                ForEach(mail.moveTargets) { folder in
                    Button(mail.displayName(for: folder)) { mail.perform(.move(toFolderID: folder.id), on: targets) }
                }
            }
        }
        Divider()
        if mail.canReportSpam { Button("Report spam…") { mail.reportSpam(targets) } }
    }
}

/// What an empty list says, under the folder's icon on a tile.
struct EmptyListNote: View {
    let symbol: String
    let message: String

    var body: some View {
        VStack(spacing: 14) {
            Spacer()
            IconTile(symbol: symbol, palette: .blue, size: 56)
            Text(message)
                .font(.system(size: 17, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.textPrimary)
                .multilineTextAlignment(.center)
            Spacer()
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 24)
    }
}

private struct EmptyListState: View {
    let mail: MailViewModel

    var body: some View { EmptyListNote(symbol: symbol, message: message) }

    private var symbol: String {
        if mail.activeSearch != nil { return "magnifyingglass" }
        return mail.currentFolder.map(mail.symbol(for:)) ?? "tray.2"
    }

    private var message: String {
        if mail.activeSearch != nil { return "No messages matched your search." }
        switch mail.currentFolder?.role {
        case .inbox?: return mail.selectedTabID != nil && mail.inboxTabs.first?.id != mail.selectedTabID ? "Nothing in this tab." : "Your inbox is empty. Nice work!"
        case .starred?: return "No starred messages."
        case .sent?: return "No sent messages."
        case .drafts?: return "You don’t have any saved drafts."
        case .snoozed?: return "Nothing snoozed."
        case .scheduled?: return "No scheduled messages."
        case .outbox?: return "Your Outbox is empty."
        case .spam?: return "Hooray, no spam here!"
        case .trash?: return "No conversations in Trash."
        default: return "No conversations here."
        }
    }
}

/// A failed list, with a way to try again.
struct ErrorState: View {
    let text: String
    let retry: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            Spacer()
            IconTile(symbol: "wifi.exclamationmark", palette: .coral, size: 56)
            Text(text).font(.pm(14)).foregroundStyle(Theme.textPrimary).multilineTextAlignment(.center).frame(maxWidth: 460)
                .textSelection(.enabled)
            PawButton("Try Again", look: .blue, compact: true, action: retry)
            Spacer()
        }
        .frame(maxWidth: .infinity)
        .padding()
    }
}

extension MailViewModel {
    var formatting: MailFormatting { AppClock.formatting }
}

/// The account's labels with a tick for those the conversations have, each putting its label on or taking it off, and
/// New label… to make one for them.
struct LabelChoices: View {
    let mail: MailViewModel
    let targets: [Conversation]

    var body: some View {
        ForEach(mail.labels, id: \.folder.id) { item in
            let all = !targets.isEmpty && targets.allSatisfy { $0.labelIDs.contains(item.folder.id) }
            let some = !all && targets.contains { $0.labelIDs.contains(item.folder.id) }
            Button {
                mail.toggleLabel(item.folder.id, on: targets)
            } label: {
                Label(String(repeating: "   ", count: item.depth) + item.folder.name,
                      systemImage: all ? "checkmark.square" : some ? "minus.square" : "square")
            }
        }
        if mail.capabilities.canEditLabels {
            if !mail.labels.isEmpty { Divider() }
            Button("New Label…") { mail.newLabel(applyingTo: targets) }
        }
    }
}

/// The inbox's categories, each moving the conversations (and their senders, from now on) there.
struct CategoryChoices: View {
    let mail: MailViewModel
    let targets: [Conversation]

    var body: some View {
        ForEach(InboxCategory.allCases, id: \.self) { category in
            Button {
                mail.moveToCategory(targets, category)
            } label: {
                Label(category.name, systemImage: category.symbol)
            }
            .disabled(category == mail.currentCategory)
        }
    }
}
