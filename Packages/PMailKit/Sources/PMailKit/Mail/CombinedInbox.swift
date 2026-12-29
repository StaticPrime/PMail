import Foundation

/// Several accounts' inboxes as one list, newest first. Each account's conversations come a page at a time, as its service
/// lists them, and `accountsNeeded` says whose next page must be loaded before the combined list is certain down to a row.
public struct CombinedInbox: Sendable {
    /// A conversation in the list, and the account whose inbox it's in. The same message sent to two of the accounts is two
    /// entries, one in each.
    public struct Entry: Sendable, Identifiable, Hashable {
        public var accountID: UUID
        public var conversation: Conversation
        /// Unique in the whole list: two accounts may use the same ID for a conversation.
        public var id: String { "\(accountID.uuidString)|\(conversation.id)" }

        public init(accountID: UUID, conversation: Conversation) {
            self.accountID = accountID
            self.conversation = conversation
        }
    }

    private struct Source: Sendable {
        var conversations: [Conversation] = []
        var pagesLoaded = 0
        var nextPageToken: String?
        var totalCount: Int?
        /// Its last page is here (or it can't be reached), so nothing more is waited for.
        var isComplete = false
        /// The date of the oldest conversation on the last page loaded: whatever is on the next one is older.
        var reachesBackTo: Date?
    }

    private var sources: [UUID: Source] = [:]
    /// Messages on their way out of an inbox, not shown meanwhile.
    private var hidden: [UUID: Set<String>] = [:]

    public init() {}

    // MARK: Loading

    /// Which accounts are in the list; the ones that aren't anymore go.
    public mutating func setAccounts(_ ids: [UUID]) {
        sources = sources.filter { ids.contains($0.key) }
        hidden = hidden.filter { ids.contains($0.key) }
        for id in ids where sources[id] == nil { sources[id] = Source() }
    }

    /// Forgets every conversation, keeping the accounts (another search, say).
    public mutating func clear() {
        for id in sources.keys { sources[id] = Source() }
    }

    /// The next page to ask an account for: its number and token.
    public func nextPage(of account: UUID) -> (index: Int, token: String?) {
        let source = sources[account]
        return (source?.pagesLoaded ?? 0, source?.nextPageToken)
    }

    /// Adds an account's next page, or with `startingOver` takes it as the account's first, in place of all it had.
    public mutating func add(_ page: ConversationPage, from account: UUID, startingOver: Bool = false) {
        guard var source = sources[account] else { return }
        if startingOver { source = Source() }
        for conversation in page.conversations {
            // Listed a page of messages at a time, a conversation can be on two pages: it's one row, with the messages of both.
            if let index = source.conversations.firstIndex(where: { $0.id == conversation.id }) {
                let known = source.conversations[index]
                let ids = Set(known.messages.map(\.id))
                let messages = known.messages + conversation.messages.filter { !ids.contains($0.id) }
                source.conversations[index] = Conversation(id: known.id, messages: messages,
                                                           messageCount: max(known.messageCount, conversation.messageCount))
            } else {
                source.conversations.append(conversation)
            }
        }
        source.pagesLoaded += 1
        source.nextPageToken = page.nextPageToken
        source.totalCount = page.totalCount
        source.isComplete = page.nextPageToken == nil
        source.reachesBackTo = page.conversations.map(\.date).min() ?? source.reachesBackTo
        sources[account] = source
    }

    /// An account that can't be asked for more now: the list goes on without the rest of its inbox.
    public mutating func stopWaiting(for account: UUID) { sources[account]?.isComplete = true }

    /// The accounts whose next page is needed before the first `count` rows are certain: ones not loaded yet, and ones
    /// whose next page could still have something newer than the last of those rows.
    public func accountsNeeded(for count: Int) -> [UUID] {
        let rows = entries
        let last = rows.count >= count && count > 0 ? rows[count - 1].conversation.date : nil
        return sources.filter { _, source in
            guard !source.isComplete else { return false }
            guard let last, let reachesBackTo = source.reachesBackTo else { return true }
            return reachesBackTo > last
        }.map(\.key).sorted { $0.uuidString < $1.uuidString }
    }

    // MARK: The list

    /// Every conversation loaded, newest first, without what's on its way out of its inbox.
    public var entries: [Entry] {
        sources.flatMap { account, source -> [Entry] in
            let leaving = hidden[account] ?? []
            return source.conversations.compactMap { conversation in
                (leaving.isEmpty ? conversation : conversation.remaining(without: leaving)).map { Entry(accountID: account, conversation: $0) }
            }
        }.sorted { first, second in
            first.conversation.date != second.conversation.date ? first.conversation.date > second.conversation.date : first.id < second.id
        }
    }

    /// How many conversations the inboxes have together, or nil while one of them doesn't say.
    public var totalCount: Int? {
        var total = 0
        for (account, source) in sources {
            guard let count = source.totalCount else { return nil }
            let leaving = hidden[account] ?? []
            let away = leaving.isEmpty ? 0 : source.conversations.filter { $0.remaining(without: leaving) == nil }.count
            total += max(0, count - away)
        }
        return total
    }

    /// Whether any inbox has more than what's loaded.
    public var hasMore: Bool { sources.values.contains { !$0.isComplete } }

    /// An account's messages in the list.
    public func messages(of account: UUID) -> [MessageSummary] { sources[account]?.conversations.flatMap(\.messages) ?? [] }

    // MARK: Changes

    /// Changes an account's messages in place (read, starred, labeled).
    public mutating func update(_ ids: Set<String>, in account: UUID, _ change: (inout MessageSummary) -> Void) {
        guard var source = sources[account] else { return }
        for index in source.conversations.indices {
            for message in source.conversations[index].messages.indices where ids.contains(source.conversations[index].messages[message].id) {
                change(&source.conversations[index].messages[message])
            }
        }
        sources[account] = source
    }

    /// Takes messages out of the list while they're on their way out of their inbox, however often it's loaded meanwhile.
    public mutating func hide(_ ids: Set<String>, in account: UUID) {
        hidden[account, default: []].formUnion(ids)
    }

    /// Messages that were on their way out: gone from the inbox, or (undone, or refused by the server) back in the list.
    public mutating func settle(_ ids: Set<String>, in account: UUID, areGone: Bool) {
        hidden[account]?.subtract(ids)
        if hidden[account]?.isEmpty == true { hidden[account] = nil }
        guard areGone, var source = sources[account] else { return }
        let before = source.conversations.count
        source.conversations = source.conversations.compactMap { $0.remaining(without: ids) }
        source.totalCount = source.totalCount.map { max(0, $0 - (before - source.conversations.count)) }
        sources[account] = source
    }
}
