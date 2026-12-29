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

    // WebKit rejects a media play() with AbortError when a pause() or a new
    // src comes first, and an aborted fetch rejects the same way. Chromium
    // hits these less often. Karryn's Prison shows "Fatal error" on any
    // unhandled rejection, about 40 s into the game. This capture listener
    // runs before the other listeners of the window, the core's logger too,
    // and stops the event for an AbortError only, so it logs the error.
    fix("AbortError", () => {
        const isAbort = (reason) => reason != null && reason.name === "AbortError";
        const stop = (event) => {
            const reason = event.type === "error" ? event.error : event.reason;
            if (!isAbort(reason)) return;
            console.warn(`EmuRPG compat: ignored ${event.type}: ${reason}`);
            event.preventDefault();
            event.stopImmediatePropagation();
        };
        window.addEventListener("unhandledrejection", stop, true);
        window.addEventListener("error", stop, true);
    });

    // The core's path module has no parse or format. Karryn's Prison stops
    // on "this._path.parse is not a function" in its mod manager. Every
    // require("path") returns the same object, so the functions go on it.
    fix("path.parse", () => {
        const path = typeof window.require === "function" ? window.require("path") : null;
        if (!path || typeof path.parse === "function") return false;
        path.parse = (value) => {
            const p = String(value);
            const base = path.basename(p);
            const ext = path.extname(p);
            const dir = path.dirname(p);
            return {
                root: p.startsWith("/") ? "/" : "",
                // Node gives "" for a name without a folder, but "." for
                // "./name". The core's dirname gives "." for "/" too.
                dir: dir !== "." || p.startsWith("./") ? dir : p.startsWith("/") ? "/" : "",
                base,
                ext,
                name: ext ? base.slice(0, -ext.length) : base,
            };
        };
        path.format = (parts) => {
            const dir = parts.dir || parts.root || "";
            const base = parts.base || (parts.name || "") + (parts.ext || "");
            if (!dir) return base;
            return dir === parts.root ? dir + base : `${dir}/${base}`;
        };
    });

    // The core has no events module. Node exports the class itself, with
    // itself as .EventEmitter. Only the page's require has it: a CommonJS
    // file of the game asks the core's own require, which this cannot reach.
    fix("events", () => {
        const original = window.require;
        if (typeof original !== "function") return false;
        try {
            original("events");
            return false;
        } catch {
            // The core has no events module.
        }
        class EventEmitter {
            constructor() {
                this._events = Object.create(null);
                this._maxListeners = 10;
            }
            _list(name) {
                if (!this._events) this._events = Object.create(null);
                return this._events[name] || (this._events[name] = []);
            }
            on(name, listener) {
                this._list(name).push(listener);
                return this;
            }
            addListener(name, listener) {
                return this.on(name, listener);
            }
            prependListener(name, listener) {
                this._list(name).unshift(listener);
                return this;
            }
            once(name, listener) {
                const once = (...args) => {
                    this.off(name, once);
                    listener.apply(this, args);
                };
                once.listener = listener;
                return this.on(name, once);
            }
            off(name, listener) {
                const list = this._list(name);
                const i = list.findIndex((l) => l === listener || l.listener === listener);
                if (i >= 0) list.splice(i, 1);
                return this;
            }
            removeListener(name, listener) {
                return this.off(name, listener);
            }
            removeAllListeners(name) {
                if (name === undefined) this._events = Object.create(null);
                else if (this._events) delete this._events[name];
                return this;
            }
            emit(name, ...args) {
                const list = this._list(name).slice();
                if (name === "error" && !list.length) {
                    throw args[0] instanceof Error ? args[0] : new Error(`Unhandled error: ${args[0]}`);
                }
                for (const listener of list) listener.apply(this, args);
                return list.length > 0;
            }
            listeners(name) {
                return this._list(name).map((l) => l.listener || l);
            }
            listenerCount(name) {
                return this._list(name).length;
            }
            eventNames() {
                return Object.keys(this._events || {}).filter((name) => this._events[name].length);
            }
            setMaxListeners(n) {
                this._maxListeners = n;
                return this;
            }
            getMaxListeners() {
                return this._maxListeners;
            }
        }
        EventEmitter.EventEmitter = EventEmitter;
        EventEmitter.default = EventEmitter;
        const added = { events: EventEmitter };
        const require = (name) => {
            const key = String(name).replace(/^node:/, "");
            return Object.prototype.hasOwnProperty.call(added, key) ? added[key] : original(name);
        };
        window.require = Object.assign(require, original);
    });
})();
