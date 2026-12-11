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
}

/// PMail's side of working with HealthyPaws: whether the two work together (there's one answer for the pair, given in
/// either app, so turning it off in one turns it off in both), and what PMail has it check: mail for phishing, and files
/// before they're opened or saved.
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

    /// Shows what's wrong with a file, and returns whether to go on with it anyway. The self-test answers in its place.
    @ObservationIgnored var warn: (FileWarning) async -> Bool = { await $0.show() }
    /// Files already found clean, by what's in them, so each is checked once while PMail runs.
    @ObservationIgnored private var cleanFiles: Set<Data> = []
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
        case suspicious(String)
        case threat(String)
        /// It couldn't be checked, and why.
        case unchecked(String)
    }

    /// Whether a file has been found clean while PMail has been running.
    func isKnownClean(_ data: Data) -> Bool { cleanFiles.contains(Data(SHA256.hash(data: data))) }

    /// Has HealthyPaws check a file.
    func check(_ data: Data, name: String) async -> FileCheck {
        let digest = Data(SHA256.hash(data: data))
        if cleanFiles.contains(digest) { return .clean }
        do {
            let verdict = try await scan(data, name: name, purpose: .file)
            switch verdict.result {
            case .clean:
                cleanFiles.insert(digest)
                return .clean
            case .threat:
                return .threat(verdict.threats.first?.reason ?? "It matches a known threat.")
            case .suspicious:
                return .suspicious(verdict.threats.first?.reason ?? "It looks suspicious.")
            case .failed:
                return .unchecked(verdict.error ?? "HealthyPaws couldn’t check it.")
            }
        } catch {
            return .unchecked(error.localizedDescription)
        }
    }

    /// Whether a file may be opened or saved. With attachments scanned, HealthyPaws checks it first, and anything but a
    /// clean bill of health is said. `onChecked` is called when HealthyPaws has answered, before anything is said.
    func allows(_ data: Data, name: String, onChecked: () -> Void = {}) async -> Bool {
        guard gatesAttachments else { return true }
        let file = name.isEmpty ? "This file" : "“\(name)”"
        let found = await check(data, name: name)
        onChecked()
        switch found {
        case .clean:
            return true
        case let .threat(reason):
            _ = await warn(FileWarning(title: "\(file) is blocked",
                                       message: "HealthyPaws found a threat in it. \(reason)", canGoOn: false))
            return false
        case let .suspicious(reason):
            return await warn(FileWarning(title: "\(file) looks suspicious",
                                          message: "\(reason) Only go on if you were expecting it.", canGoOn: true))
        case let .unchecked(reason):
            _ = await warn(FileWarning(title: "\(file) couldn’t be checked", message: """
                \(reason) Nothing is opened or saved until it has been checked. Try again, or turn off Scan attachments in \
                Settings ▸ Integrations.
                """, canGoOn: false))
            return false
        }
    }

    /// Whether a file is clean, for what's shown without being asked for (a picture's preview, an invitation). True when
    /// attachments aren't scanned.
    func isClean(_ data: Data, name: String) async -> Bool {
        guard gatesAttachments else { return true }
        return await check(data, name: name) == .clean
    }

    /// Hands HealthyPaws a copy of something to check, in a file that's deleted as soon as it's open, so nothing else can
    /// get at it.
    private func scan(_ data: Data, name: String, purpose: LinkPurpose) async throws -> LinkVerdict {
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
        return try await service.scan(file, name: name, purpose: purpose)
    }

    // MARK: Phishing

    /// Senders whose mail isn't checked for phishing: everyone in any account's contacts, and everyone marked as not spam.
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

/// What PMail says about a file that isn't to be opened or saved just like that.
struct FileWarning: Equatable {
    var title: String
    var message: String
    /// Whether the person may go on with it anyway.
    var canGoOn: Bool

    /// Asks in an alert over the window; true to go on anyway.
    func show() async -> Bool {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = message
        if canGoOn {
            alert.addButton(withTitle: "Don’t Open")
            alert.addButton(withTitle: "Open Anyway")
        } else {
            alert.addButton(withTitle: "OK")
        }
        let response: NSApplication.ModalResponse
        if let window = NSApp.keyWindow ?? NSApp.mainWindow {
            response = await alert.beginSheetModal(for: window)
        } else {
            response = alert.runModal()
        }
        return canGoOn && response == .alertSecondButtonReturn
    }
}
