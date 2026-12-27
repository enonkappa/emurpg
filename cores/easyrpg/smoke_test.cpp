// SPDX-License-Identifier: GPL-3.0-only

// Plays real games through easyrpg_session on a Mac.
//
// Usage: smoke_test <config dir> <picture dir> <broken game> <game>...
//
// It plays each game, then the first one again, in one process, because
// the app does not restart between games. Then it opens the broken game,
// which must fail with an error and not end the process.

#include "easyrpg_session.h"

#include <algorithm>
#include <cstdio>
#include <cstdlib>
#include <set>
#include <string>

namespace {

constexpr int KEY_RETURN = 40;
constexpr int KEY_DOWN = 81;

void print_line(const char *line) {
    printf("  %s\n", line);
}

void check(bool ok, const std::string &what) {
    if (!ok) {
        printf("FAIL: %s\n", what.c_str());
        exit(1);
    }
}

size_t count_colours(const EasyRpgFrame &frame) {
    std::set<uint32_t> colours;
    for (size_t i = 0; i + 3 < frame.pixels.size(); i += 4) {
        colours.insert(frame.pixels[i] | frame.pixels[i + 1] << 8 | frame.pixels[i + 2] << 16);
    }
    return colours.size();
}

void write_ppm(const EasyRpgFrame &frame, const std::string &path) {
    FILE *file = fopen(path.c_str(), "wb");
    check(file, "cannot write " + path);
    fprintf(file, "P6\n%d %d\n255\n", frame.width, frame.height);
    for (size_t i = 0; i + 3 < frame.pixels.size(); i += 4) {
        const uint8_t rgb[3] = {frame.pixels[i + 2], frame.pixels[i + 1], frame.pixels[i]};
        fwrite(rgb, 1, 3, file);
    }
    fclose(file);
}

void play(const std::string &game, const std::string &config, const std::string &picture) {
    printf("== %s\n", game.c_str());
    check(easyrpg_load(game, config, print_line), "load: " + easyrpg_error());

    int peak = 0;
    size_t most_colours = 0;
    std::set<size_t> pictures;
    for (int i = 0; i < 1200; ++i) {
        // Enter starts a new game. Later, the arrow key walks.
        const int key = i < 700 ? KEY_RETURN : KEY_DOWN;
        if (i % 60 == 30) {
            easyrpg_set_key(key, true);
        } else if (i % 60 == 36) {
            easyrpg_set_key(key, false);
        }
        check(easyrpg_step() == EasyRpgStatus::Running, "frame " + std::to_string(i) + ": " + easyrpg_error());
        easyrpg_fill_audio();
        int16_t sound[800 * 2];
        const size_t frames = easyrpg_read_audio(sound, 800);
        check(frames == 800, "the sound has gaps");
        for (size_t s = 0; s < frames * 2; ++s) {
            peak = std::max(peak, std::abs(int(sound[s])));
        }
        const EasyRpgFrame &frame = easyrpg_frame();
        if (i % 60 == 59) {
            most_colours = std::max(most_colours, count_colours(frame));
            size_t hash = 0;
            for (uint8_t byte : frame.pixels) {
                hash = hash * 31 + byte;
            }
            pictures.insert(hash);
            write_ppm(frame, picture + "-" + std::to_string(i / 60 + 100).substr(1) + ".ppm");
        }
    }
    printf("  %dx%d, %zu colours, %zu pictures, sound peak %d\n", easyrpg_frame().width, easyrpg_frame().height,
           most_colours, pictures.size(), peak);
    check(easyrpg_frame().width >= 320 && easyrpg_frame().height >= 240, "frame size");
    check(most_colours > 32, "the picture is blank");
    check(pictures.size() > 2, "the picture does not change");
    check(peak > 500, "there is no sound");
    easyrpg_unload();
}

} // namespace

int main(int argc, char **argv) {
    setvbuf(stdout, nullptr, _IOLBF, 0);
    check(argc >= 5, "usage: smoke_test <config dir> <picture dir> <broken game> <game>...");
    const std::string config = argv[1];
    const std::string pictures = argv[2];

    for (int i = 4; i <= argc; ++i) {
        play(argv[i == argc ? 4 : i], config, pictures + "/" + std::to_string(i - 3));
    }

    printf("== broken game %s\n", argv[3]);
    EasyRpgStatus status = EasyRpgStatus::Failed;
    if (easyrpg_load(argv[3], config, print_line)) {
        for (int i = 0; i < 600; ++i) {
            status = easyrpg_step();
            if (status != EasyRpgStatus::Running) {
                break;
            }
        }
    }
    check(status == EasyRpgStatus::Failed && !easyrpg_error().empty(), "a broken game must give an error");
    printf("  error: %s\n", easyrpg_error().c_str());
    easyrpg_unload();

    play(argv[4], config, pictures + "/after-error");

    // A person can close a game at any moment, also during a fade.
    printf("== close early\n");
    for (int frames = 1; frames < 300; frames += 13) {
        check(easyrpg_load(argv[4], config, nullptr), "load: " + easyrpg_error());
        for (int i = 0; i < frames; ++i) {
            if (i % 20 == 10 || i % 20 == 14) {
                easyrpg_set_key(KEY_RETURN, i % 20 == 10);
            }
            check(easyrpg_step() == EasyRpgStatus::Running, "close early: " + easyrpg_error());
        }
        easyrpg_unload();
    }
    play(argv[4], config, pictures + "/after-close");
    printf("OK\n");
    return 0;
}
