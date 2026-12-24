import Carbon.HIToolbox
import Foundation
#if canImport(NotchPadCore)
import NotchPadCore
#endif

/// Carbon `RegisterEventHotKey` wrapper: works without Accessibility permission and swallows the key event.
@MainActor
final class GlobalHotKey {
    private static let signature: OSType = 0x4E504144 // 'NPAD'
    private static let hotKeyID: UInt32 = 1

    var onTrigger: (@MainActor () -> Void)?

    private var activeShortcut: HotKeyShortcut?
    private var suspended = false
    nonisolated(unsafe) private var hotKeyRef: EventHotKeyRef?
    nonisolated(unsafe) private var handlerRef: EventHandlerRef?

    init() {
        installHandler()
    }

    deinit {
        if let hotKeyRef {
            UnregisterEventHotKey(hotKeyRef)
        }
        if let handlerRef {
            RemoveEventHandler(handlerRef)
        }
    }

    @discardableResult
    func apply(_ shortcut: HotKeyShortcut?) -> Bool {
        activeShortcut = shortcut
        unregister()
        guard !suspended, let shortcut else { return true }
        return register(shortcut)
    }

    @discardableResult
    func setSuspended(_ suspended: Bool) -> Bool {
        self.suspended = suspended
        if suspended {
            unregister()
            return true
        }
        guard let activeShortcut else { return true }
        return register(activeShortcut)
    }

    private func installHandler() {
        var eventSpec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let userData = Unmanaged.passUnretained(self).toOpaque()
        let callback: EventHandlerUPP = { _, event, userData in
            guard let event, let userData else { return noErr }
            var pressedID = EventHotKeyID()
            let status = GetEventParameter(
                event,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &pressedID
            )
            guard status == noErr,
                  pressedID.signature == GlobalHotKey.signature,
                  pressedID.id == GlobalHotKey.hotKeyID
            else {
                return noErr
            }
            let owner = Unmanaged<GlobalHotKey>.fromOpaque(userData).takeUnretainedValue()
            Task { @MainActor [weak owner] in
                owner?.onTrigger?()
            }
            return noErr
        }
        var installedRef: EventHandlerRef?
        let status = InstallEventHandler(
            GetApplicationEventTarget(),
            callback,
            1,
            &eventSpec,
            userData,
            &installedRef
        )
        if status == noErr {
            handlerRef = installedRef
        }
    }

    private func register(_ shortcut: HotKeyShortcut) -> Bool {
        guard shortcut.isValidGlobalHotKey else { return false }
        let id = EventHotKeyID(signature: Self.signature, id: Self.hotKeyID)
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(
            shortcut.keyCode,
            carbonModifiers(shortcut.modifiers),
            id,
            GetApplicationEventTarget(),
            0,
            &ref
        )
        if status == noErr {
            hotKeyRef = ref
            return true
        }
        hotKeyRef = nil
        return false
    }

    private func unregister() {
        if let hotKeyRef {
            UnregisterEventHotKey(hotKeyRef)
            self.hotKeyRef = nil
        }
    }

    private func carbonModifiers(_ mods: HotKeyShortcut.Modifiers) -> UInt32 {
        var result: UInt32 = 0
        if mods.contains(.command) { result |= UInt32(cmdKey) }
        if mods.contains(.option) { result |= UInt32(optionKey) }
        if mods.contains(.control) { result |= UInt32(controlKey) }
        if mods.contains(.shift) { result |= UInt32(shiftKey) }
        return result
    }
}
