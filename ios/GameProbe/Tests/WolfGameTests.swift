// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Mateo M. Additional terms apply: see ADDITIONAL-TERMS.md.

import Foundation
import XCTest

@testable import GameProbe

final class WolfGameTests: XCTestCase {

    private var root: URL!

    override func setUpWithError() throws {
        root = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("wolf-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func touch(_ path: String) throws {
        let url = root.appendingPathComponent(path)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data().write(to: url)
    }

    func testLooseDataIsAGameRoot() throws {
        try touch("Data/BasicData/Game.dat")
        XCTAssertTrue(WolfGame.isGameRoot(root))
    }

    func testOneArchiveIsAGameRoot() throws {
        try touch("Data.wolf")
        XCTAssertTrue(WolfGame.isGameRoot(root))
    }

    func testAnArchiveForEachFolderIsAGameRoot() throws {
        try touch("Data/BasicData.wolf")
        XCTAssertTrue(WolfGame.isGameRoot(root))
    }

    func testTheCaseOfTheNamesDoesNotMatter() throws {
        try touch("DATA/basicdata/GAME.DAT")
        XCTAssertTrue(WolfGame.isGameRoot(root))
    }

    func testOtherFoldersAreNot() throws {
        XCTAssertFalse(WolfGame.isGameRoot(root))
        try touch("Game.exe")
        try touch("Data/MapData/Map.mps")
        XCTAssertFalse(WolfGame.isGameRoot(root))
    }
}
