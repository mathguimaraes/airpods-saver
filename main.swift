import AppKit
import CoreAudio
import IOBluetooth
import SwiftUI
import ServiceManagement

let logURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/AirPodsSaver.log")

func log(_ message: String) {
    let line = Data("\(ISO8601DateFormatter().string(from: Date())) \(message)\n".utf8)
    if let handle = try? FileHandle(forWritingTo: logURL) {
        _ = try? handle.seekToEnd()
        try? handle.write(contentsOf: line)
        try? handle.close()
    } else {
        try? line.write(to: logURL)
    }
}

// MARK: - AirPods settings (private IOBluetooth properties, so check each one exists)

func read(_ device: IOBluetoothDevice, _ key: String) -> Int? {
    guard device.responds(to: NSSelectorFromString(key)) else { return nil }
    return (device.value(forKey: key) as? NSNumber)?.intValue
}

func setSetting(_ device: IOBluetoothDevice, _ key: String, _ value: Int) {
    let setter = "set" + key.prefix(1).uppercased() + key.dropFirst() + ":"
    guard device.responds(to: NSSelectorFromString(setter)) else { return log("\(key): not supported by this macOS") }
    device.setValue(NSNumber(value: value), forKey: key)
}

func connectedAirPods() -> [IOBluetoothDevice] {
    let paired = IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] ?? []
    return paired.filter { $0.isConnected() && AirPodsModel.all[read($0, "productID") ?? 0] != nil }
}

/// The audio device UID contains the Bluetooth address.
func matches(_ audio: AudioObjectPropertySelector, _ device: IOBluetoothDevice) -> Bool {
    let current = property(system, audio, AudioObjectID(0))
    let uid = (property(current, kAudioDevicePropertyDeviceUID, "" as CFString) as String)
        .uppercased().replacingOccurrences(of: "-", with: ":")
    let mac = (device.addressString ?? "").uppercased().replacingOccurrences(of: "-", with: ":")
    return !mac.isEmpty && uid.contains(mac)
}

/// With several connected, show the one that's playing the sound.
func activeAirPods() -> IOBluetoothDevice? {
    let all = connectedAirPods()
    return all.first { matches(kAudioHardwarePropertyDefaultOutputDevice, $0) } ?? all.first
}

// MARK: - Audio input

func property<T>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, _ initial: T) -> T {
    var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    var value = initial
    var size = UInt32(MemoryLayout<T>.size)
    AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value)
    return value
}

var defaultInputAddress = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultInputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
let system = AudioObjectID(kAudioObjectSystemObject)

func builtInMic() -> AudioObjectID? {
    var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    var size: UInt32 = 0
    AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size)
    var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
    AudioObjectGetPropertyData(system, &address, 0, nil, &size, &ids)
    return ids.first { id in
        var streams = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams, mScope: kAudioObjectPropertyScopeInput, mElement: kAudioObjectPropertyElementMain)
        var streamSize: UInt32 = 0
        AudioObjectGetPropertyDataSize(id, &streams, 0, nil, &streamSize)
        return streamSize > 0 && property(id, kAudioDevicePropertyTransportType, UInt32(0)) == kAudioDeviceTransportTypeBuiltIn
    }
}

func micIsAirPods() -> Bool {
    connectedAirPods().contains { matches(kAudioHardwarePropertyDefaultInputDevice, $0) }
}

/// If the Mac picked the AirPods as its microphone, move input back to the built-in mic.
func moveMicOffAirPods() {
    guard micIsAirPods(), var mic = builtInMic() else { return }
    let status = AudioObjectSetPropertyData(system, &defaultInputAddress, 0, nil, UInt32(MemoryLayout<AudioObjectID>.size), &mic)
    log(status == noErr ? "mic: switched to built-in" : "mic: switch failed (\(status))")
}

// MARK: - Battery estimate

/// Predicts only from how fast these AirPods are actually draining.
struct Estimator {
    static let waitMinutes = 5.0
    static let waitDrop = 2
    var samples: [(date: Date, level: Int)] = []
    var mode: Int?

    /// Returns nil while there isn't enough drain to go on yet.
    mutating func estimate(level: Int, mode newMode: Int?, now: Date = Date()) -> Int? {
        // Start over after charging, a mode change, or a gap (sleep).
        if let last = samples.last, level > last.level || newMode != mode || now.timeIntervalSince(last.date) > 300 { samples = [] }
        mode = newMode
        samples.append((now, level))
        // Keep the last hour, but never drop the only history behind a slow drain.
        while samples.count > 1, now.timeIntervalSince(samples[0].date) > 3600, samples[1].level - level >= Self.waitDrop {
            samples.removeFirst()
        }
        let elapsed = now.timeIntervalSince(samples[0].date) / 60
        let drop = samples[0].level - level
        guard elapsed >= Self.waitMinutes, drop >= Self.waitDrop else { return nil }
        return Int(Double(level) * elapsed / Double(drop))
    }

    func trackedMinutes(now: Date = Date()) -> Int {
        samples.first.map { Int(now.timeIntervalSince($0.date) / 60) } ?? 0
    }
}

// MARK: - App

final class App: NSObject, NSApplicationDelegate {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    let defaults = UserDefaults.standard
    let model = Model()
    let popover = NSPopover()
    var estimator = Estimator()
    /// The model the estimate and history belong to.
    var productID = 0x201B
    var history = App.loadHistory(0x201B)

    static func loadHistory(_ id: Int) -> History {
        History(file: FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/AirPodsSaver/" + AirPodsModel.historyFileName(id)))
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        defaults.register(defaults: ["noise": true, "siri": true, "mic": true, "percent": true])
        item.button?.image = NSImage(systemSymbolName: "leaf.fill", accessibilityDescription: "AirPods Saver")
        item.button?.imagePosition = .imageLeading
        item.button?.target = self
        item.button?.action = #selector(togglePanel)

        model.toggle = { [unowned self] key in
            defaults.set(!defaults.bool(forKey: key), forKey: key)
            // The menu bar switch only changes the display.
            if key == "percent" { refresh() } else { apply() }
        }
        model.toggleLogin = { [unowned self] in toggleLogin() }
        model.apply = { [unowned self] in apply() }
        let host = NSHostingController(rootView: Panel(model: model))
        host.sizingOptions = .preferredContentSize
        popover.contentViewController = host
        popover.behavior = .transient

        log("started")
        // Also fires for devices that are already connected.
        IOBluetoothDevice.register(forConnectNotifications: self, selector: #selector(connected(_:device:)))
        AudioObjectAddPropertyListenerBlock(system, &defaultInputAddress, .main) { [weak self] _, _ in
            if self?.defaults.bool(forKey: "mic") == true { moveMicOffAirPods() }
            self?.refresh()
        }
        Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in self?.refresh() }
        refresh()
    }

    @objc func togglePanel() {
        guard let button = item.button else { return }
        if popover.isShown { return popover.performClose(nil) }
        refresh()
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    func refresh() {
        model.options = ["noise": defaults.bool(forKey: "noise"), "siri": defaults.bool(forKey: "siri"), "mic": defaults.bool(forKey: "mic"), "percent": defaults.bool(forKey: "percent")]
        model.startAtLogin = SMAppService.mainApp.status == .enabled
        var data = Snapshot()
        var title = ""
        if let device = activeAirPods(), let id = read(device, "productID"), let kind = AirPodsModel.all[id] {
            if id != productID {
                history.finish()
                productID = id
                history = Self.loadHistory(id)
                estimator = Estimator()
            }
            data.kind = kind
            // 0 means the AirPod or case isn't reporting.
            func level(_ key: String) -> Int? { read(device, key).flatMap { (1...100).contains($0) ? $0 : nil } }
            data.connected = true
            data.name = device.name ?? kind.name
            data.left = level("batteryPercentLeft")
            data.right = level("batteryPercentRight")
            data.caseLevel = level("batteryPercentCase")
            if kind.overEar {
                data.single = level("batteryPercentSingle") ?? level("batteryPercentCombined") ?? level("headsetBattery")
            }
            data.noise = read(device, "listeningMode").flatMap { $0 > 0 ? $0 : nil }
            data.hasNoiseControl = read(device, "isANCSupported") == 1
            data.siri = read(device, "heySiriEnabled").map { $0 == 1 }
            data.micOffAirPods = !micIsAirPods()
            // The weaker AirPod runs out first.
            if let lowest = [data.left, data.right, data.single].compactMap({ $0 }).min() {
                data.minutesLeft = estimator.estimate(level: lowest, mode: data.noise)
                data.trackedMinutes = estimator.trackedMinutes()
                data.hasLevel = true
                history.record(level: lowest, mode: data.noise)
                if data.minutesLeft == nil {
                    data.minutesLeft = history.minutesLeft(level: lowest, mode: data.noise)
                    data.fromHistory = data.minutesLeft != nil
                }
                if defaults.bool(forKey: "percent") { title = " \(lowest)%" }
            }
        } else {
            estimator = Estimator()
            history.finish()
        }
        data.daily = history.daily()
        (data.weekHours, data.earlierHours) = history.trend()
        item.button?.title = title
        model.data = data
    }

    @objc func connected(_ note: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        guard AirPodsModel.all[read(device, "productID") ?? 0] != nil else { return }
        log("\(AirPodsModel.all[read(device, "productID") ?? 0]?.name ?? "AirPods") connected")
        device.register(forDisconnectNotification: self, selector: #selector(disconnected(_:device:)))
        // The settings channel is ready a little after the connection itself.
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { self.apply() }
    }

    @objc func disconnected(_ note: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        note.unregister()
        refresh()
    }

    func apply() {
        for device in connectedAirPods() {
            // listeningMode: 1 = off, 2 = noise cancellation, 3 = transparency, 4 = adaptive
            if defaults.bool(forKey: "noise"), read(device, "isANCSupported") == 1 { setSetting(device, "listeningMode", 1) }
            if defaults.bool(forKey: "siri") { setSetting(device, "heySiriEnabled", 0) }
        }
        if defaults.bool(forKey: "mic") { moveMicOffAirPods() }
        refresh()
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            self.refresh()
            let d = self.model.data
            log("state: connected=\(d.connected) noise=\(d.noise ?? -1) left=\(d.left ?? -1) right=\(d.right ?? -1) case=\(d.caseLevel ?? -1) minutes=\(d.minutesLeft ?? -1)")
        }
    }

    func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() }
            else { try SMAppService.mainApp.register() }
        } catch { log("login item: \(error.localizedDescription)") }
        refresh()
    }
}

let app = NSApplication.shared
// "--preview file.png" renders the panel with sample data, for checking the layout.
if CommandLine.arguments.count >= 3, CommandLine.arguments[1] == "--preview" {
    let model = Model()
    model.data = Snapshot(connected: true, left: 67, right: 66, caseLevel: 100, noise: 1, siri: false, micOffAirPods: true, minutesLeft: nil, trackedMinutes: 3, hasLevel: true)
    // Optional fourth argument: a product ID in hex, e.g. 201f.
    if CommandLine.arguments.count > 3, let id = Int(CommandLine.arguments[3], radix: 16), let kind = AirPodsModel.all[id] {
        model.data.kind = kind
        model.data.name = kind.name
        if kind.overEar { model.data.single = 72 }
        if kind.offNeedsEnabling { model.data.noise = 2 }
        UserDefaults.standard.register(defaults: ["showManual": true])
    }
    model.data.weekHours = 4.6
    model.data.earlierHours = 4.9
    model.data.daily = [5.0, 4.9, 4.8, 5.1, 4.7, 4.5, 4.6].enumerated().map {
        (Date().addingTimeInterval(Double($0.offset - 6) * 86400), $0.element)
    }
    model.options = ["noise": true, "siri": true, "mic": true, "percent": true]
    let view = NSHostingView(rootView: Panel(model: model).background(Color(nsColor: .windowBackgroundColor)))
    view.frame = NSRect(origin: .zero, size: view.fittingSize)
    let window = NSWindow(contentRect: view.frame, styleMask: .borderless, backing: .buffered, defer: false)
    window.contentView = view
    RunLoop.main.run(until: Date().addingTimeInterval(0.5))
    let image = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
    view.cacheDisplay(in: view.bounds, to: image)
    try! image.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[2]))
    exit(0)
}
let delegate = App()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
