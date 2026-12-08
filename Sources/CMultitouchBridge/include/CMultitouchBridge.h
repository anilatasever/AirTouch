#ifndef CMULTITOUCH_BRIDGE_H
#define CMULTITOUCH_BRIDGE_H

#include <stdbool.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

enum {
    AT_MAX_TOUCHES = 16,
    AT_MAX_DEVICES = 8,
    AT_SANITY_TRIP_THRESHOLD = 5
};

typedef enum {
    ATBridgeStatusIdle = 0,
    ATBridgeStatusRunning = 1,
    ATBridgeStatusFrameworkUnavailable = 2,
    ATBridgeStatusSymbolsMissing = 3,
    ATBridgeStatusNoDevices = 4,
    ATBridgeStatusSanityTripped = 5
} ATBridgeStatus;

typedef enum {
    ATTouchStateNotTracking  = 0,
    ATTouchStateStartInRange = 1,
    ATTouchStateHoverInRange = 2,
    ATTouchStateMakeTouch    = 3,
    ATTouchStateTouching     = 4,
    ATTouchStateBreakTouch   = 5,
    ATTouchStateLingerInRange = 6,
    ATTouchStateOutOfRange   = 7
} ATTouchState;

typedef struct {
    int32_t identifier;
    int32_t state;
    float normX;
    float normY;
    float velX;
    float velY;
    float majorAxis;
    float minorAxis;
    float angle;
    float totalPressure;
} ATTouchSample;

typedef struct {
    uint64_t deviceID;
    int32_t familyID;
    int32_t surfaceWidth;
    int32_t surfaceHeight;
    bool isBuiltIn;
    double timestamp;
    int32_t frameNumber;
    int32_t count; // Guaranteed in [0, AT_MAX_TOUCHES]
    ATTouchSample touches[AT_MAX_TOUCHES];
} ATRawFrame;

typedef struct {
    uint64_t deviceID;
    int32_t familyID;
    int32_t surfaceWidth;
    int32_t surfaceHeight;
    bool isBuiltIn;
} ATDeviceInfo;

typedef struct {
    int32_t activeFingers;
    int32_t trackpadActiveFingers;
    int32_t magicMouseActiveFingers;
    uint64_t lastDeviceID;
    uint64_t trackpadLastDeviceID;
    uint64_t magicMouseLastDeviceID;
    int32_t lastFamilyID;
    bool lastIsBuiltIn;
    bool lastIsMagicMouse;
    float lastCentroidX;
    float lastCentroidY;
    float trackpadCentroidX;
    float trackpadCentroidY;
    float magicMouseCentroidX;
    float magicMouseCentroidY;
} ATAtomicTouchSnapshot;

typedef void (*ATFrameHandler)(const ATRawFrame * _Nonnull frame, void * _Nullable context);
typedef void (*ATStatusHandler)(ATBridgeStatus status, void * _Nullable context);

/// Starts listening to all available Apple multitouch devices via dlopen/dlsym.
/// Returns the resulting ATBridgeStatus. Never crashes if private symbols are missing.
ATBridgeStatus at_bridge_start(
    ATFrameHandler _Nullable frameHandler,
    ATStatusHandler _Nullable statusHandler,
    void * _Nullable context
);

/// Stops all devices in strict Unregister -> Stop -> Release order and clears handlers.
void at_bridge_stop(void);

/// Suspends all devices in strict Unregister -> Stop -> Release order while preserving
/// registered callbacks/context so `at_bridge_reload()` can cleanly resume after sleep/wake.
void at_bridge_suspend(void);

/// Reloads the device list (e.g. after wake from sleep or Bluetooth connect/disconnect).
ATBridgeStatus at_bridge_reload(void);

/// Returns current bridge status.
ATBridgeStatus at_bridge_get_status(void);

/// Copies currently attached device metadata into outDevices (up to maxCount).
/// Returns number of devices written.
int32_t at_bridge_copy_devices(ATDeviceInfo * _Nullable outDevices, int32_t maxCount);

typedef struct {
    bool enabled;
    float maxMajorAxis;
    float maxMinorAxis;
    float edgeExclusionWidth;
} ATPalmFilterParams;

/// Lock-free atomic snapshot of palm-filtered active finger counts for ClickTap.
ATAtomicTouchSnapshot at_bridge_get_atomic_snapshot(void);

/// Updates lock-free palm rejection thresholds used for ClickTap's active finger count.
void at_bridge_set_palm_filter(ATPalmFilterParams params);

/// Toggles whether the live Touch Studio visualizer is open so consecutive empty frames
/// can be suppressed at the C boundary (zero GCD wakeups when idle).
void at_bridge_set_visualizer_active(bool active);

/// Pure helper returning true if a touch sample is rejected as a resting palm under current params.
bool at_bridge_is_palm_sample(const ATTouchSample * _Nullable sample, bool isMagicMouse);

/// Records a physical mouse click timestamp atomically (called synchronously from ClickTap).
void at_bridge_record_physical_click(void);

/// Returns elapsed seconds since the last recorded physical click (or a large positive value if none).
double at_bridge_seconds_since_last_click(void);

/// Pure validation & conversion helper exposed for boundary/fuzz testing (ASan/UBSan).
/// Validates raw C MTTouch-shaped buffer without requiring hardware.
/// Returns true if the frame passed sanity validation.
typedef struct {
    float x;
    float y;
} ATMTPoint;

typedef struct {
    ATMTPoint position;
    ATMTPoint velocity;
} ATMTVector;

typedef struct {
    int32_t frame;
    double timestamp;
    int32_t pathIndex;
    int32_t state;
    int32_t fingerID;
    int32_t handID;
    ATMTVector normalizedVector;
    float total;
    int32_t field9;
    float angle;
    float majorAxis;
    float minorAxis;
    ATMTVector absoluteVector;
    int32_t field14;
    int32_t field15;
    float zDensity;
} ATMTTouch;

bool at_bridge_validate_and_convert(
    const ATMTTouch * _Nullable rawTouches,
    int32_t rawCount,
    const ATDeviceInfo * _Nullable deviceInfo,
    double timestamp,
    int32_t frameNumber,
    ATRawFrame * _Nullable outFrame
);

/// Optional private CoreDock notification via dlsym (ApplicationServices).
/// Returns true if symbol exists and notification was dispatched, false otherwise.
bool at_coredock_send_notification(const char * _Nonnull notificationName);

/// Checks if CoreDockSendNotification symbol is available.
bool at_coredock_is_available(void);

#ifdef __cplusplus
}
#endif

#endif /* CMULTITOUCH_BRIDGE_H */
