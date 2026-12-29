// SPDX-License-Identifier: GPL-3.0-only

// Tests cores/mvmz/compat.js in a page that holds only what the fixes use.
// Run: node --test tools/mvmz-compat.test.mjs
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { test } from "node:test";
import vm from "node:vm";

const source = readFileSync(new URL("../cores/mvmz/compat.js", import.meta.url), "utf8");

function load(page = {}) {
    const lines = [];
    const timers = [];
    const window = {
        console: {
            info: (line) => lines.push(line),
            warn: (line) => lines.push(line),
        },
        performance: { now: () => 0 },
        setTimeout: (callback) => timers.push(callback) - 1,
        clearTimeout: (handle) => (timers[handle] = null),
        ...page,
    };
    window.window = window;
    const context = vm.createContext(window);
    vm.runInContext(source, context);
    return { window, lines, timers };
}

test("the log shows that the fixes are on", () => {
    const { lines } = load();
    assert.equal(lines[0], "EmuRPG compat: on");
});

test("a page without requestIdleCallback gets one", () => {
    const { window, lines, timers } = load();
    assert.ok(lines.includes("EmuRPG compat: requestIdleCallback"));
    let deadline;
    window.requestIdleCallback((given) => (deadline = given));
    timers[0]();
    assert.equal(deadline.didTimeout, false);
    assert.equal(deadline.timeRemaining(), 16);
});

test("a cancelled idle callback does not run", () => {
    const { window, timers } = load();
    const handle = window.requestIdleCallback(() => assert.fail("it ran"));
    window.cancelIdleCallback(handle);
    assert.equal(timers[handle], null);
});

test("a page with requestIdleCallback keeps its own", () => {
    const own = () => 7;
    const { window, lines } = load({ requestIdleCallback: own });
    assert.equal(window.requestIdleCallback, own);
    assert.ok(!lines.includes("EmuRPG compat: requestIdleCallback"));
});

test("a second load of the file changes nothing", () => {
    const { window, lines } = load();
    const first = window.requestIdleCallback;
    vm.runInContext(source, vm.createContext(window));
    assert.equal(window.requestIdleCallback, first);
    assert.equal(lines.filter((line) => line === "EmuRPG compat: on").length, 1);
});
