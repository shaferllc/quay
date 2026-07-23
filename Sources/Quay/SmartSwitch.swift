import AppKit
import CoreWLAN
import CoreLocation
import IOKit.ps

// Smart Switch: auto-apply a preset when one of its trigger apps activates
// (activating Xcode applies "Dev"), when an external display comes or goes
// (dock in → "Desk", unplug → "Laptop"), or when the Mac joins a preset's
// Wi-Fi network (office SSID → "Work"). App/display triggers need no
// permissions; reading the Wi-Fi name requires Location access on macOS 14+.
@MainActor
final class SmartSwitch: NSObject {
    static let shared = SmartSwitch()

    private var lastSwitch = Date.distantPast
    private static let cooldown: TimeInterval = 15
    private var hasExternalDisplay = false
    private var displaySettle: DispatchWorkItem?
    private var wifiSettle: DispatchWorkItem?
    private var lastSSID: String?
    private let location = CLLocationManager()
    private var powerSettle: DispatchWorkItem?
    private var wasOnBattery = false

    private override init() { super.init() }

    func start() {
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil, queue: .main) { note in
                guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey]
                        as? NSRunningApplication,
                      let bundleID = app.bundleIdentifier else { return }
                MainActor.assumeIsolated {
                    SmartSwitch.shared.appActivated(bundleID)
                }
            }
        hasExternalDisplay = Self.externalDisplayPresent
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil, queue: .main) { _ in
                MainActor.assumeIsolated {
                    SmartSwitch.shared.screensChanged()
                }
            }
        CWWiFiClient.shared().delegate = self
        try? CWWiFiClient.shared().startMonitoringEvent(with: .ssidDidChange)
        try? CWWiFiClient.shared().startMonitoringEvent(with: .linkDidChange)
        if PresetStore.shared.presets.contains(where: { $0.wifiTrigger != nil }) {
            ensureLocationAccess()
            lastSSID = Self.currentSSID
        }
        wasOnBattery = Self.onBattery
        // IOKit fires this on any power-source change (plug/unplug, battery %).
        let powerCallback: IOPowerSourceCallbackType = { _ in
            DispatchQueue.main.async {
                MainActor.assumeIsolated { SmartSwitch.shared.powerChanged() }
            }
        }
        if let source = IOPSNotificationCreateRunLoopSource(powerCallback, nil)?
            .takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
        }
    }

    // MARK: - Power triggers

    static var onBattery: Bool {
        guard let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let type = IOPSGetProvidingPowerSourceType(snapshot)?
                  .takeRetainedValue() as String? else { return false }
        return type == kIOPSBatteryPowerValue
    }

    private func powerChanged() {
        // Battery-percentage updates fire the same callback; settle and only
        // react when the AC/battery state actually flips.
        powerSettle?.cancel()
        let work = DispatchWorkItem {
            MainActor.assumeIsolated { SmartSwitch.shared.powerSettled() }
        }
        powerSettle = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: work)
    }

    private func powerSettled() {
        let now = Self.onBattery
        guard now != wasOnBattery else { return }
        wasOnBattery = now
        guard Date().timeIntervalSince(lastSwitch) > Self.cooldown else { return }
        let store = PresetStore.shared
        guard let preset = Self.matchPower(event: now ? "battery" : "ac",
                                           presets: store.presets,
                                           lastAppliedID: store.lastAppliedID)
        else { return }
        lastSwitch = Date()
        store.apply(preset)
    }

    /// Pure matcher: the preset wired to this power source, unless it's
    /// already the applied preset.
    nonisolated static func matchPower(event: String, presets: [Preset],
                                       lastAppliedID: String?) -> Preset? {
        guard let preset = presets.first(where: { $0.powerTrigger == event })
        else { return nil }
        return preset.id == lastAppliedID ? nil : preset
    }

    // MARK: - Wi-Fi triggers

    /// macOS 14+ returns a nil SSID unless the app has Location access.
    func ensureLocationAccess() {
        if location.authorizationStatus == .notDetermined {
            location.requestWhenInUseAuthorization()
        }
    }

    static var currentSSID: String? {
        CWWiFiClient.shared().interface()?.ssid()
    }

    /// Networks this Mac has joined before (the preferred-networks list),
    /// current one first — feeds the editor's network dropdown.
    static func knownNetworks() -> [String] {
        var names: [String] = []
        if let current = currentSSID { names.append(current) }
        if let profiles = CWWiFiClient.shared().interface()?
            .configuration()?.networkProfiles.array as? [CWNetworkProfile] {
            for profile in profiles {
                if let ssid = profile.ssid, !names.contains(ssid) {
                    names.append(ssid)
                }
            }
        }
        return names
    }

    private func wifiChanged() {
        // Joining a network fires several events in a row; settle first.
        wifiSettle?.cancel()
        let work = DispatchWorkItem {
            MainActor.assumeIsolated { SmartSwitch.shared.wifiSettled() }
        }
        wifiSettle = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: work)
    }

    private func wifiSettled() {
        let ssid = Self.currentSSID
        guard ssid != lastSSID else { return }
        lastSSID = ssid
        guard let ssid,
              Date().timeIntervalSince(lastSwitch) > Self.cooldown else { return }
        let store = PresetStore.shared
        guard let preset = Self.matchWifi(ssid: ssid, presets: store.presets,
                                          lastAppliedID: store.lastAppliedID)
        else { return }
        lastSwitch = Date()
        store.apply(preset)
    }

    /// Pure matcher: the preset wired to this network name, unless it's
    /// already the applied preset.
    nonisolated static func matchWifi(ssid: String, presets: [Preset],
                                      lastAppliedID: String?) -> Preset? {
        guard let preset = presets.first(where: {
            $0.wifiTrigger?.localizedCaseInsensitiveCompare(ssid) == .orderedSame
        }) else { return nil }
        return preset.id == lastAppliedID ? nil : preset
    }

    // MARK: - Display triggers

    private func screensChanged() {
        // Screens flap during sleep/wake and resolution changes — let the
        // configuration settle before deciding anything changed.
        displaySettle?.cancel()
        let work = DispatchWorkItem {
            MainActor.assumeIsolated { SmartSwitch.shared.displaysSettled() }
        }
        displaySettle = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: work)
    }

    private func displaysSettled() {
        let now = Self.externalDisplayPresent
        guard now != hasExternalDisplay else { return }
        hasExternalDisplay = now
        let store = PresetStore.shared
        guard let preset = Self.matchDisplay(event: now ? "connect" : "disconnect",
                                             presets: store.presets,
                                             lastAppliedID: store.lastAppliedID)
        else { return }
        lastSwitch = Date()
        store.apply(preset)
    }

    static var externalDisplayPresent: Bool {
        NSScreen.screens.contains { screen in
            guard let id = screen.deviceDescription[
                NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
            else { return false }
            return CGDisplayIsBuiltin(id) == 0
        }
    }

    /// Pure matcher: the preset wired to this display event, unless it's
    /// already the applied preset.
    nonisolated static func matchDisplay(event: String, presets: [Preset],
                                         lastAppliedID: String?) -> Preset? {
        guard let preset = presets.first(where: { $0.displayTrigger == event })
        else { return nil }
        return preset.id == lastAppliedID ? nil : preset
    }

    private func appActivated(_ bundleID: String) {
        guard Date().timeIntervalSince(lastSwitch) > Self.cooldown else { return }
        let store = PresetStore.shared
        guard let preset = Self.match(bundleID: bundleID,
                                      presets: store.presets,
                                      lastAppliedID: store.lastAppliedID)
        else { return }
        lastSwitch = Date()
        store.apply(preset)
    }

    /// Pure matcher: the preset triggered by this bundle id, unless it's
    /// already the applied preset.
    nonisolated static func match(bundleID: String, presets: [Preset],
                                  lastAppliedID: String?) -> Preset? {
        guard let preset = presets.first(where: { $0.triggerApps.contains(bundleID) })
        else { return nil }
        return preset.id == lastAppliedID ? nil : preset
    }
}

extension SmartSwitch: CWEventDelegate {
    nonisolated func ssidDidChangeForWiFiInterface(withName interfaceName: String) {
        Task { @MainActor in SmartSwitch.shared.wifiChanged() }
    }

    nonisolated func linkDidChangeForWiFiInterface(withName interfaceName: String) {
        Task { @MainActor in SmartSwitch.shared.wifiChanged() }
    }
}
