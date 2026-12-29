// SPDX-License-Identifier: GPL-3.0-only

// EmuRPG's own fixes for games in the web view of the MV/MZ core. The
// bridge adds this file at document start, after runtime.js of the core,
// to every load of the page, so a fix is in place before the game's own
// scripts run. WOLF games load it too: a fix that finds no MV or MZ
// global does nothing.
//
// Each fix checks for the exact thing it fixes and changes nothing else.
// A fix that throws is logged and skipped: it never stops the game. The
// log shows "EmuRPG compat: on" and then one line for each fix applied.
(() => {
    "use strict";
    if (window.__emurpgCompat) return;
    const applied = [];
    window.__emurpgCompat = { applied };

    // install returns false when the page does not need the fix.
    const fix = (name, install) => {
        try {
            if (install() === false) return;
            applied.push(name);
            console.info(`EmuRPG compat: ${name}`);
        } catch (error) {
            console.warn(`EmuRPG compat: ${name} failed: ${error}`);
        }
    };

    console.info("EmuRPG compat: on");

    // WebKit has no requestIdleCallback, which NW.js (Chromium) has, and
    // a plugin that calls it stops the game with a ReferenceError. The
    // callback runs after the current frame, with the time left in it.
    fix("requestIdleCallback", () => {
        if (typeof window.requestIdleCallback === "function") return false;
        window.requestIdleCallback = (callback, options) => {
            const start = performance.now();
            const timeout = options && options.timeout > 0 ? options.timeout : 0;
            return setTimeout(() => {
                callback({
                    didTimeout: timeout > 0 && performance.now() - start >= timeout,
                    timeRemaining: () => Math.max(0, 16 - (performance.now() - start)),
                });
            }, 1);
        };
        window.cancelIdleCallback = (handle) => clearTimeout(handle);
    });
})();
