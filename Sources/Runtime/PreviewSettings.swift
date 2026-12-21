import SwiftUI

enum SettingsPage: String, CaseIterable {
    case general = "General", temperatures = "Temperatures", simulation = "Testing"
}

struct RuntimeSettings: View {
    @ObservedObject var model: PreviewController
    @Environment(\.colorScheme) var scheme
    @Environment(\.accessibilityReduceMotion) var reduced
    @Environment(\.accessibilityReduceTransparency) var opaque
    private var p: Palette { Palette(scheme) }
    private var session: PreviewSession { model.session }
    private var limits: TemperatureBands { session.bands }
    private var latest: Temperatures? { session.temperatures }
    private var live: Binding<Bool> {
        Binding(get: { session.liveThermal }, set: { model.session.useLiveThermal($0) })
    }
    private var heatGuard: Binding<Bool> {
        Binding(get: { session.protectFromHeat }, set: { model.session.setHeatProtection($0) })
    }

    var body: some View {
        VStack(spacing: 18) {
            HStack {
                Text("Runtime settings").font(.system(size: 22, weight: .semibold))
                Spacer()
            }
            Segments(items: SettingsPage.allCases, selection: model.page, label: { $0.rawValue }) { page in
                model.page = page
            }
            Group {
                if model.page == .general {
                    general
                } else if model.page == .temperatures {
                    temperatures
                } else {
                    SimulationControls(session: $model.session)
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
                .transition(.opacity)
                .animation(.easeInOut(duration: 0.17), value: model.page)
        }
        .padding(.top, 40).padding(.horizontal, 24).padding(.bottom, 22)
        .frame(width: 444, height: 562)
        .font(.system(size: 13))
        .foregroundStyle(p.ink)
        .background {
            if opaque { p.solid }
            else { GlassBackdrop(shape: Rectangle()) }
        }
        .ignoresSafeArea()
    }

    private var general: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Power").font(.system(size: 14, weight: .semibold)).padding(.bottom, 8)
            VStack(spacing: 12) {
                Toggle("Start when plugged in", isOn: Binding(get: { model.startOnAC }, set: { model.startOnAC = $0 }))
                Toggle("Stop when unplugged", isOn: Binding(get: { model.stopOnBattery }, set: { model.stopOnBattery = $0 }))
            }.toggleStyle(SwitchStyle()).padding(12).rowGroup()
            Text("Starts the duration chosen in the menu when you connect power, and lets the Mac sleep when you disconnect it.")
                .font(.system(size: 11.5)).foregroundStyle(p.secondary).fixedSize(horizontal: false, vertical: true).padding(.top, 6)
            Spacer()
            Text("App").font(.system(size: 14, weight: .semibold)).padding(.bottom, 8)
            VStack(spacing: 12) {
                Toggle("Open at login", isOn: Binding(get: { model.openAtLogin }, set: { model.setOpenAtLogin($0) }))
                Toggle("Show timer in menu bar", isOn: $model.session.showTime)
                Toggle("Show Live Activity", isOn: $model.showLiveActivity)
            }.toggleStyle(SwitchStyle()).padding(12).rowGroup()
            if let note = model.loginNote {
                Text(note).font(.system(size: 11.5)).foregroundStyle(p.alert).fixedSize(horizontal: false, vertical: true).padding(.top, 6)
            }
            Spacer()
            Text("Command line").font(.system(size: 14, weight: .semibold)).padding(.bottom, 6)
            Text("Scripts and AI agents can use runtimectl: start, stop, extend, status, agent and run. Run runtimectl hooks for a Claude Code setup.")
                .font(.system(size: 11.5)).foregroundStyle(p.secondary).fixedSize(horizontal: false, vertical: true)
            Text(Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/runtimectl").path)
                .font(.system(size: 11, design: .monospaced)).foregroundStyle(p.secondary).textSelection(.enabled)
                .lineLimit(2).padding(.top, 4)
            Spacer()
        }
    }

    private var temperatures: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                sensor("CPU", Temperatures.label(latest?.cpu), latest?.cpu)
                sensor("GPU", Temperatures.label(latest?.gpu), latest?.gpu)
                sensor("macOS", latest?.thermal.rawValue ?? "—", nil)
            }
            HStack {
                Text(latest?.peak == nil ? "Celsius readings unavailable" : "Hottest reporting sensors")
                Spacer()
                if let latest {
                    Text(latest.sampled, style: .time).monospacedDigit()
                }
            }.font(.system(size: 11.5)).foregroundStyle(p.secondary).padding(.top, 8)
            Spacer()
            HStack {
                Text("Temperature limits").font(.system(size: 14, weight: .semibold))
                Spacer()
                Button("Reset limits") { model.setBands(TemperatureBands()) }
                    .buttonStyle(Press(plate: true)).foregroundStyle(p.accent).font(.system(size: 12))
            }
            VStack(spacing: 10) {
                level("Warn at", value: limits.warning, range: 30...(limits.stop - 1)) {
                    model.setBands(TemperatureBands(warning: $0, stop: limits.stop))
                }
                Rectangle().fill(p.faint).frame(height: 1)
                level("Let it sleep at", value: limits.stop, range: (limits.warning + 1)...105) {
                    model.setBands(TemperatureBands(warning: limits.warning, stop: $0))
                }
            }.padding(14).rowGroup().padding(.top, 10)
            Spacer()
            Toggle("Use live temperatures", isOn: live).toggleStyle(SwitchStyle())
            Toggle("Let it sleep if it runs hot", isOn: heatGuard).toggleStyle(SwitchStyle()).padding(.top, 12)
            Spacer()
            Text(explanation)
                .font(.system(size: 12)).lineSpacing(2).foregroundStyle(p.secondary)
                .frame(maxWidth: .infinity, minHeight: 46, alignment: .topLeading).fixedSize(horizontal: false, vertical: true)
        }
    }
    private var explanation: String {
        if !session.liveThermal {
            return "The readings above are live, but the Simulation page’s heat setting is in charge until you switch this back on."
        }
        if !session.protectFromHeat {
            return "Heat protection is off. A critical macOS reading still lets the Mac sleep."
        }
        if latest?.peak == nil {
            return "Celsius readings aren’t available on this Mac, so Runtime uses the macOS thermal state. Serious or critical heat lets the Mac sleep."
        }
        return "Either sensor can trigger a warning or let the Mac sleep. Serious or critical macOS heat also lets it sleep."
    }
    private func sensor(_ title: String, _ text: String, _ degrees: Double?) -> some View {
        let alert = degrees.map { $0 >= Double(limits.warning) } ?? (latest?.thermal == .serious || latest?.thermal == .critical)
        return VStack(spacing: 6) {
            Text(title).font(.system(size: 12, weight: .medium)).foregroundStyle(p.secondary)
            Text(text).font(.system(size: 21, weight: .semibold, design: .rounded)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.75)
                .foregroundStyle(alert ? p.alert : p.ink)
                .contentTransition(reduced ? .opacity : .numericText())
                .animation(.easeInOut(duration: 0.20), value: text)
        }.frame(maxWidth: .infinity).frame(height: 76).rowGroup().accessibilityElement(children: .combine)
    }
    private func level(_ name: String, value: Int, range: ClosedRange<Int>, set: @escaping @MainActor @Sendable (Int) -> Void) -> some View {
        VStack(spacing: 4) {
            HStack {
                Text(name)
                Spacer()
                Text("\(value) °C").fontWeight(.semibold).monospacedDigit().foregroundStyle(p.accent)
                Stepper(name, value: Binding(get: { value }, set: set), in: range)
                    .labelsHidden().controlSize(.small).accessibilityValue("\(value) degrees Celsius")
            }
            PercentTrack(title: name, value: value, range: 30...105, step: 1, units: "degrees Celsius") {
                set(min(range.upperBound, max(range.lowerBound, $0)))
            }
        }
    }
}

private struct SimulationControls: View {
    @Binding var session: PreviewSession
    @Environment(\.colorScheme) var scheme
    private var p: Palette { Palette(scheme) }
    private func reading<T>(_ key: WritableKeyPath<Readings, T>) -> Binding<T> {
        Binding(get: { session.readings[keyPath: key] }, set: { value in
            session.update { $0[keyPath: key] = value }
            session.useLivePower(false)
        })
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text(session.livePower ? "Battery and power are live. Changing them here overrides the real readings so you can test a cutoff."
                                       : "Battery and power are overridden for testing.")
                    .foregroundStyle(p.secondary).font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
                if !session.livePower {
                    Spacer()
                    Button("Use live readings") { session.useLivePower(true) }.buttonStyle(Press(plate: true)).foregroundStyle(p.accent)
                }
            }
            Spacer()
            VStack(spacing: 12) {
                Toggle("On battery power", isOn: reading(\.onBattery))
                Toggle("Low Power Mode", isOn: reading(\.lowPower))
            }.toggleStyle(SwitchStyle()).padding(12).rowGroup()
            Spacer()
            HStack {
                Text("Battery level")
                Spacer()
                Text("\(session.readings.battery)%").fontWeight(.semibold).monospacedDigit().foregroundStyle(p.accent)
            }
            PercentTrack(title: "Battery level", value: session.readings.battery, range: 0...100, step: 1) { value in
                session.update { $0.battery = value }
                session.useLivePower(false)
            }
            Spacer()
            HStack {
                Text("Simulate heat")
                Spacer()
                if session.liveThermal {
                    Text("Currently live").font(.caption).foregroundStyle(p.secondary)
                } else {
                    Button("Use live readings") { session.useLiveThermal(true) }.buttonStyle(Press(plate: true)).foregroundStyle(p.accent)
                }
            }.padding(.bottom, 6)
            Segments(items: Heat.allCases, selection: session.heat, label: { $0.rawValue }) { heat in
                session.update { $0.heat = heat }
                session.useLiveThermal(false)
            }
            Spacer()
            Text("Simulate a Claude session").padding(.bottom, 6)
            Segments(items: AgentPhase.allCases, selection: session.enabled && session.agents ? session.agent : .idle,
                     label: { $0.rawValue }) { phase in
                if phase != .idle || (session.enabled && session.agents) { session.simulate(phase) }
            }
            Spacer()
            HStack {
                Button("Reset simulation") { session.resetDemo() }.foregroundStyle(p.secondary)
                Spacer()
                Button("Jump to last 10s") { session.skipToEnd() }
                    .disabled(!session.canExtend).opacity(session.canExtend ? 1 : 0.4)
            }.buttonStyle(Press(plate: true)).frame(height: 23)
        }
    }
}
