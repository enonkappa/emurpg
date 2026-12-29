// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Mateo M. Additional terms apply: see ADDITIONAL-TERMS.md.

import Foundation

public enum OrientationDerivation {
    /// When `source` has no d-pad, the buttons move clear of
    /// `defaultDpad`, the d-pad that the target orientation shows.
    public static func derive(
        from source: TouchLayout,
        sourceIsLandscape: Bool,
        metrics: TouchZoneMetrics,
        defaultDpad: DPadSpec?
    ) -> TouchLayout {
        let targetIsLandscape = !sourceIsLandscape
        let targetWidth = metrics.width(isLandscape: targetIsLandscape)
        let targetHeight = metrics.height(isLandscape: targetIsLandscape)

        enum TaggedSpec {
            case key(ButtonSpec)
            case action(ActionButtonSpec)
        }
        let tagged =
            (source.buttons ?? []).map(TaggedSpec.key)
            + (source.actionButtons ?? []).map(TaggedSpec.action)
        let buttonSources = tagged.map { spec -> (x: Double, y: Double, size: Double) in
            let (x, y, size) =
                switch spec {
                case .key(let button): (button.x, button.y, button.size)
                case .action(let button): (button.x, button.y, button.size)
                }
            return (x, y, size ?? ControlLimits.defaultButtonSize)
        }
        let dpadSource = source.dpad.map {
            (x: $0.x, y: $0.y, size: $0.size ?? ControlLimits.defaultDPadSize)
        }
        // The d-pad goes last, so the buttons keep their indexes.
        let sourceHeight = metrics.height(isLandscape: sourceIsLandscape)
        var targetYs = mapRows(
            (buttonSources + (dpadSource.map { [$0] } ?? [])).map {
                (y: $0.y * sourceHeight, size: $0.size)
            },
            metrics: metrics, sourceIsLandscape: sourceIsLandscape)
        let dpadTargetY = dpadSource == nil ? nil : targetYs.removeLast()

        func mappedCenter(x: Double, y: Double, size: Double) -> (x: Double, y: Double) {
            mapCenter(
                x: x, targetY: y, size: size, metrics: metrics,
                sourceIsLandscape: sourceIsLandscape)
        }
        func fraction(_ point: (x: Double, y: Double)) -> (x: Double, y: Double) {
            (
                ControlLimits.placedCoordinate.clamp(point.x / targetWidth),
                ControlLimits.placedCoordinate.clamp(point.y / targetHeight)
            )
        }

        var derivedDpad: DPadSpec?
        var dpadObstacle: (x: Double, y: Double, size: Double)?
        if let spec = source.dpad, let dpadTargetY {
            let size = spec.size ?? ControlLimits.defaultDPadSize
            let center = mappedCenter(x: spec.x, y: dpadTargetY, size: size)
            let placed = fraction(center)
            derivedDpad = DPadSpec(
                x: placed.x, y: placed.y, size: size, opacity: spec.opacity, style: spec.style)
            dpadObstacle = (center.x, center.y, size)
        } else if let defaultDpad {
            dpadObstacle = (
                defaultDpad.x * targetWidth, defaultDpad.y * targetHeight,
                defaultDpad.size ?? ControlLimits.defaultDPadSize
            )
        }

        let inputs = zip(buttonSources, targetYs).map { button, y -> (x: Double, y: Double, size: Double) in
            let center = mappedCenter(x: button.x, y: y, size: button.size)
            return (center.x, center.y, button.size)
        }
        let positions =
            inputs.isEmpty
            ? []
            : ButtonSeparation.separate(
                inputs, width: targetWidth, height: targetHeight,
                obstacles: dpadObstacle.map { [$0] } ?? []
            ).positions

        var derivedButtons: [ButtonSpec] = []
        var derivedActionButtons: [ActionButtonSpec] = []
        for (spec, position) in zip(tagged, positions) {
            let placed = fraction(position)
            switch spec {
            case .key(let button):
                derivedButtons.append(
                    ButtonSpec(
                        label: button.label, key: button.key, x: placed.x, y: placed.y,
                        size: button.size ?? ControlLimits.defaultButtonSize,
                        opacity: button.opacity))
            case .action(let button):
                derivedActionButtons.append(
                    ActionButtonSpec(
                        action: button.action, x: placed.x, y: placed.y,
                        size: button.size ?? ControlLimits.defaultButtonSize,
                        opacity: button.opacity))
            }
        }

        return TouchLayout(
            dpad: derivedDpad,
            buttons: source.buttons.map { _ in derivedButtons },
            actionButtons: source.actionButtons.map { _ in derivedActionButtons }
        )
    }

    /// The target center Y of each control, in points. Controls whose
    /// spans overlap in Y form a row, and a row moves as one, so the
    /// controls in it keep their offsets. Only the empty space above,
    /// between and below the rows shrinks, in proportion, when the target
    /// zone is shorter. It never grows: in a taller zone the rows keep
    /// their distance from the bottom. Thus a layout at the bottom stays
    /// at the bottom, under the thumbs, and the order of the rows never
    /// changes. Rows that do not fit sit on the bottom of the zone.
    static func mapRows(
        _ controls: [(y: Double, size: Double)],
        metrics: TouchZoneMetrics,
        sourceIsLandscape: Bool
    ) -> [Double] {
        let source = sourceIsLandscape
        let target = !sourceIsLandscape
        let sourceTop = metrics.topInset(isLandscape: source)
        let sourceBottom = metrics.height(isLandscape: source) - metrics.bottomInset(isLandscape: source)
        let targetTop = metrics.topInset(isLandscape: target)
        let targetBottom = metrics.height(isLandscape: target) - metrics.bottomInset(isLandscape: target)

        // The app draws a control outside the zone at the zone edge.
        let ys = controls.map { control in
            let half = control.size * 0.5
            return min(max(control.y, sourceTop + half), max(sourceTop + half, sourceBottom - half))
        }
        let order = controls.indices.sorted {
            (ys[$0] - controls[$0].size * 0.5, $0) < (ys[$1] - controls[$1].size * 0.5, $1)
        }
        var rows: [(top: Double, bottom: Double, members: [Int])] = []
        for index in order {
            let half = controls[index].size * 0.5
            let top = ys[index] - half
            let bottom = ys[index] + half
            if let last = rows.last, top <= last.bottom {
                rows[rows.count - 1].bottom = max(last.bottom, bottom)
                rows[rows.count - 1].members.append(index)
            } else {
                rows.append((top, bottom, [index]))
            }
        }

        let occupied = rows.reduce(0) { $0 + $1.bottom - $1.top }
        let sourceFree = sourceBottom - sourceTop - occupied
        let targetFree = targetBottom - targetTop - occupied
        let fits = targetFree >= 0 && sourceFree > 0
        let scale = fits ? min(1, targetFree / sourceFree) : 0
        var cursor = targetBottom - occupied - scale * sourceFree
        var previousBottom = sourceTop
        var result = ys
        for row in rows {
            cursor += max(0, row.top - previousBottom) * scale
            for member in row.members {
                result[member] = ys[member] + (cursor - row.top)
            }
            cursor += row.bottom - row.top
            previousBottom = row.bottom
        }
        return result
    }

    /// A control on the left half keeps its distance from the left
    /// edge of the safe area, and a control on the right half from the
    /// right edge. `mapRows` gives the Y.
    private static func mapCenter(
        x fractionX: Double,
        targetY: Double,
        size: Double,
        metrics: TouchZoneMetrics,
        sourceIsLandscape: Bool
    ) -> (x: Double, y: Double) {
        let source = sourceIsLandscape
        let target = !sourceIsLandscape
        let sourceWidth = metrics.width(isLandscape: source)
        let targetWidth = metrics.width(isLandscape: target)
        let targetHeight = metrics.height(isLandscape: target)

        let sourceX = fractionX * sourceWidth

        let targetX =
            sourceX < sourceWidth * 0.5
            ? metrics.leadingInset(isLandscape: target)
                + (sourceX - metrics.leadingInset(isLandscape: source))
            : (targetWidth - metrics.trailingInset(isLandscape: target))
                - (sourceWidth - metrics.trailingInset(isLandscape: source) - sourceX)

        let half = size * 0.5
        let minX = metrics.leadingInset(isLandscape: target) + half
        let maxX = max(minX, targetWidth - metrics.trailingInset(isLandscape: target) - half)
        let minY = metrics.topInset(isLandscape: target) + half
        let maxY = max(minY, targetHeight - metrics.bottomInset(isLandscape: target) - half)
        return (min(max(targetX, minX), maxX), min(max(targetY, minY), maxY))
    }
}
