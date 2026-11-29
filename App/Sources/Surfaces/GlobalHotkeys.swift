import AppKit
import Carbon

/// Global hotkeys via Carbon RegisterEventHotKey — no Accessibility
/// permission needed. ⌥⇧M / ⌥⇧W / ⌥⇧D toggle the lyric surfaces,
/// ⌥⇧L toggles the desktop panel lock; unregistered on terminate.
@MainActor
final class GlobalHotkeys {
    private var refs: [EventHotKeyRef?] = []
    private var handler: EventHandlerRef?
    private var onPress: (@MainActor (Slot) -> Void)?
    private let signature: OSType = 0x4A4C5934  // 'JLY4'

    enum Slot: UInt32 {
        case menuBar = 1, desktop, island, desktopLock
    }

    /// `onPress` gets the slot that fired (called on the main actor).
    /// Stored on self — the Carbon callback is a C function pointer
    /// and cannot capture context.
    func register(onPress: @escaping @MainActor (Slot) -> Void) {
        self.onPress = onPress
        var spec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(),
            { _, ev, userData in
                guard let userData, let ev else { return noErr }
                var hk = EventHotKeyID()
                GetEventParameter(ev,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID), nil,
                    MemoryLayout<EventHotKeyID>.size, nil, &hk)
                let me = Unmanaged<GlobalHotkeys>
                    .fromOpaque(userData).takeUnretainedValue()
                MainActor.assumeIsolated {
                    if let s = Slot(rawValue: hk.id) {
                        me.onPress?(s)
                    }
                }
                return noErr
            }, 1, &spec,
            Unmanaged.passUnretained(self).toOpaque(), &handler)

        bind(.menuBar, keyCode: UInt32(kVK_ANSI_M))
        bind(.desktop, keyCode: UInt32(kVK_ANSI_W))
        bind(.island, keyCode: UInt32(kVK_ANSI_D))
        bind(.desktopLock, keyCode: UInt32(kVK_ANSI_L))
    }

    private func bind(_ slot: Slot, keyCode: UInt32) {
        let id = EventHotKeyID(signature: signature,
                               id: slot.rawValue)
        var ref: EventHotKeyRef?
        RegisterEventHotKey(keyCode,
            UInt32(optionKey | shiftKey), id,
            GetApplicationEventTarget(), 0, &ref)
        refs.append(ref)
    }

    func unregister() {
        for r in refs { if let r { UnregisterEventHotKey(r) } }
        refs.removeAll()
        if let h = handler { RemoveEventHandler(h); handler = nil }
    }
}
