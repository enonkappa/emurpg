// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Mateo M. Additional terms apply: see ADDITIONAL-TERMS.md.
// Modified for EmuRPG in 2026: based on cores/mvmz/mvmz_app_bridge.m.

// The launcher interface for the RPG Maker 2000 and 2003 core. EasyRPG
// Player draws each frame in memory. This file runs it from a display
// link, shows the frame in the launcher's region and plays the sound.
//
// The engine and every function here run on the main thread. A frame of
// a 320x240 game is short, and the launcher makes its calls there.

#import <AVFoundation/AVFoundation.h>
#import <QuartzCore/QuartzCore.h>
#import <UIKit/UIKit.h>

#include <fcntl.h>
#include <unistd.h>

#include <algorithm>
#include <atomic>
#include <cmath>
#include <cstring>

#include "GameCore.h"
#include "easyrpg_session.h"

typedef struct {
    void *fn;
    void *userdata;
} Callback;

static Callback gFrameRendered;
static Callback gEngineTerminated;
static Callback gErrorMessage;
static Callback gGameRectChanged;
static Callback gPaused;
static Callback gResumed;

static NSString *gGamePath;
static int gLog = -1;
static UIWindow *gWindow;
static UIView *gPicture;
static CADisplayLink *gLink;
static AVAudioEngine *gAudio;
static id gAudioObserver;

static BOOL gGameReady;
static BOOL gTerminated;
static BOOL gExitedCleanly;
static BOOL gPausedFlag;
// The launcher waits for the first frame after each start and resume.
static BOOL gReportNextFrame;
static BOOL gCheatsEnabled;
static BOOL gSmooth;
static int gFastForward = 1;
static GameCoreVerticalAlignment gVerticalAlignment = GAMECORE_VALIGN_TOP_CENTER;
static UIEdgeInsets gSafeArea;
static BOOL gHasHostRegion;
static BOOL gHostRegionPortrait;
static CGRect gHostRegion;
static CGSize gGameSize;
static NSData *gSnapshotRGBA;
static CGSize gSnapshotSize;

static double gLastTick;
// Game frames that the display link owes.
static double gOwed;
static double gFPSStart;
static int gFPSFrames;
static double gFPS;

static void logLine(const char *line) {
    // Not the system log. See logLine in mvmz_app_bridge.m.
    if (gLog < 0) {
        return;
    }
    NSString *text = [NSString stringWithFormat:@"%s\n", line];
    write(gLog, text.UTF8String, strlen(text.UTF8String));
}

static void fire(Callback cb) {
    if (cb.fn) {
        ((void (*)(void *))cb.fn)(cb.userdata);
    }
}

// The same places as placeWebView in mvmz_app_bridge.m.
static void placePicture(void) {
    UIView *host = gPicture.superview;
    const CGRect bounds = host.bounds;
    if (!host || CGRectIsEmpty(bounds) || gGameSize.width <= 0 || gGameSize.height <= 0) {
        return;
    }
    const BOOL portrait = bounds.size.height > bounds.size.width;
    const BOOL hostRegionApplies = gHasHostRegion && gHostRegionPortrait == portrait;

    CGRect box;
    if (hostRegionApplies) {
        box = CGRectMake(gHostRegion.origin.x * bounds.size.width, gHostRegion.origin.y * bounds.size.height,
                         gHostRegion.size.width * bounds.size.width,
                         gHostRegion.size.height * bounds.size.height);
    } else {
        // Landscape keeps the full height.
        UIEdgeInsets insets = gSafeArea;
        if (!portrait) {
            insets.top = 0;
            insets.bottom = 0;
        }
        box = UIEdgeInsetsInsetRect(bounds, insets);
    }
    box = CGRectIntersection(box, bounds);
    if (CGRectIsEmpty(box)) {
        return;
    }

    const CGFloat scale = MIN(box.size.width / gGameSize.width, box.size.height / gGameSize.height);
    CGRect picture;
    picture.size = CGSizeMake(gGameSize.width * scale, gGameSize.height * scale);
    picture.origin.x = CGRectGetMidX(box) - picture.size.width / 2;
    picture.origin.y = CGRectGetMidY(box) - picture.size.height / 2;
    if (!hostRegionApplies && portrait) {
        if (gVerticalAlignment == GAMECORE_VALIGN_TOP) {
            picture.origin.y = box.origin.y;
        } else if (gVerticalAlignment != GAMECORE_VALIGN_CENTER) {
            picture.origin.y = (box.origin.y + picture.origin.y) / 2;
        }
    }

    if (CGRectEqualToRect(gPicture.frame, picture)) {
        return;
    }
    gPicture.frame = picture;
    if (gGameRectChanged.fn) {
        ((gamecore_GameRectChangedCallback)gGameRectChanged.fn)(picture.origin.x, picture.origin.y,
                                                                picture.size.width, picture.size.height,
                                                                gGameRectChanged.userdata);
    }
}

static void tick(CADisplayLink *link);

__attribute__((visibility("hidden")))
@interface EasyRpgHostView : UIView
@end

@implementation EasyRpgHostView
- (void)layoutSubviews {
    [super layoutSubviews];
    placePicture();
}
@end

__attribute__((visibility("hidden")))
@interface EasyRpgViewController : UIViewController
@end

@implementation EasyRpgViewController
- (void)loadView {
    self.view = [[EasyRpgHostView alloc] init];
    self.view.backgroundColor = UIColor.blackColor;
}
@end

__attribute__((visibility("hidden")))
@interface EasyRpgTicker : NSObject
@end

@implementation EasyRpgTicker
- (void)tick:(CADisplayLink *)link {
    tick(link);
}
@end

static void startAudio(void) {
    if (!gAudio || gPausedFlag || gTerminated || gAudio.isRunning) {
        return;
    }
    NSError *error = nil;
    if (![gAudio startAndReturnError:&error]) {
        logLine([NSString stringWithFormat:@"no sound: %@", error.localizedDescription].UTF8String);
    }
}

static void makeAudio(void) {
    gAudio = [[AVAudioEngine alloc] init];
    AVAudioFormat *format = [[AVAudioFormat alloc] initStandardFormatWithSampleRate:EASYRPG_SAMPLE_RATE channels:2];
    AVAudioSourceNode *source = [[AVAudioSourceNode alloc]
        initWithFormat:format
           renderBlock:^OSStatus(BOOL *isSilence, const AudioTimeStamp *timestamp, AVAudioFrameCount frameCount,
                                 AudioBufferList *output) {
               float *left = (float *)output->mBuffers[0].mData;
               float *right = (float *)output->mBuffers[1].mData;
               AVAudioFrameCount done = 0;
               while (done < frameCount) {
                   int16_t samples[512 * 2];
                   const size_t count =
                       easyrpg_read_audio(samples, std::min<size_t>(512, frameCount - done));
                   if (count == 0) {
                       break;
                   }
                   for (size_t i = 0; i < count; ++i) {
                       left[done + i] = samples[i * 2] / 32768.0f;
                       right[done + i] = samples[i * 2 + 1] / 32768.0f;
                   }
                   done += count;
               }
               memset(left + done, 0, (frameCount - done) * sizeof(float));
               memset(right + done, 0, (frameCount - done) * sizeof(float));
               return noErr;
           }];
    [gAudio attachNode:source];
    [gAudio connect:source to:gAudio.mainMixerNode format:format];
    // iOS stops the engine when the output changes, for example to
    // headphones.
    gAudioObserver =
        [NSNotificationCenter.defaultCenter addObserverForName:AVAudioEngineConfigurationChangeNotification
                                                        object:gAudio
                                                         queue:NSOperationQueue.mainQueue
                                                    usingBlock:^(NSNotification *note) { startAudio(); }];
    startAudio();
}

static void stopAudio(void) {
    if (gAudioObserver) {
        [NSNotificationCenter.defaultCenter removeObserver:gAudioObserver];
        gAudioObserver = nil;
    }
    [gAudio stop];
    gAudio = nil;
}

static void startLink(void) {
    gLastTick = 0;
    gOwed = 0;
    gFPSStart = 0;
    gReportNextFrame = YES;
    gLink = [CADisplayLink displayLinkWithTarget:[[EasyRpgTicker alloc] init] selector:@selector(tick:)];
    gLink.preferredFrameRateRange = CAFrameRateRangeMake(EASYRPG_FPS, EASYRPG_FPS, EASYRPG_FPS);
    [gLink addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
}

static void stopLink(void) {
    [gLink invalidate];
    gLink = nil;
}

static void terminate(BOOL clean) {
    if (gTerminated) {
        return;
    }
    gTerminated = YES;
    gExitedCleanly = clean;
    stopLink();
    stopAudio();
    if (!clean) {
        const std::string message = easyrpg_error();
        logLine(message.c_str());
        if (gErrorMessage.fn) {
            ((gamecore_ErrorMessageCallback)gErrorMessage.fn)(message.c_str(), gErrorMessage.userdata);
        }
    }
    fire(gEngineTerminated);
}

static void showFrame(void) {
    const EasyRpgFrame &frame = easyrpg_frame();
    if (frame.pixels.empty()) {
        return;
    }
    NSData *data = [NSData dataWithBytes:frame.pixels.data() length:frame.pixels.size()];
    CGDataProviderRef provider = CGDataProviderCreateWithCFData((__bridge CFDataRef)data);
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGImageRef image =
        CGImageCreate(frame.width, frame.height, 8, 32, frame.width * 4, space,
                      (CGBitmapInfo)kCGImageAlphaNoneSkipFirst | kCGBitmapByteOrder32Little, provider, NULL, false,
                      kCGRenderingIntentDefault);
    gPicture.layer.contents = (__bridge_transfer id)image;
    CGColorSpaceRelease(space);
    CGDataProviderRelease(provider);

    if (gGameSize.width != frame.width || gGameSize.height != frame.height) {
        gGameSize = CGSizeMake(frame.width, frame.height);
        placePicture();
    }
    if (!gGameReady) {
        gGameReady = YES;
        logLine("first frame");
    }
    if (gReportNextFrame) {
        gReportNextFrame = NO;
        fire(gFrameRendered);
    }
}

static void tick(CADisplayLink *link) {
    const double now = link.targetTimestamp;
    // After a long stop, the game continues where it was.
    const double elapsed = gLastTick > 0 ? std::min(now - gLastTick, 4.0 / EASYRPG_FPS) : 1.0 / EASYRPG_FPS;
    gLastTick = now;
    gOwed += elapsed * EASYRPG_FPS * gFastForward;
    // The tenth absorbs the jitter of the display link.
    const int frames = (int)std::floor(gOwed + 0.1);
    if (frames < 1) {
        return;
    }
    gOwed -= frames;

    const double start = CACurrentMediaTime();
    for (int i = 0; i < frames; ++i) {
        const EasyRpgStatus status = easyrpg_step();
        if (status != EasyRpgStatus::Running) {
            terminate(status == EasyRpgStatus::Exited);
            return;
        }
        // A slow device drops the rest, so that the app stays usable.
        if (CACurrentMediaTime() - start > 0.75 / EASYRPG_FPS) {
            gOwed = 0;
            break;
        }
    }
    easyrpg_fill_audio();
    showFrame();

    ++gFPSFrames;
    if (gFPSStart == 0) {
        gFPSStart = start;
        gFPSFrames = 0;
    } else if (start - gFPSStart >= 1) {
        gFPS = gFPSFrames / (start - gFPSStart);
        gFPSStart = start;
        gFPSFrames = 0;
    }
}

// The free EasyRPG replacement of the RPG Maker runtime package, and the
// instruments of the mkxp core for MIDI music. Without the instruments,
// the engine plays MIDI with a simple synthesizer of its own.
static void giveEngineItsFiles(void) {
    NSString *rtp = [[NSBundle bundleForClass:EasyRpgTicker.class] pathForResource:@"RTP" ofType:nil];
    if (rtp) {
        setenv("RPG_RTP_PATH", rtp.fileSystemRepresentation, 1);
    }
    NSString *fonts = [NSBundle.mainBundle.privateFrameworksPath
        stringByAppendingPathComponent:@"MkxpCore.framework/Assets.bundle/SoundFonts"];
    for (NSString *name in [NSFileManager.defaultManager contentsOfDirectoryAtPath:fonts error:nil]) {
        if ([name.pathExtension.lowercaseString isEqualToString:@"sf2"]) {
            setenv("SDL_SOUNDFONTS", [fonts stringByAppendingPathComponent:name].fileSystemRepresentation, 1);
            break;
        }
    }
}

int gamecore_run_app(int argc, char **argv) {
    if (gGamePath.length == 0) {
        logLine("no game path");
        return -1;
    }
    NSString *path = gGamePath;
    gamecore_killSession();

    UIWindowScene *scene = nil;
    for (UIScene *candidate in UIApplication.sharedApplication.connectedScenes) {
        if ([candidate isKindOfClass:UIWindowScene.class]) {
            scene = (UIWindowScene *)candidate;
            break;
        }
    }
    gWindow = [[UIWindow alloc] initWithWindowScene:scene];
    gWindow.rootViewController = [[EasyRpgViewController alloc] init];
    gPicture = [[UIView alloc] init];
    gPicture.layer.magnificationFilter = gSmooth ? kCAFilterLinear : kCAFilterNearest;
    [gWindow.rootViewController.view addSubview:gPicture];
    gWindow.hidden = NO;

    giveEngineItsFiles();
    NSURL *support = [NSFileManager.defaultManager URLForDirectory:NSApplicationSupportDirectory
                                                          inDomain:NSUserDomainMask
                                                 appropriateForURL:nil
                                                            create:YES
                                                             error:nil];
    if (!easyrpg_load(path.fileSystemRepresentation, support.path.fileSystemRepresentation ?: "", logLine)) {
        terminate(NO);
        return -1;
    }
    makeAudio();
    startLink();
    return 0;
}

void gamecore_killSession(void) {
    stopLink();
    stopAudio();
    easyrpg_unload();
    gPicture = nil;
    gWindow.hidden = YES;
    gWindow = nil;
    gamecore_resetSessionState();
}

void gamecore_setGamePath(const char *path) {
    gGamePath = path ? @(path) : nil;
}

void gamecore_injectKeyEvent(int scancode, int pressed) {
    if (!gTerminated) {
        easyrpg_set_key(scancode, pressed != 0);
    }
}

void *gamecore_getGameWindow(void) {
    return (__bridge void *)gWindow;
}

void gamecore_setFrameRenderedCallback(gamecore_FrameRenderedCallback cb, void *userdata) {
    gFrameRendered = (Callback){(void *)cb, userdata};
}

void gamecore_setEngineTerminatedCallback(gamecore_EngineTerminatedCallback cb, void *userdata) {
    gEngineTerminated = (Callback){(void *)cb, userdata};
}

void gamecore_setGameRectChangedCallback(gamecore_GameRectChangedCallback cb, void *userdata) {
    gGameRectChanged = (Callback){(void *)cb, userdata};
}

void gamecore_setErrorMessageCallback(gamecore_ErrorMessageCallback cb, void *userdata) {
    gErrorMessage = (Callback){(void *)cb, userdata};
}

void gamecore_setPausedCallback(gamecore_PausedCallback cb, void *userdata) {
    gPaused = (Callback){(void *)cb, userdata};
}

void gamecore_setResumedCallback(gamecore_ResumedCallback cb, void *userdata) {
    gResumed = (Callback){(void *)cb, userdata};
}

// The engine shows its notices in the game, reports no saves, and has its
// own screen for names.
void gamecore_setInfoMessageCallback(gamecore_InfoMessageCallback cb, void *userdata) {
}
void gamecore_setSaveEventCallback(gamecore_SaveEventCallback cb, void *userdata) {
}
void gamecore_setTextInputModeCallback(gamecore_TextInputModeCallback cb, void *userdata) {
}
int gamecore_isTextInputActive(void) {
    return 0;
}
void gamecore_pushTextInput(const char *utf8) {
}

int gamecore_isGameReady(void) {
    return gGameReady;
}
int gamecore_isEngineTerminated(void) {
    return gTerminated;
}
int gamecore_didEngineExitCleanly(void) {
    return gExitedCleanly;
}
// The engine has no thread of its own that could hang.
int gamecore_isEngineHung(void) {
    return 0;
}

void gamecore_resetSessionState(void) {
    gGameReady = NO;
    gTerminated = NO;
    gExitedCleanly = NO;
    gPausedFlag = NO;
    gHasHostRegion = NO;
    gGameSize = CGSizeZero;
    gFastForward = 1;
    gCheatsEnabled = NO;
    gFPS = 0;
    gSnapshotRGBA = nil;
}

void gamecore_requestPause(void) {
    if (gPausedFlag || gTerminated) {
        return;
    }
    gPausedFlag = YES;
    stopLink();
    [gAudio pause];

    const EasyRpgFrame &frame = easyrpg_frame();
    if (!frame.pixels.empty()) {
        NSMutableData *rgba = [NSMutableData dataWithBytes:frame.pixels.data() length:frame.pixels.size()];
        uint8_t *bytes = (uint8_t *)rgba.mutableBytes;
        for (NSUInteger i = 0; i + 3 < rgba.length; i += 4) {
            std::swap(bytes[i], bytes[i + 2]);
            bytes[i + 3] = 255;
        }
        gSnapshotRGBA = rgba;
        gSnapshotSize = CGSizeMake(frame.width, frame.height);
    }
    fire(gPaused);
}

void gamecore_requestResume(void) {
    if (!gPausedFlag) {
        return;
    }
    gPausedFlag = NO;
    gSnapshotRGBA = nil;
    startAudio();
    startLink();
    fire(gResumed);
}

void gamecore_restartAudio(void) {
    startAudio();
}

bool gamecore_getSnapshotSize(int *width, int *height) {
    if (!gSnapshotRGBA) {
        return false;
    }
    if (width)
        *width = (int)gSnapshotSize.width;
    if (height)
        *height = (int)gSnapshotSize.height;
    return true;
}

bool gamecore_copySnapshotRGBA(unsigned char *dest, int destSize, int *width, int *height) {
    if (!dest || !gSnapshotRGBA || destSize < 0 || (NSUInteger)destSize < gSnapshotRGBA.length) {
        return false;
    }
    memcpy(dest, gSnapshotRGBA.bytes, gSnapshotRGBA.length);
    return gamecore_getSnapshotSize(width, height);
}

// The game has already stopped when its error shows.
void gamecore_signalErrorDismissed(void) {
}
void gamecore_signalInfoDismissed(void) {
}

void gamecore_setDebugLogPath(const char *path) {
    if (gLog >= 0) {
        close(gLog);
        gLog = -1;
    }
    if (!path || !path[0]) {
        return;
    }
    gLog = open(path, O_WRONLY | O_APPEND | O_CLOEXEC);
    logLine("log is attached");
}

void gamecore_setFastForwardMultiplier(int multiplier) {
    gFastForward = std::clamp(multiplier, 1, 9);
}
int gamecore_getFastForwardMultiplier(void) {
    return gFastForward;
}

void gamecore_setHostViewportRegion(float x, float y, float w, float h, bool isPortrait) {
    gHostRegion = CGRectMake(x, y, w, h);
    gHostRegionPortrait = isPortrait;
    gHasHostRegion = YES;
    placePicture();
}

void gamecore_clearHostViewportRegion(void) {
    gHasHostRegion = NO;
    placePicture();
}

void gamecore_setSafeAreaInsets(float top, float bottom, float left, float right) {
    gSafeArea = UIEdgeInsetsMake(top, left, bottom, right);
    placePicture();
}

void gamecore_applySessionConfig(const GameCoreSessionConfig *config) {
    if (!config) {
        return;
    }
    gVerticalAlignment = config->verticalAlignment;
    placePicture();
}

GameCoreVerticalAlignment gamecore_getVerticalAlignment(void) {
    return gVerticalAlignment;
}

void gamecore_setCheatsEnabled(bool enabled) {
    gCheatsEnabled = enabled;
}
bool gamecore_getCheatsEnabled(void) {
    return gCheatsEnabled;
}

void gamecore_setSetting(const char *key, const char *value) {
    if (key && strcmp(key, GAMECORE_SETTING_SMOOTH_SCALING) == 0) {
        gSmooth = value && strcmp(value, "1") == 0;
        gPicture.layer.magnificationFilter = gSmooth ? kCAFilterLinear : kCAFilterNearest;
        return;
    }
    logLine([NSString stringWithFormat:@"unknown setting %s", key ?: "(null)"].UTF8String);
}

// A 2000 or 2003 game has nothing these could reach.
void gamecore_setLauncherIdentity(const char *name, const char *version) {
}
void gamecore_setCABundlePath(const char *path) {
}
void gamecore_setShowViewportBounds(bool enabled) {
}
void gamecore_setViewportBoundsColor(float r, float g, float b, float a) {
}
void gamecore_setGameControllerCaptureEnabled(bool enabled) {
}
void gamecore_setTouchMouseEnabled(bool enabled) {
}

const char *gamecore_getGameTitle(void) {
    return "";
}
const char *gamecore_getDetails(void) {
    static char details[64];
    snprintf(details, sizeof(details), "EasyRPG %dx%d", (int)gGameSize.width, (int)gGameSize.height);
    return details;
}
int gamecore_getTargetFPS(void) {
    return EASYRPG_FPS;
}
double gamecore_getAverageFPS(void) {
    return gFPS;
}
