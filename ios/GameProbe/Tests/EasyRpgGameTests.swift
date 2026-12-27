// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import XCTest

@testable import GameProbe

final class EasyRpgGameTests: XCTestCase {

    private var root: URL!

    override func setUpWithError() throws {
        root = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("easyrpg-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func write(_ name: String, _ data: Data = Data()) throws {
        let url = root.appendingPathComponent(name)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url)
    }

    func testAGameNeedsItsDatabaseAndItsMapTreeInAnyCase() throws {
        try write("RPG_RT.ldb")
        XCTAssertFalse(EasyRpgGame.isGameRoot(root))
        try write("rpg_rt.LMT")
        XCTAssertTrue(EasyRpgGame.isGameRoot(root))
    }

    func testAConvertedProjectIsAGame() throws {
        try write("EASY_RT.edb")
        try write("EASY_RT.emt")
        XCTAssertTrue(EasyRpgGame.isGameRoot(root))
    }

    func testTheTitleComesFromTheIniInItsOwnEncoding() throws {
        XCTAssertNil(EasyRpgGame.title(at: root))
        let ini = "[RPG_RT]\r\nGameTitle=ゆめにっき\r\nMapEditMode=2\r\n"
        try write("RPG_RT.ini", try XCTUnwrap(ini.data(using: .shiftJIS)))
        XCTAssertEqual(EasyRpgGame.title(at: root), "ゆめにっき")
    }

    func testTheTitlePictureSkipsFilesIosCannotShow() throws {
        try write("title/A.xyz")
        XCTAssertNil(EasyRpgGame.titlePicture(at: root))
        try write("title/B.PNG")
        XCTAssertEqual(EasyRpgGame.titlePicture(at: root)?.lastPathComponent, "B.PNG")
    }

    func testTheFoldersOfThe2003RuntimeNameTheEdition() throws {
        try write("System/a.png")
        XCTAssertFalse(EasyRpgGame.is2003(at: root))
        try write("System2/a.png")
        XCTAssertTrue(EasyRpgGame.is2003(at: root))
    }

    /// An update of the game keeps these, and a backup holds them.
    func testTheSavesOfTheEngineCountAsSaves() throws {
        try write("Save01.lsd")
        try write("Save15.lsd")
        try write("Map0001.lmu")
        try write("RPG_RT.ldb")
        XCTAssertEqual(PortableGameSaves.entryNames(atGameRoot: root), ["Save01.lsd", "Save15.lsd"])
    }
}
