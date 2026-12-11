import Foundation
import os

/// An account's calendars with its task lists beside them, each list a calendar of tasks. Changes to a task go to the
/// task service, everything else to the calendars. An event's kind (out of office, focus time) that its calendar
/// can't hold is kept on this Mac (`EventTypeBook`), and the event shows as that kind there; so is the declining of
/// meetings during out of office or focus time, where the calendar doesn't do it itself (`DeclineBook`).
public final class CalendarWithTasks: CalendarService {
    public let calendars: any CalendarService
    public let tasks: (any TaskService)?
    public let types: EventTypeBook
    /// Calendars followed from web addresses, kept on this Mac for any account.
    public let feeds: CalendarFeeds?
    /// Out of office and focus time that PMail declines meetings for.
    public let declines: DeclineBook?
    private let problem = OSAllocatedUnfairLock<String?>(initialState: nil)

    public init(calendars: any CalendarService, tasks: (any TaskService)?, types: EventTypeBook, feeds: CalendarFeeds? = nil,
                declines: DeclineBook? = nil) {
        self.calendars = calendars
        self.tasks = tasks
        self.types = types
        self.feeds = feeds
        self.declines = declines
    }

    /// Why the tasks couldn't be loaded the last time they were asked for (signing in again may be needed), if they
    /// couldn't. The calendars load either way.
    public var tasksProblem: String? { problem.withLock { $0 } }

    public func loadCalendars() async throws -> [CalendarInfo] {
        var calendars = try await self.calendars.loadCalendars()
        if let feeds { calendars += await feeds.calendars() }
        guard let tasks else { return calendars }
        do {
            let lists = try await tasks.loadTaskLists()
            problem.withLock { $0 = nil }
            calendars += lists.map {
                CalendarInfo(id: TaskLists.calendarID(for: $0.id), name: $0.name, colorHex: TaskLists.colorHex, isPrimary: $0.isDefault)
            }
        } catch {
            note(error)
        }
        return calendars
    }

    public func loadEvents(in calendarIDs: [String], from start: Date, to end: Date) async throws -> [CalendarEvent] {
        let listIDs = calendarIDs.compactMap(TaskLists.listID(from:))
        let feedIDs = calendarIDs.filter(CalendarFeeds.isFeed)
        let calendarOnly = calendarIDs.filter { TaskLists.listID(from: $0) == nil && !CalendarFeeds.isFeed($0) }
        var events = calendarOnly.isEmpty ? [] : try await calendars.loadEvents(in: calendarOnly, from: start, to: end)
        events = await types.applying(to: events)
        if let declines { events = await declines.applying(to: events) }
        if let feeds, !feedIDs.isEmpty { events += await feeds.events(in: feedIDs, from: start, to: end) }
        if let tasks, !listIDs.isEmpty {
            do {
                events += try await tasks.loadTasks(in: listIDs, from: start, to: end)
            } catch {
                note(error)
            }
        }
        return events
    }

    public func create(_ event: CalendarEvent, addingConference: Bool) async throws -> CalendarEvent {
        try Self.refuseFeed(event)
        if event.isTask { return try await requireTasks().create(Self.asTask(event)) }
        let saved = try await calendars.create(event, addingConference: addingConference)
        return await reconciled(saved, wanted: event)
    }

    public func update(_ event: CalendarEvent, scope: RecurrenceScope, addingConference: Bool) async throws -> CalendarEvent {
        try Self.refuseFeed(event)
        if event.isTask { return try await requireTasks().update(Self.asTask(event)) }
        let saved = try await calendars.update(event, scope: scope, addingConference: addingConference)
        return await reconciled(saved, wanted: event)
    }

    public func delete(_ event: CalendarEvent, scope: RecurrenceScope) async throws {
        try Self.refuseFeed(event)
        if event.isTask { return try await requireTasks().delete(event) }
        try await calendars.delete(event, scope: scope)
        if scope == .allEvents || !event.isRecurring {
            await types.set(nil, for: event)
            await declines?.set(nil, for: event)
        }
    }

    public func respond(to event: CalendarEvent, with response: AttendeeResponse) async throws {
        try Self.refuseFeed(event)
        try await calendars.respond(to: event, with: response)
    }

    public func respond(to event: CalendarEvent, with response: AttendeeResponse, comment: String?, scope: RecurrenceScope) async throws {
        try Self.refuseFeed(event)
        try await calendars.respond(to: event, with: response, comment: comment, scope: scope)
    }

    public func replyText(for event: CalendarEvent, response: AttendeeResponse, scope: RecurrenceScope) async throws -> String? {
        guard !event.isTask else { return nil }
        return try await calendars.replyText(for: event, response: response, scope: scope)
    }

    // MARK: Settings

    public func settingsSupport(for calendar: CalendarInfo) -> CalendarSettingsSupport {
        calendar.isTaskList || CalendarFeeds.isFeed(calendar.id) ? CalendarSettingsSupport() : calendars.settingsSupport(for: calendar)
    }

    public func loadSettings(for calendar: CalendarInfo) async throws -> CalendarSettings {
        if calendar.isTaskList || CalendarFeeds.isFeed(calendar.id) { return CalendarSettings(name: calendar.name, colorHex: calendar.colorHex) }
        return try await calendars.loadSettings(for: calendar)
    }

    public func saveSettings(_ settings: CalendarSettings, for calendar: CalendarInfo) async throws {
        guard !calendar.isTaskList, !CalendarFeeds.isFeed(calendar.id) else { return }
        try await calendars.saveSettings(settings, for: calendar)
    }

    // MARK: Subscriptions

    public var canSubscribeToPeople: Bool { calendars.canSubscribeToPeople }

    public func subscribe(toCalendarOf email: String) async throws -> CalendarInfo {
        try await calendars.subscribe(toCalendarOf: email)
    }

    /// Follows a calendar from a web address, kept on this Mac.
    public func subscribe(toFeed address: String, name: String? = nil) async throws -> CalendarInfo {
        guard let feeds else { throw PMailError.notSupported("This account can’t follow calendars from web addresses.") }
        return try await feeds.subscribe(to: address, name: name)
    }

    public func unsubscribe(from calendarID: String) async throws {
        if CalendarFeeds.isFeed(calendarID) { return try await feeds?.unsubscribe(calendarID) ?? () }
        try await calendars.unsubscribe(from: calendarID)
    }

    /// Calendars from web addresses can only be read.
    private static func refuseFeed(_ event: CalendarEvent) throws {
        if CalendarFeeds.isFeed(event.calendarID) {
            throw PMailError.notSupported("This calendar comes from a web address, so its events can’t be changed here.")
        }
    }

    public func freeBusy(for addresses: [String], from start: Date, to end: Date) async throws -> [String: FreeBusy] {
        try await calendars.freeBusy(for: addresses, from: start, to: end)
    }

    public var emailsInvitations: Bool { calendars.emailsInvitations }

    public var takesInEmailedInvitations: Bool { calendars.takesInEmailedInvitations }

    public func invitationText(for event: CalendarEvent, method: Invitation.Method, attendees: [MailAddress]?) async throws -> String? {
        guard !event.isTask else { return nil }
        return try await calendars.invitationText(for: event, method: method, attendees: attendees)
    }

    public func receive(_ invitation: Invitation) async throws {
        try await calendars.receive(invitation)
    }

    public func withdraw(_ invitation: Invitation) async throws -> Bool {
        try await calendars.withdraw(invitation)
    }

    /// An event's data, with the kind and declining kept for it on this Mac. Tasks and calendars from web addresses
    /// have none to put back.
    public func snapshot(of event: CalendarEvent) async -> CalendarSnapshot? {
        guard !event.isTask, !CalendarFeeds.isFeed(event.calendarID), var snapshot = await calendars.snapshot(of: event) else { return nil }
        snapshot.kind = await types.type(for: event)
        snapshot.declining = await declines?.entry(for: event)
        return snapshot
    }

    public func restore(_ snapshot: CalendarSnapshot, removing made: CalendarEvent?) async throws {
        try await calendars.restore(snapshot, removing: made)
        if let made, EventTypeBook.key(for: made) != EventTypeBook.key(for: snapshot.event) {
            await types.set(nil, for: made)
            await declines?.set(nil, for: made)
        }
        await types.set(snapshot.kind, for: snapshot.event)
        await declines?.set(snapshot.declining, for: snapshot.event)
    }

    /// The event as saved, as the kind the person chose: kept on this Mac when the calendar saved it as another kind,
    /// and forgotten here when the calendar holds it itself. The same goes for declining meetings during out of office
    /// or focus time: a calendar that doesn't keep it (it comes back without) has PMail decline them instead.
    private func reconciled(_ saved: CalendarEvent, wanted: CalendarEvent) async -> CalendarEvent {
        let kind = wanted.type == .task ? .event : wanted.type
        var result = saved
        if saved.type == kind {
            await types.set(nil, for: saved)
            result.isTypeLocal = false
        } else {
            await types.set(kind, for: saved)
            result.type = kind
            result.isTypeLocal = true
        }
        if let declines {
            let away = kind == .outOfOffice || kind == .focusTime
            if away, wanted.declinesInvitations, !saved.declinesInvitations {
                let end = wanted.isRecurring ? Date.distantFuture : wanted.end
                await declines.set(DeclineBook.Entry(message: wanted.declineMessage, existing: wanted.declinesExisting, end: end), for: saved)
                (result.declinesInvitations, result.declineMessage, result.declinesExisting) = (true, wanted.declineMessage, wanted.declinesExisting)
            } else {
                await declines.set(nil, for: saved)
            }
        }
        return result
    }

    private func requireTasks() throws -> any TaskService {
        guard let tasks else { throw PMailError.notSupported("This account doesn’t have tasks.") }
        return tasks
    }

    private static func asTask(_ event: CalendarEvent) -> CalendarEvent {
        var task = event
        task.type = .task
        return task
    }

    private func note(_ error: any Error) {
        let text = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        problem.withLock { $0 = text }
    }
}

/// Kinds of events their calendars can't hold (an iCloud event shown as focus time, say), kept on this Mac by event: a
/// repeating event's kind is its series'. Kept in a JSON file in the account's folder.
public actor EventTypeBook {
    /// The file's name in the account's folder.
    public static let fileName = "EventTypes.json"
    public nonisolated let file: URL
    private var entries: [String: EventType]?

    public init(file: URL) {
        self.file = file
    }

    /// The kind kept here for an event, if any.
    public func type(for event: CalendarEvent) -> EventType? {
        loaded()[Self.key(for: event)]
    }

    /// Keeps a kind for an event (and its series), or forgets it with nil.
    public func set(_ type: EventType?, for event: CalendarEvent) {
        var current = loaded()
        let key = Self.key(for: event)
        guard current[key] != type else { return }
        current[key] = type
        save(current)
    }

    /// Events with the kinds kept here.
    public func applying(to events: [CalendarEvent]) -> [CalendarEvent] {
        let current = loaded()
        guard !current.isEmpty else { return events }
        return events.map { event in
            guard let type = current[Self.key(for: event)] else { return event }
            var shown = event
            shown.type = type
            shown.isTypeLocal = true
            return shown
        }
    }

    static func key(for event: CalendarEvent) -> String {
        event.calendarID + "\n" + (event.seriesID ?? event.id)
    }

    private func loaded() -> [String: EventType] {
        if let entries { return entries }
        let read = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode([String: EventType].self, from: $0) } ?? [:]
        entries = read
        return read
    }

    private func save(_ new: [String: EventType]) {
        entries = new
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(new).write(to: file, options: .atomic)
        } catch {
            // Kept in memory; written with the next change.
        }
    }
}

/// Out of office and focus time that PMail declines meetings for, because the calendar doesn't do it itself (only a
/// Google Workspace calendar does): the message, whether meetings already planned are declined too, and when the time
/// ends (a repeating one never does), so times that are over are forgotten. Kept on this Mac by event (a repeating
/// event's are its series'), in a JSON file in the account's folder.
public actor DeclineBook {
    /// The file's name in the account's folder.
    public static let fileName = "Declines.json"

    public struct Entry: Codable, Sendable, Hashable {
        public var message: String?
        public var existing: Bool
        public var end: Date

        public init(message: String?, existing: Bool, end: Date) {
            self.message = message
            self.existing = existing
            self.end = end
        }
    }

    public nonisolated let file: URL
    private var entries: [String: Entry]?

    public init(file: URL) {
        self.file = file
    }

    /// What's kept for an event, if anything.
    public func entry(for event: CalendarEvent) -> Entry? {
        loaded()[EventTypeBook.key(for: event)]
    }

    /// Keeps an event's declining (and its series'), or forgets it with nil.
    public func set(_ entry: Entry?, for event: CalendarEvent) {
        var current = loaded()
        let key = EventTypeBook.key(for: event)
        guard current[key] != entry else { return }
        current[key] = entry
        save(current)
    }

    /// Whether any time still to come declines meetings here.
    public func hasUpcoming(now: Date = Date()) -> Bool {
        loaded().values.contains { $0.end > now }
    }

    /// Events with the declining kept here.
    public func applying(to events: [CalendarEvent]) -> [CalendarEvent] {
        let current = loaded()
        guard !current.isEmpty else { return events }
        return events.map { event in
            guard let entry = current[EventTypeBook.key(for: event)] else { return event }
            var shown = event
            (shown.declinesInvitations, shown.declineMessage, shown.declinesExisting) = (true, entry.message, entry.existing)
            return shown
        }
    }

    private func loaded() -> [String: Entry] {
        if let entries { return entries }
        var read = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode([String: Entry].self, from: $0) } ?? [:]
        // Times over more than a day ago are forgotten.
        let over = read.filter { $0.value.end < Date().addingTimeInterval(-86_400) }.map(\.key)
        for key in over { read[key] = nil }
        entries = read
        return read
    }

    private func save(_ new: [String: Entry]) {
        entries = new
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(new).write(to: file, options: .atomic)
        } catch {
            // Kept in memory; written with the next change.
        }
    }
}

/// Tasks kept on this Mac, for an account whose servers have none (iCloud, which keeps reminders out of reach, and
/// other accounts): one list, "Tasks", in a JSON file in the account's folder.
public actor LocalTaskService: TaskService {
    public static let listID = "local"
    /// The file's name in the account's folder.
    public static let fileName = "Tasks.json"

    struct StoredTask: Codable {
        var id: String
        var title: String
        var notes: String?
        /// The day it's due, "yyyy-MM-dd", so it stays on that day wherever the Mac is.
        var due: String
        var isCompleted: Bool
    }

    public nonisolated let file: URL
    private var tasks: [StoredTask]?

    public init(file: URL) {
        self.file = file
    }

    public func loadTaskLists() async throws -> [TaskList] {
        [TaskList(id: Self.listID, name: "Tasks", isDefault: true)]
    }

    public func loadTasks(in listIDs: [String], from start: Date, to end: Date) async throws -> [CalendarEvent] {
        guard listIDs.contains(Self.listID) else { return [] }
        return loaded().compactMap(Self.event(from:)).filter { $0.start < end && $0.start >= Calendar.current.startOfDay(for: start) }
            .sorted { ($0.start, $0.title) < ($1.start, $1.title) }
    }

    public func create(_ task: CalendarEvent) async throws -> CalendarEvent {
        var current = loaded()
        let stored = Self.stored(task, id: "task-" + UUID().uuidString.lowercased())
        current.append(stored)
        try save(current)
        return Self.event(from: stored) ?? task
    }

    public func update(_ task: CalendarEvent) async throws -> CalendarEvent {
        var current = loaded()
        guard let index = current.firstIndex(where: { $0.id == task.id }) else { throw PMailError.notFound }
        current[index] = Self.stored(task, id: task.id)
        try save(current)
        return Self.event(from: current[index]) ?? task
    }

    public func delete(_ task: CalendarEvent) async throws {
        var current = loaded()
        current.removeAll { $0.id == task.id }
        try save(current)
    }

    static func stored(_ task: CalendarEvent, id: String) -> StoredTask {
        StoredTask(id: id, title: task.title, notes: task.notes, due: TaskDates.dayString(task.start), isCompleted: task.isCompleted)
    }

    static func event(from task: StoredTask) -> CalendarEvent? {
        guard let day = TaskDates.day(task.due) else { return nil }
        return TaskDates.event(id: task.id, listID: listID, title: task.title, notes: task.notes, day: day, isCompleted: task.isCompleted)
    }

    private func loaded() -> [StoredTask] {
        if let tasks { return tasks }
        let read = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode([StoredTask].self, from: $0) } ?? []
        tasks = read
        return read
    }

    private func save(_ new: [StoredTask]) throws {
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(new).write(to: file, options: .atomic)
        } catch {
            throw PMailError.server("PMail couldn’t save tasks on this Mac: \(error.localizedDescription)")
        }
        tasks = new
    }
}

/// Days for tasks, which are due on a day rather than at a time.
public enum TaskDates {
    /// A day as "yyyy-MM-dd", in the Mac's calendar.
    public static func dayString(_ date: Date) -> String {
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 1970, parts.month ?? 1, parts.day ?? 1)
    }

    /// Midnight on the day a "yyyy-MM-dd" (or the start of a longer date-time string) names, in the Mac's calendar.
    public static func day(_ text: String) -> Date? {
        let parts = text.prefix(10).split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return Calendar.current.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }

    /// A task as the calendar shows it: all day on the day it's due.
    public static func event(id: String, listID: String, title: String, notes: String?, day: Date, isCompleted: Bool,
                             etag: String? = nil, webLink: URL? = nil) -> CalendarEvent {
        let next = Calendar.current.date(byAdding: .day, value: 1, to: day) ?? day.addingTimeInterval(86_400)
        return CalendarEvent(id: id, calendarID: TaskLists.calendarID(for: listID), title: title, start: day, end: next, isAllDay: true,
                             notes: notes, availability: .free, webLink: webLink, etag: etag, type: .task, isCompleted: isCompleted)
    }
}
