import AppKit
import Observation
import PMailKit

/// All Inboxes: every account's inbox in one list, for people who turn it on (Settings ▸ Mail). It lists; whatever is done
/// to a conversation is done by its own account's `MailViewModel`, which tells this list what changed. Opening one shows
/// its account, so a reply goes from the address the message came to.
@Observable
final class AllInboxes {
    /// Whether the list is offered at all; off until someone turns it on.
    static let enabledKey = "CombinedInbox"
    /// Whether it was showing when PMail last quit.
    private static let showingKey = "ShowsAllInboxes"
    /// The account new messages go from while All Inboxes is on, once someone has said not to ask again.
    private static let senderKey = "CombinedInboxSender"

    @ObservationIgnored weak var app: AppModel?
    @ObservationIgnored private let accounts: AccountsController

    private(set) var isEnabled: Bool
    /// Whether Mail shows All Inboxes rather than one account's folder. An open conversation covers it, and closing the
    /// conversation comes back to it.
    private(set) var isShowing = false
    private(set) var activeSearch: String?
    private(set) var pageIndex = 0
    var checkedIDs: Set<String> = []
    let pageSize = 50

    /// Why an account's inbox isn't up to date in the list.
    enum Problem: Equatable {
        case needsSignIn
        case unreachable
        case other(String)
    }
    private(set) var problems: [UUID: Problem] = [:]

    private var inbox = CombinedInbox()
    private var loading: Set<UUID> = []
    /// Counts each account's loads from the start, so a page that arrives after a newer load began is dropped.
    @ObservationIgnored private var generations: [UUID: Int] = [:]

    init(accounts: AccountsController) {
        self.accounts = accounts
        isEnabled = accounts.defaults.bool(forKey: Self.enabledKey)
        rememberedSender = accounts.defaults.string(forKey: Self.senderKey).flatMap(UUID.init(uuidString:))
    }

    // MARK: On and off

    /// Whether the list is offered: turned on, with more than one account to combine.
    var isAvailable: Bool { isEnabled && accounts.accounts.count > 1 }

    /// Whether the list itself is what Mail shows, with no conversation open over it.
    var isListing: Bool { isShowing && accounts.current?.mail.openConversation == nil }

    /// Turns All Inboxes on or off (Settings ▸ Mail). Turned on, it shows.
    func setEnabled(_ on: Bool) {
        guard on != isEnabled else { return }
        isEnabled = on
        accounts.defaults.set(on, forKey: Self.enabledKey)
        if on { show() } else { hide() }
    }

    /// As PMail opens: All Inboxes again, if that's what was showing.
    func restore() {
        if accounts.defaults.bool(forKey: Self.showingKey) { show() }
    }

    /// Shows every account's inbox in the list.
    func show() {
        guard isAvailable else { return }
        // Each account goes to its inbox, where what's done to its conversations belongs.
        for session in sessions { session.mail.prepareForAllInboxes() }
        activeSearch = nil
        app?.searchText = ""
        checkedIDs = []
        pageIndex = 0
        isShowing = true
        accounts.defaults.set(true, forKey: Self.showingKey)
        inbox.setAccounts(accounts.accounts.map(\.id))
        problems = [:]
        loadAll()
    }

    /// Goes back to one account at a time.
    func hide() {
        guard isShowing else { return }
        isShowing = false
        activeSearch = nil
        checkedIDs = []
        accounts.defaults.set(false, forKey: Self.showingKey)
    }

    /// An account was added or signed in again (its services are new, so its inbox loads again), or removed. With one left,
    /// there's nothing to combine.
    func accountChanged(_ id: UUID) {
        if accounts.session(for: id) == nil {
            problems[id] = nil
            loading.remove(id)
            generations[id] = nil
            if rememberedSender == id { rememberSender(nil) }
        }
        guard isShowing else { return }
        guard isAvailable else { return hide() }
        inbox.setAccounts(accounts.accounts.map(\.id))
        load(id)
    }

    // MARK: The list

    private var sessions: [AccountSession] { accounts.accounts.compactMap { accounts.session(for: $0.id) } }

    var isLoading: Bool { !loading.isEmpty }

    /// The page showing.
    var entries: [CombinedInbox.Entry] { Array(inbox.entries.dropFirst(pageIndex * pageSize).prefix(pageSize)) }

    /// Whether any account marks important mail, so every row leaves room for the marker.
    var marksImportant: Bool { sessions.contains { $0.mail.capabilities.canMarkImportant } }

    var totalCount: Int? { inbox.totalCount }
    var canGoBack: Bool { pageIndex > 0 }
    var canGoForward: Bool { inbox.hasMore || inbox.entries.count > (pageIndex + 1) * pageSize }

    var title: String { activeSearch.map { "Results for “\($0)”" } ?? "All Inboxes" }

    /// "1–50 of 2,345".
    var rangeText: String {
        let count = entries.count
        guard count > 0 else { return "" }
        let first = pageIndex * pageSize + 1, last = first + count - 1
        let range = "\(first.formatted())–\(last.formatted())"
        if let totalCount { return "\(range) of \(max(totalCount, last).formatted())" }
        return canGoForward ? "\(range) of many" : range
    }

    /// An account's messages in the list, whose junk and phishing marks show too.
    func messages(of account: UUID) -> [MessageSummary] { isShowing ? inbox.messages(of: account) : [] }

    // MARK: Loading

    /// Loads every account's inbox (or what matches the search) from the start.
    func loadAll() {
        for session in sessions { load(session.id) }
    }

    /// Loads an account's part of the list from its start; what's there stays until the new page comes.
    private func load(_ id: UUID) {
        guard isShowing, let session = accounts.session(for: id) else { return }
        // The first time an account shows here, everything of its own starts too, as when it's switched to.
        session.activate()
        let generation = (generations[id] ?? 0) + 1
        generations[id] = generation
        loadPage(of: session, generation: generation, startingOver: true)
    }

    private func loadPage(of session: AccountSession, generation: Int, startingOver: Bool) {
        let id = session.id
        let service = session.services.mail
        let cache = session.storage.cache
        let search = activeSearch
        let next = startingOver ? (index: 0, token: nil) : inbox.nextPage(of: id)
        loading.insert(id)
        Task {
            do {
                let folders = session.mail.inbox == nil ? try await service.loadFolders() : []
                let inboxID = session.mail.inbox?.id ?? folders.first { $0.role == .inbox }?.id ?? "INBOX"
                // The key the account's own list uses for its whole inbox, so either can show what the other last loaded.
                let key = "\(inboxID)|||0"
                if startingOver, search == nil, inbox.messages(of: id).isEmpty, let kept = await cache.page(for: key),
                   isCurrent(generation, id) {
                    inbox.add(ConversationPage(conversations: kept.conversations, totalCount: kept.totalCount), from: id, startingOver: true)
                    session.mail.refreshJunkMarks()
                }
                // A search in an account with labels covers all its mail, as the account's own does.
                let folder = search != nil && service.capabilities.usesLabels ? nil : inboxID
                let page = try await service.listConversations(ListRequest(folderID: folder, query: search, pageSize: pageSize,
                                                                           pageToken: next.token, pageIndex: next.index))
                guard isCurrent(generation, id) else { return }
                loading.remove(id)
                problems[id] = nil
                inbox.add(page, from: id, startingOver: startingOver)
                if startingOver, search == nil { await cache.save(page: page, for: key) }
                session.mail.refreshJunkMarks()
            } catch {
                guard isCurrent(generation, id) else { return }
                loading.remove(id)
                problems[id] = (error as? PMailError)?.needsSignIn == true ? .needsSignIn
                    : MailViewModel.isConnectionProblem(error) ? .unreachable : .other(session.mail.describe(error))
                // The others' mail doesn't wait for this account.
                inbox.stopWaiting(for: id)
            }
            fillPage()
        }
    }

    private func isCurrent(_ generation: Int, _ id: UUID) -> Bool { isShowing && generations[id] == generation }

    /// Loads whatever pages the rows showing still need.
    private func fillPage() {
        guard isShowing else { return }
        for id in inbox.accountsNeeded(for: (pageIndex + 1) * pageSize) where !loading.contains(id) {
            guard let session = accounts.session(for: id), let generation = generations[id] else { continue }
            loadPage(of: session, generation: generation, startingOver: false)
        }
        // Mail filed away can leave the last page empty.
        if entries.isEmpty, pageIndex > 0, !isLoading { pageIndex -= 1 }
    }

    func nextPage() {
        guard canGoForward else { return }
        pageIndex += 1
        checkedIDs = []
        fillPage()
    }

    func previousPage() {
        guard pageIndex > 0 else { return }
        pageIndex -= 1
        checkedIDs = []
    }

    /// Asks every account's server for what's new.
    func refresh() {
        for session in sessions { session.mail.refresh() }
        loadAll()
    }

    // MARK: Searching

    /// Searches every account at once, each the way it searches on its own.
    func search(_ text: String) {
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return clearSearch() }
        accounts.current?.mail.closeConversation()
        startOver(searching: query)
    }

    func clearSearch() {
        guard activeSearch != nil else { return }
        startOver(searching: nil)
    }

    private func startOver(searching query: String?) {
        activeSearch = query
        pageIndex = 0
        checkedIDs = []
        problems = [:]
        inbox.clear()
        loadAll()
    }

    // MARK: Opening

    /// Opens a conversation in its own account, which becomes the one showing under the list.
    func open(_ entry: CombinedInbox.Entry) {
        guard let app, let session = accounts.session(for: entry.accountID) else { return }
        if let current = accounts.current, current !== session { current.mail.closeConversation() }
        app.makeCurrent(entry.accountID, keepingSearch: true)
        session.mail.open(entry.conversation)
    }

    /// The conversation after (newer: -1) or before (older: +1) the open one in the list, whichever account it's in.
    func neighbor(_ offset: Int) -> CombinedInbox.Entry? {
        let entries = self.entries
        guard let index = openIndex(in: entries) else { return nil }
        return entries.indices.contains(index + offset) ? entries[index + offset] : nil
    }

    private func openIndex(in entries: [CombinedInbox.Entry]) -> Int? {
        guard let account = accounts.currentID, let open = accounts.current?.mail.openConversation else { return nil }
        return entries.firstIndex { $0.accountID == account && $0.conversation.id == open.id }
    }

    /// "3 of 2,345" for the reading toolbar.
    var positionText: String {
        guard let index = openIndex(in: entries) else { return "" }
        let position = pageIndex * pageSize + index + 1
        return totalCount.map { "\(position.formatted()) of \(max($0, position).formatted())" } ?? position.formatted()
    }

    // MARK: Ticked rows

    var checkedEntries: [CombinedInbox.Entry] { entries.filter { checkedIDs.contains($0.id) } }

    func toggleChecked(_ id: String) {
        if checkedIDs.contains(id) { checkedIDs.remove(id) } else { checkedIDs.insert(id) }
    }

    func check(_ filter: MailViewModel.CheckFilter) {
        let ticked = entries.filter { entry in
            switch filter {
            case .all: true
            case .none: false
            case .read: !entry.conversation.isUnread
            case .unread: entry.conversation.isUnread
            case .starred: entry.conversation.isStarred
            case .unstarred: !entry.conversation.isStarred
            }
        }
        checkedIDs = Set(ticked.map(\.id))
    }

    // MARK: Actions

    /// Conversations with the mail of the account each is in, in the accounts' order.
    func byAccount(_ entries: [CombinedInbox.Entry]) -> [(mail: MailViewModel, conversations: [Conversation])] {
        let groups = Dictionary(grouping: entries, by: \.accountID)
        return sessions.compactMap { session in groups[session.id].map { (session.mail, $0.map(\.conversation)) } }
    }

    /// Does something to conversations, each in its own account, with one Undo for all of them. An account that can't do it
    /// (nowhere to archive to, say) leaves its own where they are.
    func perform(_ action: MailAction, on entries: [CombinedInbox.Entry]) {
        let groups = byAccount(entries).filter { mail, _ in
            switch action {
            case .archive: mail.capabilities.canArchive
            case .markSpam: mail.canReportSpam
            case .star, .unstar: mail.capabilities.canStar
            default: true
            }
        }
        let filed = groups.compactMap { mail, conversations in mail.perform(action, on: conversations).map { (mail, $0, conversations.count) } }
        offerUndo(filed.map { ($0.0, $0.1) }, note: MailViewModel.note(for: action, count: filed.reduce(0) { $0 + $1.2 }))
    }

    /// Puts conversations away until `date`, each in its own account.
    func snooze(_ entries: [CombinedInbox.Entry], until date: Date) {
        let groups = byAccount(entries).filter { $0.mail.canSnooze }
        let filed = groups.compactMap { mail, conversations in mail.snooze(conversations, until: date).map { (mail, $0) } }
        offerUndo(filed, note: MailViewModel.snoozeNote(count: groups.reduce(0) { $0 + $1.conversations.count }, until: date))
    }

    /// Reports spam. For one account's mail it asks whether to block the senders too, as the account's own list does;
    /// blocking is each account's own, so with several it only moves the mail.
    func reportSpam(_ entries: [CombinedInbox.Entry]) {
        let groups = byAccount(entries)
        if groups.count == 1, let (mail, conversations) = groups.first { return mail.reportSpam(conversations) }
        perform(.markSpam, on: entries)
    }

    /// Mail filed away in several accounts gets one note, whose Undo puts it all back (each account made its own, for its
    /// part).
    private func offerUndo(_ filed: [(mail: MailViewModel, id: UUID)], note: String) {
        guard filed.count > 1, let app else { return }
        app.show(note, actionTitle: "Undo", duration: filed.map(\.mail.undoDelay).min()) {
            for (mail, id) in filed { mail.undo(id) }
        }
    }

    // MARK: What the accounts say
    // Heard whether or not the list is showing, so it's right when it shows again.

    /// An account's messages were read, starred or labeled (or a change was taken back).
    func update(_ ids: Set<String>, in account: UUID, _ change: (inout MessageSummary) -> Void) {
        inbox.update(ids, in: account, change)
    }

    /// Messages are on their way out of an account's inbox.
    func filingAway(_ ids: Set<String>, in account: UUID) {
        inbox.hide(ids, in: account)
        if !checkedIDs.isEmpty { checkedIDs.formIntersection(Set(inbox.entries.map(\.id))) }
        fillPage()
    }

    /// They've left it, or they're back: undone, or refused by the server.
    func settled(_ ids: Set<String>, in account: UUID, areGone: Bool) {
        inbox.settle(ids, in: account, areGone: areGone)
    }

    /// An account's inbox changed on its server or was loaded again. Like the account's own list, a later page or a search
    /// stays as it is.
    func inboxChanged(in account: UUID) {
        guard isShowing, activeSearch == nil, pageIndex == 0 else { return }
        load(account)
    }

    // MARK: Who new messages are from

    /// The account chosen with "Don't ask again", if there is one.
    private(set) var rememberedSender: UUID?

    /// Remembers the account new messages go from; nil asks every time again (Settings ▸ Mail).
    func rememberSender(_ id: UUID?) {
        rememberedSender = id
        accounts.defaults.set(id?.uuidString, forKey: Self.senderKey)
    }

    /// The account a new message goes from: with All Inboxes on, the one remembered, or nil when the person has to say;
    /// otherwise the one showing.
    var newMessageSender: AccountSession? {
        guard isAvailable else { return accounts.current }
        return rememberedSender.flatMap { accounts.session(for: $0) }
    }
}
