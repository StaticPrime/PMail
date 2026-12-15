import Foundation
import Testing
@testable import PMailKit

@Suite("The inbox's unread count as mail is filed away")
struct InboxUnreadTests {
    // An IMAP account: a message is in one folder, and the count is in messages.
    private let folders = [MailFolder(id: "INBOX", name: "Inbox", role: .inbox), MailFolder(id: "Archive", name: "Archive", role: .archive),
                           MailFolder(id: "Trash", name: "Trash", role: .trash), MailFolder(id: "Junk", name: "Junk", role: .spam),
                           MailFolder(id: "Sent", name: "Sent", role: .sent), MailFolder(id: "Projects", name: "Projects")]

    private func change(_ action: MailAction, _ messages: [MessageSummary], listedIn: String? = "INBOX") -> Int {
        InboxUnread.change(of: action, on: messages, folders: folders, listedIn: listedIn, countsConversations: false)
    }

    private func message(_ id: String, in folder: String?, unread: Bool = true) -> MessageSummary {
        MessageSummary(id: id, threadID: "t-\(id)", folderID: folder, isUnread: unread)
    }

    @Test func messagesLeavingTheInbox() {
        let mail = [message("a", in: "INBOX"), message("b", in: "INBOX"), message("c", in: "INBOX", unread: false)]
        for action in [MailAction.trash, .archive, .markSpam, .deleteForever, .move(toFolderID: "Projects"), .move(toFolderID: "Trash")] {
            #expect(change(action, mail) == -2, "\(action)")
        }
        // A reply from Sent in the same conversation was never in the inbox's count.
        #expect(change(.trash, [message("a", in: "INBOX"), message("sent", in: "Sent")]) == -1)
        // The same message twice counts once.
        #expect(change(.trash, [message("a", in: "INBOX"), message("a", in: "INBOX")]) == -1)
    }

    @Test func messagesComingIn() {
        #expect(change(.notSpam, [message("j", in: "Junk"), message("k", in: "Junk", unread: false)], listedIn: "Junk") == 1)
        #expect(change(.moveToInbox, [message("x", in: "Archive")], listedIn: "Archive") == 1)
        #expect(change(.move(toFolderID: "INBOX"), [message("p", in: "Projects")], listedIn: "Projects") == 1)
        // Already in the inbox: no change.
        #expect(change(.moveToInbox, [message("a", in: "INBOX")]) == 0)
    }

    @Test func nothingElseChangesIt() {
        // Mail elsewhere going elsewhere, and actions that don't file anything away.
        #expect(change(.trash, [message("x", in: "Archive")], listedIn: "Archive") == 0)
        #expect(change(.move(toFolderID: "Archive"), [message("p", in: "Projects")], listedIn: "Projects") == 0)
        for action in [MailAction.markRead, .markUnread, .star, .unstar, .addLabel("Projects"), .removeLabel("Projects")] {
            #expect(change(action, [message("a", in: "INBOX")]) == 0, "\(action)")
        }
        // An account with no inbox listed yet.
        #expect(InboxUnread.change(of: .trash, on: [message("a", in: "INBOX")], folders: [], listedIn: "INBOX", countsConversations: false) == 0)
    }

    @Test func messagesThatDontSayWhereTheyAre() {
        // Where they were listed decides, for a folder that isn't named or isn't one of the account's.
        #expect(change(.trash, [message("a", in: nil)]) == -1)
        #expect(change(.trash, [message("a", in: "somewhere-else")]) == -1)
        #expect(change(.trash, [message("a", in: nil)], listedIn: "Projects") == 0)
        #expect(change(.notSpam, [message("a", in: nil)], listedIn: "Junk") == 1)
    }

    // Gmail kept on the Mac: labels, each message in All Mail, Spam or Trash, and the count in conversations.
    private let gmail = [MailFolder(id: "INBOX", name: "Inbox", role: .inbox), MailFolder(id: "[Gmail]/All Mail", name: "All Mail", role: .allMail),
                         MailFolder(id: "[Gmail]/Trash", name: "Trash", role: .trash), MailFolder(id: "[Gmail]/Spam", name: "Spam", role: .spam),
                         MailFolder(id: "[Gmail]/Starred", name: "Starred", role: .starred), MailFolder(id: "Family", name: "Family", kind: .label)]

    private func gmailChange(_ action: MailAction, _ messages: [MessageSummary], in conversations: [[MessageSummary]] = [],
                             listedIn: String? = "INBOX") -> Int {
        InboxUnread.change(of: action, on: messages, in: conversations, folders: gmail, listedIn: listedIn, countsConversations: true)
    }

    private func gmailMessage(_ id: String, thread: String, inbox: Bool = true, unread: Bool = true, place: String = "[Gmail]/All Mail") -> MessageSummary {
        MessageSummary(id: id, threadID: thread, folderID: place, labelIDs: inbox ? ["INBOX", "Family"] : ["Family"], isUnread: unread)
    }

    @Test func gmailCountsConversations() {
        let first = [gmailMessage("a1", thread: "a"), gmailMessage("a2", thread: "a")]
        let second = [gmailMessage("b1", thread: "b"), gmailMessage("b2", thread: "b", unread: false)]
        // Two conversations with three unread messages between them are two in the count.
        #expect(gmailChange(.trash, first + second, in: [first, second]) == -2)
        #expect(gmailChange(.archive, first + second, in: [first, second]) == -2)
        #expect(gmailChange(.move(toFolderID: "Family"), first, in: [first]) == -1)
        #expect(gmailChange(.removeLabel("INBOX"), first, in: [first]) == -1)
        // Without their conversations, messages are put together by Gmail's conversation ID.
        #expect(gmailChange(.trash, first + second) == -2)
    }

    @Test func gmailKeepsCountingWhatsLeftOfAConversation() {
        let thread = [gmailMessage("m1", thread: "m"), gmailMessage("m2", thread: "m"), gmailMessage("m3", thread: "m", unread: false)]
        // One unread message deleted while another stays: still one unread conversation.
        #expect(gmailChange(.trash, [thread[0]], in: [thread]) == 0)
        // Both unread ones deleted, the read one still in the inbox: no longer unread.
        #expect(gmailChange(.trash, [thread[0], thread[1]], in: [thread]) == -1)
        // Archived, they're still unread in All Mail, and the read one keeps the conversation in the inbox, as Gmail counts it.
        #expect(gmailChange(.archive, [thread[0], thread[1]], in: [thread]) == 0)
        // An unread message archived earlier counts while the conversation has a message in the inbox.
        let mixed = [gmailMessage("r1", thread: "r", unread: false), gmailMessage("r2", thread: "r", inbox: false)]
        #expect(gmailChange(.archive, [mixed[0]], in: [mixed]) == -1)
    }

    @Test func gmailMovesThatDontLeaveTheInbox() {
        let thread = [gmailMessage("s1", thread: "s")]
        #expect(gmailChange(.move(toFolderID: "[Gmail]/Starred"), thread, in: [thread]) == 0)
        #expect(gmailChange(.removeLabel("Family"), thread, in: [thread]) == 0)
        #expect(gmailChange(.addLabel("Family"), thread, in: [thread]) == 0)
    }

    @Test func gmailMailComingIn() {
        let spam = [gmailMessage("x1", thread: "x", inbox: false, place: "[Gmail]/Spam")]
        #expect(gmailChange(.notSpam, spam, in: [spam], listedIn: "[Gmail]/Spam") == 1)
        let trashed = [gmailMessage("y1", thread: "y", inbox: false, place: "[Gmail]/Trash")]
        #expect(gmailChange(.move(toFolderID: "INBOX"), trashed, in: [trashed], listedIn: "[Gmail]/Trash") == 1)
        // A conversation already counted stays one.
        let counted = [gmailMessage("z1", thread: "z"), gmailMessage("z2", thread: "z", inbox: false)]
        #expect(gmailChange(.moveToInbox, [counted[1]], in: [counted], listedIn: "Family") == 0)
    }
}
