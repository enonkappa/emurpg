// SPDX-License-Identifier: GPL-3.0-only

// Tests cores/mvmz/cheats.js with a page and a game that hold only what the
// menu uses. Run: node --test tools/mvmz-cheats.test.mjs
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { test } from "node:test";
import vm from "node:vm";

const source = readFileSync(new URL("../cores/mvmz/cheats.js", import.meta.url), "utf8");

class Element {
    children = [];
    listeners = {};
    style = {};
    textContent = "";
    className = "";
    classList = { add() {}, remove() {} };
    append(...elements) { this.children.push(...elements); }
    replaceChildren() { this.children = []; }
    addEventListener(type, listener) { this.listeners[type] = listener; }
    attachShadow() { return this; }
    setAttribute() {}
    scrollIntoView() {}
    remove() { this.removed = true; }
}

function start({ mapId = 1, title = false } = {}) {
    class Scene_Title {}
    class Scene_Map {}
    class Game_BattlerBase {
        _hp = 100;
        setHp(hp) { this._hp = hp; }
        deathStateId() { return 1; }
    }
    class Game_Battler extends Game_BattlerBase {
        isStateAddable() { return true; }
    }
    class Actor extends Game_Battler { isActor() { return true; } }
    class Enemy extends Game_Battler { isActor() { return false; } }
    class Game_Player {
        isDebugThrough() { return false; }
        canEncounter() { return true; }
        reserveTransfer(...transfer) { this.transfer = transfer; }
    }
    const body = new Element();
    const keyListeners = {};
    // The top row of the map is a wall, and so is the tile under the door.
    const map = { width: 4, height: 3, tilesetId: 1, data: Array(48).fill(0), events: [
        null, { x: 1, y: 1, pages: [{ list: [{ code: 201 }] }] },
    ] };
    map.data.splice(0, 12, 2, 2, 2, 2, 1, 1, 1, 1, 1, 2, 1, 1);
    const page = {
        console: { error() {} }, setTimeout: () => 0, clearTimeout() {},
        visualViewport: { scale: 0.4, addEventListener() {}, removeEventListener() {} },
        document: { body, createElement: () => new Element() },
        addEventListener: (type, listener) => (keyListeners[type] = listener),
        removeEventListener: (type) => delete keyListeners[type],
        XMLHttpRequest: class {
            open(method, url) { this.url = url; }
            send() {
                page.requested = this.url;
                this.responseText = this.url === "data/Map002.json" ? JSON.stringify(map) : "not found";
                this.onload();
            }
        },
        Scene_Title, Scene_Map, Game_BattlerBase, Game_Battler, Game_Player, updates: 0,
        SceneManager: { _scene: title ? new Scene_Title() : new Scene_Map(), updateScene: () => page.updates++ },
        $gameMap: { mapId: () => mapId, isEventRunning: () => page.eventRuns },
        $gameMessage: { isBusy: () => false },
        $gamePlayer: new Game_Player(),
        $gameParty: { coins: 0, gold() { return this.coins; }, gainGold(gold) { this.coins += gold; } },
        $gameVariables: { data: [0, 5, "Bob"], value(id) { return this.data[id]; },
            setValue(id, value) { this.data[id] = value; } },
        $dataSystem: { variables: ["", "Coins", "Name"] },
        $dataMapInfos: [null, { id: 1, order: 1, name: "Village" }, { id: 2, order: 2, name: "Castle" },
            { id: 3, order: 3, name: "Lost map" }],
        $dataTilesets: [null, { flags: [0x10, 0x00, 0x0f] }],
        actor: new Actor(), enemy: new Enemy(),
    };
    page.window = page;
    vm.createContext(page);
    const toggle = () => vm.runInContext(source, page);
    toggle();
    const menu = () => body.children.at(-1).children[1];
    return {
        page, toggle,
        isOpen: () => !body.children.at(-1).removed,
        title: () => menu().children[0].children[2].textContent,
        note: () => menu().children[1].textContent,
        key: (keyCode) =>
            keyListeners.keydown({ type: "keydown", keyCode, preventDefault() {}, stopImmediatePropagation() {} }),
        tap(label) {
            const buttons = menu().children[2].children.map((row) => row.children[0]);
            buttons.find((button) => button.children[0].textContent.includes(label)).listeners.click();
        },
    };
}

test("the menu needs a game that runs", () => {
    for (const options of [{ title: true }, { mapId: 0 }]) {
        const game = start(options);
        assert.equal(game.note(), "Start or load a game first.");
        game.key(27);
        assert.equal(game.isOpen(), false);
    }
});

test("the game waits behind the menu and goes on after it", () => {
    const game = start();
    game.page.SceneManager.updateScene();
    assert.equal(game.page.updates, 0);
    game.toggle();
    game.page.SceneManager.updateScene();
    assert.equal(game.page.updates, 1);
});

test("the three switches change the game and change it back", () => {
    const game = start();
    const { actor, enemy, $gamePlayer } = game.page;
    const tapAll = () => ["No damage", "Walk through walls", "No random battles"].forEach(game.tap);
    tapAll();
    actor.setHp(10);
    enemy.setHp(10);
    assert.deepEqual([actor._hp, enemy._hp], [100, 10]);
    assert.deepEqual([actor.isStateAddable(1), actor.isStateAddable(2)], [false, true]);
    assert.equal(enemy.isStateAddable(1), true);
    assert.deepEqual([$gamePlayer.isDebugThrough(), $gamePlayer.canEncounter()], [true, false]);
    tapAll();
    actor.setHp(10);
    assert.equal(actor._hp, 10);
    assert.deepEqual([$gamePlayer.isDebugThrough(), $gamePlayer.canEncounter()], [false, true]);
});

test("the keys change a number", () => {
    const game = start();
    game.tap("Gold");
    // Down to 1,000, right and Enter add it. Up to 100, left takes it away.
    for (const keyCode of [40, 39, 13, 38, 37]) game.key(keyCode);
    assert.equal(game.page.$gameParty.coins, 1900);
    assert.equal(game.title(), `Gold: ${(1900).toLocaleString()}`);
});

test("a variable that is not a number stays as it is", () => {
    const game = start();
    game.tap("Variables");
    game.tap("Name");
    assert.match(game.note(), /not a number/);
    game.tap("Coins");
    game.tap("100");
    assert.deepEqual(game.page.$gameVariables.data, [0, 105, "Bob"]);
});

test("teleport goes to a free tile next to a door", () => {
    const game = start();
    game.tap("Teleport");
    game.tap("Lost map");
    assert.equal(game.note(), "This map did not load.");
    game.page.eventRuns = true;
    game.tap("Castle");
    assert.match(game.note(), /event/);
    assert.equal(game.page.$gamePlayer.transfer, undefined);
    game.page.eventRuns = false;
    game.tap("Castle");
    assert.equal(game.page.requested, "data/Map002.json");
    assert.deepEqual(game.page.$gamePlayer.transfer, [2, 0, 1, 2, 0]);
    assert.equal(game.isOpen(), false);
});
