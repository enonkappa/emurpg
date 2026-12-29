// SPDX-License-Identifier: GPL-3.0-only

import GameProbe
import XCTest

@testable import Empo

/// The orientation that the user has not edited follows the edited one.
/// After an edit of both, each keeps its own layout.
@MainActor
final class LayoutRotationTests: XCTestCase {

    private var game: GameContainer!
    private var profiles: Set<String> = []
    private var layout: ControlsLayout { ControlsLayout.shared }
    private var store: LayoutProfileStore { LayoutProfilesManager.store }

    override func setUp() async throws {
        profiles = Set(store.listProfiles())
        layout.setOrientation(.portrait)
        game = GameContainer(folderName: "rotation-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: game.gameURL, withIntermediateDirectories: true)
        try Data("# game".utf8).write(to: game.gameURL.appendingPathComponent("Game.rb"))
        openGame()
    }

    override func tearDown() async throws {
        layout.switchGame(id: nil, container: nil)
        layout.setOrientation(.portrait)
        for name in store.listProfiles() where !profiles.contains(name) {
            try? store.deleteProfile(name)
        }
        try? FileManager.default.removeItem(at: game.url)
    }

    private func openGame() {
        layout.switchGame(id: game.id, container: game, title: "Rotation \(game.id)")
    }

    private struct Placed: Equatable {
        var label: String
        var center: CGPoint
        var size: CGFloat
    }

    private var placed: [Placed] {
        // The file has six decimals.
        func rounded(_ value: CGFloat) -> CGFloat { (value * 1_000_000).rounded() / 1_000_000 }
        return layout.buttons.map {
            Placed(
                label: $0.label,
                center: CGPoint(x: rounded($0.relativeCenter.x), y: rounded($0.relativeCenter.y)),
                size: $0.size)
        }
    }

    /// The buttons at `orientation`, back in the orientation of before.
    private func placed(in orientation: ControlsOrientation) -> [Placed] {
        let before = layout.currentOrientation
        layout.setOrientation(orientation)
        defer { layout.setOrientation(before) }
        return placed
    }

    private func editFirstButton(center: CGPoint, size: CGFloat) throws {
        let button = try XCTUnwrap(layout.buttons.first)
        layout.updateButton(id: button.id, size: size, relativeCenter: center)
    }

    private func pinnedProfile() throws -> String {
        let name: String? = if case .pinnedProfile(let name) = layout.provenance { name } else { nil }
        return try XCTUnwrap(name, "The save did not pin a profile.")
    }

    func testAnEditOfOneSideCarriesOverAndSurvivesRotation() throws {
        let stockLandscape = placed(in: .landscape)
        layout.beginEditSession()
        try editFirstButton(center: CGPoint(x: 0.3, y: 0.6), size: 80)
        try layout.save()
        layout.endEditSession()
        let portrait = placed

        let landscape = placed(in: .landscape)
        XCTAssertNotEqual(landscape, stockLandscape)
        XCTAssertEqual(landscape.first?.size, 80)
        XCTAssertEqual(landscape.map(\.label), portrait.map(\.label))
        XCTAssertEqual(placed, portrait, "The way back must not move the edited side.")

        let name = try pinnedProfile()
        let touch = try XCTUnwrap(store.readProfile(name)?.touch)
        XCTAssertNotNil(touch.portrait)
        XCTAssertNil(touch.landscape)

        layout.switchGame(id: nil, container: nil)
        openGame()
        XCTAssertEqual(placed, portrait)
        XCTAssertEqual(placed(in: .landscape).first?.size, 80)
    }

    func testAfterAnEditOfBothSidesEachKeepsItsOwn() throws {
        layout.beginEditSession()
        try editFirstButton(center: CGPoint(x: 0.3, y: 0.6), size: 80)
        try layout.save()
        let portrait = placed

        layout.setOrientation(.landscape)
        try editFirstButton(center: CGPoint(x: 0.5, y: 0.5), size: 50)
        try layout.save()
        let landscape = placed

        layout.setOrientation(.portrait)
        XCTAssertEqual(placed, portrait)
        try editFirstButton(center: CGPoint(x: 0.4, y: 0.7), size: 60)
        try layout.save()
        XCTAssertEqual(placed(in: .landscape), landscape)
    }

    /// Older versions saved the stock layout for the other side.
    func testAnOldProfileWithOneStockSideCarriesOver() throws {
        let stockLandscape = placed(in: .landscape)
        layout.beginEditSession()
        try editFirstButton(center: CGPoint(x: 0.3, y: 0.6), size: 80)
        try layout.save()
        layout.endEditSession()
        let name = try pinnedProfile()
        var touch = try XCTUnwrap(store.readProfile(name)?.touch)
        touch.landscape = LayoutProfilesManager.builtins(keys: layout.gameKeys).landscape
        // A profile that came through sync has no empty list.
        touch.landscape?.actionButtons = nil
        layout.switchGame(id: nil, container: nil)
        try store.writeProfile(name, touch: touch)

        openGame()
        XCTAssertNotEqual(placed(in: .landscape), stockLandscape)
        XCTAssertEqual(placed(in: .landscape).first?.size, 80)
    }

    func testRotationAndDoneWithNoEditCreateNoProfile() throws {
        let stockLandscape = placed(in: .landscape)
        layout.beginEditSession()
        layout.setOrientation(.landscape)
        XCTAssertEqual(placed, stockLandscape)
        layout.setOrientation(.portrait)
        try layout.save()
        layout.endEditSession()
        XCTAssertEqual(Set(store.listProfiles()), profiles)
    }
}
