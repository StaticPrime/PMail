import PMailKit
import SwiftUI

/// "HealthyPaws is on this Mac. Should PMail work with it?", asked when PMail opens and no one has answered here or in
/// HealthyPaws. Closing it unanswered leaves it to be asked another time.
struct HealthyPawsQuestion: View {
    let app: AppModel
    private let healthyPaws = HealthyPaws.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: "cross.case.fill")
                    .font(.system(size: 30))
                    .foregroundStyle(Theme.accent)
                    .frame(width: 44)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 8) {
                    Text("HealthyPaws is on this Mac. Should PMail work with it?")
                        .font(.pm(15, .semibold)).foregroundStyle(Theme.textPrimary)
                    Text("HealthyPaws, PuggleSoft’s free malware scanner, can check your email for phishing and send what it flags to the spam folder, and check attachments before they’re opened or saved. Mail from people in your contacts, and from senders you’ve marked as not spam, isn’t checked for phishing. Nothing leaves your Mac.")
                        .font(.pm(12.5)).foregroundStyle(Theme.textSecondary)
                    Text("You can change this later in Settings ▸ Integrations.")
                        .font(.pm(11.5)).foregroundStyle(Theme.textTertiary)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Spacer()
                Button("No Thanks") { answer(false) }
                Button("Turn On") { answer(true) }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(22)
        .frame(width: 460)
        .onExitCommand { app.sheet = nil }
        .onAppear {
            healthyPaws.isAsking = true
            Task { await healthyPaws.sync() }
        }
        .onDisappear {
            healthyPaws.isAsking = false
            Task { await healthyPaws.sync() }
        }
        // Answered in HealthyPaws while this was up.
        .onChange(of: healthyPaws.consent.isOn) { app.sheet = nil }
    }

    private func answer(_ on: Bool) {
        healthyPaws.isAsking = false
        healthyPaws.answer(on)
        app.sheet = nil
    }
}

/// Settings ▸ Integrations: working with HealthyPaws, and what PMail has it check.
struct IntegrationsSettingsPane: View {
    @Bindable private var healthyPaws = HealthyPaws.shared

    var body: some View {
        Form {
            Section {
                if !healthyPaws.isInstalled {
                    Text("HealthyPaws, PuggleSoft’s free malware scanner, isn’t installed on this Mac.")
                        .foregroundStyle(.secondary)
                } else if healthyPaws.answers == false, !healthyPaws.isOn {
                    Text("HealthyPaws didn’t answer. Open it once, or update it to a version that works with PMail.")
                        .foregroundStyle(.secondary)
                } else {
                    Toggle("Work with HealthyPaws", isOn: Binding(get: { healthyPaws.isOn }, set: { healthyPaws.answer($0) }))
                    if healthyPaws.answers == false {
                        Text("HealthyPaws didn’t answer just now. Until it does, attachments can’t be checked.")
                            .font(.pm(11.5)).foregroundStyle(Theme.danger)
                    }
                }
            } header: {
                Text("HealthyPaws")
            } footer: {
                Text("Turning this off turns it off in HealthyPaws too. Nothing leaves your Mac.")
                    .font(.pm(11.5)).foregroundStyle(.secondary)
            }
            if healthyPaws.isOn, healthyPaws.isInstalled {
                Section("Phishing") {
                    Toggle("Check every email for phishing", isOn: $healthyPaws.checksPhishing)
                    Text("New mail is checked as it arrives, and older mail as you open it. What’s flagged goes to the spam folder. Mail from people in your contacts, and from senders you’ve marked as not spam, isn’t checked.")
                        .font(.pm(11.5)).foregroundStyle(.secondary)
                }
                Section("Attachments") {
                    Toggle("Scan attachments", isOn: $healthyPaws.scansAttachments)
                    Text("A file is checked before it’s opened, saved, previewed or sent. One HealthyPaws flags is blocked until you mark it as safe, or move the email to the Trash. Nothing is opened while HealthyPaws can’t check it.")
                        .font(.pm(11.5)).foregroundStyle(.secondary)
                }
            }
        }
        .settingsPane()
        .task {
            healthyPaws.refresh()
            await healthyPaws.sync()
        }
    }
}

extension MailViewModel {
    /// Moves a message with a flagged file to the Trash; nil where it can't be.
    func removal(of message: MessageSummary) -> (() -> Void)? {
        guard openQueuedItem == nil, !message.isDraft, allows(.trash) else { return nil }
        return { [weak self] in self?.perform(.trash, onMessage: message) }
    }
}

/// Above a message HealthyPaws flagged as phishing: why, with Not Spam, and a move to the spam folder while it's still
/// in the inbox.
struct PhishingBanner: View {
    let mail: MailViewModel
    let message: MessageSummary
    let warning: String

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.shield.fill").foregroundStyle(Theme.danger)
            VStack(alignment: .leading, spacing: 4) {
                Text("HealthyPaws thinks this is phishing. Don’t follow its links or open its files.")
                    .font(.pm(12.5, .semibold)).foregroundStyle(Theme.textPrimary)
                Text(warning).font(.pm(12)).foregroundStyle(Theme.textSecondary)
                HStack(spacing: 8) {
                    Button("Not Spam") { mail.notPhishing(message) }
                        .buttonStyle(.link).font(.pm(12.5))
                    if mail.canReportSpam, !mail.isInSpam(message) {
                        Text("·").foregroundStyle(Theme.textTertiary)
                        Button("Move to \(mail.spamFolderName)") { mail.perform(.markSpam, onMessage: message) }
                            .buttonStyle(.link).font(.pm(12.5))
                    }
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 12)
        .background(RoundedRectangle(cornerRadius: 8).fill(Theme.danger.opacity(0.1)))
    }
}
