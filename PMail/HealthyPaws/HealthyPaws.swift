import AppKit
import CryptoKit
import Observation
import PMailKit

/// What PMail asks of HealthyPaws, PuggleSoft's free malware scanner. Sample runs have a made-up one, so they never reach
/// the real one.
protocol HealthyPawsService: Sendable {
    var isInstalled: Bool { get }
    /// Passes on PMail's answer, or that it has none, and returns HealthyPaws'.
    func consent(_ mine: LinkConsent) async throws -> LinkConsent
    /// Has an open file checked.
    func scan(_ file: FileHandle, name: String, purpose: LinkPurpose) async throws -> LinkVerdict
    /// Has HealthyPaws remember an open file as safe, by what's in it.
    func markSafe(_ file: FileHandle, name: String, threat: String) async throws -> LinkAnswer
}

/// The HealthyPaws on this Mac, asked over XPC.
struct InstalledHealthyPaws: HealthyPawsService {
    var isInstalled: Bool { NSWorkspace.shared.urlForApplication(withBundleIdentifier: PuggleLink.healthyPawsApp) != nil }

    func consent(_ mine: LinkConsent) async throws -> LinkConsent {
        try await HealthyPawsClient().consent(mine, caller: .pMail)
    }

    func scan(_ file: FileHandle, name: String, purpose: LinkPurpose) async throws -> LinkVerdict {
        try await HealthyPawsClient().scan(file, name: name, caller: .pMail, purpose: purpose)
    }

    func markSafe(_ file: FileHandle, name: String, threat: String) async throws -> LinkAnswer {
        try await HealthyPawsClient().markSafe(file, name: name, threat: threat, caller: .pMail)
    }
}

/// PMail's side of working with HealthyPaws: whether the two work together (there's one answer for the pair, given in
/// either app, so turning it off in one turns it off in both), and what PMail has it check: mail for phishing, and files
/// before they're opened, saved or sent.
@Observable
final class HealthyPaws {
    /// The app's. Sample runs swap in their own before anything reads it.
    static var shared = HealthyPaws(service: InstalledHealthyPaws(), store: .standard)

    private static let consentKey = "HealthyPawsConsent"
    private static let phishingKey = "HealthyPawsChecksPhishing"
    private static let attachmentsKey = "HealthyPawsScansAttachments"

    @ObservationIgnored let service: any HealthyPawsService
    @ObservationIgnored private let store: UserDefaults
    private(set) var consent: LinkConsent
    private(set) var isInstalled: Bool
    /// Whether HealthyPaws answered when it was last asked; nil until it has been.
    private(set) var answers: Bool?
    /// PMail's question about working together is on screen.
    @ObservationIgnored var isAsking = false

    /// "Check every email for phishing".
    var checksPhishing: Bool { didSet { store.set(checksPhishing, forKey: Self.phishingKey) } }
    /// "Scan attachments".
    var scansAttachments: Bool { didSet { store.set(scansAttachments, forKey: Self.attachmentsKey) } }

    /// Says what's wrong with a file, and returns what was chosen. The self-test answers in its place.
    @ObservationIgnored var warn: (FileWarning) async -> FileWarning.Choice = { await $0.show() }
    /// Files found clean or marked as safe, by what's in them, so each is checked once while PMail runs.
    @ObservationIgnored private var cleanFiles: Set<Data> = []
    /// What was made of the files that aren't clean, so they're marked where they're shown.
    private var notClean: [Data: FileCheck] = [:]
    @ObservationIgnored private var observers: [any NSObjectProtocol] = []

    init(service: any HealthyPawsService, store: UserDefaults) {
        self.service = service
        self.store = store
        consent = store.data(forKey: Self.consentKey).flatMap { PuggleLink.decode(LinkConsent.self, from: $0) } ?? LinkConsent()
        checksPhishing = store.object(forKey: Self.phishingKey) as? Bool ?? true
        scansAttachments = store.object(forKey: Self.attachmentsKey) as? Bool ?? true
        isInstalled = service.isInstalled
    }

    /// Whether someone has said the two should work together.
    var isOn: Bool { consent.isOn == true }
    /// Whether mail is checked for phishing.
    var screensMail: Bool { isOn && checksPhishing && isInstalled }
    /// Whether files are checked before they're opened or saved.
    var gatesAttachments: Bool { isOn && scansAttachments && isInstalled }

    // MARK: Working together

    /// Looks again for HealthyPaws, which may have been installed or removed since.
    func refresh() {
        let found = service.isInstalled
        if found != isInstalled { isInstalled = found }
    }

    /// Each time PMail opens: looks for HealthyPaws and takes an answer given there. Returns whether PMail should ask
    /// about working together: no one has answered in either app, and HealthyPaws isn't asking.
    func look(patience: Duration = .seconds(4)) async -> Bool {
        refresh()
        guard await sync() != nil, consent.isOn == nil else { return false }
        // Asking may be what opened HealthyPaws, which asks too as it starts.
        try? await Task.sleep(for: patience)
        guard let theirs = await sync() else { return false }
        return consent.isOn == nil && !theirs.isAsking
    }

    /// Tells HealthyPaws where PMail stands, takes HealthyPaws' answer if that's the later one, and returns what it said;
    /// nil when it said nothing: it isn't installed, or is a version that can't work with PMail.
    @discardableResult
    func sync() async -> LinkConsent? {
        guard isInstalled else { return nil }
        var mine = consent
        mine.isAsking = isAsking
        do {
            let theirs = try await service.consent(mine)
            answers = true
            keep(consent.merged(with: theirs))
            return theirs
        } catch {
            answers = false
            return nil
        }
    }

    /// The person's own answer, which HealthyPaws is told.
    func answer(_ on: Bool) {
        keep(LinkConsent(isOn: on, date: Date()))
        Task { await sync() }
    }

    private func keep(_ new: LinkConsent) {
        var kept = new
        kept.isAsking = false
        guard kept != consent else { return }
        consent = kept
        store.set(PuggleLink.encode(kept), forKey: Self.consentKey)
    }

    /// Hears of an answer given in HealthyPaws while PMail is open (HealthyPaws never connects to PMail, so it says so
    /// and PMail asks), and of HealthyPaws being installed or removed.
    func listen() {
        guard observers.isEmpty else { return }
        observers = [
            DistributedNotificationCenter.default().addObserver(forName: Notification.Name(PuggleLink.healthyPawsChanged),
                                                                object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { _ = Task { await self?.sync() } }
            },
            NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil,
                                                   queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            },
        ]
    }

    // MARK: Checking files

    /// What HealthyPaws made of a file.
    enum FileCheck: Equatable {
        case clean
        case flagged(FileFlag)
        /// It couldn't be checked, and why.
        case unchecked(String)
    }

    private static func digest(_ data: Data) -> Data { Data(SHA256.hash(data: data)) }

    /// Whether a file has been found clean, or marked as safe, while PMail has been running.
    func isKnownClean(_ data: Data) -> Bool { cleanFiles.contains(Self.digest(data)) }

    /// What was made of a file that isn't clean; nil for one that is, or hasn't been checked.
    func problem(with data: Data) -> FileCheck? { notClean.isEmpty ? nil : notClean[Self.digest(data)] }

    /// Has HealthyPaws check a file.
    @discardableResult
    func check(_ data: Data, name: String) async -> FileCheck {
        let digest = Self.digest(data)
        if cleanFiles.contains(digest) { return .clean }
        let found = await ask(about: data, name: name)
        // Marked as safe while this was being checked.
        if cleanFiles.contains(digest) { return .clean }
        if found == .clean {
            cleanFiles.insert(digest)
            notClean[digest] = nil
        } else {
            notClean[digest] = found
        }
        return found
    }

    private func ask(about data: Data, name: String) async -> FileCheck {
        do {
            let verdict = try await scan(data, name: name, purpose: .file)
            switch verdict.result {
            case .clean:
                return .clean
            case .threat, .suspicious:
                // What could harm this Mac is said first.
                let threat = verdict.threats.first { $0.system == nil } ?? verdict.threats.first
                let isCertain = threat?.isCertain ?? (verdict.result == .threat)
                return .flagged(FileFlag(name: threat?.name ?? "",
                                         reason: threat?.reason ?? (isCertain ? "It matches a known threat." : "It looks suspicious."),
                                         system: threat?.system, isCertain: isCertain))
            case .failed:
                return .unchecked(verdict.error ?? "HealthyPaws couldn’t check it.")
            }
        } catch {
            return .unchecked(error.localizedDescription)
        }
    }

    /// Whether a file may be opened or saved. With attachments scanned, HealthyPaws checks it first. One it flags has to
    /// be marked as safe before anything is done with it; `remove`, where the file came in an email, moves that to the
    /// Trash instead. `onChecked` is called when HealthyPaws has answered, before anything is said.
    func allows(_ data: Data, name: String, remove: (() -> Void)? = nil, onChecked: () -> Void = {}) async -> Bool {
        guard gatesAttachments else { return true }
        let found = await check(data, name: name)
        onChecked()
        switch found {
        case .clean:
            return true
        case let .flagged(flag):
            return await settle(flag, data, name: name, remove: remove)
        case let .unchecked(reason):
            _ = await warn(.unchecked(name, because: reason))
            return false
        }
    }

    /// Says what's in a flagged file and does what's chosen; true when it was marked as safe.
    @discardableResult
    func settle(_ flag: FileFlag, _ data: Data, name: String, remove: (() -> Void)? = nil) async -> Bool {
        switch await warn(.flagged(name, flag, canRemove: remove != nil)) {
        case .cancel:
            return false
        case .remove:
            remove?()
            return false
        case .markSafe:
            // Mac malware is asked about twice.
            if flag.system == nil, flag.isCertain, await warn(.markingMacMalwareSafe(name)) != .markSafe { return false }
            await markSafe(data, name: name, flag: flag)
            return true
        }
    }

    /// Remembers a file as safe because the person said so, here and in HealthyPaws, which then leaves it alone too.
    private func markSafe(_ data: Data, name: String, flag: FileFlag) async {
        let digest = Self.digest(data)
        cleanFiles.insert(digest)
        notClean[digest] = nil
        let problem: String?
        do {
            problem = try await handing(data) { try await self.service.markSafe($0, name: name, threat: flag.name) }.error
        } catch {
            problem = "Updating HealthyPaws may help."
        }
        if let problem { _ = await warn(.notRemembered(because: problem)) }
    }

    /// Whether a file is clean, for what's shown without being asked for (a picture's preview, an invitation). True when
    /// attachments aren't scanned.
    func isClean(_ data: Data, name: String) async -> Bool {
        guard gatesAttachments else { return true }
        return await check(data, name: name) == .clean
    }

    private func scan(_ data: Data, name: String, purpose: LinkPurpose) async throws -> LinkVerdict {
        try await handing(data) { try await self.service.scan($0, name: name, purpose: purpose) }
    }

    /// Hands HealthyPaws a copy of something, in a file that's deleted as soon as it's open, so nothing else can get at
    /// it.
    private func handing<Reply>(_ data: Data, to ask: (FileHandle) async throws -> Reply) async throws -> Reply {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Check-\(UUID().uuidString)")
        try data.write(to: url, options: .withoutOverwriting)
        let file: FileHandle
        do {
            file = try FileHandle(forReadingFrom: url)
        } catch {
            try? FileManager.default.removeItem(at: url)
            throw error
        }
        try? FileManager.default.removeItem(at: url)
        defer { try? file.close() }
        return try await ask(file)
    }

    // MARK: Phishing

    /// Senders whose mail isn't checked for phishing: everyone in any account's contacts, and everyone marked as not spam,
    /// when the server that received the message confirms it's from them (`PhishingScreen.needingCheck`).
    func trustedSenders(among sessions: [AccountSession]) async -> Set<String> {
        var trusted: Set<String> = []
        for session in sessions {
            trusted.formUnion(await session.storage.notSpamSenders.all())
            for contact in await session.storage.cache.contacts() ?? [] where contact.kind == .contact {
                trusted.formUnion(contact.emails.map { $0.value.trimmingCharacters(in: .whitespaces).lowercased() })
            }
        }
        return trusted
    }

    /// Has HealthyPaws check messages for phishing, one at a time, and returns the ones it flags, with why. Not checked:
    /// mail from a trusted sender, drafts, and mail checked before or taken out of junk. `sources` has the messages
    /// already at hand as they came from the server; the rest are fetched.
    func screen(_ messages: [MessageSummary], in session: AccountSession, trusted: Set<String>,
                sources: [String: Data] = [:]) async -> [(message: MessageSummary, warning: String)] {
        guard screensMail, !messages.isEmpty else { return [] }
        let storage = session.storage
        let service = session.services.mail
        let checked = Set(await storage.phishingChecks.results(for: messages).keys)
        let kept = await storage.keptFromJunk.kept(among: messages)
        var flagged: [(message: MessageSummary, warning: String)] = []
        for summary in PhishingScreen.needingCheck(messages, trusted: trusted, checked: checked, kept: kept) {
            // Turned off while it was working through them.
            guard screensMail else { break }
            var source = sources[summary.id]
            if source == nil {
                source = await BackgroundWork.run { try? await service.loadMessage(summary).rawSource }
            }
            guard let source else { continue }
            let verdict: LinkVerdict
            do {
                verdict = try await scan(source, name: "Message.eml", purpose: .phishing)
            } catch {
                answers = false
                break
            }
            // Not checked: it's tried again when it's opened.
            guard verdict.result != .failed else { continue }
            let warning = verdict.result == .clean ? nil : verdict.threats.first?.reason ?? "It looks like phishing."
            await storage.phishingChecks.record([summary], warning: warning)
            if let warning { flagged.append((summary, warning)) }
        }
        return flagged
    }
}

/// What HealthyPaws found in a file it flagged.
struct FileFlag: Equatable {
    /// The definition that matched.
    var name: String
    /// What it is, in words.
    var reason: String
    /// The system it's malware for when that isn't the Mac, as HealthyPaws names it. It can't harm this Mac.
    var system: String?
    /// Whether it matched something known, rather than only looking suspicious.
    var isCertain: Bool

    /// The system, as people know it; nil for what could harm this Mac.
    var systemName: String? {
        system.map { ["windows": "Windows", "android": "Android", "linux": "Linux", "ios": "iPhone and iPad"][$0] ?? "another system" }
    }

    /// A few words for the file's card.
    var label: String {
        if let systemName { return isCertain ? "\(systemName) malware" : "Possible \(systemName) malware" }
        return isCertain ? "Malware" : "Looks suspicious"
    }
}

/// What PMail says about a file that isn't to be opened, saved or sent just like that, and what can be done about it.
struct FileWarning: Equatable {
    enum Choice: Equatable {
        /// Leave the file as it is.
        case cancel
        case markSafe
        /// Move the email it came in to the Trash.
        case remove
    }

    var title: String
    var message: String
    /// What can be done besides leaving it.
    var choices: [Choice] = []
    var markTitle = "Mark as Safe"

    private static func called(_ name: String) -> String { name.isEmpty ? "This file" : "“\(name)”" }

    static func flagged(_ name: String, _ flag: FileFlag, canRemove: Bool) -> FileWarning {
        let file = called(name)
        let title: String, advice: String
        if let system = flag.systemName {
            title = "\(file) \(flag.isCertain ? "has" : "may have") malware for \(system)"
            advice = switch flag.system {
            case "windows", "linux": "It won’t harm this Mac unless you run \(system) programs on it, but don’t pass it on."
            default: "It won’t harm this Mac, but don’t pass it on."
            }
        } else if flag.isCertain {
            title = "\(file) has malware"
            advice = "Don’t open or send it unless you’re certain HealthyPaws is wrong."
        } else {
            title = "\(file) looks suspicious"
            advice = "Only mark it as safe if you know where it came from and were expecting it."
        }
        return FileWarning(title: title, message: "\(flag.reason) \(advice)",
                           choices: canRemove ? [.markSafe, .remove] : [.markSafe])
    }

    static func markingMacMalwareSafe(_ name: String) -> FileWarning {
        FileWarning(title: "Mark Mac malware as safe?", message: """
            \(called(name)) matches known malware that runs on a Mac. Opening it can let someone take control of your Mac \
            and steal your passwords and files. Mark it as safe only if you’re certain HealthyPaws is wrong. It won’t be \
            flagged again.
            """, choices: [.markSafe], markTitle: "Mark as Safe Anyway")
    }

    static func unchecked(_ name: String, because reason: String) -> FileWarning {
        FileWarning(title: "\(called(name)) couldn’t be checked", message: """
            \(reason) Nothing is opened or saved until it has been checked. Try again, or turn off Scan attachments in \
            Settings ▸ Integrations.
            """)
    }

    static func notRemembered(because reason: String) -> FileWarning {
        FileWarning(title: "Marked as safe in PMail only",
                    message: "HealthyPaws couldn’t be told, so it’s only remembered until you quit PMail. \(reason)")
    }

    /// Asks in an alert over the window. Return and Esc both leave the file as it is.
    func show() async -> Choice {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: choices.isEmpty ? "OK" : "Cancel")
        for choice in choices { alert.addButton(withTitle: choice == .remove ? "Move Email to Trash" : markTitle) }
        let response: NSApplication.ModalResponse
        if let window = NSApp.keyWindow ?? NSApp.mainWindow {
            response = await alert.beginSheetModal(for: window)
        } else {
            response = alert.runModal()
        }
        let chosen = response.rawValue - NSApplication.ModalResponse.alertSecondButtonReturn.rawValue
        return choices.indices.contains(chosen) ? choices[chosen] : .cancel
    }
}
