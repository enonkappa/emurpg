// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Mateo M. Additional terms apply: see ADDITIONAL-TERMS.md.

import Foundation

public enum TouchSectionCompletion {
    /// An explicit `{}` counts as a present orientation, so the function
    /// does not derive it.
    public static func complete(
        _ section: TouchSection,
        metrics: TouchZoneMetrics
    ) -> (section: TouchSection, involvedDerivation: Bool) {
        switch (section.portrait, section.landscape) {
        case (let portrait?, nil):
            let landscape = OrientationDerivation.derive(
                from: portrait, sourceIsLandscape: false, metrics: metrics,
                defaultDpad: BuiltinLayout.dpad(isLandscape: true))
            return (TouchSection(portrait: portrait, landscape: landscape), true)
        case (nil, let landscape?):
            let portrait = OrientationDerivation.derive(
                from: landscape, sourceIsLandscape: true, metrics: metrics,
                defaultDpad: BuiltinLayout.dpad(isLandscape: false))
            return (TouchSection(portrait: portrait, landscape: landscape), true)
        default:
            return (section, false)
        }
    }

    /// Leaves out the side that the user has not edited, so that
    /// `complete` derives it from the side that they did edit. A side
    /// has no edits when it equals the stock layout, or `filledIn`, the
    /// side that the last derivation gave.
    public static func withoutUneditedSide(
        _ section: TouchSection,
        stock: TouchSection,
        filledIn: TouchSection = TouchSection()
    ) -> TouchSection {
        // The form in the file, because a number can come back from the
        // file with another last digit.
        func same(_ first: TouchLayout?, _ second: TouchLayout?) -> Bool {
            ControlsManifestSerializer.serialize(TouchSection(portrait: first))
                == ControlsManifestSerializer.serialize(TouchSection(portrait: second))
        }
        if let filled = filledIn.portrait, same(section.portrait, filled) {
            return same(section.landscape, stock.landscape)
                ? stock : TouchSection(landscape: section.landscape)
        }
        if let filled = filledIn.landscape, same(section.landscape, filled) {
            return same(section.portrait, stock.portrait)
                ? stock : TouchSection(portrait: section.portrait)
        }
        guard section.portrait != nil, section.landscape != nil else { return section }
        switch (same(section.portrait, stock.portrait), same(section.landscape, stock.landscape)) {
        case (true, false): return TouchSection(landscape: section.landscape)
        case (false, true): return TouchSection(portrait: section.portrait)
        default: return section
        }
    }
}
