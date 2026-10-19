//
//  LitraKitConfiguration.swift
//  LitraKit
//

import UIKit

/// Appearance and timing. Defaults follow the system look and adapt to dark mode.
public struct LitraKitConfiguration {
    /// Color of the line under the selected word in the text (and in the strip, unless
    /// `stripHighlightColor` is set).
    public var underlineColor: UIColor = .tintColor
    /// Thickness of the underline in the text, in points.
    public var underlineThickness: CGFloat = 2

    /// Underline of the translated word inside the strip. `nil` — `underlineColor`.
    public var stripHighlightColor: UIColor?

    /// How long the finger must rest before the loupe appears.
    public var minimumPressDuration: TimeInterval = 0.35

    /// Hold longer than this (from touch-down) and LitraKit steps aside: the loupe hides,
    /// no word is selected on release, and the delegate gets
    /// `litraKit(_:didHoldBeyondMaximumAt:)` so the app can run its own long-hold action
    /// (for example, native text selection). `nil` — no limit.
    public var maximumPressDuration: TimeInterval?

    /// Backdrop behind the translation strip. `nil` — the text view's background, or
    /// `.systemBackground` for web content.
    public var stripBackgroundColor: UIColor?

    /// Turn the loupe off entirely.
    public var showsLoupe: Bool = true
    /// How much the loupe enlarges the text under the finger.
    public var loupeMagnification: CGFloat = 1.6
    /// Size of the loupe bubble.
    public var loupeSize: CGSize = CGSize(width: 130, height: 46)
    /// Gap between the finger and the bottom of the loupe.
    public var loupeVerticalOffset: CGFloat = 36

    public init() {}
}
