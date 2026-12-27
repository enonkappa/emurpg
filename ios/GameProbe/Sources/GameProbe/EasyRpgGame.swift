// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// Tells whether the RPG Maker 2000 and 2003 core can run a folder.
///
/// EasyRPG Player asks for the database and the map tree of the game, and
/// so does this. A project that was converted for EasyRPG has the same two
/// files under other names. Windows ignores case, so a game can have
/// either spelling.
public enum EasyRpgGame {

    /// The lowercase names of the files that an archive probe extracts.
    public static let probeNames: Set<String> = [
        "rpg_rt.ldb", "rpg_rt.lmt", "rpg_rt.ini", "easy_rt.edb", "easy_rt.emt",
    ]

    public static func isGameRoot(_ url: URL, fileManager: FileManager = .default) -> Bool {
        guard let items = try? fileManager.contentsOfDirectory(atPath: url.path) else { return false }
        let names = Set(items.map { $0.lowercased() })
        return names.isSuperset(of: ["rpg_rt.ldb", "rpg_rt.lmt"])
            || names.isSuperset(of: ["easy_rt.edb", "easy_rt.emt"])
    }

    /// The title the game shows in its window, from `RPG_RT.ini`.
    public static func title(at url: URL) -> String? {
        guard
            let title = GameINI.parseINIValue(at: url, section: "RPG_RT", key: "GameTitle")?
                .trimmingCharacters(in: .whitespacesAndNewlines),
            !title.isEmpty
        else { return nil }
        return title
    }

    /// The first picture in `Title/`. iOS cannot show the XYZ pictures of
    /// RPG Maker 2000.
    public static func titlePicture(at url: URL, fileManager: FileManager = .default) -> URL? {
        guard let items = try? fileManager.contentsOfDirectory(atPath: url.path),
            let folder = items.first(where: { $0.lowercased() == "title" })
        else { return nil }
        let titles = url.appendingPathComponent(folder)
        return (try? fileManager.contentsOfDirectory(atPath: titles.path))?
            .sorted()
            .first { ["png", "bmp"].contains(($0 as NSString).pathExtension.lowercased()) }
            .map { titles.appendingPathComponent($0) }
    }

    /// No file names the editor of a game, but the 2003 editor makes
    /// folders that the 2000 editor does not have.
    public static func is2003(at url: URL, fileManager: FileManager = .default) -> Bool {
        let names = Set(
            ((try? fileManager.contentsOfDirectory(atPath: url.path)) ?? []).map { $0.lowercased() })
        return !names.isDisjoint(with: ["battle2", "battlecharset", "battleweapon", "frame", "system2"])
    }
}
