// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import GameProbe
import SwiftUI

struct EasyRpgCore: GameCore {
    let framework = "EasyRpgCore"
    var displayName: String { String(localized: "RPG Maker 2000 and 2003 core") }
    var gamesLine: String { String(localized: "Runs RPG Maker 2000 and 2003 games") }
    let madeWith = "RPG Maker"

    /// EasyRPG Player frees a game before it loads the next one.
    /// cores/easyrpg/smoke_test.cpp plays games one after another.
    var canKillSession: Bool { true }

    // The engine reads Shift for its own menu keys and for games that
    // check it, and it does not read B.
    func defaultKeys(forGameAt root: URL) -> [GameKey] {
        GameKey.standard.map {
            $0.scancode == Int32(GAMECORE_SCANCODE_B)
                ? GameKey(label: "Shift", scancode: Int32(GAMECORE_SCANCODE_LSHIFT)) : $0
        }
    }

    func isGameRoot(_ url: URL, fileManager: FileManager) -> Bool {
        EasyRpgGame.isGameRoot(url, fileManager: fileManager)
    }

    func archiveEntryUse(_ entry: ArchiveEntry) -> ArchiveEntryUse {
        if EasyRpgGame.probeNames.contains(entry.lowercaseName) { return .extract }
        return entry.isPicture && entry.isIn("title") ? .extract : .skip
    }

    func title(at root: URL) -> String? {
        EasyRpgGame.title(at: root)
    }

    /// Many releases have no title of their own.
    var usesFolderName: Bool { true }

    func titlePicture(at root: URL) -> URL? {
        EasyRpgGame.titlePicture(at: root)
    }

    func madeWith(at root: URL) -> String {
        EasyRpgGame.is2003(at: root) ? "RPG Maker 2003" : "RPG Maker 2000"
    }

    func launch(_ container: GameContainer) -> [CoreSetting] {
        [smoothScaling(GameSettings.load(from: container.empoStateURL))]
    }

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
