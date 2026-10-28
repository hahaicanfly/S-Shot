import AppKit

/// Shared visual constants (F-010 G). Controls follow the system accent colour; the brand blue is
/// only for chrome S-Shot draws itself on top of captures (selection frames and handles).
enum Theme {
    enum Spacing {
        static let xs: CGFloat = 4
        static let s: CGFloat = 8
        static let m: CGFloat = 12
        static let l: CGFloat = 16
    }

    /// HUD and floating panels.
    static let panelRadius: CGFloat = 10

    /// The app icon's corner blue (#9EBCE5) deepened to #2F6FC6 so it stays visible on light captures.
    static let brand = NSColor(srgbRed: 0x2F / 255.0, green: 0x6F / 255.0, blue: 0xC6 / 255.0, alpha: 1)
}
