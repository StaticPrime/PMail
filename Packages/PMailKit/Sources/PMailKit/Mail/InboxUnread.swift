import Foundation

/// What filing mail away does to the inbox's unread count, worked out on the Mac, so the count follows at once rather
/// than once the change has reached the server and the count is loaded again.
public enum InboxUnread {
    /// The change in the inbox's unread count when `action` is taken on `messages`: less what it takes out of the
    /// inbox unread, more what it brings in. Counted in messages, or in conversations where the service counts those
    /// (Gmail: a conversation counts while any of its messages is in the inbox and any is unread, judged from all of
    /// each one's messages in `conversations`). `listedIn`: the folder the messages were listed in, for messages that
    /// don't say which folder they're in.
    public static func change(of action: MailAction, on messages: [MessageSummary], in conversations: [[MessageSummary]] = [],
                              folders: [MailFolder], listedIn: String?, countsConversations: Bool) -> Int {
        guard let inbox = folders.first(where: { $0.role == .inbox })?.id else { return 0 }
        var roles: [String: FolderRole] = [:]
        for folder in folders { if let role = folder.role, roles[folder.id] == nil { roles[folder.id] = role } }
        let known = Set(folders.map(\.id))
        guard let effect = Effect(action, inbox: inbox, roles: roles) else { return 0 }

        // Where a message is before the action: in the inbox or not, and kept (not in the trash or spam).
        func before(_ message: MessageSummary) -> Place {
            let folder = message.folderID.flatMap { known.contains($0) ? $0 : nil } ?? listedIn
            let role = folder.flatMap { roles[$0] }
            let kept = role != .trash && role != .spam
            let inInbox = message.folderID == inbox || message.labelIDs.contains(inbox) || folder == inbox
            return Place(inInbox: inInbox && kept, kept: kept)
        }
        let acted = Set(messages.map(\.id))
        func after(_ message: MessageSummary) -> Place {
            let place = before(message)
            return acted.contains(message.id) ? effect.apply(to: place) : place
        }

        if !countsConversations {
            var seen = Set<String>()
            return messages.reduce(0) { total, message in
                guard message.isUnread, seen.insert(message.id).inserted else { return total }
                return total + (after(message).inInbox ? 1 : 0) - (before(message).inInbox ? 1 : 0)
            }
        }
        // Each conversation the action touches, with all of its messages that are known.
        var groups = conversations.filter { $0.contains { acted.contains($0.id) } }
        let grouped = Set(groups.flatMap { $0.map(\.id) })
        var loose: [String: [MessageSummary]] = [:]
        var order: [String] = []
        for message in messages where !grouped.contains(message.id) {
            let thread = message.threadID ?? message.id
            if loose[thread] == nil { order.append(thread) }
            loose[thread, default: []].append(message)
        }
        groups += order.compactMap { loose[$0] }
        func counted(_ group: [MessageSummary], _ place: (MessageSummary) -> Place) -> Bool {
            group.contains { place($0).inInbox } && group.contains { $0.isUnread && place($0).kept }
        }
        return groups.reduce(0) { total, group in
            total + (counted(group, after) ? 1 : 0) - (counted(group, before) ? 1 : 0)
        }
    }

    private struct Place {
        var inInbox: Bool
        var kept: Bool
    }

    /// What an action does to where a message is, for the inbox's count.
    private enum Effect {
        /// Out of the inbox, still kept (archived, or moved to another folder or label).
        case leaves
        /// Out of the inbox into the trash or spam, or gone.
        case discards
        /// Into the inbox, out of the trash or spam.
        case arrives

        /// Nil for an action that doesn't move mail in or out of the inbox.
        init?(_ action: MailAction, inbox: String, roles: [String: FolderRole]) {
            switch action {
            case .archive: self = .leaves
            case .trash, .markSpam, .deleteForever: self = .discards
            case .moveToInbox, .notSpam: self = .arrives
            case let .removeLabel(label):
                guard label == inbox else { return nil }
                self = .leaves
            case let .move(target):
                if target == inbox { self = .arrives; return }
                switch roles[target] {
                case .trash?, .spam?: self = .discards
                // Gmail stars or marks important for these, and won't move into Sent or Drafts.
                case .starred?, .important?, .sent?, .drafts?: return nil
                default: self = .leaves
                }
            default:
                return nil
            }
        }

        func apply(to place: Place) -> Place {
            switch self {
            case .leaves: Place(inInbox: false, kept: true)
            case .discards: Place(inInbox: false, kept: false)
            case .arrives: Place(inInbox: true, kept: true)
            }
        }
    }
}
