// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Mateo M. Additional terms apply: see ADDITIONAL-TERMS.md.

public enum BuiltinLayout {
    public struct Key: Equatable, Sendable {
        public var label: String
        /// nil for a key that has no code. Its button is left out, and
        /// the other buttons keep their places.
        public var code: String?

        public init(label: String, code: String?) {
            self.label = label
            self.code = code
        }
    }

    /// Like PPSSPP, Lemuroid and the Dolphin and Azahar overlays, the
    /// stock layout starts from the bottom corners of the touch zone in
    /// points: the d-pad at the bottom left, the grid of keys at the
    /// bottom right, where the thumbs rest. Then the points of the
    /// reference phone become fractions of the screen. The margins are
    /// ours to tune: PPSSPP, for one, raises its portrait bottom more.
    static let sideMargin: Double = 20
    static let bottomMargin: Double = 20
    static let columnStep: Double = 70
    static let rowStep: Double = 66
    private static let metrics = TouchZoneMetrics.reference

    public static func dpad(isLandscape: Bool) -> DPadSpec {
        let size = ControlLimits.defaultDPadSize
        let x = metrics.leadingInset(isLandscape: isLandscape) + sideMargin + size / 2
        let y = baseline(isLandscape: isLandscape) - size / 2
        return DPadSpec(
            x: x / metrics.width(isLandscape: isLandscape),
            y: y / metrics.height(isLandscape: isLandscape),
            size: size,
            opacity: 1)
    }

    /// Top left, top right, bottom left, bottom right.
    public static func buttonCenters(isLandscape: Bool) -> [(x: Double, y: Double)] {
        let width = metrics.width(isLandscape: isLandscape)
        let height = metrics.height(isLandscape: isLandscape)
        let half = ControlLimits.defaultButtonSize / 2
        let right = width - metrics.trailingInset(isLandscape: isLandscape) - sideMargin - half
        let bottom = baseline(isLandscape: isLandscape) - half
        return [(right - columnStep, bottom - rowStep), (right, bottom - rowStep), (right - columnStep, bottom), (right, bottom)]
            .map { (x: $0.0 / width, y: $0.1 / height) }
    }

    /// The lowest edge of the stock controls.
    private static func baseline(isLandscape: Bool) -> Double {
        metrics.height(isLandscape: isLandscape) - metrics.bottomInset(isLandscape: isLandscape)
            - bottomMargin
    }

    public static func layout(keys: [Key], isLandscape: Bool) -> TouchLayout {
        TouchLayout(
            dpad: dpad(isLandscape: isLandscape),
            buttons: zip(keys, buttonCenters(isLandscape: isLandscape)).compactMap { key, center in
                key.code.map {
                    ButtonSpec(
                        label: key.label, key: $0, x: center.x, y: center.y,
                        size: ControlLimits.defaultButtonSize, opacity: 1)
                }
            },
            actionButtons: [])
    }
}
