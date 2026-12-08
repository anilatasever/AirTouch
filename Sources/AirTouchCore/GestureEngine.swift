import Foundation

public struct TwoFingerRecognitionOptions: Sendable, Equatable {
    public var allowTap: Bool
    public var allowSwipe: Bool
    public var allowHold: Bool

    public static let allEnabled = TwoFingerRecognitionOptions(allowTap: true, allowSwipe: true, allowHold: true)

    public init(allowTap: Bool = true, allowSwipe: Bool = true, allowHold: Bool = true) {
        self.allowTap = allowTap
        self.allowSwipe = allowSwipe
        self.allowHold = allowHold
    }
}

/// Zero-allocation deterministic state machine recognizing Trackpad & Magic Mouse gestures.
/// Maintains isolated per-device trackers (up to 8 simultaneous physical devices keyed by `deviceID`)
/// so multiple connected trackpads (e.g., built-in + Bluetooth Magic Trackpad) never collide.
public struct GestureEngine: Sendable {
    public var sensitivity: SensitivitySettings
    public var twoFingerOptions: TwoFingerRecognitionOptions
    private var devices = FixedDeviceTrackerTable()

    public init(
        sensitivity: SensitivitySettings = .default,
        twoFingerOptions: TwoFingerRecognitionOptions = .allEnabled
    ) {
        self.sensitivity = sensitivity
        self.twoFingerOptions = twoFingerOptions
    }

    /// True if any device tracker is currently tracking touches or cooling down.
    public var hasActiveSession: Bool {
        devices.hasActiveSession
    }

    public mutating func reset() {
        devices.resetAll()
    }

    /// Called by ClickTap when a physical mouse click occurs so finger-lift afterwards never double-fires a tap.
    public mutating func notifyPhysicalClick(deviceKind: DeviceKind, deviceID: UInt64 = 0) {
        devices.markPhysicalClick(deviceKind: deviceKind, deviceID: deviceID)
    }

    public mutating func process(_ filtered: FilteredTouchFrame) -> RecognitionMatch? {
        devices.process(filtered, settings: sensitivity, twoFingerOptions: twoFingerOptions)
    }
}

private struct DeviceTrackerSlot: Sendable {
    var inUse: Bool = false
    var deviceID: UInt64 = 0
    var tracker = DeviceGestureTracker(deviceKind: .trackpad)
}

/// Fixed 8-slot inline table matching `AT_MAX_DEVICES` for zero-allocation per-device isolation.
private struct FixedDeviceTrackerTable: Sendable {
    static let capacity = 8
    private var d0 = DeviceTrackerSlot()
    private var d1 = DeviceTrackerSlot()
    private var d2 = DeviceTrackerSlot()
    private var d3 = DeviceTrackerSlot()
    private var d4 = DeviceTrackerSlot()
    private var d5 = DeviceTrackerSlot()
    private var d6 = DeviceTrackerSlot()
    private var d7 = DeviceTrackerSlot()

    var hasActiveSession: Bool {
        for i in 0..<Self.capacity where self[i].inUse {
            if !self[i].tracker.isIdle {
                return true
            }
        }
        return false
    }

    subscript(index: Int) -> DeviceTrackerSlot {
        get {
            switch index {
            case 0: return d0
            case 1: return d1
            case 2: return d2
            case 3: return d3
            case 4: return d4
            case 5: return d5
            case 6: return d6
            case 7: return d7
            default: return DeviceTrackerSlot()
            }
        }
        set {
            switch index {
            case 0: d0 = newValue
            case 1: d1 = newValue
            case 2: d2 = newValue
            case 3: d3 = newValue
            case 4: d4 = newValue
            case 5: d5 = newValue
            case 6: d6 = newValue
            case 7: d7 = newValue
            default: break
            }
        }
    }

    mutating func resetAll() {
        for i in 0..<Self.capacity where self[i].inUse {
            var slot = self[i]
            slot.tracker.reset()
            self[i] = slot
        }
    }

    mutating func markPhysicalClick(deviceKind: DeviceKind, deviceID: UInt64) {
        var matchedExact = false
        if deviceID != 0 {
            for i in 0..<Self.capacity where self[i].inUse && self[i].deviceID == deviceID {
                var slot = self[i]
                slot.tracker.markPhysicalClick()
                self[i] = slot
                matchedExact = true
            }
        }
        if !matchedExact {
            for i in 0..<Self.capacity where self[i].inUse && self[i].tracker.deviceKind == deviceKind {
                var slot = self[i]
                slot.tracker.markPhysicalClick()
                self[i] = slot
            }
        }
    }

    mutating func process(
        _ filtered: FilteredTouchFrame,
        settings: SensitivitySettings,
        twoFingerOptions: TwoFingerRecognitionOptions
    ) -> RecognitionMatch? {
        let devID = filtered.frame.deviceID
        let kind = filtered.frame.deviceKind

        // 1. Existing tracker for this exact (deviceID, deviceKind)
        for i in 0..<Self.capacity where self[i].inUse && self[i].deviceID == devID && self[i].tracker.deviceKind == kind {
            var slot = self[i]
            let match = slot.tracker.process(filtered, settings: settings, twoFingerOptions: twoFingerOptions)
            self[i] = slot
            return match
        }

        // 2. First free slot
        var targetIndex = -1
        for i in 0..<Self.capacity where !self[i].inUse {
            targetIndex = i
            break
        }

        // 3. Evict least recently active device slot if >8 devices seen over lifetime
        if targetIndex < 0 {
            targetIndex = 0
            var oldestTs = self[0].tracker.lastFrameTimestamp
            for i in 1..<Self.capacity {
                if self[i].tracker.lastFrameTimestamp < oldestTs {
                    oldestTs = self[i].tracker.lastFrameTimestamp
                    targetIndex = i
                }
            }
        }

        var slot = DeviceTrackerSlot(
            inUse: true,
            deviceID: devID,
            tracker: DeviceGestureTracker(deviceKind: kind)
        )
        let match = slot.tracker.process(filtered, settings: settings, twoFingerOptions: twoFingerOptions)
        self[targetIndex] = slot
        return match
    }
}

private struct TrackedFinger: Sendable {
    var identifier: Int32 = -1
    var startX: Float = 0
    var startY: Float = 0
    var currentX: Float = 0
    var currentY: Float = 0
    var baselineAngle: Float = 0
    var baselineRadius: Float = 0
    var startTime: Double = 0
    var maxDisplacement: Float = 0
    var active: Bool = false
    var seenThisFrame: Bool = false
}

/// Fixed 16-slot finger table for zero heap allocations on the hot path.
private struct FixedFingerTable: Sendable {
    static let capacity = 16
    private var s0 = TrackedFinger()
    private var s1 = TrackedFinger()
    private var s2 = TrackedFinger()
    private var s3 = TrackedFinger()
    private var s4 = TrackedFinger()
    private var s5 = TrackedFinger()
    private var s6 = TrackedFinger()
    private var s7 = TrackedFinger()
    private var s8 = TrackedFinger()
    private var s9 = TrackedFinger()
    private var s10 = TrackedFinger()
    private var s11 = TrackedFinger()
    private var s12 = TrackedFinger()
    private var s13 = TrackedFinger()
    private var s14 = TrackedFinger()
    private var s15 = TrackedFinger()

    subscript(index: Int) -> TrackedFinger {
        get {
            switch index {
            case 0: return s0
            case 1: return s1
            case 2: return s2
            case 3: return s3
            case 4: return s4
            case 5: return s5
            case 6: return s6
            case 7: return s7
            case 8: return s8
            case 9: return s9
            case 10: return s10
            case 11: return s11
            case 12: return s12
            case 13: return s13
            case 14: return s14
            case 15: return s15
            default: return TrackedFinger()
            }
        }
        set {
            switch index {
            case 0: s0 = newValue
            case 1: s1 = newValue
            case 2: s2 = newValue
            case 3: s3 = newValue
            case 4: s4 = newValue
            case 5: s5 = newValue
            case 6: s6 = newValue
            case 7: s7 = newValue
            case 8: s8 = newValue
            case 9: s9 = newValue
            case 10: s10 = newValue
            case 11: s11 = newValue
            case 12: s12 = newValue
            case 13: s13 = newValue
            case 14: s14 = newValue
            case 15: s15 = newValue
            default: break
            }
        }
    }

    mutating func clear() {
        for i in 0..<Self.capacity {
            self[i] = TrackedFinger()
        }
    }

    mutating func clearSeenFlags() {
        for i in 0..<Self.capacity where self[i].active {
            self[i].seenThisFrame = false
        }
    }

    func index(ofIdentifier id: Int32) -> Int? {
        for i in 0..<Self.capacity where self[i].active && self[i].identifier == id {
            return i
        }
        return nil
    }

    func firstFreeIndex() -> Int? {
        for i in 0..<Self.capacity where !self[i].active {
            return i
        }
        return nil
    }
}

private struct DeviceGestureTracker: Sendable {
    enum State: Sendable {
        case idle
        case tracking
        case cooldown(until: Double, waitingForLift: Bool)
    }

    let deviceKind: DeviceKind
    var state: State = .idle
    var table = FixedFingerTable()

    // Session metrics
    var lastFrameTimestamp: Double = 0
    var sessionStartTime: Double = 0
    var peakFingers: Int = 0
    var maxSessionDisplacement: Float = 0
    var peakCentroidX: Float = 0.5
    var peakCentroidY: Float = 0.5
    var didPhysicalClick: Bool = false
    var typingSuppressedSession: Bool = false
    var palmDroppedDuringSession: Bool = false

    // Steady-count baseline (used for Swipe, Pinch, Rotate, Hold)
    var baselineFingerCount: Int = 0
    var baselineStartTime: Double = 0
    var baselineCentroidX: Float = 0
    var baselineCentroidY: Float = 0
    var baselineSpread: Float = 0

    // TipTap tracking
    var restingCandidateCount: Int = 0
    var tipTapTapID: Int32 = -1
    var tipTapTapStartX: Float = 0
    var tipTapTapStartY: Float = 0
    var tipTapTapStartTime: Double = 0
    var tipTapMaxMove: Float = 0
    var tipTapRestingAvgX: Float = 0

    init(deviceKind: DeviceKind) {
        self.deviceKind = deviceKind
    }

    var isIdle: Bool {
        if case .idle = state { return true }
        return false
    }

    mutating func reset() {
        state = .idle
        table.clear()
        lastFrameTimestamp = 0
        resetSessionMetrics()
    }

    mutating func markPhysicalClick() {
        didPhysicalClick = true
    }

    private mutating func resetSessionMetrics() {
        sessionStartTime = 0
        peakFingers = 0
        maxSessionDisplacement = 0
        peakCentroidX = 0.5
        peakCentroidY = 0.5
        didPhysicalClick = false
        typingSuppressedSession = false
        palmDroppedDuringSession = false
        baselineFingerCount = 0
        baselineStartTime = 0
        baselineCentroidX = 0
        baselineCentroidY = 0
        baselineSpread = 0
        clearTipTap()
    }

    private mutating func clearTipTap() {
        restingCandidateCount = 0
        tipTapTapID = -1
        tipTapTapStartX = 0
        tipTapTapStartY = 0
        tipTapTapStartTime = 0
        tipTapMaxMove = 0
        tipTapRestingAvgX = 0
    }

    mutating func process(
        _ filtered: FilteredTouchFrame,
        settings: SensitivitySettings,
        twoFingerOptions: TwoFingerRecognitionOptions
    ) -> RecognitionMatch? {
        let frame = filtered.frame
        let ts = frame.timestamp
        guard ts.isFinite else {
            reset()
            return nil
        }
        let activeNow = frame.activeCount

        // Reset stale state if hardware timestamps jump backwards or stall >3s across sleep/wake
        if lastFrameTimestamp > 0 && (ts < lastFrameTimestamp || (ts - lastFrameTimestamp) > 3.0) {
            state = .idle
            table.clear()
            resetSessionMetrics()
        }
        lastFrameTimestamp = ts

        // Cooldown handling
        if case .cooldown(let until, let waitingForLift) = state {
            if activeNow == 0 {
                if ts >= until {
                    state = .idle
                    table.clear()
                    resetSessionMetrics()
                } else {
                    state = .cooldown(until: until, waitingForLift: false)
                }
                return nil
            }
            if waitingForLift || ts < until {
                return nil
            }
            state = .idle
            table.clear()
            resetSessionMetrics()
        }

        // Idle -> Tracking transition
        if case .idle = state {
            if activeNow == 0 {
                return nil
            }
            state = .tracking
            table.clear()
            resetSessionMetrics()
            sessionStartTime = ts
        }

        if filtered.isTypingSuppressed {
            typingSuppressedSession = true
        }

        // Sync active touches into fixed table
        table.clearSeenFlags()
        var newlyAddedID: Int32 = -1
        var newlyAddedCount = 0
        var newlyAddedX: Float = 0
        var newlyAddedY: Float = 0

        for i in 0..<frame.touches.count {
            let pt = frame.touches[i]
            guard pt.phase.isActive, pt.x.isFinite, pt.y.isFinite else { continue }
            if let idx = table.index(ofIdentifier: pt.identifier) {
                var slot = table[idx]
                slot.currentX = pt.x
                slot.currentY = pt.y
                let dist = hypotf(pt.x - slot.startX, pt.y - slot.startY)
                if dist > slot.maxDisplacement {
                    slot.maxDisplacement = dist
                }
                if dist > maxSessionDisplacement {
                    maxSessionDisplacement = dist
                }
                slot.seenThisFrame = true
                table[idx] = slot
            } else if let freeIdx = table.firstFreeIndex() {
                table[freeIdx] = TrackedFinger(
                    identifier: pt.identifier,
                    startX: pt.x,
                    startY: pt.y,
                    currentX: pt.x,
                    currentY: pt.y,
                    baselineAngle: 0,
                    baselineRadius: 0,
                    startTime: ts,
                    maxDisplacement: 0,
                    active: true,
                    seenThisFrame: true
                )
                newlyAddedID = pt.identifier
                newlyAddedX = pt.x
                newlyAddedY = pt.y
                newlyAddedCount += 1
            }
        }

        // Detect lifted fingers (and guard against mid-session PalmFilter drops masquerading as finger lifts!)
        var liftedTipTap = false
        for i in 0..<FixedFingerTable.capacity where table[i].active && !table[i].seenThisFrame {
            if filtered.rejectedPalmIDs.contains(table[i].identifier) {
                palmDroppedDuringSession = true
            }
            if table[i].identifier == tipTapTapID {
                liftedTipTap = true
            }
            table[i].active = false
        }

        // Compute current centroid & spread of active fingers
        var sumX: Float = 0
        var sumY: Float = 0
        var activeCount = 0
        for i in 0..<FixedFingerTable.capacity where table[i].active {
            sumX += table[i].currentX
            sumY += table[i].currentY
            activeCount += 1
        }
        let centroidX = activeCount > 0 ? sumX / Float(activeCount) : peakCentroidX
        let centroidY = activeCount > 0 ? sumY / Float(activeCount) : peakCentroidY

        var spreadSum: Float = 0
        if activeCount >= 2 {
            for i in 0..<FixedFingerTable.capacity where table[i].active {
                spreadSum += hypotf(table[i].currentX - centroidX, table[i].currentY - centroidY)
            }
        }
        let spread = activeCount >= 2 ? spreadSum / Float(activeCount) : 0

        // 1. Check TipTap completion (tapping finger lifted while 1..3 resting fingers remain down)
        if liftedTipTap && activeCount >= 1 && !didPhysicalClick && !typingSuppressedSession && !palmDroppedDuringSession {
            let tapDuration = ts - tipTapTapStartTime
            let validRestingCount: Bool = (deviceKind == .trackpad)
                ? (restingCandidateCount >= 1 && restingCandidateCount <= 3)
                : (restingCandidateCount == 1)

            // Re-verify resting fingers remained still (prevents mini 2-finger scroll from false-triggering TipTap)
            var restingStillSteady = true
            for i in 0..<FixedFingerTable.capacity where table[i].active {
                if table[i].maxDisplacement > settings.tapMaxMovement * 1.3 {
                    restingStillSteady = false
                    break
                }
            }

            if validRestingCount &&
                restingStillSteady &&
                activeCount == restingCandidateCount &&
                tapDuration >= 0.01 &&
                tapDuration <= settings.tipTapMaxDuration &&
                tipTapMaxMove <= settings.tapMaxMovement * 1.6 &&
                abs(tipTapTapStartX - tipTapRestingAvgX) >= 0.04 {
                let side: TipTapSide = tipTapTapStartX < tipTapRestingAvgX ? .left : .right
                let trigger: GestureTrigger = (deviceKind == .trackpad)
                    ? .trackpadTipTap(restingFingers: restingCandidateCount, side: side)
                    : .magicMouseTipTap(side: side)
                enterCooldown(now: ts, duration: settings.cooldownDuration, waitingForLift: true)
                return RecognitionMatch(primary: trigger, recognitionTimestamp: ts)
            }
            clearTipTap()
        }

        // Update active TipTap candidate movement or detect TipTap onset
        if tipTapTapID != -1 {
            if let idx = table.index(ofIdentifier: tipTapTapID) {
                let move = hypotf(table[idx].currentX - tipTapTapStartX, table[idx].currentY - tipTapTapStartY)
                if move > tipTapMaxMove { tipTapMaxMove = move }
                if (ts - tipTapTapStartTime) > settings.tipTapMaxDuration || move > settings.tapMaxMovement * 1.6 {
                    clearTipTap()
                }
            }
        } else if newlyAddedCount == 1 {
            // Check if 1..3 other fingers have been steadily resting >= 75ms before this new finger landed
            var steadyCount = 0
            var steadySumX: Float = 0
            for i in 0..<FixedFingerTable.capacity where table[i].active && table[i].identifier != newlyAddedID {
                let held = ts - table[i].startTime
                if held >= 0.075 && table[i].maxDisplacement <= settings.tapMaxMovement * 1.3 {
                    steadyCount += 1
                    steadySumX += table[i].currentX
                }
            }
            let maxAllowedResting = deviceKind == .trackpad ? 3 : 1
            if steadyCount >= 1 && steadyCount <= maxAllowedResting && activeCount == steadyCount + 1 {
                let avgX = steadySumX / Float(steadyCount)
                if abs(newlyAddedX - avgX) >= 0.04 {
                    restingCandidateCount = steadyCount
                    tipTapTapID = newlyAddedID
                    tipTapTapStartX = newlyAddedX
                    tipTapTapStartY = newlyAddedY
                    tipTapTapStartTime = ts
                    tipTapMaxMove = 0
                    tipTapRestingAvgX = avgX
                }
            }
        }

        // 2. All fingers lifted -> evaluate Tap / Corner Tap / Middle Tap
        if activeCount == 0 {
            let duration = ts - sessionStartTime
            let result = evaluateTapOnLift(
                duration: duration,
                timestamp: ts,
                settings: settings,
                allowTwoFingerTap: twoFingerOptions.allowTap
            )
            if result != nil {
                enterCooldown(now: ts, duration: settings.cooldownDuration * 0.65, waitingForLift: false)
            } else {
                state = .idle
                table.clear()
                resetSessionMetrics()
            }
            return result
        }

        // Update peak finger metrics
        if activeCount > peakFingers {
            peakFingers = activeCount
            peakCentroidX = centroidX
            peakCentroidY = centroidY
        } else if activeCount == peakFingers {
            peakCentroidX = centroidX
            peakCentroidY = centroidY
        }

        // Update steady-finger baseline when count changes (including per-finger baseline angles for Rotate)
        if activeCount != baselineFingerCount {
            baselineFingerCount = activeCount
            baselineStartTime = ts
            baselineCentroidX = centroidX
            baselineCentroidY = centroidY
            baselineSpread = spread
            for i in 0..<FixedFingerTable.capacity where table[i].active {
                var slot = table[i]
                let rx = slot.currentX - centroidX
                let ry = slot.currentY - centroidY
                slot.baselineRadius = hypotf(rx, ry)
                slot.baselineAngle = atan2f(ry, rx)
                table[i] = slot
            }
            return nil
        }

        // 3. Evaluate Pinch / Spread (Trackpad, 2..5 fingers; 3 free, 2/4/5 unlocked only if macOS setting disabled)
        let scaleRatio: Float = baselineSpread >= 0.04 ? (spread - baselineSpread) / baselineSpread : 0
        if deviceKind == .trackpad && activeCount >= 2 && activeCount <= 5 && baselineSpread >= 0.04 {
            let deltaSpread = spread - baselineSpread
            let centroidMove = hypotf(centroidX - baselineCentroidX, centroidY - baselineCentroidY)

            if abs(scaleRatio) >= settings.pinchMinScaleDelta &&
                centroidMove < abs(deltaSpread) * 1.8 {
                let dir: PinchDirection = scaleRatio < 0 ? .in : .out
                enterCooldown(now: ts, duration: settings.cooldownDuration, waitingForLift: true)
                return RecognitionMatch(
                    primary: .trackpadPinch(fingers: activeCount, direction: dir),
                    recognitionTimestamp: ts
                )
            }
        }

        // 4. Evaluate Rotate (Trackpad, 2..4 fingers; 3 & 4 free, 2 auto-locked if macOS TrackpadRotate is enabled)
        if deviceKind == .trackpad && activeCount >= 2 && activeCount <= 4 && baselineSpread >= 0.04 {
            let centroidMove = hypotf(centroidX - baselineCentroidX, centroidY - baselineCentroidY)
            if centroidMove < baselineSpread * 0.85 && abs(scaleRatio) < settings.pinchMinScaleDelta * 1.1 {
                var angleSum: Float = 0
                var validCount = 0
                var posCount = 0
                var negCount = 0
                for i in 0..<FixedFingerTable.capacity where table[i].active {
                    let slot = table[i]
                    guard slot.baselineRadius >= 0.025 else { continue }
                    let rx = slot.currentX - centroidX
                    let ry = slot.currentY - centroidY
                    let curRadius = hypotf(rx, ry)
                    guard curRadius >= 0.025 else { continue }
                    let curAngle = atan2f(ry, rx)
                    let diff = curAngle - slot.baselineAngle
                    let wrapped = atan2f(sinf(diff), cosf(diff))
                    angleSum += wrapped
                    validCount += 1
                    if wrapped > 0.06 { posCount += 1 }
                    else if wrapped < -0.06 { negCount += 1 }
                }
                if validCount >= 2 {
                    let meanDelta = angleSum / Float(validCount)
                    let coherentCW = meanDelta <= -settings.rotateMinAngle && negCount >= 2
                    let coherentCCW = meanDelta >= settings.rotateMinAngle && posCount >= 2
                    if coherentCW || coherentCCW {
                        let dir: RotateDirection = coherentCW ? .clockwise : .counterClockwise
                        enterCooldown(now: ts, duration: settings.cooldownDuration, waitingForLift: true)
                        return RecognitionMatch(
                            primary: .trackpadRotate(fingers: activeCount, direction: dir),
                            recognitionTimestamp: ts
                        )
                    }
                }
            }
        }

        // 5. Evaluate Swipe (Trackpad 2..5 fingers; Magic Mouse 2 or 3 fingers)
        // Note: Trackpad 2-finger swipe only activates when enabled so normal 2-finger scrolling never triggers cooldown.
        let swipeEligible: Bool =
            (deviceKind == .trackpad && ((activeCount >= 3 && activeCount <= 5) || (activeCount == 2 && twoFingerOptions.allowSwipe))) ||
            (deviceKind == .magicMouse && (activeCount == 2 || activeCount == 3))
        if swipeEligible {
            let dx = centroidX - baselineCentroidX
            let dy = centroidY - baselineCentroidY
            let absX = abs(dx)
            let absY = abs(dy)

            var detectedDir: SwipeDirection?
            if absX >= settings.swipeMinDistance && absX >= absY * settings.swipeDirectionRatio {
                detectedDir = dx > 0 ? .right : .left
            } else if absY >= settings.swipeMinDistance && absY >= absX * settings.swipeDirectionRatio {
                detectedDir = dy > 0 ? .up : .down
            }

            if let dir = detectedDir {
                let trigger: GestureTrigger
                if deviceKind == .trackpad {
                    trigger = .trackpadSwipe(fingers: activeCount, direction: dir)
                } else if activeCount == 3 {
                    trigger = .magicMouseThreeFingerSwipe(direction: dir)
                } else {
                    trigger = .magicMouseSwipe(direction: dir)
                }
                enterCooldown(now: ts, duration: settings.cooldownDuration, waitingForLift: true)
                return RecognitionMatch(primary: trigger, recognitionTimestamp: ts)
            }
        }

        // 6. Evaluate Touch & Hold (Trackpad 2..5 fingers; 2F Hold only activates when enabled so TipTap/scroll never hits cooldown)
        let holdEligible = deviceKind == .trackpad &&
            ((activeCount >= 3 && activeCount <= 5) || (activeCount == 2 && twoFingerOptions.allowHold))
        if holdEligible &&
            !didPhysicalClick &&
            !typingSuppressedSession &&
            !palmDroppedDuringSession {
            let heldDuration = ts - baselineStartTime
            let centroidDrift = hypotf(centroidX - baselineCentroidX, centroidY - baselineCentroidY)
            if heldDuration >= settings.holdMinDuration &&
                maxSessionDisplacement <= settings.tapMaxMovement &&
                centroidDrift <= settings.tapMaxMovement {
                enterCooldown(now: ts, duration: settings.cooldownDuration, waitingForLift: true)
                return RecognitionMatch(
                    primary: .trackpadHold(fingers: activeCount),
                    recognitionTimestamp: ts
                )
            }
        }

        return nil
    }

    private func evaluateTapOnLift(
        duration: Double,
        timestamp: Double,
        settings: SensitivitySettings,
        allowTwoFingerTap: Bool
    ) -> RecognitionMatch? {
        guard !didPhysicalClick,
              !typingSuppressedSession,
              !palmDroppedDuringSession,
              duration >= 0.008,
              duration <= settings.tapMaxDuration,
              maxSessionDisplacement <= settings.tapMaxMovement else {
            return nil
        }

        switch deviceKind {
        case .trackpad:
            if peakFingers == 1 {
                if let corner = CornerRegion.detect(
                    x: peakCentroidX,
                    y: peakCentroidY,
                    cornerSize: settings.cornerSize
                ) {
                    return RecognitionMatch(
                        primary: .trackpadCornerTap(corner: corner, fingers: 1),
                        recognitionTimestamp: timestamp
                    )
                }
                return nil
            }
            if peakFingers == 2 {
                guard allowTwoFingerTap else { return nil }
                return RecognitionMatch(
                    primary: .trackpadTap(fingers: 2),
                    recognitionTimestamp: timestamp
                )
            }
            if peakFingers == 3 {
                if let corner = CornerRegion.detect(
                    x: peakCentroidX,
                    y: peakCentroidY,
                    cornerSize: settings.cornerSize
                ) {
                    return RecognitionMatch(
                        primary: .trackpadCornerTap(corner: corner, fingers: 3),
                        fallback: .trackpadTap(fingers: 3),
                        recognitionTimestamp: timestamp
                    )
                }
                return RecognitionMatch(
                    primary: .trackpadTap(fingers: 3),
                    recognitionTimestamp: timestamp
                )
            }
            if peakFingers == 4 || peakFingers == 5 {
                return RecognitionMatch(
                    primary: .trackpadTap(fingers: peakFingers),
                    recognitionTimestamp: timestamp
                )
            }
            return nil

        case .magicMouse:
            if peakFingers == 1 {
                let inMiddleStrip = peakCentroidX >= 0.30 && peakCentroidX <= 0.70 &&
                                    peakCentroidY >= 0.25 && peakCentroidY <= 0.78
                if inMiddleStrip {
                    return RecognitionMatch(
                        primary: .magicMouseMiddleTap,
                        fallback: .magicMouseTap(fingers: 1),
                        recognitionTimestamp: timestamp
                    )
                }
                return RecognitionMatch(
                    primary: .magicMouseTap(fingers: 1),
                    recognitionTimestamp: timestamp
                )
            }
            if peakFingers >= 2 && peakFingers <= 4 {
                return RecognitionMatch(
                    primary: .magicMouseTap(fingers: peakFingers),
                    recognitionTimestamp: timestamp
                )
            }
            return nil

        case .mouse:
            return nil
        }
    }

    private mutating func enterCooldown(now: Double, duration: Double, waitingForLift: Bool) {
        state = .cooldown(until: now + duration, waitingForLift: waitingForLift)
        clearTipTap()
    }
}
