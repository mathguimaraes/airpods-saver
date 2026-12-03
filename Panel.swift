import SwiftUI

struct Snapshot {
    var connected = false
    var kind = AirPodsModel.all[0x201B]!
    var single: Int?
    var hasNoiseControl = true
    var name = "AirPods"
    var left: Int?, right: Int?, caseLevel: Int?
    var noise: Int?
    var siri: Bool?
    var micOffAirPods: Bool?
    var minutesLeft: Int?
    var trackedMinutes = 0
    var hasLevel = false
    var fromHistory = false
    var daily: [(day: Date, hours: Double)] = []
    var weekHours: Double?, earlierHours: Double?
}

final class Model: ObservableObject {
    @Published var data = Snapshot()
    @Published var options: [String: Bool] = [:]
    @Published var startAtLogin = false
    var toggle: (String) -> Void = { _ in }
    var toggleLogin: () -> Void = {}
    var apply: () -> Void = {}
}

struct Panel: View {
    @ObservedObject var model: Model
    @AppStorage("showManual") private var showManual = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if model.data.connected {
                HStack(spacing: 12) {
                    if model.data.kind.overEar {
                        battery("Headphones", model.data.single)
                    } else {
                        battery("Left", model.data.left)
                        battery("Right", model.data.right)
                        battery("Case", model.data.caseLevel)
                    }
                }
                estimate
                Divider()
                heading("RIGHT NOW")
                status
                applied
            }
            Divider()
            trend
            Divider()
            heading("WHEN AIRPODS CONNECT")
            option("noise", "Turn noise control off")
            option("siri", "Turn “Hey Siri” off")
            option("mic", "Keep the mic off the AirPods")
            Divider()
            manual
            Divider()
            option("percent", "Show battery % in menu bar")
            row("Start at login", isOn: model.startAtLogin, action: model.toggleLogin)
            HStack {
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
            }
        }
        .padding(14)
        .frame(width: 290)
    }

    /// Features macOS won't let a third-party app change, so they're listed to do by hand.
    var manual: some View {
        DisclosureGroup(isExpanded: $showManual) {
          VStack(alignment: .leading, spacing: 6) {
            ForEach(model.data.kind.manual, id: \.name) { step($0.name, $0.place) }
            Button("Open Bluetooth Settings") {
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.BluetoothSettings")!)
            }
          }
          .frame(maxWidth: .infinity, alignment: .leading)
        } label: {
            heading("TURN OFF BY HAND (ONCE)")
        }
    }

    func step(_ name: String, _ place: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(name)
            Text(place).font(.caption).foregroundStyle(.secondary)
        }
    }

    var trend: some View {
        let data = model.data
        let top = data.daily.map(\.hours).max() ?? 1
        return VStack(alignment: .leading, spacing: 4) {
            heading("FULL CHARGE LASTS (YOUR HISTORY)")
            if data.daily.isEmpty {
                Text("Nothing yet. Needs a session of 10+ min with a 3% drop.")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                if let week = data.weekHours {
                    Text("Last 7 days: \(duration(week))")
                }
                if let earlier = data.earlierHours {
                    Text("Before that: \(duration(earlier))").foregroundStyle(.secondary)
                }
                HStack(alignment: .bottom, spacing: 3) {
                    ForEach(data.daily, id: \.day) { entry in
                        RoundedRectangle(cornerRadius: 2).fill(Color.green)
                            .frame(width: 14, height: max(2, 36 * entry.hours / top))
                            .help("\(entry.day.formatted(date: .abbreviated, time: .omitted)): \(duration(entry.hours))")
                    }
                }
                Text("One bar per day used, newest on the right")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    func duration(_ hours: Double) -> String {
        let minutes = Int(hours * 60)
        return "\(minutes / 60)h \(minutes % 60)m"
    }

    var header: some View {
        HStack {
            Image(systemName: model.data.kind.icon).font(.title2)
            VStack(alignment: .leading) {
                Text(model.data.name).font(.headline)
                Text(model.data.connected ? "Connected" : "Not connected")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    var status: some View {
        let data = model.data
        let names: [Int: String] = [1: "Off", 2: "Noise Cancellation", 3: "Transparency", 4: "Adaptive"]
        let noise: String = names[data.noise ?? 0] ?? "Unknown"
        var siri = "Unknown"
        if let on = data.siri { siri = on ? "On" : "Off" }
        var mic = "Unknown"
        if let off = data.micOffAirPods { mic = off ? "Not AirPods" : "AirPods" }
        return VStack(spacing: 6) {
            if data.hasNoiseControl {
                state("Noise control", noise, saving: data.noise.map { $0 == 1 })
            }
            state("Hey Siri", siri, saving: data.siri.map { !$0 })
            state("Microphone", mic, saving: data.micOffAirPods)
        }
    }

    /// Says whether the chosen savings are in effect; offers a button only if not.
    @ViewBuilder var applied: some View {
        let data = model.data
        let pending = (model.options["noise"] == true && data.hasNoiseControl && (data.noise ?? 1) != 1)
            || (model.options["siri"] == true && data.siri == true)
            || (model.options["mic"] == true && data.micOffAirPods == false)
        if pending {
            Button("Turn savings back on", action: model.apply)
            if data.kind.offNeedsEnabling, data.hasNoiseControl, (data.noise ?? 1) != 1 {
                Text("If noise control stays on, enable Off Listening Mode in your AirPods settings.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } else if ["noise", "siri", "mic"].contains(where: { model.options[$0] == true }) {
            Label("Your chosen savings are active", systemImage: "checkmark.circle.fill")
                .font(.caption).foregroundStyle(.green)
        }
    }

    @ViewBuilder var estimate: some View {
        if let minutes = model.data.minutesLeft {
            let end = Date().addingTimeInterval(Double(minutes) * 60)
            VStack(alignment: .leading, spacing: 2) {
                Text("About \(minutes / 60)h \(minutes % 60)m left").font(.title3.bold())
                Text("Dies around \(end.formatted(date: .omitted, time: .shortened))")
                Text(model.data.fromHistory ? "Based on your past sessions" : "Based on how fast your AirPods are draining")
                    .font(.caption).foregroundStyle(.secondary)
            }
        } else if model.data.hasLevel {
            VStack(alignment: .leading, spacing: 2) {
                Text("Tracking battery drain…").font(.title3.bold())
                Text("Watched for \(model.data.trackedMinutes) min. A time appears after at least 5 min and a 2% drop.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } else {
            Text("No battery reading yet").foregroundStyle(.secondary)
        }
    }

    func battery(_ label: String, _ level: Int?) -> some View {
        let value: Int = level ?? 0
        let text: String = level == nil ? "—" : "\(value)%"
        return VStack(spacing: 4) {
            Text(text).font(.title3.monospacedDigit())
            ProgressView(value: Double(value), total: 100)
                .tint(value > 20 ? Color.green : Color.red)
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    func heading(_ text: String) -> some View {
        Text(text).font(.caption.bold()).foregroundStyle(.secondary)
    }

    /// Green dot = in its battery-saving state, orange = not.
    func state(_ label: String, _ value: String, saving: Bool?) -> some View {
        var color = Color.gray
        if let saving { color = saving ? .green : .orange }
        return HStack {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(label)
            Spacer()
            Text(value).foregroundStyle(.secondary)
        }
    }

    func option(_ key: String, _ label: String) -> some View {
        row(label, isOn: model.options[key] ?? false) { model.toggle(key) }
    }

    func row(_ label: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        HStack {
            Text(label)
            Spacer()
            Toggle(label, isOn: Binding(get: { isOn }, set: { _ in action() }))
                .toggleStyle(.switch).controlSize(.mini).labelsHidden()
        }
    }
}
