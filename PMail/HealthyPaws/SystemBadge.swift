import SwiftUI

/// Which system a flagged file is malware for, as a small coloured picture of it on a white tile: Windows' panes, the
/// Android robot, the Linux penguin or a phone. All are drawn here, as HealthyPaws draws them. The tile is the same on a
/// light or dark panel, so each picture reads on both.
struct SystemBadge: View {
    /// As HealthyPaws names it.
    let system: String
    /// The tile's; the picture on it is a little under two thirds of that.
    var size: CGFloat = 40

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
        shape
            .fill(LinearGradient(colors: [.white, Theme.hex(0xE3E9EC)], startPoint: .top, endPoint: .bottom))
            .overlay { shape.strokeBorder(.black.opacity(0.08), lineWidth: 1) }
            .overlay { picture.frame(width: size * 0.64, height: size * 0.64) }
            .frame(width: size, height: size)
            .shadow(color: .black.opacity(0.2), radius: size * 0.1, y: size * 0.05)
            .accessibilityHidden(true)
    }

    @ViewBuilder private var picture: some View {
        switch system {
        case "windows": Canvas { context, size in Self.window(&context, size) }
        case "android": Canvas { context, size in Self.robot(&context, size) }
        case "linux": Canvas { context, size in Self.penguin(&context, size) }
        default:
            Image(systemName: system == "ios" ? "iphone" : "desktopcomputer").resizable().scaledToFit()
                .foregroundStyle(Color(red: 0.45, green: 0.45, blue: 0.5))
        }
    }

    /// Squares are given on a grid of 100.
    private static func rect(_ size: CGSize, _ x: Double, _ y: Double, _ width: Double, _ height: Double) -> CGRect {
        CGRect(x: x / 100 * size.width, y: y / 100 * size.height, width: width / 100 * size.width,
               height: height / 100 * size.height)
    }

    /// Windows' four panes in perspective, light at the top left and deeper towards the bottom right.
    private static func window(_ context: inout GraphicsContext, _ size: CGSize) {
        let corners: [[(Double, Double)]] = [
            [(0, 20.9), (42.1, 13.9), (42.1, 49.8), (0, 49.9)],
            [(47.2, 13.2), (100, 4), (100, 49), (47.2, 49.7)],
            [(0, 54), (42.3, 54), (42.3, 88.9), (0, 83.2)],
            [(47.2, 54), (100, 53.8), (100, 96), (47.3, 89.6)],
        ]
        var panes = Path()
        for pane in corners {
            panes.addLines(pane.map { rect(size, $0.0, $0.1, 0, 0).origin })
            panes.closeSubpath()
        }
        let blues = Gradient(colors: [Color(red: 0, green: 0.8, blue: 1), Color(red: 0, green: 0.55, blue: 0.92),
                                      Color(red: 0, green: 0.31, blue: 0.8)])
        context.fill(panes, with: .linearGradient(blues, startPoint: .zero, endPoint: CGPoint(x: size.width, y: size.height)))
    }

    private static func robot(_ context: inout GraphicsContext, _ size: CGSize) {
        let green = Color(red: 0.24, green: 0.86, blue: 0.52)
        var antennae = Path()
        antennae.move(to: rect(size, 26, 16, 0, 0).origin)
        antennae.addLine(to: rect(size, 38, 38, 0, 0).origin)
        antennae.move(to: rect(size, 74, 16, 0, 0).origin)
        antennae.addLine(to: rect(size, 62, 38, 0, 0).origin)
        context.stroke(antennae, with: .color(green), style: StrokeStyle(lineWidth: 0.07 * size.width, lineCap: .round))
        var head = Path()
        head.addArc(center: rect(size, 50, 78, 0, 0).origin, radius: 0.46 * size.width, startAngle: .degrees(180),
                    endAngle: .degrees(0), clockwise: false)
        head.closeSubpath()
        context.fill(head, with: .color(green))
        for eye in [rect(size, 28, 54, 11, 11), rect(size, 61, 54, 11, 11)] {
            context.fill(Path(ellipseIn: eye), with: .color(.white))
        }
    }

    private static func penguin(_ context: inout GraphicsContext, _ size: CGSize) {
        let black = Color(red: 0.12, green: 0.12, blue: 0.14), orange = Color(red: 0.98, green: 0.66, blue: 0.07)
        func oval(_ x: Double, _ y: Double, _ width: Double, _ height: Double, _ colour: Color) {
            context.fill(Path(ellipseIn: rect(size, x, y, width, height)), with: .color(colour))
        }
        oval(14, 40, 72, 56, black)       // body
        oval(28, 3, 44, 56, black)        // head
        oval(27, 50, 46, 44, .white)      // belly
        oval(35, 18, 13, 17, .white)
        oval(52, 18, 13, 17, .white)
        oval(40, 23, 6, 8, black)
        oval(54, 23, 6, 8, black)
        oval(36, 33, 28, 13, orange)      // beak
        oval(9, 85, 34, 14, orange)       // feet
        oval(57, 85, 34, 14, orange)
    }
}
