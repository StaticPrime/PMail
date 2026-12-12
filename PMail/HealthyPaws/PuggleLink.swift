import Foundation

// How PuggleSoft's apps ask each other things, on one Mac and nowhere else. GuardDog and PMail ask HealthyPaws to check
// a file or a program; HealthyPaws asks GuardDog what a program has been doing, and has it cut off from the internet.
// TidyPaws asks HealthyPaws how the Mac's protection stands, and to start a Quick Scan.
// This needs nothing but Foundation: each app that uses it keeps a copy of this one file.
//
// Everything crosses as JSON, so one side can learn something new without the other being updated. It goes over XPC:
// macOS hands each message from one process straight to the other, so there's nothing on a network or on disk for
// another program to read. Each end takes the other's word only once macOS has checked its code signature.
//
// That check is made on what comes in. So whoever asks says hello first (`status`, which carries nothing), and sends
// anything else only once a signed answer has come back: otherwise a program that had taken a name while its real owner
// wasn't registered would be handed the first message.
//
// A sandboxed app also needs the com.apple.security.temporary-exception.mach-lookup.global-name entitlement, naming
// `PuggleLink.healthyPaws`, before it can reach HealthyPaws.

public nonisolated enum PuggleLink {
    /// The team that signs PuggleSoft's apps.
    public static let team = "PNQZ3UU9R9"

    /// The names the two services are found by.
    public static let healthyPaws = "com.pugglesoft.HealthyPaws.Link"
    public static let guardDog = "com.pugglesoft.GuardDog.Link"

    /// The distributed notification HealthyPaws posts when it's told whether to work with PMail, which it never connects
    /// to: PMail hears it, if it's open, and asks where things stand. It carries nothing, so there's nothing to forge.
    public static let healthyPawsChanged = "com.pugglesoft.HealthyPaws.LinkChanged"

    // The identifiers the apps are signed with.
    public static let healthyPawsApp = "com.pugglesoft.HealthyPaws"
    public static let healthyPawsHelper = "com.pugglesoft.HealthyPaws.Helper"
    public static let healthyPawsTool = "com.pugglesoft.HealthyPaws.cli"
    public static let guardDogApp = "com.pugglesoft.GuardDog"
    public static let guardDogHelper = "com.pugglesoft.GuardDog.Helper"
    public static let pMailApp = "com.pugglesoft.PMail"
    public static let tidyPawsApp = "com.pugglesoft.TidyPaws"
    public static let tidyPawsHelper = "com.pugglesoft.TidyPaws.Helper"

    /// Who HealthyPaws listens to, and who it takes for GuardDog.
    public static let healthyPawsCallers = [guardDogApp, guardDogHelper, pMailApp, healthyPawsTool, tidyPawsApp,
                                            tidyPawsHelper]
    public static let guardDogServers = [guardDogApp, guardDogHelper]

    /// What a code signature must say to be one of these apps, signed by `team`.
    public static func requirement(_ identifiers: [String], team: String = team) -> String {
        let names = identifiers.map { "identifier \"\($0)\"" }.joined(separator: " or ")
        return "anchor apple generic and certificate leaf[subject.OU] = \"\(team)\" and (\(names))"
    }

    public static func encode(_ value: some Encodable) -> Data { (try? JSONEncoder().encode(value)) ?? Data() }

    public static func decode<T: Decodable>(_ type: T.Type, from data: Data) -> T? {
        try? JSONDecoder().decode(type, from: data)
    }
}

// MARK: - Working together

/// Where two of the apps stand on working together. There's one answer for the pair: given in either app, it's passed to
/// the other, so no one is asked twice and turning it off in one turns it off in both.
public nonisolated struct LinkConsent: Codable, Sendable, Equatable {
    /// Nil until someone answers.
    public var isOn: Bool?
    /// When it was answered. Of two answers, the later stands.
    public var date: Date?
    /// The question is on that app's screen now, so the other needn't ask it too.
    public var isAsking: Bool

    public init(isOn: Bool? = nil, date: Date? = nil, isAsking: Bool = false) {
        self.isOn = isOn
        self.date = date
        self.isAsking = isAsking
    }

    /// This app's answer once it has heard `other`'s: whichever was given last.
    public func merged(with other: LinkConsent) -> LinkConsent {
        guard let theirs = other.isOn, let when = other.date, when > (date ?? .distantPast) else { return self }
        return LinkConsent(isOn: theirs, date: when, isAsking: isAsking)
    }
}

public nonisolated struct ConsentRequest: Codable, Sendable, Equatable {
    public var consent: LinkConsent
    public var caller: LinkCaller

    public init(consent: LinkConsent, caller: LinkCaller) {
        self.consent = consent
        self.caller = caller
    }
}

// MARK: - Asking HealthyPaws

/// What HealthyPaws Helper answers, at `PuggleLink.healthyPaws`.
@objc(PuggleHealthyPawsLink) public nonisolated protocol HealthyPawsLink {
    /// Replies with a `HealthyPawsStatus`.
    func status(reply: @escaping @Sendable (Data) -> Void)
    /// Says where the caller stands on working together, and hears where HealthyPaws does. `request` is a
    /// `ConsentRequest`; replies with a `LinkConsent`. Until the answer is yes, nothing below is done for GuardDog, PMail
    /// or TidyPaws.
    func consent(_ request: Data, reply: @escaping @Sendable (Data) -> Void)
    /// Checks one open file with the definition types its purpose calls for. `request` is a `ScanFileRequest`; replies
    /// with a `LinkVerdict`.
    func scanFile(_ file: FileHandle, request: Data, reply: @escaping @Sendable (Data) -> Void)
    /// Checks a program and what starts it, and keeps what was seen of it. `request` is a `ReportRequest`; replies with
    /// a `LinkVerdict`.
    func report(_ request: Data, reply: @escaping @Sendable (Data) -> Void)
    /// Moves to the Dog House the file a `scanFile` found a threat in. `request` is a `MoveRequest`; replies with a
    /// `LinkAnswer`.
    func moveToDogHouse(_ request: Data, reply: @escaping @Sendable (Data) -> Void)
    /// Remembers an open file as fine, by what's in it, so it isn't flagged again until it changes. Asked only when the
    /// person says so. `request` is a `MarkSafeRequest`; replies with a `LinkAnswer`.
    func markSafe(_ file: FileHandle, request: Data, reply: @escaping @Sendable (Data) -> Void)
    /// Starts HealthyPaws' own Quick Scan, which HealthyPaws shows, records and tells of as if it had been started there.
    /// `request` is a `QuickScanRequest`; replies with a `LinkAnswer` once the scan has started, or with why it didn't.
    /// Asked only of a HealthyPaws whose `HealthyPawsStatus.canQuickScan` is true: an older one hasn't got it.
    func quickScan(_ request: Data, reply: @escaping @Sendable (Data) -> Void)
}

public nonisolated enum LinkCaller: String, Codable, Sendable, CaseIterable {
    case guardDog, pMail, tidyPaws
    /// The `healthypaws` command.
    case tool

    public var name: String {
        switch self {
        case .guardDog: "GuardDog"
        case .pMail: "PMail"
        case .tidyPaws: "TidyPaws"
        case .tool: "The healthypaws command"
        }
    }
}

public nonisolated struct HealthyPawsStatus: Codable, Sendable, Equatable {
    public var version: String
    public var protectionOn: Bool
    /// Whether it has virus definitions to check with yet.
    public var isReady: Bool
    /// When Cisco built the definitions it has, and when it last asked for newer ones.
    public var definitionsDate: Date?
    public var definitionsCheckedAt: Date?
    public var fullDiskAccess: Bool
    /// Whether it takes `quickScan`. Nil from a HealthyPaws from before it did.
    public var canQuickScan: Bool?
    /// Whether a scan is under way now.
    public var isScanning: Bool?
    /// The last scan that finished, of any kind.
    public var lastScan: LinkScanSummary?
    /// Threats found and not yet dealt with, in HealthyPaws or elsewhere.
    public var openThreats: Int?

    public init(version: String, protectionOn: Bool, isReady: Bool, definitionsDate: Date? = nil,
                definitionsCheckedAt: Date? = nil, fullDiskAccess: Bool = false, canQuickScan: Bool? = nil,
                isScanning: Bool? = nil, lastScan: LinkScanSummary? = nil, openThreats: Int? = nil) {
        self.version = version
        self.protectionOn = protectionOn
        self.isReady = isReady
        self.definitionsDate = definitionsDate
        self.definitionsCheckedAt = definitionsCheckedAt
        self.fullDiskAccess = fullDiskAccess
        self.canQuickScan = canQuickScan
        self.isScanning = isScanning
        self.lastScan = lastScan
        self.openThreats = openThreats
    }
}

/// A scan HealthyPaws finished, summed up.
public nonisolated struct LinkScanSummary: Codable, Sendable, Equatable {
    /// What HealthyPaws calls it: "Quick Scan", "System Scan", "Deep Scan" or a profile's name.
    public var name: String
    public var finished: Date
    /// How many threats it found.
    public var threats: Int

    public init(name: String, finished: Date, threats: Int) {
        self.name = name
        self.finished = finished
        self.threats = threats
    }
}

public nonisolated struct QuickScanRequest: Codable, Sendable, Equatable {
    public var caller: LinkCaller
    public init(caller: LinkCaller) { self.caller = caller }
}

/// What a file is being checked for, which says which definitions check it.
public nonisolated enum LinkPurpose: String, Codable, Sendable {
    /// A file about to be opened or saved: the definition types chosen for the caller.
    case file
    /// An email, as it came from its server, checked for phishing alone.
    case phishing
}

public nonisolated struct ScanFileRequest: Codable, Sendable, Equatable {
    /// The file's name, which can say what kind of file it is.
    public var name: String
    public var caller: LinkCaller
    /// Nil is `file`.
    public var purpose: LinkPurpose?

    public init(name: String, caller: LinkCaller, purpose: LinkPurpose? = nil) {
        self.name = name
        self.caller = caller
        self.purpose = purpose
    }
}

/// Something about a program that made the caller worried.
public nonisolated struct LinkEvidence: Codable, Sendable, Equatable {
    public enum Kind: String, Codable, Sendable {
        /// It tried to reach a place on a blocklist.
        case blocklisted
        case other

        public init(from decoder: Decoder) throws {
            // A kind added since this copy was made is still worth keeping.
            self = Kind(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .other
        }
    }

    public var kind: Kind
    /// The host it reached, or a short plain sentence about what was seen.
    public var detail: String
    public var date: Date

    public init(kind: Kind, detail: String, date: Date = Date()) {
        self.kind = kind
        self.detail = detail
        self.date = date
    }
}

public nonisolated struct ReportRequest: Codable, Sendable, Equatable {
    /// The program's path.
    public var path: String
    public var evidence: [LinkEvidence]
    public var caller: LinkCaller

    public init(path: String, evidence: [LinkEvidence], caller: LinkCaller) {
        self.path = path
        self.evidence = evidence
        self.caller = caller
    }
}

public nonisolated struct LinkThreat: Codable, Sendable, Equatable {
    /// The definition or rule that matched.
    public var name: String
    /// What it's a threat to, as HealthyPaws calls its definition types: mac, windows, documents and so on.
    public var type: String
    /// A definite match, rather than something that only looks suspicious.
    public var isCertain: Bool
    /// One line, in plain words.
    public var reason: String
    public var path: String?
    /// The system it's malware for, when that isn't the Mac: windows, android, linux or ios. It can't harm this Mac.
    /// Nil for what could, and from a HealthyPaws that doesn't say.
    public var system: String?

    public init(name: String, type: String, isCertain: Bool, reason: String, path: String? = nil, system: String? = nil) {
        self.name = name
        self.type = type
        self.isCertain = isCertain
        self.reason = reason
        self.path = path
        self.system = system
    }
}

public nonisolated struct LinkVerdict: Codable, Sendable, Equatable {
    public enum Result: String, Codable, Sendable {
        case clean, suspicious, threat
        /// Nothing could be checked: see `error`.
        case failed
    }

    /// Names this check to `moveToDogHouse`.
    public var id: UUID
    public var result: Result
    public var threats: [LinkThreat]
    /// How many files were checked.
    public var checked: Int
    public var error: String?
    /// Whether `moveToDogHouse` can take what was found.
    public var canMove: Bool

    public init(id: UUID = UUID(), result: Result, threats: [LinkThreat] = [], checked: Int = 0, error: String? = nil,
                canMove: Bool = false) {
        self.id = id
        self.result = result
        self.threats = threats
        self.checked = checked
        self.error = error
        self.canMove = canMove
    }
}

/// A file someone has said is fine, though it was flagged.
public nonisolated struct MarkSafeRequest: Codable, Sendable, Equatable {
    /// The file's name, to list it by.
    public var name: String
    /// What it was flagged as.
    public var threat: String
    public var caller: LinkCaller

    public init(name: String, threat: String, caller: LinkCaller) {
        self.name = name
        self.threat = threat
        self.caller = caller
    }
}

public nonisolated struct MoveRequest: Codable, Sendable, Equatable {
    /// The `LinkVerdict`'s.
    public var id: UUID
    public init(id: UUID) { self.id = id }
}

/// Whether something was done.
public nonisolated struct LinkAnswer: Codable, Sendable, Equatable {
    /// Why not, in words to show; nil when it was.
    public var error: String?
    public init(error: String? = nil) { self.error = error }
}

/// A line to HealthyPaws, for GuardDog, PMail, TidyPaws and the `healthypaws` command. Asking opens HealthyPaws Helper
/// if it isn't running.
public nonisolated final class HealthyPawsClient: @unchecked Sendable {
    public struct Unreachable: LocalizedError {
        /// What macOS said.
        public var cause: String?
        public var errorDescription: String? { "HealthyPaws is off. Open HealthyPaws to turn it on." }
    }

    private let connection: NSXPCConnection

    public init(team: String = PuggleLink.team) {
        connection = NSXPCConnection(machServiceName: PuggleLink.healthyPaws)
        connection.setCodeSigningRequirement(PuggleLink.requirement([PuggleLink.healthyPawsHelper], team: team))
        connection.remoteObjectInterface = NSXPCInterface(with: HealthyPawsLink.self)
        connection.resume()
    }

    deinit { connection.invalidate() }

    public func status() async throws -> HealthyPawsStatus {
        try await ask { $0.status(reply: $1) }
    }

    /// Passes on this app's answer, or that it has none, and returns HealthyPaws'.
    public func consent(_ mine: LinkConsent, caller: LinkCaller) async throws -> LinkConsent {
        let request = PuggleLink.encode(ConsentRequest(consent: mine, caller: caller))
        return try await ask { $0.consent(request, reply: $1) }
    }

    /// Has an open file checked. It's read, never changed.
    public func scan(_ file: FileHandle, name: String, caller: LinkCaller, purpose: LinkPurpose = .file) async throws -> LinkVerdict {
        let request = PuggleLink.encode(ScanFileRequest(name: name, caller: caller, purpose: purpose))
        return try await ask { $0.scanFile(file, request: request, reply: $1) }
    }

    public func report(_ report: ReportRequest) async throws -> LinkVerdict {
        let request = PuggleLink.encode(report)
        return try await ask { $0.report(request, reply: $1) }
    }

    public func moveToDogHouse(_ id: UUID) async throws -> LinkAnswer {
        let request = PuggleLink.encode(MoveRequest(id: id))
        return try await ask { $0.moveToDogHouse(request, reply: $1) }
    }

    public func markSafe(_ file: FileHandle, name: String, threat: String, caller: LinkCaller) async throws -> LinkAnswer {
        let request = PuggleLink.encode(MarkSafeRequest(name: name, threat: threat, caller: caller))
        return try await ask { $0.markSafe(file, request: request, reply: $1) }
    }

    /// Starts HealthyPaws' Quick Scan. Only for a HealthyPaws whose status says it can.
    public func quickScan(caller: LinkCaller) async throws -> LinkAnswer {
        let request = PuggleLink.encode(QuickScanRequest(caller: caller))
        return try await ask { $0.quickScan(request, reply: $1) }
    }

    /// Says hello, and once HealthyPaws has proved it's HealthyPaws, sends the message.
    private func ask<Reply: Decodable & Sendable>(
        _ message: (HealthyPawsLink, @escaping @Sendable (Data) -> Void) -> Void) async throws -> Reply {
        _ = try await exchange { $0.status(reply: $1) }
        let data = try await exchange(message)
        guard let reply = PuggleLink.decode(Reply.self, from: data) else {
            throw Unreachable(cause: "The answer wasn’t understood.")
        }
        return reply
    }

    private func exchange(_ message: (HealthyPawsLink, @escaping @Sendable (Data) -> Void) -> Void) async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            // XPC calls exactly one of the two.
            let proxy = connection.remoteObjectProxyWithErrorHandler {
                continuation.resume(throwing: Unreachable(cause: $0.localizedDescription))
            }
            guard let service = proxy as? HealthyPawsLink else { return continuation.resume(throwing: Unreachable()) }
            message(service) { continuation.resume(returning: $0) }
        }
    }
}

// MARK: - Asking GuardDog

/// What HealthyPaws asks GuardDog, at `PuggleLink.guardDog`. GuardDog answers HealthyPaws Helper only, and only
/// `status` and `consent` until the two are working together. After `watch`, GuardDog tells what it sees with
/// `HealthyPawsLink.report`.
@objc(PuggleGuardDogLink) public nonisolated protocol GuardDogLink {
    /// Replies with a `GuardDogStatus`.
    func status(reply: @escaping @Sendable (Data) -> Void)
    /// `request` is HealthyPaws' `LinkConsent`; replies with GuardDog's.
    func consent(_ request: Data, reply: @escaping @Sendable (Data) -> Void)
    /// `request` is a `ProgramRequest`; replies with a `NetworkSummary`.
    func networkSummary(_ request: Data, reply: @escaping @Sendable (Data) -> Void)
    /// `request` is a `WatchRequest`; replies with a `LinkAnswer`.
    func watch(_ request: Data, reply: @escaping @Sendable (Data) -> Void)
    /// Adds a rule that denies the program every connection. `request` is a `BlockRequest`; replies with a `LinkAnswer`.
    func block(_ request: Data, reply: @escaping @Sendable (Data) -> Void)
}

public nonisolated struct GuardDogStatus: Codable, Sendable, Equatable {
    public var version: String
    public init(version: String) { self.version = version }
}

public nonisolated struct ProgramRequest: Codable, Sendable, Equatable {
    /// A program's path, or an app's, which stands for the programs in it.
    public var path: String
    public init(path: String) { self.path = path }
}

/// What GuardDog has seen a program do on the network.
public nonisolated struct NetworkSummary: Codable, Sendable, Equatable {
    public struct Destination: Codable, Sendable, Equatable {
        public var host: String
        public var lastSeen: Date
        public var connections: Int
        public var isBlocklisted: Bool

        public init(host: String, lastSeen: Date, connections: Int = 1, isBlocklisted: Bool = false) {
            self.host = host
            self.lastSeen = lastSeen
            self.connections = connections
            self.isBlocklisted = isBlocklisted
        }
    }

    /// When GuardDog first saw the program; nil when it never has.
    public var firstSeen: Date?
    public var destinations: [Destination]

    public init(firstSeen: Date? = nil, destinations: [Destination] = []) {
        self.firstSeen = firstSeen
        self.destinations = destinations
    }
}

public nonisolated struct WatchRequest: Codable, Sendable, Equatable {
    public var path: String
    public var until: Date

    public init(path: String, until: Date) {
        self.path = path
        self.until = until
    }
}

public nonisolated struct BlockRequest: Codable, Sendable, Equatable {
    public var path: String
    /// Why, for the rule's note.
    public var reason: String

    public init(path: String, reason: String) {
        self.path = path
        self.reason = reason
    }
}
