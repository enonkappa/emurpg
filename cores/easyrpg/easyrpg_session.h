// SPDX-License-Identifier: GPL-3.0-only

// Runs EasyRPG Player through its libretro interface. Plain C++, so that
// smoke_test.cpp runs the same code on a Mac that the app runs on iOS.
//
// Call every function on one thread, except easyrpg_read_audio, which one
// other thread may call at any time.

#ifndef EASYRPG_SESSION_H
#define EASYRPG_SESSION_H

#include <cstddef>
#include <cstdint>
#include <string>
#include <vector>

enum class EasyRpgStatus {
    Running,
    // The game ended itself, for example from its title screen.
    Exited,
    // easyrpg_error() holds the reason.
    Failed,
};

struct EasyRpgFrame {
    // B, G, R, X bytes, with no gap between the rows.
    std::vector<uint8_t> pixels;
    int width = 0;
    int height = 0;
};

constexpr int EASYRPG_FPS = 60;
constexpr int EASYRPG_SAMPLE_RATE = 48000;

// config_dir must exist. The engine keeps its settings there.
bool easyrpg_load(const std::string &game_dir, const std::string &config_dir, void (*log)(const char *line));

// Runs one frame of 1/60 second. After Exited or Failed, only
// easyrpg_unload may follow.
EasyRpgStatus easyrpg_step();

// Frees the game. Safe to call when no game is loaded.
void easyrpg_unload();

const std::string &easyrpg_error();
const EasyRpgFrame &easyrpg_frame();

// hid: USB HID usage ID.
void easyrpg_set_key(int hid, bool pressed);

// Makes sound until the buffer is full. The sound follows the clock of
// the listener, not the speed of the game.
void easyrpg_fill_audio();

// Copies up to `frames` stereo frames and returns how many it copied.
size_t easyrpg_read_audio(int16_t *out, size_t frames);

#endif
