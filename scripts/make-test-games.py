#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-only

"""Writes one small game for each of RPG Maker XP, VX, VX Ace, MV and MZ.

scripts/simulator-smoke.sh plays them. Each game draws its name and moves a
square to the right for as long as the right arrow key is down.

Usage: make-test-games.py <folder>    Prints the title of each game.
"""

import json
import pathlib
import sys
import zlib

RUBY = """
sprite = Sprite.new
sprite.bitmap = Bitmap.new(400, 60)
sprite.bitmap.draw_text(0, 0, 400, 60, "%s works")
sprite.x = sprite.y = 60
square = Sprite.new
square.bitmap = Bitmap.new(40, 40)
square.bitmap.fill_rect(0, 0, 40, 40, Color.new(255, 160, 0))
square.x = 60
square.y = 160
loop do
  Graphics.update
  Input.update
  square.x += 2 if Input.press?(Input::RIGHT)
end
"""

PAGE = """<!DOCTYPE html>
<html><head><meta charset="utf-8"><script src="js/%s"></script></head>
<body style="margin:0;background:#024"><canvas id="c" width="816" height="624"></canvas></body></html>
"""

SCRIPT = """
addEventListener("load", () => {
  const request = new XMLHttpRequest();
  request.open("GET", "data/System.json");
  request.onload = () => {
    const title = JSON.parse(request.responseText).gameTitle;
    const context = document.getElementById("c").getContext("2d");
    const keys = new Set();
    addEventListener("keydown", (event) => keys.add(event.keyCode));
    addEventListener("keyup", (event) => keys.delete(event.keyCode));
    let x = 60;
    const draw = () => {
      if (keys.has(39)) x += 4;
      context.fillStyle = "#024";
      context.fillRect(0, 0, 816, 624);
      context.fillStyle = "#fff";
      context.font = "48px sans-serif";
      context.fillText(title + " works", 60, 120);
      context.fillStyle = "#fa0";
      context.fillRect(x, 200, 60, 60);
      requestAnimationFrame(draw);
    };
    draw();
  };
  request.send();
});
"""


def marshal_int(number):
    if number == 0:
        return b"\0"
    if number < 123:
        return bytes([number + 5])
    data = number.to_bytes((number.bit_length() + 7) // 8, "little")
    return bytes([len(data)]) + data


def scripts_file(source):
    """Ruby's Marshal.dump([[1, "Main", Zlib::Deflate.deflate(source)]])."""
    strings = b"".join(
        b'"' + marshal_int(len(text)) + text for text in (b"Main", zlib.compress(source.encode()))
    )
    return b"\x04\x08[" + marshal_int(1) + b"[" + marshal_int(3) + b"i" + marshal_int(1) + strings


def write(path, data):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(data)


def main():
    assert marshal_int(300) == b"\x02\x2c\x01" and marshal_int(122) == b"\x7f"
    root = pathlib.Path(sys.argv[1])
    for name, dll, kind in (
        ("XP", "RGSS104E", "rxdata"),
        ("VX", "RGSS202E", "rvdata"),
        ("VX Ace", "RGSS301", "rvdata2"),
    ):
        game = root / f"Test {name}" / "Game"
        ini = f"[Game]\r\nLibrary={dll}.dll\r\nScripts=Data\\Scripts.{kind}\r\nTitle=Test {name}\r\n"
        write(game / "Game.ini", ini.encode())
        write(game / "Data" / f"Scripts.{kind}", scripts_file(RUBY % name))
        print(f"Test {name}")
    for name, script in (("MV", "rpg_core.js"), ("MZ", "rmmz_core.js")):
        game = root / f"Test {name}" / "Game"
        write(game / "index.html", (PAGE % script).encode())
        write(game / "js" / script, SCRIPT.encode())
        write(game / "data" / "System.json", json.dumps({"gameTitle": f"Test {name}"}).encode())
        print(f"Test {name}")


main()
