import PMailKit
import SwiftUI

/// Whether a view sits on the deep backdrop (the sidebar panel, the header, cards on the backdrop) rather than on a
/// surface panel, so the shared controls draw the version that reads there.
extension EnvironmentValues {
    @Entry var isOnBackdrop = false
}

extension View {
    /// Marks a view as sitting on the deep backdrop: white words, and the dark look whatever the Mac's own.
    func onBackdrop() -> some View {
        environment(\.isOnBackdrop, true).environment(\.colorScheme, .dark)
    }
}

extension AppModel.Module {
    /// The deep gradient each part of the app sits on.
    var backdrop: Backdrop {
        switch self {
        case .mail: .mail
        case .calendar: .calendar
        case .contacts: .contacts
        }
    }
}

/// One part of the app (Mail, Calendar or Contacts) in the window's frame: its sidebar in the floating sidebar panel,
/// under PMail's name and the way between the parts; its title and controls in the header on the backdrop; and its
/// content on a solid surface panel.
struct ModuleFrame<Sidebar: View, Controls: View, Content: View>: View {
    let app: AppModel
    /// The page's title in the header: the folder, the dates showing, the group of contacts.
    let title: String
    @ViewBuilder var sidebar: () -> Sidebar
    /// The page's own controls in the header, beside its title (on the backdrop).
    @ViewBuilder var controls: () -> Controls
    @ViewBuilder var content: () -> Content

    var body: some View {
        HStack(spacing: 0) {
            sidebar()
            Panel {
                VStack(spacing: 0) {
                    if Controls.self != EmptyView.self {
                        HStack { controls() }.padding(.horizontal, 16).frame(height: 56)
                    }
                    content()
                }
            }
        }
    }
}

extension ModuleFrame where Controls == EmptyView {
    init(app: AppModel, title: String, @ViewBuilder sidebar: @escaping () -> Sidebar, @ViewBuilder content: @escaping () -> Content) {
        self.init(app: app, title: title, sidebar: sidebar, controls: { EmptyView() }, content: content)
    }
}
