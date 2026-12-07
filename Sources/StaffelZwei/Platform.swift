import SwiftUI
import StaffelCore

#if os(macOS)
import AppKit
typealias PlatformImage = NSImage
typealias PlatformColor = NSColor
#else
import UIKit
typealias PlatformImage = UIImage
typealias PlatformColor = UIColor

/// The Mac-only snapshot and self-test modes do not exist on iOS.
enum Snapshot { static let requested = false }
enum SelfTest { static let requested = false }

extension UIColor {
    convenience init(srgbRed red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat) {
        self.init(red: red, green: green, blue: blue, alpha: alpha)
    }
}
#endif

/// The few places where macOS and iOS need different calls.
enum Platform {
    #if os(macOS)
    static let hostName = "Mac"
    static let linuxKind = "einer lokalen Alpine-Linux-VM"
    #else
    static let hostName = "iPhone"
    static let linuxKind = "einem lokalen, emulierten Alpine Linux"
    #endif

    #if os(macOS)
    static let linuxArchitecture = "ARM64"
    static func supportsDesktop(_ episode: Int) -> Bool { BrowserMission.supportsDesktop(episode) }
    #else
    static let linuxArchitecture = "x86"
    /// The graphical Linux screen needs the Mac's virtual display.
    static func supportsDesktop(_ episode: Int) -> Bool { false }
    #endif

    static func image(contentsOf url: URL) -> PlatformImage? {
        #if os(macOS)
        NSImage(contentsOf: url)
        #else
        UIImage(contentsOfFile: url.path)
        #endif
    }

    static func copy(_ text: String) {
        #if os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #else
        UIPasteboard.general.string = text
        #endif
    }
}

extension Image {
    init(platformImage: PlatformImage) {
        #if os(macOS)
        self.init(nsImage: platformImage)
        #else
        self.init(uiImage: platformImage)
        #endif
    }
}

extension View {
    /// A fixed size in a Mac sheet; on iOS the view takes the offered width.
    @ViewBuilder
    func sheetFrame(width: CGFloat) -> some View {
        #if os(macOS)
        frame(width: width)
        #else
        frame(maxWidth: .infinity)
        #endif
    }

    /// 768 × 432 in a Mac sheet; on iOS as wide as the screen at 16:9.
    @ViewBuilder
    func videoFrame() -> some View {
        #if os(macOS)
        frame(width: 768, height: 432)
        #else
        aspectRatio(16 / 9, contentMode: .fit).frame(maxWidth: .infinity)
        #endif
    }
}

/// A row of buttons: one line on the Mac, wrapping onto further lines on a phone.
struct AdaptiveRow<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        #if os(macOS)
        HStack(spacing: Space.sm) { content }
        #else
        FlowLayout(spacing: Space.sm) { content }
        #endif
    }
}

#if os(iOS)
/// Places views left to right and starts a new line when the width runs out.
struct FlowLayout: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(subviews, width: proposal.width ?? .infinity)
        return CGSize(width: rows.map(\.width).max() ?? 0,
                      height: rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(rows.count - 1, 0)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(subviews, width: bounds.width) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(ProposedViewSize(width: bounds.width, height: nil))
                subviews[index].place(at: CGPoint(x: x, y: y + (row.height - size.height) / 2),
                                      proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> [Row] {
        var rows = [Row()]
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(ProposedViewSize(width: width, height: nil))
            let needed = rows[rows.count - 1].indices.isEmpty ? size.width : rows[rows.count - 1].width + spacing + size.width
            if needed > width, !rows[rows.count - 1].indices.isEmpty {
                rows.append(Row(indices: [index], width: size.width, height: size.height))
            } else {
                rows[rows.count - 1].indices.append(index)
                rows[rows.count - 1].width = needed
                rows[rows.count - 1].height = max(rows[rows.count - 1].height, size.height)
            }
        }
        return rows
    }
}
#endif
