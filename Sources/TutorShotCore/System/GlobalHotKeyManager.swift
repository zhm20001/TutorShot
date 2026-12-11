import Carbon
import Foundation

public enum GlobalHotKeyAction: UInt32, Sendable {
    case captureNow = 1      // ⌥⌘S
    case captureDelayed = 2  // ⌥⌘D
    case resizeTarget = 3    // ⌥⌘R
}

@MainActor
public final class GlobalHotKeyManager {
    private static let signature: OSType = 0x54534854 // 'TSHT'

    private var eventHandlerRef: EventHandlerRef?
    private var hotKeyRefs: [EventHotKeyRef] = []
    private var onTrigger: ((GlobalHotKeyAction) -> Void)?

    public init() {}

    public func registerDefaults(onTrigger: @escaping (GlobalHotKeyAction) -> Void) {
        unregisterAll()
        self.onTrigger = onTrigger

        var eventSpec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        let installStatus = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, eventRef, userData -> OSStatus in
                guard let userData, let eventRef else { return OSStatus(eventNotHandledErr) }
                var hotKeyID = EventHotKeyID()
                let status = GetEventParameter(
                    eventRef,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hotKeyID
                )
                guard status == noErr, let action = GlobalHotKeyAction(rawValue: hotKeyID.id) else {
                    return OSStatus(eventNotHandledErr)
                }
                let manager = Unmanaged<GlobalHotKeyManager>.fromOpaque(userData).takeUnretainedValue()
                Task { @MainActor in
                    manager.handleTrigger(action)
                }
                return noErr
            },
            1,
            &eventSpec,
            selfPtr,
            &eventHandlerRef
        )

        guard installStatus == noErr else { return }

        let modifiers = UInt32(cmdKey | optionKey)
        register(keyCode: UInt32(kVK_ANSI_S), modifiers: modifiers, action: .captureNow)
        register(keyCode: UInt32(kVK_ANSI_D), modifiers: modifiers, action: .captureDelayed)
        register(keyCode: UInt32(kVK_ANSI_R), modifiers: modifiers, action: .resizeTarget)
    }

    private func register(keyCode: UInt32, modifiers: UInt32, action: GlobalHotKeyAction) {
        let hotKeyID = EventHotKeyID(signature: Self.signature, id: action.rawValue)
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(
            keyCode,
            modifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &ref
        )
        if status == noErr, let ref {
            hotKeyRefs.append(ref)
        }
    }

    private func handleTrigger(_ action: GlobalHotKeyAction) {
        onTrigger?(action)
    }

    public func unregisterAll() {
        for ref in hotKeyRefs {
            UnregisterEventHotKey(ref)
        }
        hotKeyRefs.removeAll()
        if let handler = eventHandlerRef {
            RemoveEventHandler(handler)
            eventHandlerRef = nil
        }
    }

    deinit {
        // Explicit cleanup should happen via unregisterAll() on MainActor before app exit.
    }
}
