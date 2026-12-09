#include "CMultitouchBridge.h"

#include <CoreFoundation/CoreFoundation.h>
#include <dlfcn.h>
#include <math.h>
#include <os/lock.h>
#include <sched.h>
#include <stdatomic.h>
#include <stddef.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

// Compile-time ABI layout checks for arm64 / x86_64 Apple MultitouchSupport MTTouch
_Static_assert(sizeof(ATMTPoint) == 8, "ATMTPoint must be 8 bytes");
_Static_assert(sizeof(ATMTVector) == 16, "ATMTVector must be 16 bytes");
_Static_assert(offsetof(ATMTTouch, timestamp) == 8, "ATMTTouch.timestamp offset mismatch");
_Static_assert(offsetof(ATMTTouch, state) == 20, "ATMTTouch.state offset mismatch");
_Static_assert(offsetof(ATMTTouch, normalizedVector) == 32, "ATMTTouch.normalizedVector offset mismatch");
_Static_assert(offsetof(ATMTTouch, total) == 48, "ATMTTouch.total offset mismatch");
_Static_assert(offsetof(ATMTTouch, angle) == 56, "ATMTTouch.angle offset mismatch");
_Static_assert(offsetof(ATMTTouch, majorAxis) == 60, "ATMTTouch.majorAxis offset mismatch");
_Static_assert(offsetof(ATMTTouch, minorAxis) == 64, "ATMTTouch.minorAxis offset mismatch");
_Static_assert(sizeof(ATMTTouch) == 96, "ATMTTouch must be 96 bytes");

// Fixed absolute paths to prevent DYLD path injection
static const char * const kMultitouchFrameworkPath =
    "/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport";
static const char * const kApplicationServicesPath =
    "/System/Library/Frameworks/ApplicationServices.framework/ApplicationServices";

typedef void *MTDeviceRef;
typedef int (*MTContactCallbackFn)(MTDeviceRef device, const ATMTTouch *touches, int count, double timestamp, int frame);

typedef CFArrayRef (*FnMTDeviceCreateList)(void);
typedef void (*FnMTRegisterContactFrameCallback)(MTDeviceRef, MTContactCallbackFn);
typedef void (*FnMTUnregisterContactFrameCallback)(MTDeviceRef, MTContactCallbackFn);
typedef int32_t (*FnMTDeviceStart)(MTDeviceRef, int32_t);
typedef int32_t (*FnMTDeviceStop)(MTDeviceRef);
typedef void (*FnMTDeviceRelease)(MTDeviceRef);
typedef bool (*FnMTDeviceIsBuiltIn)(MTDeviceRef);
typedef int32_t (*FnMTDeviceGetDeviceID)(MTDeviceRef, uint64_t *);
typedef int32_t (*FnMTDeviceGetFamilyID)(MTDeviceRef, int32_t *);
typedef int32_t (*FnMTDeviceGetSensorSurfaceDimensions)(MTDeviceRef, int32_t *, int32_t *);
typedef void (*FnCoreDockSendNotification)(CFStringRef, void *);

typedef struct {
    void *handle;
    FnMTDeviceCreateList createList;
    FnMTRegisterContactFrameCallback registerCallback;
    FnMTUnregisterContactFrameCallback unregisterCallback;
    FnMTDeviceStart start;
    FnMTDeviceStop stop;
    FnMTDeviceRelease release;
    FnMTDeviceIsBuiltIn isBuiltIn;
    FnMTDeviceGetDeviceID getDeviceID;
    FnMTDeviceGetFamilyID getFamilyID;
    FnMTDeviceGetSensorSurfaceDimensions getSurfaceDimensions;
    bool loaded;
} MTSymbols;

typedef struct {
    MTDeviceRef deviceRef;
    ATDeviceInfo info;
    bool isMagicMouse;
    _Atomic int32_t activeFingers;
    _Atomic uint32_t centroidXBits;
    _Atomic uint32_t centroidYBits;
    _Atomic bool lastFrameEmpty;
} ATDeviceSlot;

static os_unfair_lock g_lifecycle_lock = OS_UNFAIR_LOCK_INIT;
static MTSymbols g_mt = {0};

// Immutable while devices are running; written only under g_lifecycle_lock when stopped.
static ATDeviceSlot g_slots[AT_MAX_DEVICES];
static _Atomic int32_t g_slot_count = 0;

static _Atomic(ATFrameHandler) g_frame_handler = NULL;
static _Atomic(ATStatusHandler) g_status_handler = NULL;
static _Atomic(void *) g_handler_context = NULL;
static _Atomic int32_t g_status = ATBridgeStatusIdle;
static _Atomic int32_t g_consecutive_invalid_frames = 0;
static _Atomic int32_t g_in_flight_callbacks = 0;

// Lock-free reader / serialized-writer seqlock snapshot fields read by ClickTap
static os_unfair_lock g_snapshot_write_lock = OS_UNFAIR_LOCK_INIT;
static _Atomic uint32_t g_snapshot_seq = 0;
static _Atomic int32_t g_atomic_active_fingers = 0;
static _Atomic int32_t g_atomic_trackpad_fingers = 0;
static _Atomic int32_t g_atomic_mouse_fingers = 0;
static _Atomic uint64_t g_atomic_last_device_id = 0;
static _Atomic uint64_t g_atomic_trackpad_device_id = 0;
static _Atomic uint64_t g_atomic_mouse_device_id = 0;
static _Atomic int32_t g_atomic_last_family_id = 0;
static _Atomic bool g_atomic_last_is_built_in = true;
static _Atomic bool g_atomic_last_is_magic_mouse = false;
static _Atomic uint32_t g_atomic_last_centroid_x_bits = 0x3F000000u; // 0.5f
static _Atomic uint32_t g_atomic_last_centroid_y_bits = 0x3F000000u; // 0.5f
static _Atomic uint32_t g_atomic_tp_centroid_x_bits = 0x3F000000u;
static _Atomic uint32_t g_atomic_tp_centroid_y_bits = 0x3F000000u;
static _Atomic uint32_t g_atomic_mm_centroid_x_bits = 0x3F000000u;
static _Atomic uint32_t g_atomic_mm_centroid_y_bits = 0x3F000000u;
static _Atomic uint64_t g_atomic_last_click_ns = 0;

// Lock-free atomic palm rejection thresholds mirrored from PalmRejectionConfig for ClickTap
static _Atomic bool g_palm_enabled = true;
static _Atomic uint32_t g_palm_max_major_bits = 0x41B00000u; // 22.0f
static _Atomic uint32_t g_palm_max_minor_bits = 0x41800000u; // 16.0f
static _Atomic uint32_t g_palm_edge_width_bits = 0x3D75C28Fu; // 0.06f
static _Atomic bool g_visualizer_active = false;

static inline uint32_t float_to_bits(float v) {
    uint32_t bits = 0;
    memcpy(&bits, &v, sizeof(bits));
    return bits;
}

static inline float bits_to_float(uint32_t bits) {
    float v = 0.0f;
    memcpy(&v, &bits, sizeof(v));
    return v;
}

static bool classify_is_magic_mouse(const ATDeviceInfo *info) {
    if (info->isBuiltIn) {
        return false;
    }
    // Known Apple Magic Mouse family IDs (112, 113) or taller-than-wide external surface
    if (info->familyID == 112 || info->familyID == 113) {
        return true;
    }
    if (info->surfaceWidth > 0 && info->surfaceHeight > 0 &&
        info->surfaceHeight > info->surfaceWidth) {
        return true;
    }
    return false;
}

static bool load_mt_symbols_locked(void) {
    if (g_mt.loaded) {
        return true;
    }
    void *handle = dlopen(kMultitouchFrameworkPath, RTLD_NOW | RTLD_LOCAL);
    if (!handle) {
        atomic_store_explicit(&g_status, ATBridgeStatusFrameworkUnavailable, memory_order_release);
        return false;
    }

    g_mt.handle = handle;
    g_mt.createList = (FnMTDeviceCreateList)dlsym(handle, "MTDeviceCreateList");
    g_mt.registerCallback = (FnMTRegisterContactFrameCallback)dlsym(handle, "MTRegisterContactFrameCallback");
    g_mt.unregisterCallback = (FnMTUnregisterContactFrameCallback)dlsym(handle, "MTUnregisterContactFrameCallback");
    g_mt.start = (FnMTDeviceStart)dlsym(handle, "MTDeviceStart");
    g_mt.stop = (FnMTDeviceStop)dlsym(handle, "MTDeviceStop");
    g_mt.release = (FnMTDeviceRelease)dlsym(handle, "MTDeviceRelease");
    g_mt.isBuiltIn = (FnMTDeviceIsBuiltIn)dlsym(handle, "MTDeviceIsBuiltIn");
    g_mt.getDeviceID = (FnMTDeviceGetDeviceID)dlsym(handle, "MTDeviceGetDeviceID");
    g_mt.getFamilyID = (FnMTDeviceGetFamilyID)dlsym(handle, "MTDeviceGetFamilyID");
    g_mt.getSurfaceDimensions = (FnMTDeviceGetSensorSurfaceDimensions)dlsym(handle, "MTDeviceGetSensorSurfaceDimensions");

    if (!g_mt.createList || !g_mt.registerCallback || !g_mt.unregisterCallback ||
        !g_mt.start || !g_mt.stop || !g_mt.release) {
        dlclose(handle);
        memset(&g_mt, 0, sizeof(g_mt));
        atomic_store_explicit(&g_status, ATBridgeStatusSymbolsMissing, memory_order_release);
        return false;
    }

    g_mt.loaded = true;
    return true;
}

bool at_bridge_validate_and_convert(
    const ATMTTouch *rawTouches,
    int32_t rawCount,
    const ATDeviceInfo *deviceInfo,
    double timestamp,
    int32_t frameNumber,
    ATRawFrame *outFrame
) {
    if (!outFrame || !deviceInfo) {
        return false;
    }
    memset(outFrame, 0, sizeof(*outFrame));

    if (!isfinite(timestamp)) {
        return false;
    }
    if (rawCount < 0 || rawCount > AT_MAX_TOUCHES) {
        return false;
    }
    if (rawCount > 0 && rawTouches == NULL) {
        return false;
    }

    outFrame->deviceID = deviceInfo->deviceID;
    outFrame->familyID = deviceInfo->familyID;
    outFrame->surfaceWidth = deviceInfo->surfaceWidth;
    outFrame->surfaceHeight = deviceInfo->surfaceHeight;
    outFrame->isBuiltIn = deviceInfo->isBuiltIn;
    outFrame->timestamp = timestamp;
    outFrame->frameNumber = frameNumber;
    outFrame->count = rawCount;

    for (int32_t i = 0; i < rawCount; i++) {
        const ATMTTouch *src = &rawTouches[i];

        // Runtime ABI sanity checks:
        // - state must be in [0..7]
        // - floats must be finite
        // - normalized coordinates in [-0.5..1.5] (Apple trackpad edges slightly exceed [0..1])
        // - axes and pressure must be finite and non-negative within plausible bounds
        if (src->state < ATTouchStateNotTracking || src->state > ATTouchStateOutOfRange) {
            memset(outFrame, 0, sizeof(*outFrame));
            return false;
        }
        const float nx = src->normalizedVector.position.x;
        const float ny = src->normalizedVector.position.y;
        const float vx = src->normalizedVector.velocity.x;
        const float vy = src->normalizedVector.velocity.y;
        const float maj = src->majorAxis;
        const float minA = src->minorAxis;
        const float ang = src->angle;
        const float tot = src->total;

        if (!isfinite(nx) || !isfinite(ny) || !isfinite(vx) || !isfinite(vy) ||
            !isfinite(maj) || !isfinite(minA) || !isfinite(ang) || !isfinite(tot)) {
            memset(outFrame, 0, sizeof(*outFrame));
            return false;
        }
        if (nx < -0.5f || nx > 1.5f || ny < -0.5f || ny > 1.5f) {
            memset(outFrame, 0, sizeof(*outFrame));
            return false;
        }
        if (maj < 0.0f || maj > 500.0f || minA < 0.0f || minA > 500.0f) {
            memset(outFrame, 0, sizeof(*outFrame));
            return false;
        }
        if (fabsf(vx) > 1000.0f || fabsf(vy) > 1000.0f || tot < -10.0f || tot > 10000.0f) {
            memset(outFrame, 0, sizeof(*outFrame));
            return false;
        }

        ATTouchSample *dst = &outFrame->touches[i];
        dst->identifier = src->pathIndex;
        dst->state = src->state;
        dst->normX = nx;
        dst->normY = ny;
        dst->velX = vx;
        dst->velY = vy;
        dst->majorAxis = maj;
        dst->minorAxis = minA;
        dst->angle = ang;
        dst->totalPressure = tot;
    }

    return true;
}

void at_bridge_set_visualizer_active(bool active) {
    atomic_store_explicit(&g_visualizer_active, active, memory_order_release);
}

void at_bridge_set_palm_filter(ATPalmFilterParams params) {
    if (!isfinite(params.maxMajorAxis) || params.maxMajorAxis < 6.0f || params.maxMajorAxis > 80.0f) {
        return;
    }
    if (!isfinite(params.maxMinorAxis) || params.maxMinorAxis < 4.0f || params.maxMinorAxis > 60.0f) {
        return;
    }
    if (!isfinite(params.edgeExclusionWidth) || params.edgeExclusionWidth < 0.0f || params.edgeExclusionWidth > 0.25f) {
        return;
    }
    atomic_store_explicit(&g_palm_max_major_bits, float_to_bits(params.maxMajorAxis), memory_order_release);
    atomic_store_explicit(&g_palm_max_minor_bits, float_to_bits(params.maxMinorAxis), memory_order_release);
    atomic_store_explicit(&g_palm_edge_width_bits, float_to_bits(params.edgeExclusionWidth), memory_order_release);
    atomic_store_explicit(&g_palm_enabled, params.enabled, memory_order_release);
}

bool at_bridge_is_palm_sample(const ATTouchSample *sample, bool isMagicMouse) {
    if (!sample) {
        return false;
    }
    if (!atomic_load_explicit(&g_palm_enabled, memory_order_acquire)) {
        return false;
    }
    float maxMajor = bits_to_float(atomic_load_explicit(&g_palm_max_major_bits, memory_order_acquire));
    float maxMinor = bits_to_float(atomic_load_explicit(&g_palm_max_minor_bits, memory_order_acquire));
    float edgeW = bits_to_float(atomic_load_explicit(&g_palm_edge_width_bits, memory_order_acquire));

    if (sample->majorAxis > maxMajor || sample->minorAxis > maxMinor) {
        return true;
    }
    if (!isMagicMouse && edgeW > 0.0f) {
        bool inSideEdge = (sample->normX < edgeW) || (sample->normX > (1.0f - edgeW));
        bool inLowerZone = (sample->normY < 0.48f);
        bool wideEdgeTouch = (sample->majorAxis > (maxMajor * 0.62f));
        if (inSideEdge && inLowerZone && wideEdgeTouch) {
            return true;
        }
    }
    return false;
}

// Hot-path callback invoked on MultitouchSupport's HID thread.
// Zero heap allocations and zero logging; the only lock is the short, uncontended seqlock writer
// section that serializes snapshot updates between devices. The touch pointer never escapes.
static int mt_contact_callback(
    MTDeviceRef device,
    const ATMTTouch *touches,
    int count,
    double timestamp,
    int frameNumber
) {
    // seq_cst pairs with stop_devices_locked(): either this callback observes the non-Running
    // status and exits, or the shutdown drain observes this in-flight increment and waits for it.
    // (release/acquire alone would allow both sides to miss each other: a StoreLoad reorder.)
    atomic_fetch_add_explicit(&g_in_flight_callbacks, 1, memory_order_seq_cst);
    if (atomic_load_explicit(&g_status, memory_order_seq_cst) != ATBridgeStatusRunning) {
        atomic_fetch_sub_explicit(&g_in_flight_callbacks, 1, memory_order_acq_rel);
        return 0;
    }

    ATDeviceInfo matchedInfo = {0};
    int32_t matchedSlot = -1;
    int32_t slotCount = atomic_load_explicit(&g_slot_count, memory_order_acquire);
    if (slotCount > AT_MAX_DEVICES) {
        slotCount = AT_MAX_DEVICES;
    }
    for (int32_t i = 0; i < slotCount; i++) {
        if (g_slots[i].deviceRef == device) {
            matchedInfo = g_slots[i].info;
            matchedSlot = i;
            break;
        }
    }
    if (matchedSlot < 0) {
        // Ignore stray callbacks from unregistered devices
        atomic_fetch_sub_explicit(&g_in_flight_callbacks, 1, memory_order_acq_rel);
        return 0;
    }

    ATRawFrame frame;
    bool valid = at_bridge_validate_and_convert(
        touches,
        (int32_t)count,
        &matchedInfo,
        timestamp,
        (int32_t)frameNumber,
        &frame
    );

    if (!valid) {
        int32_t streak = atomic_fetch_add_explicit(&g_consecutive_invalid_frames, 1, memory_order_acq_rel) + 1;
        if (streak >= AT_SANITY_TRIP_THRESHOLD) {
            int32_t expected = ATBridgeStatusRunning;
            if (atomic_compare_exchange_strong_explicit(
                    &g_status, &expected, ATBridgeStatusSanityTripped,
                    memory_order_acq_rel, memory_order_acquire)) {
                ATStatusHandler sh = atomic_load_explicit(&g_status_handler, memory_order_acquire);
                void *ctx = atomic_load_explicit(&g_handler_context, memory_order_acquire);
                if (sh) {
                    sh(ATBridgeStatusSanityTripped, ctx);
                }
            }
        }
        atomic_fetch_sub_explicit(&g_in_flight_callbacks, 1, memory_order_acq_rel);
        return 0;
    }

    atomic_store_explicit(&g_consecutive_invalid_frames, 0, memory_order_release);

    // Update lock-free atomic finger snapshot for ClickTap (excluding resting palms!)
    bool isMouse = g_slots[matchedSlot].isMagicMouse;
    int32_t activeCount = 0;
    float sumX = 0.0f;
    float sumY = 0.0f;
    for (int32_t i = 0; i < frame.count; i++) {
        int32_t st = frame.touches[i].state;
        if (st == ATTouchStateMakeTouch || st == ATTouchStateTouching) {
            if (at_bridge_is_palm_sample(&frame.touches[i], isMouse)) {
                continue;
            }
            activeCount++;
            sumX += frame.touches[i].normX;
            sumY += frame.touches[i].normY;
        }
    }
    float cx = activeCount > 0 ? (sumX / (float)activeCount) : 0.5f;
    float cy = activeCount > 0 ? (sumY / (float)activeCount) : 0.5f;

    // Update per-slot active finger count & centroid so multiple connected trackpads/mice never overwrite each other
    uint32_t cxBits = float_to_bits(cx);
    uint32_t cyBits = float_to_bits(cy);
    atomic_store_explicit(&g_slots[matchedSlot].centroidXBits, cxBits, memory_order_release);
    atomic_store_explicit(&g_slots[matchedSlot].centroidYBits, cyBits, memory_order_release);
    atomic_store_explicit(&g_slots[matchedSlot].activeFingers, activeCount, memory_order_release);

    int32_t maxTrackpad = 0;
    int32_t maxMouse = 0;
    uint64_t tpDeviceID = 0;
    uint64_t mmDeviceID = 0;
    uint32_t tpXBits = 0x3F000000u;
    uint32_t tpYBits = 0x3F000000u;
    uint32_t mmXBits = 0x3F000000u;
    uint32_t mmYBits = 0x3F000000u;

    for (int32_t i = 0; i < slotCount; i++) {
        int32_t c = atomic_load_explicit(&g_slots[i].activeFingers, memory_order_acquire);
        if (g_slots[i].isMagicMouse) {
            if (c > maxMouse) {
                maxMouse = c;
                mmDeviceID = g_slots[i].info.deviceID;
                mmXBits = atomic_load_explicit(&g_slots[i].centroidXBits, memory_order_acquire);
                mmYBits = atomic_load_explicit(&g_slots[i].centroidYBits, memory_order_acquire);
            }
        } else {
            if (c > maxTrackpad) {
                maxTrackpad = c;
                tpDeviceID = g_slots[i].info.deviceID;
                tpXBits = atomic_load_explicit(&g_slots[i].centroidXBits, memory_order_acquire);
                tpYBits = atomic_load_explicit(&g_slots[i].centroidYBits, memory_order_acquire);
            }
        }
    }

    // Serialized seqlock write section (odd = write in progress, even = stable)
    os_unfair_lock_lock(&g_snapshot_write_lock);
    uint32_t seq = atomic_load_explicit(&g_snapshot_seq, memory_order_relaxed);
    atomic_store_explicit(&g_snapshot_seq, seq + 1u, memory_order_release);
    atomic_thread_fence(memory_order_seq_cst);
    atomic_store_explicit(&g_atomic_active_fingers, activeCount, memory_order_relaxed);
    atomic_store_explicit(&g_atomic_mouse_fingers, maxMouse, memory_order_relaxed);
    atomic_store_explicit(&g_atomic_trackpad_fingers, maxTrackpad, memory_order_relaxed);
    atomic_store_explicit(&g_atomic_last_device_id, matchedInfo.deviceID, memory_order_relaxed);
    atomic_store_explicit(&g_atomic_trackpad_device_id, tpDeviceID, memory_order_relaxed);
    atomic_store_explicit(&g_atomic_mouse_device_id, mmDeviceID, memory_order_relaxed);
    atomic_store_explicit(&g_atomic_last_family_id, matchedInfo.familyID, memory_order_relaxed);
    atomic_store_explicit(&g_atomic_last_is_built_in, matchedInfo.isBuiltIn, memory_order_relaxed);
    atomic_store_explicit(&g_atomic_last_is_magic_mouse, isMouse, memory_order_relaxed);
    atomic_store_explicit(&g_atomic_last_centroid_x_bits, cxBits, memory_order_relaxed);
    atomic_store_explicit(&g_atomic_last_centroid_y_bits, cyBits, memory_order_relaxed);
    atomic_store_explicit(&g_atomic_tp_centroid_x_bits, tpXBits, memory_order_relaxed);
    atomic_store_explicit(&g_atomic_tp_centroid_y_bits, tpYBits, memory_order_relaxed);
    atomic_store_explicit(&g_atomic_mm_centroid_x_bits, mmXBits, memory_order_relaxed);
    atomic_store_explicit(&g_atomic_mm_centroid_y_bits, mmYBits, memory_order_relaxed);
    atomic_store_explicit(&g_snapshot_seq, seq + 2u, memory_order_release);
    os_unfair_lock_unlock(&g_snapshot_write_lock);

    // Suppress redundant consecutive empty frames at the C boundary when Visualizer is closed
    // (always forwards the first empty frame so finger-lift taps recognize with 0ms delay).
    bool isEmptyFrame = (frame.count == 0);
    bool wasEmptyFrame = atomic_exchange_explicit(&g_slots[matchedSlot].lastFrameEmpty, isEmptyFrame, memory_order_acq_rel);
    bool visOpen = atomic_load_explicit(&g_visualizer_active, memory_order_acquire);

    if (!(isEmptyFrame && wasEmptyFrame && !visOpen)) {
        ATFrameHandler fh = atomic_load_explicit(&g_frame_handler, memory_order_acquire);
        void *ctx = atomic_load_explicit(&g_handler_context, memory_order_acquire);
        if (fh) {
            fh(&frame, ctx);
        }
    }

    atomic_fetch_sub_explicit(&g_in_flight_callbacks, 1, memory_order_acq_rel);
    return 0;
}

static void stop_devices_locked(void) {
    // Transition status away from Running FIRST so new/concurrent callbacks exit immediately.
    // seq_cst: see the matching comment in mt_contact_callback().
    atomic_store_explicit(&g_status, ATBridgeStatusIdle, memory_order_seq_cst);

    int32_t currentCount = atomic_load_explicit(&g_slot_count, memory_order_acquire);
    if (currentCount > AT_MAX_DEVICES) {
        currentCount = AT_MAX_DEVICES;
    }

    // Strict shutdown sequence: Unregister -> Stop -> Drain In-Flight -> Release
    if (g_mt.loaded) {
        for (int32_t i = 0; i < currentCount; i++) {
            MTDeviceRef dev = g_slots[i].deviceRef;
            if (dev) {
                g_mt.unregisterCallback(dev, mt_contact_callback);
                g_mt.stop(dev);
            }
        }
    }

    // Unconditionally drain all in-flight HID callbacks before mutating g_slots or releasing devices
    int spin = 0;
    while (atomic_load_explicit(&g_in_flight_callbacks, memory_order_seq_cst) > 0) {
        if (spin < 2000) {
            sched_yield();
            spin++;
        } else {
            usleep(200);
        }
    }

    if (g_mt.loaded) {
        for (int32_t i = 0; i < currentCount; i++) {
            MTDeviceRef dev = g_slots[i].deviceRef;
            if (dev) {
                g_mt.release(dev);
            }
        }
    }

    atomic_store_explicit(&g_slot_count, 0, memory_order_release);
    memset(g_slots, 0, sizeof(g_slots));
    os_unfair_lock_lock(&g_snapshot_write_lock);
    uint32_t seq = atomic_load_explicit(&g_snapshot_seq, memory_order_relaxed);
    atomic_store_explicit(&g_snapshot_seq, seq + 1u, memory_order_release);
    atomic_thread_fence(memory_order_seq_cst);
    atomic_store_explicit(&g_atomic_active_fingers, 0, memory_order_relaxed);
    atomic_store_explicit(&g_atomic_trackpad_fingers, 0, memory_order_relaxed);
    atomic_store_explicit(&g_atomic_mouse_fingers, 0, memory_order_relaxed);
    atomic_store_explicit(&g_atomic_trackpad_device_id, 0, memory_order_relaxed);
    atomic_store_explicit(&g_atomic_mouse_device_id, 0, memory_order_relaxed);
    atomic_store_explicit(&g_atomic_tp_centroid_x_bits, 0x3F000000u, memory_order_relaxed);
    atomic_store_explicit(&g_atomic_tp_centroid_y_bits, 0x3F000000u, memory_order_relaxed);
    atomic_store_explicit(&g_atomic_mm_centroid_x_bits, 0x3F000000u, memory_order_relaxed);
    atomic_store_explicit(&g_atomic_mm_centroid_y_bits, 0x3F000000u, memory_order_relaxed);
    atomic_store_explicit(&g_snapshot_seq, seq + 2u, memory_order_release);
    os_unfair_lock_unlock(&g_snapshot_write_lock);
    atomic_store_explicit(&g_consecutive_invalid_frames, 0, memory_order_release);
}

static ATBridgeStatus start_devices_locked(void) {
    if (!load_mt_symbols_locked()) {
        return (ATBridgeStatus)atomic_load_explicit(&g_status, memory_order_acquire);
    }

    CFArrayRef deviceList = g_mt.createList();
    if (!deviceList) {
        atomic_store_explicit(&g_status, ATBridgeStatusNoDevices, memory_order_release);
        return ATBridgeStatusNoDevices;
    }
    if (CFGetTypeID(deviceList) != CFArrayGetTypeID()) {
        CFRelease(deviceList);
        atomic_store_explicit(&g_status, ATBridgeStatusSanityTripped, memory_order_release);
        return ATBridgeStatusSanityTripped;
    }

    CFIndex count = CFArrayGetCount(deviceList);
    if (count <= 0) {
        CFRelease(deviceList);
        atomic_store_explicit(&g_status, ATBridgeStatusNoDevices, memory_order_release);
        return ATBridgeStatusNoDevices;
    }

    int32_t attached = 0;
    for (CFIndex i = 0; i < count && attached < AT_MAX_DEVICES; i++) {
        MTDeviceRef dev = (MTDeviceRef)CFArrayGetValueAtIndex(deviceList, i);
        if (!dev) {
            continue;
        }
        // Retain each device independently so we own it safely across CFRelease(deviceList)
        CFRetain(dev);

        ATDeviceInfo info = {0};
        if (g_mt.getDeviceID) {
            uint64_t did = 0;
            if (g_mt.getDeviceID(dev, &did) == 0) {
                info.deviceID = did;
            }
        }
        if (g_mt.getFamilyID) {
            int32_t fid = 0;
            if (g_mt.getFamilyID(dev, &fid) == 0) {
                info.familyID = fid;
            }
        }
        if (g_mt.getSurfaceDimensions) {
            int32_t w = 0, h = 0;
            if (g_mt.getSurfaceDimensions(dev, &w, &h) == 0) {
                info.surfaceWidth = w;
                info.surfaceHeight = h;
            }
        }
        if (g_mt.isBuiltIn) {
            info.isBuiltIn = g_mt.isBuiltIn(dev);
        }

        g_slots[attached].deviceRef = dev;
        g_slots[attached].info = info;
        g_slots[attached].isMagicMouse = classify_is_magic_mouse(&info);
        atomic_store_explicit(&g_slots[attached].activeFingers, 0, memory_order_relaxed);
        atomic_store_explicit(&g_slots[attached].centroidXBits, 0x3F000000u, memory_order_relaxed);
        atomic_store_explicit(&g_slots[attached].centroidYBits, 0x3F000000u, memory_order_relaxed);
        atomic_store_explicit(&g_slots[attached].lastFrameEmpty, true, memory_order_relaxed);
        attached++;
    }

    CFRelease(deviceList);

    if (attached == 0) {
        atomic_store_explicit(&g_status, ATBridgeStatusNoDevices, memory_order_release);
        return ATBridgeStatusNoDevices;
    }

    // Publish slot count BEFORE registering callbacks so HID thread reads valid slots.
    atomic_store_explicit(&g_slot_count, attached, memory_order_release);
    atomic_store_explicit(&g_consecutive_invalid_frames, 0, memory_order_release);
    atomic_store_explicit(&g_status, ATBridgeStatusRunning, memory_order_release);

    for (int32_t i = 0; i < attached; i++) {
        g_mt.registerCallback(g_slots[i].deviceRef, mt_contact_callback);
        g_mt.start(g_slots[i].deviceRef, 0);
    }

    return ATBridgeStatusRunning;
}

ATBridgeStatus at_bridge_start(
    ATFrameHandler frameHandler,
    ATStatusHandler statusHandler,
    void *context
) {
    os_unfair_lock_lock(&g_lifecycle_lock);
    stop_devices_locked();
    atomic_store_explicit(&g_frame_handler, frameHandler, memory_order_release);
    atomic_store_explicit(&g_status_handler, statusHandler, memory_order_release);
    atomic_store_explicit(&g_handler_context, context, memory_order_release);
    ATBridgeStatus st = start_devices_locked();
    os_unfair_lock_unlock(&g_lifecycle_lock);
    return st;
}

void at_bridge_stop(void) {
    os_unfair_lock_lock(&g_lifecycle_lock);
    atomic_store_explicit(&g_status, ATBridgeStatusIdle, memory_order_release);
    stop_devices_locked();
    atomic_store_explicit(&g_frame_handler, NULL, memory_order_release);
    atomic_store_explicit(&g_status_handler, NULL, memory_order_release);
    atomic_store_explicit(&g_handler_context, NULL, memory_order_release);
    os_unfair_lock_unlock(&g_lifecycle_lock);
}

void at_bridge_suspend(void) {
    os_unfair_lock_lock(&g_lifecycle_lock);
    atomic_store_explicit(&g_status, ATBridgeStatusIdle, memory_order_release);
    stop_devices_locked();
    os_unfair_lock_unlock(&g_lifecycle_lock);
}

ATBridgeStatus at_bridge_reload(void) {
    os_unfair_lock_lock(&g_lifecycle_lock);
    atomic_store_explicit(&g_status, ATBridgeStatusIdle, memory_order_release);
    stop_devices_locked();
    ATBridgeStatus st = start_devices_locked();
    os_unfair_lock_unlock(&g_lifecycle_lock);
    return st;
}

ATBridgeStatus at_bridge_get_status(void) {
    return (ATBridgeStatus)atomic_load_explicit(&g_status, memory_order_acquire);
}

int32_t at_bridge_copy_devices(ATDeviceInfo *outDevices, int32_t maxCount) {
    if (!outDevices || maxCount <= 0) {
        return 0;
    }
    os_unfair_lock_lock(&g_lifecycle_lock);
    int32_t n = atomic_load_explicit(&g_slot_count, memory_order_acquire);
    if (n > maxCount) {
        n = maxCount;
    }
    for (int32_t i = 0; i < n; i++) {
        outDevices[i] = g_slots[i].info;
    }
    os_unfair_lock_unlock(&g_lifecycle_lock);
    return n;
}

ATAtomicTouchSnapshot at_bridge_get_atomic_snapshot(void) {
    ATAtomicTouchSnapshot snap = {0};
    for (int attempt = 0; attempt < 32; attempt++) {
        uint32_t seq1 = atomic_load_explicit(&g_snapshot_seq, memory_order_acquire);
        if ((seq1 & 1u) != 0u) {
            sched_yield();
            continue;
        }
        snap.activeFingers = atomic_load_explicit(&g_atomic_active_fingers, memory_order_relaxed);
        snap.trackpadActiveFingers = atomic_load_explicit(&g_atomic_trackpad_fingers, memory_order_relaxed);
        snap.magicMouseActiveFingers = atomic_load_explicit(&g_atomic_mouse_fingers, memory_order_relaxed);
        snap.lastDeviceID = atomic_load_explicit(&g_atomic_last_device_id, memory_order_relaxed);
        snap.trackpadLastDeviceID = atomic_load_explicit(&g_atomic_trackpad_device_id, memory_order_relaxed);
        snap.magicMouseLastDeviceID = atomic_load_explicit(&g_atomic_mouse_device_id, memory_order_relaxed);
        snap.lastFamilyID = atomic_load_explicit(&g_atomic_last_family_id, memory_order_relaxed);
        snap.lastIsBuiltIn = atomic_load_explicit(&g_atomic_last_is_built_in, memory_order_relaxed);
        snap.lastIsMagicMouse = atomic_load_explicit(&g_atomic_last_is_magic_mouse, memory_order_relaxed);
        snap.lastCentroidX = bits_to_float(atomic_load_explicit(&g_atomic_last_centroid_x_bits, memory_order_relaxed));
        snap.lastCentroidY = bits_to_float(atomic_load_explicit(&g_atomic_last_centroid_y_bits, memory_order_relaxed));
        snap.trackpadCentroidX = bits_to_float(atomic_load_explicit(&g_atomic_tp_centroid_x_bits, memory_order_relaxed));
        snap.trackpadCentroidY = bits_to_float(atomic_load_explicit(&g_atomic_tp_centroid_y_bits, memory_order_relaxed));
        snap.magicMouseCentroidX = bits_to_float(atomic_load_explicit(&g_atomic_mm_centroid_x_bits, memory_order_relaxed));
        snap.magicMouseCentroidY = bits_to_float(atomic_load_explicit(&g_atomic_mm_centroid_y_bits, memory_order_relaxed));
        atomic_thread_fence(memory_order_acquire);
        uint32_t seq2 = atomic_load_explicit(&g_snapshot_seq, memory_order_acquire);
        if (seq1 == seq2) {
            return snap;
        }
    }
    return snap;
}

void at_bridge_record_physical_click(void) {
    uint64_t nowNs = clock_gettime_nsec_np(CLOCK_UPTIME_RAW);
    if (nowNs == 0) {
        nowNs = 1;
    }
    atomic_store_explicit(&g_atomic_last_click_ns, nowNs, memory_order_release);
}

double at_bridge_seconds_since_last_click(void) {
    uint64_t lastNs = atomic_load_explicit(&g_atomic_last_click_ns, memory_order_acquire);
    if (lastNs == 0) {
        return 1e9;
    }
    uint64_t nowNs = clock_gettime_nsec_np(CLOCK_UPTIME_RAW);
    if (nowNs <= lastNs) {
        return 0.0;
    }
    return (double)(nowNs - lastNs) / 1e9;
}

// MARK: - Optional Private CoreDockSendNotification (isolated here)

static os_unfair_lock g_coredock_lock = OS_UNFAIR_LOCK_INIT;
static bool g_coredock_probed = false;
static FnCoreDockSendNotification g_coredock_fn = NULL;

static FnCoreDockSendNotification resolve_coredock_fn(void) {
    os_unfair_lock_lock(&g_coredock_lock);
    if (!g_coredock_probed) {
        g_coredock_probed = true;
        void *handle = dlopen(kApplicationServicesPath, RTLD_NOW | RTLD_LOCAL);
        if (handle) {
            g_coredock_fn = (FnCoreDockSendNotification)dlsym(handle, "CoreDockSendNotification");
            if (!g_coredock_fn) {
                dlclose(handle);
            }
        }
    }
    FnCoreDockSendNotification fn = g_coredock_fn;
    os_unfair_lock_unlock(&g_coredock_lock);
    return fn;
}

bool at_coredock_is_available(void) {
    return resolve_coredock_fn() != NULL;
}

bool at_coredock_send_notification(const char *notificationName) {
    if (!notificationName || notificationName[0] == '\0') {
        return false;
    }
    // Allowlist strictly the 4 supported Dock notifications
    if (strcmp(notificationName, "com.apple.expose.awake") != 0 &&
        strcmp(notificationName, "com.apple.expose.front.awake") != 0 &&
        strcmp(notificationName, "com.apple.showdesktop.awake") != 0 &&
        strcmp(notificationName, "com.apple.launchpad.toggle") != 0) {
        return false;
    }
    FnCoreDockSendNotification fn = resolve_coredock_fn();
    if (!fn) {
        return false;
    }
    CFStringRef cfName = CFStringCreateWithCString(kCFAllocatorDefault, notificationName, kCFStringEncodingUTF8);
    if (!cfName) {
        return false;
    }
    fn(cfName, NULL);
    CFRelease(cfName);
    return true;
}
