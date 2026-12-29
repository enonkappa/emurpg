// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Mateo M. Additional terms apply: see ADDITIONAL-TERMS.md.

import Foundation

/// Tells whether the WOLF core can run a folder.
///
/// A WOLF RPG Editor game keeps its data in `Data/`, as loose files with
/// `Data/BasicData/Game.dat`, or packed: all of it in `Data.wolf` next to
/// `Data/`, or one archive for each folder, such as `Data/BasicData.wolf`.
/// The names can have any case.
public enum WolfGame {
    public static func isGameRoot(_ url: URL, fileManager: FileManager = .default) -> Bool {
        if child("data.wolf", of: url, fileManager) != nil { return true }
        guard let data = child("data", of: url, fileManager) else { return false }
        if child("basicdata.wolf", of: data, fileManager) != nil { return true }
        guard let basic = child("basicdata", of: data, fileManager) else { return false }
        return child("game.dat", of: basic, fileManager) != nil
    }

    /// The item of `folder` named `lowercaseName` in any case.
    private static func child(_ lowercaseName: String, of folder: URL, _ fileManager: FileManager) -> URL? {
        (try? fileManager.contentsOfDirectory(atPath: folder.path))?
            .first { $0.lowercased() == lowercaseName }
            .map { folder.appendingPathComponent($0) }
    }
}
