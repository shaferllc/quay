import AppKit
import Carbon.HIToolbox

struct KeyCombo: Equatable {
    var keyCode: UInt32
    var carbonModifiers: UInt32

    init(keyCode: UInt32, carbonModifiers: UInt32) {
        self.keyCode = keyCode
        self.carbonModifiers = carbonModifiers
    }

    init?(dict: [String: Int]) {
        guard let code = dict["keyCode"], let mods = dict["mods"] else { return nil }
        self.init(keyCode: UInt32(code), carbonModifiers: UInt32(mods))
    }

    var dict: [String: Int] { ["keyCode": Int(keyCode), "mods": Int(carbonModifiers)] }

    init?(event: NSEvent) {
        var mods: UInt32 = 0
        if event.modifierFlags.contains(.command) { mods |= UInt32(cmdKey) }
        if event.modifierFlags.contains(.option) { mods |= UInt32(optionKey) }
        if event.modifierFlags.contains(.control) { mods |= UInt32(controlKey) }
        if event.modifierFlags.contains(.shift) { mods |= UInt32(shiftKey) }
        guard mods != 0 else { return nil }   // bare keys would swallow typing
        self.init(keyCode: UInt32(event.keyCode), carbonModifiers: mods)
    }

    /// e.g. "⌃⌥⌘D"
    var display: String {
        var s = ""
        if carbonModifiers & UInt32(controlKey) != 0 { s += "⌃" }
        if carbonModifiers & UInt32(optionKey) != 0 { s += "⌥" }
        if carbonModifiers & UInt32(shiftKey) != 0 { s += "⇧" }
        if carbonModifiers & UInt32(cmdKey) != 0 { s += "⌘" }
        return s + Self.keyName(Int(keyCode))
    }

    static let cycle = KeyCombo(keyCode: UInt32(kVK_ANSI_0),
                                carbonModifiers: UInt32(controlKey | optionKey | cmdKey))

    static let defaultSwitcher = KeyCombo(
        keyCode: UInt32(kVK_Space),
        carbonModifiers: UInt32(controlKey | optionKey | cmdKey))

    /// The Switcher's combo — recordable in the window footer.
    static var switcher: KeyCombo {
        if let dict = UserDefaults.standard
            .dictionary(forKey: "switcherHotkey") as? [String: Int],
           let combo = KeyCombo(dict: dict) {
            return combo
        }
        return defaultSwitcher
    }

    /// Legacy slot (⌃⌥⌘1–9) → combo, for migrating old presets.
    static func fromLegacySlot(_ slot: Int) -> KeyCombo? {
        let codes = [1: kVK_ANSI_1, 2: kVK_ANSI_2, 3: kVK_ANSI_3,
                     4: kVK_ANSI_4, 5: kVK_ANSI_5, 6: kVK_ANSI_6,
                     7: kVK_ANSI_7, 8: kVK_ANSI_8, 9: kVK_ANSI_9]
        guard let code = codes[slot] else { return nil }
        return KeyCombo(keyCode: UInt32(code),
                        carbonModifiers: UInt32(controlKey | optionKey | cmdKey))
    }

    static func keyName(_ code: Int) -> String {
        let names: [Int: String] = [
            kVK_ANSI_A: "A", kVK_ANSI_B: "B", kVK_ANSI_C: "C", kVK_ANSI_D: "D",
            kVK_ANSI_E: "E", kVK_ANSI_F: "F", kVK_ANSI_G: "G", kVK_ANSI_H: "H",
            kVK_ANSI_I: "I", kVK_ANSI_J: "J", kVK_ANSI_K: "K", kVK_ANSI_L: "L",
            kVK_ANSI_M: "M", kVK_ANSI_N: "N", kVK_ANSI_O: "O", kVK_ANSI_P: "P",
            kVK_ANSI_Q: "Q", kVK_ANSI_R: "R", kVK_ANSI_S: "S", kVK_ANSI_T: "T",
            kVK_ANSI_U: "U", kVK_ANSI_V: "V", kVK_ANSI_W: "W", kVK_ANSI_X: "X",
            kVK_ANSI_Y: "Y", kVK_ANSI_Z: "Z",
            kVK_ANSI_0: "0", kVK_ANSI_1: "1", kVK_ANSI_2: "2", kVK_ANSI_3: "3",
            kVK_ANSI_4: "4", kVK_ANSI_5: "5", kVK_ANSI_6: "6", kVK_ANSI_7: "7",
            kVK_ANSI_8: "8", kVK_ANSI_9: "9",
            kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4",
            kVK_F5: "F5", kVK_F6: "F6", kVK_F7: "F7", kVK_F8: "F8",
            kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
            kVK_Space: "Space", kVK_Return: "↩", kVK_Tab: "⇥",
            kVK_ANSI_Minus: "-", kVK_ANSI_Equal: "=", kVK_ANSI_Grave: "`",
            kVK_ANSI_LeftBracket: "[", kVK_ANSI_RightBracket: "]",
            kVK_ANSI_Semicolon: ";", kVK_ANSI_Quote: "'",
            kVK_ANSI_Comma: ",", kVK_ANSI_Period: ".", kVK_ANSI_Slash: "/",
            kVK_UpArrow: "↑", kVK_DownArrow: "↓",
            kVK_LeftArrow: "←", kVK_RightArrow: "→",
        ]
        return names[code] ?? "key\(code)"
    }
}

/// System-wide hotkeys via Carbon — no Accessibility permission needed.
/// Bindings map an arbitrary recorded combo to an id ("cycle" or a preset id).
@MainActor
final class HotKeyCenter {
    static let shared = HotKeyCenter()

    /// Invoked on the main thread with the binding id that fired.
    var onTrigger: ((String) -> Void)?

    private var refs: [EventHotKeyRef] = []
    private var idsByNumber: [UInt32: String] = [:]
    private var handlerRef: EventHandlerRef?

    private init() {}

    /// (Re)registers exactly the given bindings (cycle is added automatically).
    func sync(bindings: [(id: String, combo: KeyCombo)]) {
        installHandlerIfNeeded()
        for ref in refs { UnregisterEventHotKey(ref) }
        refs.removeAll()
        idsByNumber.removeAll()
        var all = bindings
        all.append((id: "cycle", combo: .cycle))
        all.append((id: "switcher", combo: .switcher))
        for (index, binding) in all.enumerated() {
            let number = UInt32(index + 1)
            var ref: EventHotKeyRef?
            let hotKeyID = EventHotKeyID(signature: OSType(0x51554159), // 'QUAY'
                                         id: number)
            RegisterEventHotKey(binding.combo.keyCode, binding.combo.carbonModifiers,
                                hotKeyID, GetApplicationEventTarget(), 0, &ref)
            if let ref {
                refs.append(ref)
                idsByNumber[number] = binding.id
            }
        }
    }

    private func installHandlerIfNeeded() {
        guard handlerRef == nil else { return }
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                      eventKind: OSType(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, userData in
            guard let userData, let event else { return noErr }
            var hkID = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject),
                              EventParamType(typeEventHotKeyID), nil,
                              MemoryLayout<EventHotKeyID>.size, nil, &hkID)
            let center = Unmanaged<HotKeyCenter>.fromOpaque(userData).takeUnretainedValue()
            let number = hkID.id
            MainActor.assumeIsolated {
                if let id = center.idsByNumber[number] { center.onTrigger?(id) }
            }
            return noErr
        }, 1, &eventType, Unmanaged.passUnretained(self).toOpaque(), &handlerRef)
    }
}
