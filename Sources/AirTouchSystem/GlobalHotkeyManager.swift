import AirTouchCore
import Carbon.HIToolbox
import Foundation

/// Safe, non-keylogging global window hotkey manager backed by Carbon `RegisterEventHotKey`.
/// Never taps regular keyboard events, never sees user typing, requires ZERO Input Monitoring permission,
/// and automatically suppresses execution during Secure Event Input or protected security apps.
@MainActor
public final class GlobalHotkeyManager {
    public typealias TriggerHandler = @MainActor (WindowAction) -> Void

    private final class CallbackBox {
        weak var owner: GlobalHotkeyManager?
        init(owner: GlobalHotkeyManager) { self.owner = owner }
    }

    private static let signature: OSType = 0x4154_5748 // 'ATWH'

    private var eventHandlerRef: EventHandlerRef?
    private var callbackBox: CallbackBox?
    private var registeredRefs: [UInt32: EventHotKeyRef] = [:]
    private var actionByHotKeyID: [UInt32: WindowAction] = [:]
    private var onTrigger: TriggerHandler?

    public init() {}

    public func configure(
        enabled: Bool,
        bindings: [WindowHotkeyBinding],
        onTrigger: @escaping TriggerHandler
    ) {
        self.onTrigger = onTrigger
        unregisterAll()

        guard enabled else {
            uninstallHandler()
            return
        }

        installHandlerIfNeeded()

        var nextID: UInt32 = 1
        for binding in bindings where binding.isEnabled && binding.isValid {
            let carbonMods = Self.carbonModifiers(from: binding.modifiers)
            guard carbonMods != 0 else { continue }
            var hotKeyRef: EventHotKeyRef?
            let hotKeyID = EventHotKeyID(signature: Self.signature, id: nextID)
            let status = RegisterEventHotKey(
                UInt32(binding.keyCode),
                carbonMods,
                hotKeyID,
                GetApplicationEventTarget(),
                0,
                &hotKeyRef
            )
            if status == noErr, let ref = hotKeyRef {
                registeredRefs[nextID] = ref
                actionByHotKeyID[nextID] = binding.action
                nextID &+= 1
            }
        }
    }

    public func stop() {
        unregisterAll()
        uninstallHandler()
        onTrigger = nil
    }

    public var activeCount: Int {
        registeredRefs.count
    }

    private func installHandlerIfNeeded() {
        guard eventHandlerRef == nil else { return }
        var eventSpec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let box = CallbackBox(owner: self)
        self.callbackBox = box
        let userData = Unmanaged.passUnretained(box).toOpaque()

        let handler: EventHandlerUPP = { _, event, userData in
            guard let event, let userData else { return noErr }
            var hkID = EventHotKeyID()
            let err = GetEventParameter(
                event,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &hkID
            )
            guard err == noErr, hkID.signature == GlobalHotkeyManager.signature else {
                return noErr
            }
            let box = Unmanaged<CallbackBox>.fromOpaque(userData).takeUnretainedValue()
            let firedID = hkID.id
            MainActor.assumeIsolated {
                box.owner?.handleHotKey(id: firedID)
            }
            return noErr
        }

        var ref: EventHandlerRef?
        let status = InstallEventHandler(
            GetApplicationEventTarget(),
            handler,
            1,
            &eventSpec,
            userData,
            &ref
        )
        if status == noErr {
            self.eventHandlerRef = ref
        }
    }

    private func handleHotKey(id: UInt32) {
        guard !SecurityContextGuard.isSecureInputActive() else { return }
        guard let action = actionByHotKeyID[id] else { return }
        onTrigger?(action)
    }

    private func unregisterAll() {
        for (_, ref) in registeredRefs {
            UnregisterEventHotKey(ref)
        }
        registeredRefs.removeAll()
        actionByHotKeyID.removeAll()
    }

    private func uninstallHandler() {
        if let ref = eventHandlerRef {
            RemoveEventHandler(ref)
            eventHandlerRef = nil
        }
        callbackBox?.owner = nil
        callbackBox = nil
    }

    private static func carbonModifiers(from modifiers: KeyModifiers) -> UInt32 {
        var out: UInt32 = 0
        if modifiers.contains(.command) { out |= UInt32(cmdKey) }
        if modifiers.contains(.option)  { out |= UInt32(optionKey) }
        if modifiers.contains(.control) { out |= UInt32(controlKey) }
        if modifiers.contains(.shift)   { out |= UInt32(shiftKey) }
        return out
    }
}
