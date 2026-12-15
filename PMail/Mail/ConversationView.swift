import AppKit
import PMailKit
import SwiftUI
import UniformTypeIdentifiers

/// An open conversation: the toolbar, the subject, then each message, newest first (older ones folded to a line), with
/// Reply (the thing to do next), Reply all and Forward under the newest.
struct ConversationView: View {
    let app: AppModel
    let session: AccountSession
    let mail: MailViewModel

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 2) {
                IconButton(symbol: "arrow.left", help: "Back to \(mail.listTitle)") { mail.closeConversation() }
                    .padding(.leading, 12)
                    .padding(.trailing, 8)
                if let queued = mail.openQueuedItem {
                    PawButton("Send Now", look: .blue, compact: true) { mail.sendQueuedNow(queued) }
                        .padding(.trailing, 4)
                    OutlinePillButton(title: queued.isScheduled ? "Cancel Send" : "Edit", symbol: "pencil", height: 34) { mail.editQueued(queued) }
                        .help(queued.isScheduled ? "Stop the scheduled send and open the message to edit" : "Take it out of the Outbox to edit")
                    IconButton(symbol: "trash", help: "Delete") { mail.deleteQueued(queued) }
                    if let sendAt = queued.sendAt {
                        Text("Sends \(AppClock.formatting.laterDate(sendAt))").font(.pm(12.5)).foregroundStyle(Theme.textSecondary)
                            .padding(.leading, 8)
                    } else if let error = queued.lastError {
                        Text("Not sent yet: \(error)").font(.pm(12.5)).foregroundStyle(Theme.danger).lineLimit(1).padding(.leading, 8)
                    }
                } else if let wake = mail.openSnoozeTime, let conversation = mail.openConversation {
                    OutlinePillButton(title: "Unsnooze", symbol: "tray.and.arrow.down", height: 34) { mail.unsnooze(conversation) }
                    Text("Snoozed until \(AppClock.formatting.laterDate(wake))").font(.pm(12.5)).foregroundStyle(Theme.textSecondary)
                        .padding(.leading, 8)
                } else if let conversation = mail.openConversation {
                    ConversationActions(app: app, mail: mail, targets: [conversation])
                }
                Spacer()
                IconButton(symbol: "chevron.left", help: help("Newer"), isDisabled: mail.neighbor(-1) == nil) {
                    if let newer = mail.neighbor(-1) { mail.open(newer) }
                }
                IconButton(symbol: "chevron.right", help: help("Older"), isDisabled: mail.neighbor(1) == nil) {
                    if let older = mail.neighbor(1) { mail.open(older) }
                }
                .padding(.trailing, 12)
            }
            .frame(height: 52)
            Divider().overlay(Theme.divider)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    subjectRow
                    if let error = mail.conversationError {
                        ErrorState(text: error) { if let conversation = mail.openConversation { mail.open(conversation) } }
                            .frame(height: 240)
                    } else if mail.isLoadingConversation && mail.openMessages.isEmpty {
                        ProgressView().controlSize(.small).frame(maxWidth: .infinity).padding(.top, 40)
                    } else {
                        // The message Reply answers: the newest that isn't a draft.
                        let newest = mail.openQueuedItem == nil ? mail.openMessages.last(where: { !$0.summary.isDraft }) : nil
                        ForEach(mail.shownMessages) { message in
                            if mail.expandedMessageIDs.contains(message.id) {
                                ExpandedMessage(app: app, session: session, mail: mail, message: message)
                            } else {
                                CollapsedMessage(mail: mail, message: message)
                            }
                            if message.id == newest?.id { replyButtons(to: message) }
                            Divider().overlay(Theme.divider).padding(.leading, 80).padding(.trailing, 28)
                        }
                    }
                }
                .padding(.bottom, 80)
            }
        }
    }

    /// An arrow's help, with where the conversation is in the list.
    private func help(_ title: String) -> String {
        mail.positionText.isEmpty ? title : "\(title) (\(mail.positionText))"
    }

    /// Reply as a paw button, then Reply all (when there's anyone else to reply to) and Forward, under the newest
    /// message.
    private func replyButtons(to message: MailMessage) -> some View {
        HStack(spacing: 10) {
            PawButton("Reply", look: .blue, compact: true) { app.reply(to: message, kind: .reply, in: session) }
            if message.summary.to.count + message.summary.cc.count > 1 {
                OutlinePillButton(title: "Reply all", symbol: "arrowshape.turn.up.left.2", height: 34) {
                    app.reply(to: message, kind: .replyAll, in: session)
                }
            }
            OutlinePillButton(title: "Forward", symbol: "arrowshape.turn.up.right", height: 34) {
                app.reply(to: message, kind: .forward, in: session)
            }
        }
        .padding(.leading, 80)
        .padding(.top, 6)
        .padding(.bottom, 28)
    }

    private var subjectRow: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(mail.openConversation?.subject.isEmpty == false ? mail.openConversation!.subject : "(no subject)")
                .font(.pm(22, .semibold))
                .foregroundStyle(Theme.textPrimary)
                .textSelection(.enabled)
            ForEach(chips, id: \.id) { folder in
                Chip(text: mail.displayName(for: folder), color: Theme.color(hexString: folder.colorHex),
                     onRemove: !mail.showsTrash && ((folder.kind == .label && folder.role == nil) || (mail.capabilities.usesLabels && folder.role != .inbox)) ? {
                         if let conversation = mail.openConversation { mail.perform(.removeLabel(folder.id), on: [conversation]) }
                     } : nil)
            }
            Spacer()
        }
        .padding(.leading, 80)
        .padding(.trailing, 28)
        .padding(.top, 24)
        .padding(.bottom, 16)
    }

    /// The folders and labels the conversation is in.
    private var chips: [MailFolder] {
        guard let conversation = mail.openConversation else { return [] }
        if mail.capabilities.usesLabels {
            return conversation.labelIDs.compactMap { mail.folder($0) }
                .filter { $0.role == nil || $0.role == .inbox }.sorted { ($0.role == .inbox ? 0 : 1, $0.name) < ($1.role == .inbox ? 0 : 1, $1.name) }
        }
        let places = Set(conversation.messages.compactMap(\.folderID)).compactMap { mail.folder($0) }
        guard mail.hasLabels else { return places }
        let labels = conversation.labelIDs.compactMap { mail.folder($0) }.filter { $0.kind == .label && $0.role == nil }
        return places + labels.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}

/// A message folded to one line: who, the start of the text and when.
private struct CollapsedMessage: View {
    let mail: MailViewModel
    let message: MailMessage
    @State private var hovering = false

    var body: some View {
        let sender = message.summary.from ?? MailAddress(email: "")
        HStack(spacing: 16) {
            Avatar(name: sender.name ?? "", email: sender.email, size: 40)
            Text(message.summary.isDraft ? "Draft" : sender.isSameMailbox(as: mail.account.email) ? "me" : sender.displayName)
                .font(.pm(14, message.summary.isUnread ? .bold : .semibold))
                .foregroundStyle(message.summary.isDraft ? Theme.danger : Theme.textPrimary)
                .frame(width: 180, alignment: .leading)
                .lineLimit(1)
            Text(message.summary.snippet.isEmpty ? HTMLText.snippet(from: message.textBody ?? "") : message.summary.snippet)
                .font(.pm(13.5))
                .foregroundStyle(Theme.textTertiary)
                .lineLimit(1)
            Spacer()
            Text(mail.formatting.listDate(message.summary.date)).font(.pm(12)).foregroundStyle(Theme.textSecondary)
        }
        .padding(.leading, 24)
        .padding(.trailing, 28)
        .frame(height: 64)
        .background(hovering ? Theme.hover.opacity(0.5) : .clear)
        .contentShape(Rectangle())
        .onTapGesture {
            // A draft opens to carry on writing it.
            if message.summary.isDraft { mail.editDraft(message.summary) } else { mail.toggleExpanded(message.id) }
        }
        .onHover { hovering = $0 }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint(message.summary.isDraft ? "Opens the draft to edit it" : "Shows the whole message")
    }
}

/// A whole message: who sent it to whom and when, its body, and its files.
private struct ExpandedMessage: View {
    let app: AppModel
    let session: AccountSession
    let mail: MailViewModel
    let message: MailMessage
    @State private var bodyHeight: CGFloat = 60
    @State private var isOverLink = false
    @State private var showsDetails = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let summary = message.summary
        let sender = summary.from ?? MailAddress(email: "")
        HStack(alignment: .top, spacing: 16) {
            Avatar(name: sender.name ?? "", email: sender.email, size: 40)
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(sender.displayName).font(.pm(14.5, .semibold)).foregroundStyle(Theme.textPrimary).textSelection(.enabled)
                    if sender.name != nil {
                        Text("<\(sender.email)>").font(.pm(12.5)).foregroundStyle(Theme.textSecondary).textSelection(.enabled)
                    }
                    Spacer(minLength: 8)
                    Text(mail.formatting.messageDate(summary.date)).font(.pm(12.5)).foregroundStyle(Theme.textSecondary)
                    // A draft isn't mail yet: it's edited or thrown away, not starred or replied to.
                    if summary.isDraft, mail.openQueuedItem == nil {
                        Text("Draft").font(.pm(12.5, .semibold)).foregroundStyle(Theme.danger)
                        Button("Edit") { mail.editDraft(summary) }.help("Carry on writing this draft")
                        Button("Discard") { mail.discardDraft(summary) }.help("Throw this draft away")
                    }
                    // A message waiting to be sent has nothing to star or reply to yet.
                    if mail.openQueuedItem == nil, !summary.isDraft {
                        if mail.capabilities.canStar, !mail.showsTrash {
                            IconButton(symbol: summary.isStarred ? "star.fill" : "star", help: summary.isStarred ? "Starred" : "Not starred",
                                       size: 30, iconSize: 14, tint: summary.isStarred ? Theme.star : Theme.icon) {
                                mail.perform(summary.isStarred ? .unstar : .star, onMessage: summary)
                            }
                        }
                        IconButton(symbol: "arrowshape.turn.up.left", help: "Reply", size: 30, iconSize: 14) {
                            app.reply(to: message, kind: .reply, in: session)
                        }
                        Menu {
                            Button("Reply") { app.reply(to: message, kind: .reply, in: session) }
                            Button("Reply all") { app.reply(to: message, kind: .replyAll, in: session) }
                            Button("Forward") { app.reply(to: message, kind: .forward, in: session) }
                            Divider()
                            Button("Delete this message") { mail.perform(.trash, onMessage: summary) }
                            Button("Mark unread from here") { mail.perform(.markUnread, onMessage: summary); mail.closeConversation() }
                            Divider()
                            if message.rawSource != nil || mail.openQueuedItem == nil { Button("Download message") { saveOriginal() } }
                            if let unsubscribe = message.listUnsubscribe.flatMap(unsubscribeURL) {
                                Button("Unsubscribe") { NSWorkspace.shared.open(unsubscribe) }
                            }
                        } label: {
                            Image(systemName: "ellipsis").rotationEffect(.degrees(90)).foregroundStyle(Theme.icon)
                        }
                        .menuStyle(.borderlessButton)
                        .menuIndicator(.hidden)
                        .frame(width: 30, height: 30)
                        .help("More")
                    }
                }
                Button { showsDetails.toggle() } label: {
                    HStack(spacing: 3) {
                        Text(recipientsLine).font(.pm(12)).foregroundStyle(Theme.textSecondary).lineLimit(1)
                        Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold)).foregroundStyle(Theme.textSecondary)
                    }
                }
                .buttonStyle(.plain)
                .popover(isPresented: $showsDetails, arrowEdge: .bottom) { MessageDetails(mail: mail, message: message) }
                if let warning = mail.phishingWarnings[message.id] {
                    PhishingBanner(mail: mail, message: summary, warning: warning).padding(.top, 8)
                } else if let mark = mail.junkMarks[message.id] {
                    JunkBanner(mail: mail, message: summary, mark: mark).padding(.top, 8)
                }
                if MessageHTML.hasRemoteContent(message), !mail.showsImages(for: message) {
                    HStack(spacing: 8) {
                        Image(systemName: "photo").font(.system(size: 12)).foregroundStyle(Theme.textSecondary)
                        Text("Pictures in this message are hidden.").font(.pm(12.5)).foregroundStyle(Theme.textSecondary)
                        Button("Show pictures") { mail.imagesShownFor.insert(message.id) }.buttonStyle(.link).font(.pm(12.5))
                        if let email = summary.from?.email.lowercased() {
                            Text("·").foregroundStyle(Theme.textTertiary)
                            Button("Always show pictures from \(summary.from?.email ?? "")") { mail.trustedImageSenders.insert(email) }
                                .buttonStyle(.link).font(.pm(12.5))
                        }
                    }
                    .padding(.vertical, 9)
                    .padding(.horizontal, 14)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.chip.opacity(0.5)))
                    .padding(.top, 10)
                }
                let onCard = colorScheme == .dark && !(message.htmlBody?.isEmpty ?? true)
                MessageBodyView(message: message, loadsRemoteImages: mail.showsImages(for: message), cache: mail.remoteContentCache, height: $bodyHeight,
                                isOverLink: $isOverLink) { url in
                    app.handleMailto(url)
                }
                .linkCursor(isOverLink)
                .frame(height: bodyHeight)
                .padding(onCard ? 16 : 0)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(onCard ? Color.white : .clear))
                .padding(.top, 16)
                if let file = message.attachments.first(where: { Invitation.isCalendarFile(mimeType: $0.mimeType, filename: $0.filename) }) {
                    InvitationCard(app: app, mail: mail, message: message, file: file)
                        .padding(.top, 16)
                }
                if !message.attachments.isEmpty {
                    AttachmentStrip(app: app, mail: mail, message: message)
                        .padding(.top, 16)
                }
            }
        }
        .padding(.leading, 24)
        .padding(.trailing, 28)
        .padding(.vertical, 18)
    }

    private var recipientsLine: String {
        let me = mail.account.email
        let names = (message.summary.to + message.summary.cc).map { $0.isSameMailbox(as: me) ? "me" : $0.shortName }
        return names.isEmpty ? "to undisclosed recipients" : "to " + names.joined(separator: ", ")
    }

    private func unsubscribeURL(_ header: String) -> URL? {
        let links = header.split(separator: ",").map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " <>")) }
        return (links.first { $0.hasPrefix("https://") } ?? links.first { $0.hasPrefix("mailto:") }).flatMap(URL.init(string:))
    }

    /// Saves the message as it came from the server. A copy kept on this Mac doesn't keep that, so it's fetched. It
    /// carries the message's files with it, so with attachments scanned, one that has any is checked first.
    private func saveOriginal() {
        let service = mail.service
        let summary = message.summary
        Task {
            do {
                var source = message.rawSource
                if source == nil { source = try await service.loadMessage(summary).rawSource }
                guard let source else { throw PMailError.notFound }
                if !(message.attachments + message.inlineParts).isEmpty,
                   !(await HealthyPaws.shared.allows(source, name: fileName, remove: mail.removal(of: summary))) { return }
                save(source)
            } catch {
                app.report(error, doing: "Downloading the message")
            }
        }
    }

    private var fileName: String {
        (message.summary.subject.isEmpty ? "Message" : message.summary.subject).replacingOccurrences(of: "/", with: "-") + ".eml"
    }

    private func save(_ data: Data) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = fileName
        panel.allowedContentTypes = [UTType(filenameExtension: "eml") ?? .data]
        if panel.runModal() == .OK, let url = panel.url { try? data.write(to: url) }
    }
}

/// From, to, cc, date and subject of a message, from "to me ▾".
private struct MessageDetails: View {
    let mail: MailViewModel
    let message: MailMessage

    var body: some View {
        let summary = message.summary
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 6) {
            row("from:", summary.from.map { [$0] } ?? [])
            if !message.replyTo.isEmpty { row("reply-to:", message.replyTo) }
            row("to:", summary.to)
            if !summary.cc.isEmpty { row("cc:", summary.cc) }
            if !message.bcc.isEmpty { row("bcc:", message.bcc) }
            GridRow {
                Text("date:").foregroundStyle(Theme.textSecondary)
                Text(summary.date.formatted(date: .abbreviated, time: .shortened)).textSelection(.enabled)
            }
            GridRow {
                Text("subject:").foregroundStyle(Theme.textSecondary)
                Text(summary.subject).textSelection(.enabled)
            }
        }
        .font(.pm(12))
        .foregroundStyle(Theme.textPrimary)
        .padding(16)
        .frame(maxWidth: 480)
    }

    private func row(_ label: String, _ addresses: [MailAddress]) -> some View {
        GridRow {
            Text(label).foregroundStyle(Theme.textSecondary)
            Text(addresses.map(\.formatted).joined(separator: ",\n")).textSelection(.enabled)
        }
    }
}

/// A calendar invitation in a message, on a card under its calendar tile: the event, who sent it and Going? Yes, No or
/// Maybe (the answer goes to the organizer), or that it was cancelled, or a guest's answer.
private struct InvitationCard: View {
    static let spamNote = "This email is spam, so PMail leaves your calendar as it is."

    let app: AppModel
    let mail: MailViewModel
    let message: MailMessage
    let file: Attachment
    @State private var invitation: Invitation?

    var body: some View {
        // Something is always there, so the file is read even before there's a card to show.
        ZStack(alignment: .topLeading) {
            if let invitation, let calendar = mail.session?.calendar {
                card(invitation, calendar)
            } else {
                Color.clear.frame(height: 0)
            }
        }
        // Again once it's no longer spam (Not Spam, Not Junk).
        .task(id: [message.id, String(mail.isSpam(message.summary))]) {
            invitation = await load()
            // An invitation for the account goes on its calendar as it's read, if it isn't there yet. Never from spam.
            guard let invitation, await mail.allowsOnCalendar(message.summary) else { return }
            await mail.session?.calendar.takeIn(invitation)
        }
    }

    private func load() async -> Invitation? {
        var data = file.data
        if data == nil { data = try? await mail.service.loadAttachment(file, in: message.summary) }
        // Nothing from a file HealthyPaws hasn't passed goes on the screen or the calendar.
        guard let data, await HealthyPaws.shared.isClean(data, name: file.filename) else { return nil }
        return Invitation.read(data, ownerEmail: mail.account.email, sender: message.summary.credibleFrom)
    }

    private func card(_ invitation: Invitation, _ calendar: CalendarViewModel) -> some View {
        let event = invitation.event
        return HStack(alignment: .top, spacing: 14) {
            IconTile(symbol: invitation.method == .cancel ? "calendar.badge.minus" : "calendar",
                     palette: invitation.method == .cancel ? .coral : .blue, size: 40)
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: event.shownTitle).font(.pm(15, .semibold)).foregroundStyle(Theme.textPrimary)
                    .strikethrough(invitation.method == .cancel)
                Text(calendar.formatting.eventTime(start: event.start, end: event.end, isAllDay: event.isAllDay, includeDate: true))
                    .font(.pm(13)).foregroundStyle(Theme.textSecondary)
                if let location = event.location, !location.isEmpty {
                    Text(location).font(.pm(13)).foregroundStyle(Theme.textSecondary).lineLimit(1)
                }
                // An older email: the calendar has the time it changed to.
                if let now = calendar.changedTime(of: invitation) {
                    Label("Changed since: \(calendar.formatting.eventTime(start: now.start, end: now.end, isAllDay: now.isAllDay, includeDate: true))",
                          systemImage: "arrow.triangle.2.circlepath")
                        .font(.pm(12)).foregroundStyle(Theme.textSecondary)
                }
                status(invitation, calendar).padding(.top, 6)
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(maxWidth: 560, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.surfaceRaised))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.divider))
    }

    @ViewBuilder
    private func status(_ invitation: Invitation, _ calendar: CalendarViewModel) -> some View {
        // The organizer by name: the invitation's, or the sender's when they sent it themselves.
        let sender = message.summary.from
        let organizer = invitation.organizer.map { address in
            address.name.flatMap { $0.isEmpty ? nil : $0 }
                ?? (sender?.isSameMailbox(as: address.email) == true ? sender?.name : nil)
                ?? address.email
        } ?? "The organizer"
        switch invitation.method {
        // No answering spam: that would put it on the calendar, and tell its sender the address is read.
        case _ where mail.isSpam(message.summary):
            Text(Self.spamNote).font(.pm(12)).foregroundStyle(Theme.textSecondary)
        case .request where !(invitation.organizer?.isSameMailbox(as: mail.account.email) ?? false):
            let current = calendar.currentAnswer(to: invitation)
            VStack(alignment: .leading, spacing: 10) {
                Text("\(organizer) invited you.").font(.pm(12.5)).foregroundStyle(Theme.textSecondary)
                HStack(spacing: 8) {
                    Text("Going?").font(.pm(13, .semibold)).foregroundStyle(Theme.textPrimary).padding(.trailing, 2)
                    ForEach([AttendeeResponse.accepted, .declined, .tentative], id: \.self) { response in
                        answerButton(response, current: current, organizer: organizer, invitation: invitation, calendar: calendar)
                    }
                }
            }
        case .cancel:
            Text("\(organizer) canceled this event.").font(.pm(12.5)).foregroundStyle(Theme.textSecondary)
        case .reply:
            if let replier = invitation.replier {
                let name = replier.address.name ?? replier.address.email
                let said = switch replier.response {
                case .accepted: "is going."
                case .declined: "isn’t going."
                case .tentative: "might go."
                case .needsAction: "hasn’t answered yet."
                }
                Text("\(name) \(said)").font(.pm(12.5)).foregroundStyle(Theme.textSecondary)
            }
        default:
            EmptyView()
        }
    }

    /// Yes, No or Maybe: the answer given is filled, green for Yes, red for No and blue for Maybe, with a tick; the
    /// others are outlined.
    @ViewBuilder
    private func answerButton(_ response: AttendeeResponse, current: AttendeeResponse?, organizer: String, invitation: Invitation,
                              calendar: CalendarViewModel) -> some View {
        let title = switch response {
        case .accepted: "Yes"
        case .declined: "No"
        default: "Maybe"
        }
        let answer = { calendar.answer(invitation, with: response) }
        Group {
            if current == response {
                Button(title, action: answer)
                    .buttonStyle(PawButtonStyle(symbol: "checkmark", look: response == .accepted ? .green : response == .declined ? .red : .blue,
                                                compact: true))
                    .accessibilityAddTraits(.isSelected)
            } else {
                OutlinePillButton(title: title, height: 34, action: answer)
            }
        }
        .help("Your answer goes to \(organizer)")
    }
}

/// A message's files as cards: click one to save it to Downloads; right-click for more.
private struct AttachmentStrip: View {
    let app: AppModel
    let mail: MailViewModel
    let message: MailMessage
    /// The contents of the files fetched to open or save, by message and file.
    @State private var fetched: [String: Data] = [:]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Divider().overlay(Theme.divider)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 180, maximum: 200), spacing: 12, alignment: .leading)], alignment: .leading, spacing: 12) {
                ForEach(message.attachments) { attachment in
                    let isCalendarFile = Invitation.isCalendarFile(mimeType: attachment.mimeType, filename: attachment.filename)
                    AttachmentCard(attachment: attachment, data: attachment.data ?? fetched[key(attachment)],
                                   review: { data, flag in review(attachment, data, flag) },
                                   save: { open in Task { await save(attachment, open: open) } },
                                   saveAs: { Task { await saveAs(attachment) } },
                                   showInCalendar: isCalendarFile ? { Task { await showInCalendar(attachment) } } : nil)
                }
            }
        }
    }

    private func key(_ attachment: Attachment) -> String { message.id + "/" + attachment.id }

    /// What HealthyPaws flagged in a file, with what can be done about it.
    private func review(_ attachment: Attachment, _ data: Data, _ flag: FileFlag) {
        Task {
            await HealthyPaws.shared.settle(flag, data, name: attachment.filename, remove: mail.removal(of: message.summary))
        }
    }

    /// A file's contents, to open or save. With attachments scanned, only once HealthyPaws has passed it, or it has been
    /// marked as safe.
    private func data(for attachment: Attachment) async -> Data? {
        let data: Data
        if let loaded = attachment.data {
            data = loaded
        } else {
            do {
                data = try await mail.service.loadAttachment(attachment, in: message.summary)
            } catch {
                app.report(error, doing: "Downloading “\(attachment.filename)”")
                return nil
            }
        }
        // Kept so its card can say what's made of it.
        fetched[key(attachment)] = data
        let healthyPaws = HealthyPaws.shared
        guard healthyPaws.gatesAttachments, !healthyPaws.isKnownClean(data) else { return data }
        // Said only when it takes a moment, as the first check after HealthyPaws opens can.
        let note = "Checking “\(attachment.filename)” with HealthyPaws…"
        let saying = Task {
            try await Task.sleep(for: .milliseconds(600))
            app.show(note, duration: 120)
        }
        let passed = await healthyPaws.allows(data, name: attachment.filename, remove: mail.removal(of: message.summary)) {
            saying.cancel()
            if app.toast?.text == note { app.dismissToast() }
        }
        return passed ? data : nil
    }

    /// Shows a calendar file's event in PMail's calendar (taking an invitation for the account in first), rather than
    /// handing the file to another calendar app.
    private func showInCalendar(_ attachment: Attachment) async {
        guard await mail.allowsOnCalendar(message.summary) else {
            app.show(InvitationCard.spamNote)
            return
        }
        guard let data = await data(for: attachment), let calendar = mail.session?.calendar,
              let invitation = Invitation.read(data, ownerEmail: mail.account.email, sender: message.summary.credibleFrom) else {
            app.show("PMail couldn’t read the event in “\(attachment.filename)”.")
            return
        }
        await calendar.takeIn(invitation)
        app.show(.calendar)
        calendar.go(to: invitation.event.start)
        if let event = await calendar.event(withUID: invitation.uid, near: invitation.event) { calendar.selectedEventKey = event.key }
    }

    /// Saves to Downloads under a name not already taken, and opens it or offers to show it.
    private func save(_ attachment: Attachment, open: Bool) async {
        guard let data = await data(for: attachment),
              let downloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first else { return }
        let name = attachment.filename.isEmpty ? "Attachment" : attachment.filename.replacingOccurrences(of: "/", with: "-")
        var url = downloads.appendingPathComponent(name)
        var copy = 1
        let base = url.deletingPathExtension().lastPathComponent
        let ext = url.pathExtension
        while FileManager.default.fileExists(atPath: url.path) {
            copy += 1
            url = downloads.appendingPathComponent("\(base) \(copy)" + (ext.isEmpty ? "" : ".\(ext)"))
        }
        do {
            try data.write(to: url)
            if open {
                NSWorkspace.shared.open(url)
            } else {
                app.show("Saved “\(url.lastPathComponent)” to Downloads.", actionTitle: "Show") {
                    NSWorkspace.shared.activateFileViewerSelecting([url])
                }
            }
        } catch {
            app.report(error, doing: "Saving “\(name)”")
        }
    }

    private func saveAs(_ attachment: Attachment) async {
        guard let data = await data(for: attachment) else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = attachment.filename
        if panel.runModal() == .OK, let url = panel.url {
            do { try data.write(to: url) } catch { app.report(error, doing: "Saving “\(attachment.filename)”") }
        }
    }
}

private struct AttachmentCard: View {
    let attachment: Attachment
    /// Its contents, once PMail has them.
    let data: Data?
    /// Shows what HealthyPaws flagged in it, to mark it as safe or move the email to the Trash.
    let review: (Data, FileFlag) -> Void
    let save: (_ open: Bool) -> Void
    let saveAs: () -> Void
    /// For a calendar file: shows its event in PMail's calendar, which a click does instead of saving it.
    var showInCalendar: (() -> Void)?
    @State private var hovering = false
    /// HealthyPaws has passed it, so a picture's preview shows.
    @State private var passed = false

    private var flag: FileFlag? {
        guard HealthyPaws.shared.gatesAttachments, let data, case let .flagged(flag)? = HealthyPaws.shared.problem(with: data)
        else { return nil }
        return flag
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack {
                Rectangle().fill(Theme.chip.opacity(0.5))
                if let flag {
                    if let system = flag.system {
                        SystemBadge(system: system, size: 40)
                    } else {
                        Image(systemName: "exclamationmark.shield.fill").font(.system(size: 38)).foregroundStyle(Theme.danger)
                    }
                } else if attachment.mimeType.hasPrefix("image/"), passed || !HealthyPaws.shared.gatesAttachments,
                   let data = attachment.data, let image = NSImage(data: data) {
                    Image(nsImage: image).resizable().scaledToFill()
                } else {
                    Image(nsImage: NSWorkspace.shared.icon(for: UTType(mimeType: attachment.mimeType) ?? .data))
                        .resizable().frame(width: 48, height: 48)
                }
            }
            .frame(height: 96)
            .clipped()
            HStack(spacing: 8) {
                Image(systemName: flag == nil ? "doc" : "exclamationmark.triangle.fill").font(.system(size: 12))
                    .foregroundStyle(flag == nil ? Theme.icon : Theme.danger)
                VStack(alignment: .leading, spacing: 1) {
                    Text(attachment.filename.isEmpty ? "Attachment" : attachment.filename).font(.pm(12.5, .medium)).lineLimit(1)
                    if let flag {
                        Text(flag.label).font(.pm(11, .semibold)).foregroundStyle(Theme.danger).lineLimit(1)
                    } else {
                        Text(MailFormatting().fileSize(attachment.size)).font(.pm(11)).foregroundStyle(Theme.textSecondary)
                    }
                }
                Spacer(minLength: 0)
                if hovering, flag == nil {
                    Image(systemName: "arrow.down.to.line").font(.system(size: 12)).foregroundStyle(Theme.icon)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 9)
        }
        .frame(width: 190)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.surfaceRaised))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(flag == nil ? Theme.divider : Theme.danger))
        .shadow(color: .black.opacity(hovering ? 0.12 : 0), radius: 4, y: 2)
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { if let showInCalendar { showInCalendar() } else { save(true) } }
        .onTapGesture { if let showInCalendar { showInCalendar() } else { save(false) } }
        .onHover { hovering = $0 }
        .contextMenu {
            if let data, let flag {
                Button("Mark as Safe or Remove…") { review(data, flag) }
            } else {
                if let showInCalendar {
                    Button("Show in Calendar") { showInCalendar() }
                } else {
                    Button("Open") { save(true) }
                }
                Button("Save to Downloads") { save(false) }
                Button("Save As…") { saveAs() }
            }
        }
        .help(flag != nil ? "HealthyPaws flagged this file. Click to see why and what you can do."
              : showInCalendar == nil ? "Click to save to Downloads, double-click to open" : "Click to show it in the calendar")
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .task(id: [attachment.hashValue, HealthyPaws.shared.gatesAttachments ? 1 : 0, flag == nil ? 0 : 1]) {
            passed = false
            // A file PMail already holds is checked as it's shown, so a flagged one is marked before anyone tries it.
            guard HealthyPaws.shared.gatesAttachments, let data = attachment.data else { return }
            passed = await HealthyPaws.shared.isClean(data, name: attachment.filename)
        }
    }
}

/// Above a message left in the inbox marked as junk or as from a blocked sender: what PMail thinks, with Not Junk (or
/// Unblock) and a move to the Junk folder.
private struct JunkBanner: View {
    let mail: MailViewModel
    let message: MessageSummary
    let mark: JunkMarks.Mark

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: mark == .junk ? "xmark.bin" : "hand.raised").foregroundStyle(mark == .junk ? Theme.junk : Theme.textSecondary)
                .padding(.trailing, 2)
            Text(mark == .junk ? "PMail thinks this message is junk." : "This message is from a sender you blocked.")
                .font(.pm(12.5, .medium)).foregroundStyle(Theme.textPrimary)
            Button(mark == .junk ? "Not Junk" : "Unblock") {
                if mark == .junk { mail.notJunk(message) } else { mail.unblockSender(of: message) }
            }
            .buttonStyle(.link).font(.pm(12.5))
            if mail.canReportSpam {
                Text("·").foregroundStyle(Theme.textTertiary)
                Button("Move to \(mail.spamFolderName)") { mail.perform(.markSpam, onMessage: message) }
                    .buttonStyle(.link).font(.pm(12.5))
            }
        }
        .padding(.vertical, 9)
        .padding(.horizontal, 14)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill((mark == .junk ? Theme.junk : Theme.chip).opacity(mark == .junk ? 0.12 : 0.5)))
    }
}
