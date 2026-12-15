import PMailKit
import SwiftUI

/// Settings ▸ Junk Mail, in two tabs. Junk Mail: whether PMail filters junk and what it does with it (marks it, moves
/// it to the Junk folder, or does what's set up under Advanced), who's never taken for junk, and whether servers' own
/// junk marks count. Blocked: what happens to mail from blocked senders, whose lists are each account's own.
struct JunkMailSettingsPane: View {
    let app: AppModel
    @Bindable private var junk = JunkSettings.shared
    @State private var tab = Tab.junk
    @State private var editsRule = false
    @State private var confirmsReset = false

    enum Tab { case junk, blocked }

    var body: some View {
        Form {
            Picker("Show", selection: $tab) {
                Text("Junk Mail").tag(Tab.junk)
                Text("Blocked").tag(Tab.blocked)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(maxWidth: .infinity)
            switch tab {
            case .junk: junkSections
            case .blocked: blockedSections
            }
        }
        .settingsPane()
        .sheet(isPresented: $editsRule) {
            RuleEditor(rule: junk.policy.customRule, accounts: app.accounts.accounts) { junk.policy.customRule = $0 }
        }
        .alert("Reset what PMail has learned about junk mail?", isPresented: $confirmsReset) {
            Button("Reset", role: .destructive) {
                Task {
                    await junk.filter.reset()
                    for session in app.accounts.sessions.values { await app.sync?.startLearning(session) }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("It forgets the junk and good mail it learned from.")
        }
        #if DEBUG
        // `-PMJunkTab blocked` shows the Blocked tab; `-PMJunkRule YES` opens Advanced.
        .onAppear {
            if UserDefaults.standard.string(forKey: "PMJunkTab") == "blocked" { tab = .blocked }
            if UserDefaults.standard.bool(forKey: "PMJunkRule") { editsRule = true }
        }
        #endif
    }

    @ViewBuilder private var junkSections: some View {
        let filters = junk.policy.filtersJunk
        let custom = junk.policy.junkAction == .custom
        Section {
            Toggle("Filter junk mail", isOn: $junk.policy.filtersJunk)
            Picker("When junk mail arrives:", selection: $junk.policy.junkAction) {
                Text("Mark it as junk, but leave it in the inbox").tag(JunkPolicy.JunkAction.mark)
                Text("Move it to the Junk or Spam folder").tag(JunkPolicy.JunkAction.moveToJunk)
                Text("Do what’s set up under Advanced").tag(JunkPolicy.JunkAction.custom)
            }
            .pickerStyle(.radioGroup)
            .disabled(!filters)
        }
        Section {
            Toggle("Mail from people in my contacts", isOn: $junk.policy.exemptsContacts)
            Toggle("Mail from people I’ve written to", isOn: $junk.policy.exemptsPreviousRecipients)
            Toggle("Mail addressed to me by my full name", isOn: $junk.policy.exemptsFullName)
        } header: {
            Text("Never junk")
        } footer: {
            // Anyone can write a contact's address as the sender: only the server's check shows it's theirs.
            Text("Mail from people you know counts only when your mail server confirms it came from their address.")
                .font(.pm(11.5))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .disabled(!filters || custom)
        Section {
            Toggle("Trust the junk marks mail servers put in messages", isOn: $junk.policy.trustsServerMarks)
        }
        .disabled(!filters)
        Section {
            HStack {
                Button("Reset…") { confirmsReset = true }
                Spacer()
                // Advanced is what junk gets when that's chosen above.
                Button("Advanced…") { editsRule = true }
                    .disabled(!filters || !custom)
                    .help(custom ? "Set up what happens to junk mail" : "Choose “Do what’s set up under Advanced” to set it up")
            }
        }
    }

    @ViewBuilder private var blockedSections: some View {
        Section {
            Toggle("Filter mail from blocked senders", isOn: $junk.policy.filtersBlocked)
            Picker("When mail from a blocked sender arrives:", selection: $junk.policy.blockedAction) {
                Text("Mark it as blocked, but leave it in the inbox").tag(JunkPolicy.BlockedAction.mark)
                Text("Move it to the Junk or Spam folder").tag(JunkPolicy.BlockedAction.moveToJunk)
                Text("Move it to the Trash").tag(JunkPolicy.BlockedAction.moveToTrash)
            }
            .pickerStyle(.radioGroup)
            .disabled(!junk.policy.filtersBlocked)
        }
        Section {
            Button("Manage Blocked Senders…") { SettingsWindowController.show(app, pane: .accounts) }
        }
    }
}
