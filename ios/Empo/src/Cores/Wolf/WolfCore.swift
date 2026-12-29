// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Mateo M. Additional terms apply: see ADDITIONAL-TERMS.md.

import Foundation
import GameProbe
import SwiftUI

/// Runs WOLF RPG Editor games with the web player of EasyWolf
/// (github.com/Mysterken/EasyWolf), in the web view of the MV/MZ core.
///
/// cores/wolf/fetch.sh puts the player into MvmzCore.framework as
/// `easywolf`. Each start copies it into the folder `emurpg-wolf` of the
/// game, with the list of the game's files, and puts its page at the top
/// of the game as `index.html`, which the MV/MZ core opens.
struct WolfCore: GameCore {
    let framework = "MvmzCore"
    var displayName: String { String(localized: "WOLF RPG Editor core") }
    var gamesLine: String { String(localized: "Runs WOLF RPG Editor games with EasyWolf") }
    let madeWith = "WOLF RPG Editor"

    /// WebKit ends the page and all of its JavaScript when the core
    /// removes its web view.
    var canKillSession: Bool { true }

    /// The title is in Game.dat, which EasyWolf reads.
    var usesFolderName: Bool { true }

    /// The MvmzCore targets write EasyWolfVersion, the release that
    /// cores/wolf/.version pins.
    var version: String {
        let release = bundle?.object(forInfoDictionaryKey: "EasyWolfVersion") as? String ?? "unknown"
        return release == "unknown" ? release : "EasyWolf \(release)"
    }

    static let playerFolder = "emurpg-wolf"
    static let fileList = "emurpg-files.json"
    /// The patch of cores/wolf puts it in the page, so an `index.html`
    /// with it is one that a start wrote.
    static let pageMark = "EmuRPG: the WOLF core"

    // EasyWolf reads Enter as confirm, Escape as cancel and Shift as sub
    // (InputMap::handle in crates/wolf-web/src/input.rs), and Z and X
    // through the game's own keys.
    func defaultKeys(forGameAt root: URL) -> [GameKey] {
        GameKey.standard.map {
            $0.scancode == Int32(GAMECORE_SCANCODE_B)
                ? GameKey(label: "Shift", scancode: Int32(GAMECORE_SCANCODE_LSHIFT)) : $0
        }
    }

    func isGameRoot(_ url: URL, fileManager: FileManager) -> Bool {
        WolfGame.isGameRoot(url, fileManager: fileManager)
    }

    /// Data.wolf holds the whole game, so the probe marks its folder
    /// instead of extracting it.
    func archiveEntryUse(_ entry: ArchiveEntry) -> ArchiveEntryUse {
        switch entry.lowercaseName {
        case "data.wolf": .markRoot
        case "basicdata.wolf" where entry.isIn("data"): .extract
        case "game.dat" where entry.isIn("data", "basicdata"): .extract
        default: .skip
        }
    }

    func prepareLaunch(_ container: GameContainer) async {
        do {
            try Self.installPlayer(from: bundle, into: container.gameURL)
        } catch {
            NSLog("[empo] the WOLF player is not in the game folder: %@", "\(error)")
        }
    }

    /// Copies the player into `root`, lists the files of the game for it,
    /// and writes its page as `root/index.html`. A start copies it again,
    /// so a new app brings its own player. An `index.html` of the game
    /// itself stays as it is.
    static func installPlayer(from bundle: Bundle?, into root: URL, fileManager fm: FileManager = .default) throws {
        guard let player = bundle?.url(forResource: "easywolf", withExtension: nil) else {
            throw CocoaError(.fileNoSuchFile)
        }
        let page = root.appendingPathComponent("index.html")
        // Bytes, so that a page in another encoding counts as the game's.
        if fm.fileExists(atPath: page.path),
            (try? Data(contentsOf: page))?.range(of: Data(pageMark.utf8)) == nil
        {
            throw CocoaError(.fileWriteFileExists, userInfo: [NSFilePathErrorKey: page.path])
        }

        let folder = root.appendingPathComponent(playerFolder)
        try? fm.removeItem(at: folder)
        // On APFS a copy is a clone, which takes no space.
        try fm.copyItem(at: player, to: folder)

        let files = try gameFiles(in: root, fileManager: fm)
        try JSONEncoder().encode(files).write(to: folder.appendingPathComponent(fileList))

        try? fm.removeItem(at: page)
        try fm.copyItem(at: folder.appendingPathComponent("index.html"), to: page)
    }

    /// The paths of the files of `root`, relative to it, without the
    /// player and its page. EasyWolf picks the ones the game needs.
    static func gameFiles(in root: URL, fileManager fm: FileManager = .default) throws -> [String] {
        guard let walk = fm.enumerator(atPath: root.path) else { throw CocoaError(.fileReadUnknown) }
        var files: [String] = []
        while let path = walk.nextObject() as? String {
            if path == playerFolder {
                walk.skipDescendants()
                continue
            }
            guard path != "index.html", walk.fileAttributes?[.type] as? FileAttributeType == .typeRegular
            else { continue }
            files.append(path)
        }
        return files.sorted()
    }

    func launch(_ container: GameContainer) -> [CoreSetting] {
        [smoothScaling(GameSettings.load(from: container.empoStateURL))]
    }

    /// The game reads touches itself, and keeps its own proportions in the
    /// web view.
    @MainActor func settingsPage(_ model: GameSettingsModel) -> AnyView {
        AnyView(
            Group {
                GameplaySettingsSection(model: model)
                DisplaySettingsSection(model: model, fields: [.smoothScaling])
                #if os(iOS)
                LayoutSettingsSection(model: model)
                #endif
            })
    }
}
