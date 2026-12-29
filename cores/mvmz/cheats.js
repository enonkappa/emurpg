// SPDX-License-Identifier: GPL-3.0-only

// The cheat menu of RPG Maker MV and MZ games. mvmz_app_bridge.m runs
// this script in the game page each time the player opens the menu. The
// first run builds the menu, and a later run opens or closes it.
//
// The menu is a layer over the game picture, so it looks the same in each
// game. The game stands still behind it. The switches at the top of the
// menu last until the game closes, and no save file holds them.
//
// tools/mvmz-cheats.test.mjs tests this file.
(() => {
    "use strict";

    if (window.__emurpgCheats) return window.__emurpgCheats.toggle();

    const cheats = { noDamage: false, noWalls: false, noEncounters: false };
    let host = null;
    let list, title, note, back;
    // The open pages, from the main page to the one that shows.
    let pages = [];

    // MARK: changes to the engine

    let engineChanged = false;
    const wrap = (object, name, make) => {
        const original = object[name];
        object[name] = make(original);
    };
    const changeEngine = () => {
        if (engineChanged) return;
        engineChanged = true;
        // The frames go on, because the app waits for one after a pause.
        wrap(SceneManager, "updateScene", (update) => function () {
            if (!host) return update.apply(this, arguments);
        });
        wrap(Game_BattlerBase.prototype, "setHp", (setHp) => function (hp) {
            return setHp.call(this, cheats.noDamage && this.isActor() ? Math.max(hp, this._hp) : hp);
        });
        wrap(Game_Battler.prototype, "isStateAddable", (addable) => function (stateId) {
            if (cheats.noDamage && this.isActor() && stateId === this.deathStateId()) return false;
            return addable.apply(this, arguments);
        });
        // The engine has this for the test play of the editor.
        wrap(Game_Player.prototype, "isDebugThrough", (through) => function () {
            return cheats.noWalls || through.apply(this, arguments);
        });
        wrap(Game_Player.prototype, "canEncounter", (can) => function () {
            return !cheats.noEncounters && can.apply(this, arguments);
        });
    };

    // The title screen keeps the state of the last game, and a new game
    // throws it away.
    const gameRuns = () =>
        typeof SceneManager !== "undefined" && typeof $gameMap !== "undefined" && !!$gameMap &&
        $gameMap.mapId() > 0 && !(SceneManager._scene instanceof Scene_Title);

    // MARK: teleport

    // A free tile next to a door of the map, because the player can walk
    // to the rest of the map from there. Without a door, the middle.
    const freeTile = (map) => {
        const { width, height, data } = map;
        const flags = $dataTilesets[map.tilesetId].flags;
        const events = map.events.filter(Boolean);
        const isFree = (x, y) => {
            if (events.some((event) => event.x === x && event.y === y)) return false;
            for (let layer = 3; layer >= 0; layer--) {
                const flag = flags[data[(layer * height + y) * width + x]];
                if (!(flag & 0x10)) return (flag & 0x0f) === 0;
            }
            return false;
        };
        const door = events.find((event) =>
            event.pages.some((page) => page.list.some((command) => command.code === 201)));
        const start = door || { x: width >> 1, y: height >> 1 };
        let best = null;
        let bestDistance = Infinity;
        for (let y = 0; y < height; y++) {
            for (let x = 0; x < width; x++) {
                const distance = Math.abs(x - start.x) + Math.abs(y - start.y);
                if (distance < bestDistance && isFree(x, y)) {
                    best = { x, y };
                    bestDistance = distance;
                }
            }
        }
        return best || start;
    };

    const teleport = (mapId) => {
        if (!(SceneManager._scene instanceof Scene_Map)) {
            return say("Go back to the map first, then teleport.");
        }
        if ($gameMap.isEventRunning() || $gameMessage.isBusy()) {
            return say("Wait until the event ends, then teleport.");
        }
        const request = new XMLHttpRequest();
        request.open("GET", `data/Map${String(mapId).padStart(3, "0")}.json`);
        const failed = () => host && say("This map did not load.");
        request.onerror = failed;
        request.onload = () => {
            // The player can close the menu during the load.
            if (!host) return;
            try {
                const { x, y } = freeTile(JSON.parse(request.responseText));
                $gamePlayer.reserveTransfer(mapId, x, y, 2, 0);
            } catch (error) {
                console.error(`teleport: ${error}`);
                return failed();
            }
            close();
        };
        request.send();
    };

    // MARK: pages

    // A row has a label, and can have a value to show, a press action,
    // and a step action for its minus and plus buttons.
    const open = (page) => {
        pages.push({ selected: 0, ...page });
        show();
    };

    const openNumber = (name, get, add, steps) => open({
        title: () => `${name}: ${get().toLocaleString()}`,
        rows: () => steps.map((size) => ({
            label: size.toLocaleString(),
            press: () => add(size),
            step: (direction) => add(size * direction),
        })),
    });

    const numbered = (id, name) => `${String(id).padStart(4, "0")} ${name}`;

    const openItems = (name, data) => open({
        title: () => name,
        rows: () => data.filter((item) => item && item.name).map((item) => ({
            label: item.name,
            value: () => $gameParty.numItems(item),
            press: () => openNumber(item.name, () => $gameParty.numItems(item),
                (count) => $gameParty.gainItem(item, count), [1, 10, 100]),
        })),
    });

    const openLevels = () => open({
        title: () => "Levels",
        rows: () => $gameParty.allMembers().map((actor) => ({
            label: actor.name(),
            value: () => actor.level,
            press: () => openNumber(actor.name(), () => actor.level,
                (levels) => actor.changeLevel(actor.level + levels, false), [1, 10]),
        })),
    });

    // The names of the switches or the variables start at index 1.
    const rowsById = (names, values, makeRow) => names
        .map((name, id) => ({ name, id }))
        .filter(({ name, id }) => id > 0 && (name || values.value(id)))
        .map(({ name, id }) => ({ label: numbered(id, name), ...makeRow(id, name) }));

    const openSwitches = () => open({
        title: () => "Switches",
        rows: () => rowsById($dataSystem.switches, $gameSwitches, (id) => ({
            value: () => onOff($gameSwitches.value(id)),
            press: () => $gameSwitches.setValue(id, !$gameSwitches.value(id)),
        })),
    });

    const openVariables = () => open({
        title: () => "Variables",
        rows: () => rowsById($dataSystem.variables, $gameVariables, (id, name) => ({
            value: () => String($gameVariables.value(id)).slice(0, 20),
            press: () => {
                // A script of the game can store any value in a variable.
                if (typeof $gameVariables.value(id) !== "number") {
                    return say("This variable is not a number, so it can't change here.");
                }
                openNumber(numbered(id, name), () => $gameVariables.value(id),
                    (amount) => $gameVariables.setValue(id, $gameVariables.value(id) + amount),
                    [1, 10, 100, 1000, 10000]);
            },
        })),
    });

    const openMaps = () => open({
        title: () => "Teleport",
        rows: () => $dataMapInfos.filter(Boolean).sort((a, b) => a.order - b.order).map((map) => ({
            label: map.name,
            value: () => (map.id === $gameMap.mapId() ? "You are here" : ""),
            press: () => teleport(map.id),
        })),
    });

    const onOff = (on) => (on ? "On" : "Off");
    const cheatRow = (label, name) => ({
        label,
        value: () => onOff(cheats[name]),
        press: () => { cheats[name] = !cheats[name]; },
    });

    const mainPage = {
        title: () => "Cheats",
        rows: () => [
            cheatRow("No damage", "noDamage"),
            cheatRow("Walk through walls", "noWalls"),
            cheatRow("No random battles", "noEncounters"),
            {
                label: "Heal the party",
                press: () => {
                    $gameParty.allMembers().forEach((actor) => actor.recoverAll());
                    say("The party is healed.");
                },
            },
            {
                label: "Gold",
                value: () => $gameParty.gold().toLocaleString(),
                press: () => openNumber("Gold", () => $gameParty.gold(), (gold) => $gameParty.gainGold(gold),
                    [100, 1000, 10000, 100000, 1000000]),
            },
            { label: "Levels", press: openLevels },
            { label: "Items", press: () => openItems("Items", $dataItems) },
            { label: "Weapons", press: () => openItems("Weapons", $dataWeapons) },
            { label: "Armors", press: () => openItems("Armors", $dataArmors) },
            { label: "Teleport", press: openMaps },
            { label: "Switches", press: openSwitches },
            { label: "Variables", press: openVariables },
        ],
    };
    const noGamePage = {
        title: () => "Cheats",
        rows: () => [],
        note: "Start or load a game first.",
    };

    // MARK: the layer

    const style = `
        :host { position: fixed; inset: 0; z-index: 100000; }
        .menu { position: absolute; inset: 0; display: flex; flex-direction: column; color: #fff;
            background: rgba(14, 16, 24, 0.96); font-family: system-ui, sans-serif; line-height: 1.25;
            user-select: none; -webkit-user-select: none; -webkit-tap-highlight-color: transparent; }
        header { display: flex; align-items: center; border-bottom: 1px solid #444b5e; }
        h1 { flex: 1; margin: 0; padding: 0 0.75em; font-size: 1em; overflow-wrap: anywhere; }
        button { min-width: 2.75em; min-height: 2.75em; padding: 0 0.75em; border: 0; font: inherit;
            color: inherit; background: none; text-align: start; }
        header button { font-weight: 600; color: #ffb52e; }
        p { margin: 0; padding: 0.6em 0.75em; color: #ffd894; }
        p:empty { display: none; }
        .list { flex: 1; overflow-y: auto; overscroll-behavior: contain; }
        .row { display: flex; align-items: center; border-bottom: 1px solid #2a2f3d; }
        .row.selected { background: #333b52; }
        .row > button { display: flex; flex: 1; align-items: center; gap: 0.75em; min-width: 0; }
        .label { flex: 1; min-width: 0; overflow-wrap: anywhere; }
        .value { color: #b8c0d6; overflow-wrap: anywhere; }
        .row > button.step { flex: none; justify-content: center; margin: 0.2em; font-size: 1.25em;
            min-width: 2.4em; min-height: 2em; border-radius: 0.4em; background: #444d68; }
    `;

    const make = (tag, className, text) => {
        const element = document.createElement(tag);
        if (className) element.className = className;
        if (text !== undefined) element.textContent = text;
        return element;
    };
    const makeButton = (className, text, press) => {
        const button = make("button", className, text);
        button.addEventListener("click", press);
        return button;
    };

    const say = (text) => { note.textContent = text; };

    // The page of a game can be wider than the screen, and WebKit then
    // shows it smaller. This gives the text its normal size again.
    const fitText = () => {
        host.style.fontSize = `${16 / (window.visualViewport?.scale || 1)}px`;
    };

    const current = () => pages[pages.length - 1];

    const select = (index) => {
        const page = current();
        if (!page.built.length) return;
        page.built[page.selected].element.classList.remove("selected");
        page.selected = (index + page.built.length) % page.built.length;
        const { element } = page.built[page.selected];
        element.classList.add("selected");
        element.scrollIntoView({ block: "nearest" });
    };

    const update = () => {
        const page = current();
        title.textContent = page.title();
        for (const { row, value } of page.built) if (row.value) value.textContent = row.value();
    };

    // A plugin of the game can throw in any of these.
    const run = (action, argument) => {
        if (!action) return;
        const page = current();
        say("");
        try {
            action(argument);
            if (host && current() === page) update();
        } catch (error) {
            console.error(`cheat menu: ${error}`);
            say("This cheat does not work in this game.");
        }
    };

    const show = () => {
        const page = current();
        list.replaceChildren();
        back.hidden = pages.length < 2;
        page.built = page.rows().map((row, index) => {
            const element = make("div", "row");
            const value = make("span", "value");
            const act = (action, argument) => {
                select(index);
                run(action, argument);
            };
            const main = makeButton("", undefined, () => act(row.press));
            main.append(make("span", "label", row.label), value);
            element.append(main);
            if (row.step) {
                const minus = makeButton("step", "\u2212", () => act(row.step, -1));
                const plus = makeButton("step", "+", () => act(row.step, 1));
                minus.setAttribute("aria-label", `Take away ${row.label}`);
                plus.setAttribute("aria-label", `Add ${row.label}`);
                element.append(minus, plus);
            }
            list.append(element);
            return { row, element, value };
        });
        say(page.note || "");
        if (!page.built.length && !page.note) say("Nothing is here.");
        update();
        select(page.selected);
    };

    const goBack = () => {
        pages.pop();
        if (pages.length) show();
        else close();
    };

    // MARK: input

    // The touch buttons and the controller send one keydown for each
    // press, so a held arrow repeats here.
    let repeat = 0;
    const stopRepeat = () => {
        clearTimeout(repeat);
        repeat = 0;
    };
    const hold = (action) => {
        action();
        repeat = setTimeout(function again() {
            repeat = setTimeout(again, 80);
            action();
        }, 400);
    };

    const onKey = (event) => {
        event.stopImmediatePropagation();
        event.preventDefault();
        if (event.type !== "keydown") return stopRepeat();
        if (event.repeat) return;
        stopRepeat();
        const page = current();
        const move = (rows) => hold(() => {
            const last = page.built.length - 1;
            // A long jump stops at the ends of the list.
            const next = page.selected + rows;
            select(Math.abs(rows) > 1 ? Math.min(Math.max(next, 0), last) : next);
        });
        const step = (direction) => {
            const { row } = page.built[page.selected] || {};
            if (row?.step) hold(() => run(row.step, direction));
        };
        // The keys that MV and MZ read for the same actions.
        switch (event.keyCode) {
        case 38: return move(-1);
        case 40: return move(1);
        case 33: case 81: return move(-10);
        case 34: case 87: return move(10);
        case 37: return step(-1);
        case 39: return step(1);
        case 13: case 32: case 90: return run(page.built[page.selected]?.row.press);
        case 27: case 45: case 88: case 96: return goBack();
        }
    };

    // The game listens on the document, so a touch must stop here.
    const pointerEvents = ["touchstart", "touchmove", "touchend", "touchcancel", "mousedown", "mousemove",
        "mouseup", "pointerdown", "pointermove", "pointerup", "click", "wheel"];

    const close = () => {
        stopRepeat();
        for (const type of ["keydown", "keyup"]) window.removeEventListener(type, onKey, true);
        window.visualViewport?.removeEventListener("resize", fitText);
        host.remove();
        host = null;
        pages = [];
    };

    const toggle = () => {
        if (host) return close();
        const ready = gameRuns();
        if (ready) changeEngine();
        // A key that is down now sends its keyup to the menu.
        if (typeof Input !== "undefined") Input.clear();
        if (typeof TouchInput !== "undefined") TouchInput.clear();

        host = make("div");
        for (const type of pointerEvents) host.addEventListener(type, (event) => event.stopPropagation());
        const menu = make("div", "menu");
        menu.setAttribute("role", "dialog");
        menu.setAttribute("aria-label", "Cheats");
        const header = make("header");
        back = makeButton("", "Back", goBack);
        title = make("h1");
        // The app has its own buttons over the top right corner.
        header.append(makeButton("", "Close", close), back, title);
        note = make("p");
        note.setAttribute("role", "status");
        list = make("div", "list");
        menu.append(header, note, list);
        host.attachShadow({ mode: "open" }).append(make("style", "", style), menu);
        document.body.append(host);

        fitText();
        window.visualViewport?.addEventListener("resize", fitText);
        for (const type of ["keydown", "keyup"]) window.addEventListener(type, onKey, true);
        open(ready ? mainPage : noGamePage);
    };

    window.__emurpgCheats = { toggle };
    toggle();
})();
