import AppKit
import SwiftUI

/// Close to the colors of Xcode. Blue and orange stay free for things to click and warnings.
extension StartupLine.Ink {
    var color: NSColor {
        switch self {
        case .note: .secondaryLabelColor
        case .mark: .secondaryLabelColor
        case .section: Self.purple
        case .kind: Self.teal
        case .word: Self.pink
        case .number: Self.violet
        case .text: Self.green
        }
    }
    private static let purple = mix(0x7A3E9D, 0xC792F0), teal = mix(0x0B7285, 0x6BD0E0), pink = mix(0xB4246F, 0xFF7AB2), violet = mix(0x4B3FBF, 0xB3A8FF), green = mix(0x2B7A3D, 0x86D993)
    private static func mix(_ light: Int, _ dark: Int) -> NSColor {
        NSColor(name: nil) { look in
            let hex = look.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255, alpha: 1)
        }
    }
}

extension StartupFile {
    /// A line as people see it in an editor for code.
    func colored(_ text: String) -> AttributedString {
        let made = NSMutableAttributedString(string: text)
        for line in StartupFiles.lines(text, of: self) { for ink in line.inks { made.addAttribute(.foregroundColor, value: ink.ink.color, range: ink.range) } }
        return (try? AttributedString(made, including: \.appKit)) ?? AttributedString(text)
    }
}
