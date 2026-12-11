import AppKit
import SwiftUI

/// PMail's glass: Liquid Glass on macOS 26 and later, and frosted glass (a system material with a lit edge) before
/// that. It's for what floats over the window and its controls; mail, events and contacts stay on solid surfaces, to be
/// read. With Reduce Transparency on, the system makes it all solid.
enum GlassLook {
    /// Whether this is Liquid Glass. `-PMFrostedGlass YES` shows a debug build as earlier versions of macOS do.
    static var isLiquid: Bool {
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "PMFrostedGlass") { return false }
        #endif
        if #available(macOS 26.0, *) { return true }
        return false
    }
}

extension View {
    /// A pane of glass behind a control or a floating note, in a shape. `tint` colors it, and `interactive` glass
    /// answers the pointer where it's Liquid Glass. A window that isn't in front loses Liquid Glass's tint, so nothing
    /// that has to be read counts on it: give that a fill of its own over the glass.
    @ViewBuilder func glass(in shape: some InsettableShape, tint: Color? = nil, interactive: Bool = false) -> some View {
        if #available(macOS 26.0, *), GlassLook.isLiquid {
            glassEffect(.regular.tint(tint).interactive(interactive), in: shape)
        } else {
            background {
                ZStack {
                    shape.fill(.regularMaterial)
                    if let tint { shape.fill(tint.opacity(0.85)) }
                    shape.strokeBorder(.white.opacity(0.3), lineWidth: 0.5)
                }
                .compositingGroup()
                .shadow(color: .black.opacity(0.12), radius: 5, y: 1.5)
            }
        }
    }
}

/// What the main window is made of: what's behind it shows through, softened, under a wash of PMail's own color.
struct WindowBackdrop: View {
    @Environment(\.accessibilityReduceTransparency) private var reducesTransparency

    var body: some View {
        if reducesTransparency {
            Theme.canvas
        } else {
            BehindWindowBlur().overlay(Theme.canvas.opacity(0.55))
        }
    }
}

private struct BehindWindowBlur: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .sidebar
        view.blendingMode = .behindWindow
        view.state = .followsWindowActiveState
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}
