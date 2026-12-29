// SPDX-License-Identifier: GPL-3.0-only

// Tests cores/mvmz/compat.js in a page that holds only what the fixes use.
// Run: node --test tools/mvmz-compat.test.mjs
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { posix } from "node:path";
import { test } from "node:test";
import vm from "node:vm";

const source = readFileSync(new URL("../cores/mvmz/compat.js", import.meta.url), "utf8");

function load(page = {}) {
    const lines = [];
    const timers = [];
    const events = new EventTarget();
    const window = {
        addEventListener: events.addEventListener.bind(events),
        dispatchEvent: events.dispatchEvent.bind(events),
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

// The core's require: a path module without parse or format, and no events.
function coreRequire() {
    const path = {
        basename: posix.basename,
        dirname: posix.dirname,
        extname: posix.extname,
    };
    const require = (name) => {
        if (name.replace(/^node:/, "") === "path") return path;
        throw new Error(`Cannot find module '${name}'`);
    };
    return { require, path };
}

test("path.parse and path.format give what Node gives", () => {
    const { require, path } = coreRequire();
    const { lines } = load({ require });
    assert.ok(lines.includes("EmuRPG compat: path.parse"));
    for (const p of ["/www/mods/a.js", "/file", "a.txt", "./a.txt", "mods/", ".bashrc", "/a/b.c.d", "", "/"]) {
        assert.deepEqual({ ...path.parse(p) }, posix.parse(p), p);
    }
    for (const parts of [
        { dir: "/www/mods", base: "a.js" },
        { root: "/", base: "a.js" },
        { root: "/", dir: "/", name: "a", ext: ".js" },
        { name: "a", ext: ".js" },
        posix.parse("/www/mods/a.js"),
    ]) {
        assert.equal(path.format(parts), posix.format(parts), JSON.stringify(parts));
    }
});

test("require gives an events module that a class can extend", () => {
    const { require } = coreRequire();
    const { window } = load({ require });
    const events = window.require("node:events");
    assert.equal(window.require("events"), events);
    assert.equal(events.EventEmitter, events);
    class Logger extends events {}
    const logger = new Logger();
    const seen = [];
    logger.once("line", (a, b) => seen.push(a + b));
    logger.on("line", (a) => seen.push(a));
    assert.equal(logger.emit("line", 1, 2), true);
    assert.equal(logger.emit("line", 5), true);
    assert.deepEqual(seen, [3, 1, 5]);
    assert.equal(logger.listenerCount("line"), 1);
    assert.throws(() => logger.emit("error", new Error("boom")), /boom/);
    assert.equal(logger.emit("nothing"), false);
    assert.throws(() => window.require("missing"), /Cannot find module 'missing'/);
    assert.equal(window.require("path"), require("path"));
});

test("a core that has these modules keeps its own", () => {
    const own = { parse: () => "own" };
    const ownEvents = function OwnEvents() {};
    const require = (name) => ({ path: own, events: ownEvents })[name];
    const { window, lines } = load({ require });
    assert.equal(window.require, require);
    assert.equal(own.parse(), "own");
    assert.ok(!lines.includes("EmuRPG compat: path.parse"));
    assert.ok(!lines.includes("EmuRPG compat: events"));
});

test("a page without require gets neither fix", () => {
    const { lines } = load();
    assert.ok(!lines.some((line) => /path\.parse|events/.test(line)));
});

test("an AbortError rejection never reaches the game's own handler", () => {
    const { window, lines } = load();
    assert.ok(lines.includes("EmuRPG compat: AbortError"));
    const seen = [];
    window.addEventListener("unhandledrejection", (event) => seen.push(event.reason.name));
    const reject = (name) => {
        const event = Object.assign(new Event("unhandledrejection", { cancelable: true }), {
            reason: Object.assign(new Error("x"), { name }),
        });
        window.dispatchEvent(event);
        return event.defaultPrevented;
    };
    assert.equal(reject("AbortError"), true);
    assert.equal(reject("TypeError"), false);
    assert.deepEqual(seen, ["TypeError"]);
});

test("a second load of the file changes nothing", () => {
    const { window, lines } = load();
    const first = window.requestIdleCallback;
    vm.runInContext(source, vm.createContext(window));
    assert.equal(window.requestIdleCallback, first);
    assert.equal(lines.filter((line) => line === "EmuRPG compat: on").length, 1);
});
