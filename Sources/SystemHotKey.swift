import AppKit
import Carbon.HIToolbox

/// Registers exactly one user-facing shortcut. Does not monitor or record keyboard input.
/// Create, update and destroy on the main thread. A conflicting shortcut returns false.
final class SystemHotKey {
    private var reference: EventHotKeyRef?
    private var callback: EventHandlerRef?
    private var action: (() -> Void)?
    private let token: UInt32
    private static var next: UInt32 = 10
    private static let signature: OSType = 0x504c484b
    init() {
        SystemHotKey.next &+= 1
        token = SystemHotKey.next
    }

    @discardableResult
    func register(keyCode: UInt32, modifiers: UInt32, action: @escaping () -> Void) -> Bool {
        unregister()
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let installed = InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            let receiver = Unmanaged<SystemHotKey>.fromOpaque(context).takeUnretainedValue()
            var pressed = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &pressed)
            guard status == noErr, pressed.signature == SystemHotKey.signature, pressed.id == receiver.token,
                  let block = receiver.action else { return OSStatus(eventNotHandledErr) }
            block()
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &callback)
        guard installed == noErr else { unregister(); return false }
        let id = EventHotKeyID(signature: SystemHotKey.signature, id: token)
        guard RegisterEventHotKey(keyCode, modifiers, id, GetApplicationEventTarget(), 0, &reference) == noErr else {
            unregister()
            return false
        }
        self.action = action
        return true
    }

    func unregister() {
        if let reference { UnregisterEventHotKey(reference) }
        if let callback { RemoveEventHandler(callback) }
        reference = nil
        callback = nil
        action = nil
    }
    deinit { unregister() }
}
