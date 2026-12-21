import SwiftUI
import AppKit

@MainActor private final class TimeEditor: ObservableObject {
    @Published var editing = false
    @Published var input = ""
}

struct Panel: View {
    @StateObject private var editor = TimeEditor()
    @FocusState private var typing: Bool
    @Binding var session: PreviewSession
    var openSettings: () -> Void = {}
    @Environment(\.colorScheme) var scheme
    @Environment(\.accessibilityReduceMotion) var reduced
    @Environment(\.accessibilityReduceTransparency) var opaque
    @Environment(\.proofing) var proof
    @Environment(\.displayScale) var scale
    private var p: Palette { Palette(scheme) }
    private let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
    var body: some View {
        dashboard
        .frame(width: 260, height: 388)
        .padding(12)
        .font(.system(size: 12))
        .foregroundStyle(p.ink)
        .background { backdrop }
        .clipShape(shape)
        .overlay(shape.strokeBorder(p.edge, lineWidth: 1 / scale))
        .overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.36), .clear, .clear],
                                                  startPoint: .top, endPoint: .bottom), lineWidth: 1 / scale))
        .onChange(of: session.enabled) { _, _ in editor.editing = false }
        .onDisappear { editor.editing = false }
    }
    @ViewBuilder private var backdrop: some View {
        if opaque { shape.fill(p.solid) }
        else {
            if proof {
                shape.fill(p.dark ? Color(red: 0.115, green: 0.12, blue: 0.15).opacity(0.83)
                                  : Color(red: 0.98, green: 0.98, blue: 1.0).opacity(0.81))
            } else {
                shape.fill(.ultraThinMaterial)
            }
            shape.fill(LinearGradient(colors: [.white.opacity(p.dark ? 0.035 : 0.20), .clear],
                                      startPoint: .topLeading, endPoint: .bottomTrailing))
        }
    }
    private var dashboard: some View {
        VStack(spacing: 0) {
            header
            timerRow.frame(height: 56)
            Segments(items: Preset.buttons, selection: session.preset, label: { $0.rawValue }) {
                editor.editing = false
                session.choose($0)
            }
            Spacer(minLength: 7)
            options
            Spacer(minLength: 8)
            floorControl
            Spacer(minLength: 8)
            stats
            Spacer(minLength: 7)
            footer
        }
    }
    private var subtitle: String {
        if !session.enabled || session.atFloor { return session.status }
        if session.finishing { return "Letting go" }
        if session.warm { return "Temperature warning" }
        if session.agents { return session.agent == .waiting ? "Claude is waiting for you" : "Claude is working" }
        return session.closedLid ? "Simulating · Lid closed" : "Simulating · Lid open"
    }
    private var header: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 7) {
                    Text("Runtime").font(.system(size: 15.5, weight: .semibold))
                    Text("Preview").font(.system(size: 10, weight: .medium)).foregroundStyle(p.secondary)
                        .padding(.horizontal, 6).padding(.vertical, 2).background(p.faint, in: Capsule())
                        .help("Simulates activity. No power settings are changed.")
                }
                Text(subtitle).font(.system(size: 11)).lineLimit(1).minimumScaleFactor(0.86)
                    .foregroundStyle(session.warning ? p.alert : p.secondary)
                    .contentTransition(.opacity)
                    .animation(.easeInOut(duration: 0.16), value: subtitle)
            }
            Spacer(minLength: 0)
            Toggle("Simulate keeping this Mac awake", isOn: Binding(get: { session.enabled },
                                                                   set: { session.turn($0) }))
                .toggleStyle(SwitchStyle(large: true))
                .help("Preview only. This switch doesn't prevent sleep.")
        }.padding(.horizontal, 2).frame(height: 36)
    }

    private var bigTime: String {
        if session.enabled { return session.timer }
        if session.agents { return "Idle" }
        if let seconds = session.selectedDuration { return PreviewSession.format(seconds: Int(seconds)) }
        return "∞"
    }
    private var action: String {
        if !session.enabled { return "Start" }
        if session.canExtend { return "+1 hr" }
        if session.finishing { return "Resume" }
        if session.agents { return "Finish" }
        return "Stop"
    }
    private func handleAction() {
        if !session.enabled { session.turn(true) }
        else if session.canExtend { session.addHour() }
        else if session.agents { session.simulate(session.finishing ? .working : .idle) }
        else { session.turn(false) }
    }
    private var timerRow: some View {
        HStack(spacing: 8) {
            if editor.editing {
                timeEntry
            } else {
                Button {
                    editor.input = ""
                    editor.editing = true
                } label: {
                    Text(bigTime).font(.system(size: 32, weight: .medium, design: .rounded))
                        .monospacedDigit().tracking(-0.8).lineLimit(1).minimumScaleFactor(0.70)
                        .foregroundStyle(session.warning ? p.alert : p.ink)
                        .contentTransition(reduced ? .opacity : .numericText(countsDown: !session.agents))
                        .animation(.easeOut(duration: 0.2), value: bigTime)
                        .contentShape(Rectangle())
                }.buttonStyle(.plain)
                    .accessibilityLabel("Set a custom duration")
                    .accessibilityValue(bigTime)
                    .help("Click to type a duration")
                Spacer(minLength: 0)
                Button(action: handleAction) {
                    actionTitle(action)
                }.buttonStyle(Press())
                    .accessibilityLabel(session.canExtend ? "Add one hour" : action)
                    .help(session.canExtend ? "Add one hour to the remaining time" : action)
            }
        }.padding(.horizontal, 2)
    }

    private func actionTitle(_ title: String) -> some View {
        Text(title).font(.system(size: 12, weight: .semibold))
            .frame(minWidth: 56, minHeight: 27).padding(.horizontal, 5)
            .foregroundStyle(p.buttonInk)
            .contentTransition(.opacity)
            .modifier(GlassPill(accented: true))
            .contentShape(Capsule())
    }

    private func saveTime() {
        if session.setDuration(editor.input) { editor.editing = false }
    }

    @ViewBuilder private var timeEntry: some View {
        let duration = DurationInput.seconds(editor.input)
        let invalid = !editor.input.isEmpty && duration == nil
        // Same type as the read-only time, so clicking to edit doesn't resize anything.
        TextField(bigTime, text: $editor.input).textFieldStyle(.plain)
            .font(.system(size: 32, weight: .medium, design: .rounded))
            .monospacedDigit().tracking(-0.8).lineLimit(1).minimumScaleFactor(0.70)
            .foregroundStyle(invalid ? p.alert : p.ink)
            .focused($typing).onSubmit(saveTime)
            .onAppear { typing = true }
            .onExitCommand { editor.editing = false }
            .accessibilityLabel("Duration in minutes, hours and minutes, or hours minutes seconds")
            .help("Minutes, 1h 30m or H:MM:SS. Esc cancels.")
        Button(action: saveTime) { actionTitle("Set") }.buttonStyle(Press())
            .disabled(duration == nil).opacity(duration == nil ? 0.5 : 1)
    }

    private var options: some View {
        VStack(spacing: 0) {
            option("macbook", "Stay awake with lid closed", $session.closedLid)
            divider
            option("terminal", "Agent mode", Binding(get: { session.agents }, set: { session.setAgents($0) }))
            divider
            option("thermometer.medium", "Let it sleep if it runs hot",
                   Binding(get: { session.protectFromHeat }, set: { session.setHeatProtection($0) }))
        }.padding(.horizontal, 10).rowGroup()
    }
    private var divider: some View { Rectangle().fill(p.faint).frame(height: 1/scale).padding(.leading, 23) }
    private func option(_ icon: String, _ label: String, _ binding: Binding<Bool>) -> some View {
        Toggle(isOn: binding) {
            HStack(spacing: 8) {
                Image(systemName: icon).frame(width: 15).foregroundStyle(p.secondary).accessibilityHidden(true)
                Text(label).lineLimit(1).minimumScaleFactor(0.9)
            }
        }.toggleStyle(SwitchStyle()).frame(height: 31)
    }
    private var floorControl: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text("Battery floor").fontWeight(.medium)
                Spacer()
                Text("\(session.floor)%").monospacedDigit().fontWeight(.semibold)
                    .foregroundStyle(session.readings.battery < session.floor ? p.alert : p.accent)
            }
            PercentTrack(title: "Battery floor", value: session.floor, range: 5...50, step: 5) { session.changeFloor($0) }
            Text("Sleep comes back below this, or if Runtime quits.")
                .font(.system(size: 10.5)).lineLimit(1).minimumScaleFactor(0.9).foregroundStyle(p.secondary)
        }.padding(.horizontal, 3)
    }
    private var stats: some View {
        let r = session.readings
        let thermal = session.heat == .nominal ? p.good : p.alert
        let degrees = session.liveThermal ? session.temperatures?.peak : nil
        let label = degrees.map { String(format: "%.0f °C", $0) } ?? session.heat.rawValue
        return HStack(spacing: 6) {
            tile("Battery", "\(r.battery)%", r.battery <= session.floor ? p.alert : p.ink)
            Button(action: openSettings) {
                tile("Thermal", label, thermal)
            }.buttonStyle(Press()).help("Temperature readings and limits")
            tile("Power", r.lowPower ? "Low" : (r.onBattery ? "Battery" : "AC"), r.lowPower ? p.alert : p.ink)
        }
    }
    private func tile(_ name: String, _ value: String, _ color: Color) -> some View {
        VStack(spacing: 3) {
            Text(name).font(.system(size: 10.5)).foregroundStyle(p.secondary)
            Text(value).font(.system(size: 13, weight: .semibold)).monospacedDigit().foregroundStyle(color)
        }.frame(maxWidth: .infinity).frame(height: 44).rowGroup(radius: 11)
            .accessibilityElement(children: .combine)
    }
    private var footer: some View {
        HStack {
            Button(action: openSettings) {
                HStack(spacing: 6) { Image(systemName: "gearshape"); Text("Settings…") }.frame(height: 20)
            }.keyboardShortcut(",", modifiers: .command)
            Spacer()
            Button("Quit Runtime") { NSApplication.shared.terminate(nil) }.keyboardShortcut("q", modifiers: .command)
        }.foregroundStyle(p.secondary).buttonStyle(Press()).font(.system(size: 11)).padding(.horizontal, 3)
    }
}
