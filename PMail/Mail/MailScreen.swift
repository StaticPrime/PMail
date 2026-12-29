import AppKit
import PMailKit
import SwiftUI

/// Mail: the sidebar with Compose and the folders, the folder (or the search) as the page's title, and the list or
/// the open conversation on its panel. The list is the account's, or every account's in All Inboxes. Mail has no controls
/// in the header: the list's toolbar acts on the rows under it, so it stays on the panel with them.
struct MailScreen: View {
    let app: AppModel
    let session: AccountSession
    let mail: MailViewModel

    var body: some View {
        ModuleFrame(app: app, title: app.mailListTitle) {
            MailSidebar(app: app, mail: mail)
        } content: {
            VStack(spacing: 0) {
                if app.allInboxes.isListing {
                    AllInboxesBanners(app: app)
                } else if mail.needsSignIn {
                    Banner(text: "\(session.account.email) needs to be signed in again.", symbol: "person.crop.circle.badge.exclamationmark",
                           actionTitle: "Sign In…") { app.sheet = .addAccount(session.account.kind) }
                } else if mail.isOffline {
                    OfflineBanner()
                }
                if mail.openConversation != nil {
                    ConversationView(app: app, session: session, mail: mail)
                } else if app.allInboxes.isShowing {
                    AllInboxesList(app: app)
                } else {
                    MessageList(app: app, mail: mail)
                }
            }
        }
        .mailQuestions(mail)
        .background {
            // In All Inboxes, labeling or reporting another account's mail asks here too.
            if app.allInboxes.isShowing {
                ForEach(app.accounts.accounts.filter { $0.id != session.id }) { account in
                    if let other = app.accounts.session(for: account.id) { Color.clear.mailQuestions(other.mail) }
                }
            }
        }
    }
}

private extension View {
    /// What an account's mail asks about over its list: a label being made or changed, and whether reporting spam blocks
    /// the sender too.
    func mailQuestions(_ mail: MailViewModel) -> some View {
        sheet(item: Binding(get: { mail.labelEditor }, set: { mail.labelEditor = $0 })) { editing in
            LabelEditorView(mail: mail, editing: editing)
        }
        .confirmationDialog("Report spam", isPresented: Binding(get: { mail.spamReport != nil }, set: { if !$0 { mail.spamReport = nil } }),
                            presenting: mail.spamReport) { report in
            Button("Report Spam") { mail.finishSpamReport(report, block: .nobody) }
            Button(report.addresses.count == 1 ? "Report and Block \(report.addresses[0])"
                                               : "Report and Block These \(report.addresses.count) Senders") {
                mail.finishSpamReport(report, block: .senders)
            }
            if !report.domains.isEmpty {
                Button(report.domains.count == 1 ? "Report and Block Everything from \(report.domains[0])"
                                                 : "Report and Block Everything from These \(report.domains.count) Domains") {
                    mail.finishSpamReport(report, block: .domains)
                }
            }
            Button("Cancel", role: .cancel) { mail.spamReport = nil }
        } message: { _ in
            Text("Mail from blocked senders goes to \(mail.spamFolderName) as it arrives.")
        }
    }
}

/// Compose, then the folders and labels, on the dark sidebar panel: white words, and only the counts that matter (the
/// inbox's unread mail, and the Outbox while mail waits there). Folded away, Compose and the main folders as icons.
struct MailSidebar: View {
    let app: AppModel
    let mail: MailViewModel
    @State private var labelToDelete: MailFolder?

    var body: some View {
        let expanded = app.isSidebarExpanded
        VStack(alignment: .leading, spacing: 0) {
            BigActionButton(title: "Compose", symbol: "pencil", collapsed: !expanded) { app.compose() }
                .frame(maxWidth: expanded ? nil : .infinity)
                .padding(.leading, expanded ? 8 : 0)
                .padding(.bottom, 16)
                .help("Compose a new message (C)")
            if expanded {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        if app.allInboxes.isAvailable {
                            let unread = app.sync?.totalUnread ?? 0
                            SidebarRow(title: "All Inboxes", symbol: "tray.full", isSelected: app.allInboxes.isShowing, isBold: unread > 0,
                                       trailing: { if unread > 0 { Text(unread.formatted()) } }) { app.allInboxes.show() }
                            // The folders under it are one account's.
                            sectionHeader(mail.account.email)
                        }
                        ForEach(mail.primaryFolders) { folder in folderRow(folder) }
                        if !mail.moreFolders.isEmpty || mail.showsAllMail {
                            SidebarRow(title: mail.showsMoreFolders ? "Less" : "More",
                                       symbol: mail.showsMoreFolders ? "chevron.up" : "chevron.down", isSelected: false) {
                                withAnimation(.easeInOut(duration: 0.15)) { mail.showsMoreFolders.toggle() }
                            }
                            if mail.showsMoreFolders {
                                if mail.showsAllMail {
                                    SidebarRow(title: "All Mail", symbol: "tray.2", isSelected: isChosen(nil)) { choose(nil) }
                                }
                                ForEach(mail.moreFolders) { folder in folderRow(folder) }
                            }
                        }
                        if !mail.userFolders.isEmpty {
                            sectionHeader("Folders")
                            ForEach(mail.userFolders, id: \.folder.id) { item in
                                folderRow(item.folder, depth: item.depth)
                            }
                        }
                        if mail.hasLabels {
                            sectionHeader("Labels") {
                                if mail.capabilities.canEditLabels {
                                    IconButton(symbol: "plus", help: "New label", size: 28, iconSize: 12) { mail.newLabel() }
                                }
                            }
                            ForEach(mail.labels, id: \.folder.id) { item in
                                folderRow(item.folder, depth: item.depth)
                                    .contextMenu {
                                        if mail.capabilities.canEditLabels {
                                            Button("Edit Label…") { mail.editLabel(item.folder) }
                                            Button("Delete Label…") { labelToDelete = item.folder }
                                        }
                                    }
                            }
                        }
                        if !mail.foldersLoaded {
                            ProgressView().controlSize(.small).padding(.leading, 30).padding(.top, 8)
                        }
                    }
                    .padding(.bottom, 16)
                }
                .scrollIndicators(.never)
            } else {
                VStack(spacing: 6) {
                    if app.allInboxes.isAvailable {
                        IconButton(symbol: "tray.full", help: "All Inboxes", size: 40, iconSize: 16, tint: Theme.onBackdrop) { app.allInboxes.show() }
                            .background(Circle().fill(.white.opacity(app.allInboxes.isShowing ? 0.18 : 0)))
                            .accessibilityAddTraits(app.allInboxes.isShowing ? .isSelected : [])
                    }
                    ForEach(mail.primaryFolders) { folder in
                        let selected = isChosen(folder.id)
                        // White on the dark panel, the chosen one on frosted glass (white on it reads at 4:1 or better).
                        IconButton(symbol: mail.symbol(for: folder), help: mail.displayName(for: folder), size: 40, iconSize: 16,
                                   tint: Theme.onBackdrop) {
                            choose(folder.id)
                        }
                        .background(Circle().fill(.white.opacity(selected ? 0.18 : 0)))
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
                .frame(maxWidth: .infinity)
            }
            Spacer(minLength: 0)
        }
        // As wide as it's given, up to its own width.
        .frame(maxWidth: expanded ? 256 : 80, alignment: .leading)
        .confirmationDialog("Delete the label “\(labelToDelete?.name ?? "")”?",
                            isPresented: Binding(get: { labelToDelete != nil }, set: { if !$0 { labelToDelete = nil } }),
                            presenting: labelToDelete) { label in
            Button("Delete Label", role: .destructive) { mail.deleteLabel(label) }
            Button("Cancel", role: .cancel) { labelToDelete = nil }
        }
    }

    /// Whether a folder (nil for All Mail) is what's listed.
    private func isChosen(_ folderID: String?) -> Bool {
        mail.selectedFolderID == folderID && mail.activeSearch == nil && !app.allInboxes.isShowing
    }

    /// Lists one of the account's folders, leaving All Inboxes if that was showing.
    private func choose(_ folderID: String?) {
        app.allInboxes.hide()
        mail.select(folderID: folderID)
    }

    private func sectionHeader(_ title: String, @ViewBuilder trailing: () -> some View = { EmptyView() }) -> some View {
        HStack {
            Text(title)
                .font(.pm(12.5, .semibold))
                .foregroundStyle(Theme.onBackdropSecondary)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            trailing()
        }
        .padding(.leading, 22)
        .padding(.trailing, 8)
        .padding(.top, 20)
        .padding(.bottom, 6)
    }

    private func folderRow(_ folder: MailFolder, depth: Int = 0) -> some View {
        let selected = isChosen(folder.id)
        // One count at most: the inbox's unread mail, and the Outbox's while mail waits there to go.
        let count = switch folder.role {
        case .inbox?: folder.unreadCount
        case .outbox?: folder.totalCount ?? 0
        default: 0
        }
        return SidebarRow(title: mail.displayName(for: folder), symbol: mail.symbol(for: folder), isSelected: selected,
                          isBold: count > 0, symbolColor: Theme.onSidebar(labelHex: folder.colorHex),
                          trailing: {
                              if count > 0 { Text(count.formatted()) }
                          }) {
            choose(folder.id)
        }
        .padding(.leading, CGFloat(depth) * 14)
        .opacity(folder.isSelectable ? 1 : 0.7)
        .disabled(!folder.isSelectable)
        .dropDestination(for: String.self) { ids, _ in
            let conversations = mail.conversations.filter { ids.contains($0.id) }
            guard !conversations.isEmpty, folder.id != mail.selectedFolderID else { return false }
            let isLabel = folder.kind == .label && folder.role == nil || mail.capabilities.usesLabels && folder.role == nil
            if folder.role == .starred {
                // Dropped on Starred: starred (not in the Trash).
                guard mail.allows(.star) else { return false }
                mail.perform(.star, on: conversations)
            } else if isLabel {
                // Nothing in the Trash takes a label; it can be moved out of it.
                guard mail.allows(.addLabel(folder.id)) else { return false }
                mail.perform(.addLabel(folder.id), on: conversations)
            } else {
                // Only where mail can be moved: never Sent, Drafts, Scheduled, Outbox or Snoozed.
                guard mail.moveTargets.contains(where: { $0.id == folder.id }) else { return false }
                mail.perform(.move(toFolderID: folder.id), on: conversations)
            }
            return true
        }
    }
}

extension Theme {
    /// A label's colour for its tag on the dark sidebar panel: its own colour lifted toward white until it reads at 3:1
    /// or better against the panel at its lightest, under a chosen row's frosting (#4A74BB: the mail backdrop's top in
    /// its glow, with white at 0.16 over it), and so against the rest of the panel too. Nil for a label without one.
    static func onSidebar(labelHex: String?) -> Color? {
        guard var text = labelHex?.trimmingCharacters(in: .whitespaces), text.hasPrefix("#") else { return nil }
        text.removeFirst()
        if text.count == 8 { text = String(text.prefix(6)) }
        guard text.count == 6, let value = UInt32(text, radix: 16) else { return nil }
        let own = [16, 8, 0].map { Double((value >> UInt32($0)) & 0xFF) / 255 }
        let ground = luminance([0x4A, 0x74, 0xBB].map { Double($0) / 255 })
        var color = own
        var lift = 0.0
        // Lighter than the ground, and 3:1 from it.
        while lift < 1, luminance(color) < 3 * (ground + 0.05) - 0.05 {
            lift += 0.02
            color = own.map { $0 + (1 - $0) * lift }
        }
        return Color(.sRGB, red: color[0], green: color[1], blue: color[2])
    }

    /// How light a colour is, as contrast is measured.
    private static func luminance(_ rgb: [Double]) -> Double {
        let linear = rgb.map { $0 <= 0.03928 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2]
    }
}
