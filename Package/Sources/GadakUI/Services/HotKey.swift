import AppKit
import Carbon.HIToolbox

/// 다른 앱을 쓰는 중에도 빠른 추가 창을 여는 단축키(⌃⌥Space). 손쉬운 사용 권한이 필요 없는 방식이다.
final class HotKey {
    static let label = "⌃⌥Space"

    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private let action: () -> Void

    /// 다른 앱이 같은 단축키를 쓰고 있으면 nil.
    init?(action: @escaping () -> Void) {
        self.action = action
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let callback: EventHandlerUPP = { _, _, context in
            guard let context else { return noErr }
            let hotKey = Unmanaged<HotKey>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { hotKey.action() }
            return noErr
        }
        guard InstallEventHandler(GetApplicationEventTarget(), callback, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler) == noErr else { return nil }
        let id = EventHotKeyID(signature: OSType(0x4744_414B), id: 1)  // 'GDAK'
        let status = RegisterEventHotKey(UInt32(kVK_Space), UInt32(controlKey | optionKey), id, GetApplicationEventTarget(), 0, &hotKey)
        guard status == noErr else {
            stop()
            return nil
        }
    }

    func stop() {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        if let handler { RemoveEventHandler(handler) }
        hotKey = nil
        handler = nil
    }
}
