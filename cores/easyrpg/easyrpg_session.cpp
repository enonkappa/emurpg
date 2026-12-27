// SPDX-License-Identifier: GPL-3.0-only

#include "easyrpg_session.h"

#include "libretro.h"

#include <atomic>
#include <cstdarg>
#include <cstdio>
#include <cstring>
#include <exception>

// From player.patch.
extern "C" void easyrpg_app_set_key(int hid, int pressed);

namespace {

// A power of two, so that the positions can wrap. The target is 70 ms.
constexpr size_t RING_FRAMES = 8192;
constexpr size_t TARGET_FRAMES = 3360;
int16_t ring[RING_FRAMES * 2];
std::atomic<size_t> ring_written{0};
std::atomic<size_t> ring_read{0};

bool loaded = false;
bool exited = false;
std::string error_text;
std::string config_path;
EasyRpgFrame frame;
void (*log_line)(const char *) = nullptr;
retro_audio_callback audio = {};
retro_frame_time_callback frame_time = {};

void RETRO_CALLCONV on_log(enum retro_log_level, const char *fmt, ...) {
    char line[2048];
    va_list args;
    va_start(args, fmt);
    vsnprintf(line, sizeof(line), fmt, args);
    va_end(args);
    line[strcspn(line, "\n")] = '\0';
    if (log_line) {
        log_line(line);
    }
}

bool RETRO_CALLCONV on_environment(unsigned cmd, void *data) {
    switch (cmd) {
    case RETRO_ENVIRONMENT_SET_PIXEL_FORMAT:
        return *static_cast<const retro_pixel_format *>(data) == RETRO_PIXEL_FORMAT_XRGB8888;
    case RETRO_ENVIRONMENT_GET_SYSTEM_DIRECTORY:
        *static_cast<const char **>(data) = config_path.c_str();
        return true;
    case RETRO_ENVIRONMENT_GET_LOG_INTERFACE:
        static_cast<retro_log_callback *>(data)->log = on_log;
        return true;
    case RETRO_ENVIRONMENT_GET_VARIABLE:
        // The only variable is the debug mode. The engine does not check
        // the value for null.
        static_cast<retro_variable *>(data)->value = "Disabled";
        return true;
    case RETRO_ENVIRONMENT_GET_VARIABLE_UPDATE:
        *static_cast<bool *>(data) = false;
        return true;
    case RETRO_ENVIRONMENT_SET_AUDIO_CALLBACK:
        audio = *static_cast<const retro_audio_callback *>(data);
        return true;
    case RETRO_ENVIRONMENT_SET_FRAME_TIME_CALLBACK:
        frame_time = *static_cast<const retro_frame_time_callback *>(data);
        return true;
    case RETRO_ENVIRONMENT_SHUTDOWN:
        exited = true;
        return true;
    case RETRO_ENVIRONMENT_SET_GEOMETRY:
    case RETRO_ENVIRONMENT_SET_VARIABLES:
    case RETRO_ENVIRONMENT_SET_SUPPORT_NO_GAME:
        return true;
    default:
        // No virtual file system, so the engine uses the normal one.
        return false;
    }
}

void RETRO_CALLCONV on_video(const void *data, unsigned width, unsigned height, size_t pitch) {
    if (!data) {
        return;
    }
    const size_t row = size_t(width) * 4;
    frame.pixels.resize(row * height);
    frame.width = int(width);
    frame.height = int(height);
    for (unsigned y = 0; y < height; ++y) {
        memcpy(frame.pixels.data() + y * row, static_cast<const uint8_t *>(data) + y * pitch, row);
    }
}

size_t RETRO_CALLCONV on_audio(const int16_t *data, size_t frames) {
    const size_t written = ring_written.load(std::memory_order_relaxed);
    const size_t room = RING_FRAMES - (written - ring_read.load(std::memory_order_acquire));
    const size_t count = frames < room ? frames : room;
    for (size_t i = 0; i < count; ++i) {
        const size_t at = (written + i) % RING_FRAMES * 2;
        ring[at] = data[i * 2];
        ring[at + 1] = data[i * 2 + 1];
    }
    ring_written.store(written + count, std::memory_order_release);
    return frames;
}

void RETRO_CALLCONV on_input_poll() {
}

// Every input arrives through easyrpg_set_key.
int16_t RETRO_CALLCONV on_input_state(unsigned, unsigned, unsigned, unsigned) {
    return 0;
}

// Runs one engine call. The engine reports a fatal error with an
// exception (player.patch), and a damaged game file can make the
// standard library throw.
template <typename Call> bool guarded(Call call) {
    try {
        call();
        return true;
    } catch (const std::exception &e) {
        error_text = e.what();
    } catch (...) {
        error_text = "Unknown error";
    }
    return false;
}

} // namespace

bool easyrpg_load(const std::string &game_dir, const std::string &config_dir, void (*log)(const char *)) {
    easyrpg_unload();
    log_line = log;
    config_path = config_dir;
    error_text.clear();
    exited = false;
    frame = {};

    bool accepted = false;
    loaded = true;
    const bool returned = guarded([&] {
        // The engine drops its log callback when a game unloads, and this
        // call sets it again.
        retro_set_environment(on_environment);
        retro_set_video_refresh(on_video);
        retro_set_audio_sample_batch(on_audio);
        retro_set_input_poll(on_input_poll);
        retro_set_input_state(on_input_state);
        retro_init();
        retro_game_info info = {};
        info.path = game_dir.c_str();
        accepted = retro_load_game(&info);
    });
    if (!returned || !accepted) {
        const std::string reason = returned ? "The engine cannot open this game folder." : error_text;
        // Unload only what the engine began to load.
        if (returned) {
            loaded = false;
        }
        easyrpg_unload();
        error_text = reason;
        return false;
    }
    if (audio.set_state) {
        audio.set_state(true);
    }
    return true;
}

EasyRpgStatus easyrpg_step() {
    if (!loaded) {
        return EasyRpgStatus::Failed;
    }
    const bool returned = guarded([] {
        if (frame_time.callback) {
            frame_time.callback(frame_time.reference);
        }
        retro_run();
    });
    if (!returned) {
        return EasyRpgStatus::Failed;
    }
    return exited ? EasyRpgStatus::Exited : EasyRpgStatus::Running;
}

void easyrpg_unload() {
    if (loaded) {
        loaded = false;
        const std::string reason = error_text;
        guarded([] { retro_unload_game(); });
        error_text = reason;
    }
    audio = {};
    // The listener has stopped, or reads an empty buffer.
    ring_read.store(ring_written.load());
}

const std::string &easyrpg_error() {
    return error_text;
}

const EasyRpgFrame &easyrpg_frame() {
    return frame;
}

void easyrpg_set_key(int hid, bool pressed) {
    if (loaded) {
        easyrpg_app_set_key(hid, pressed);
    }
}

void easyrpg_fill_audio() {
    if (!loaded || !audio.callback) {
        return;
    }
    guarded([] {
        while (ring_written.load(std::memory_order_relaxed) - ring_read.load(std::memory_order_acquire) <
               TARGET_FRAMES) {
            const size_t before = ring_written.load(std::memory_order_relaxed);
            audio.callback();
            if (ring_written.load(std::memory_order_relaxed) == before) {
                break;
            }
        }
    });
}

size_t easyrpg_read_audio(int16_t *out, size_t frames) {
    const size_t read = ring_read.load(std::memory_order_relaxed);
    const size_t ready = ring_written.load(std::memory_order_acquire) - read;
    const size_t count = frames < ready ? frames : ready;
    for (size_t i = 0; i < count; ++i) {
        const size_t at = (read + i) % RING_FRAMES * 2;
        out[i * 2] = ring[at];
        out[i * 2 + 1] = ring[at + 1];
    }
    ring_read.store(read + count, std::memory_order_release);
    return count;
}
