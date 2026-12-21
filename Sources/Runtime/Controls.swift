import SwiftUI

// @State needs the SwiftUI macro plugin, which only ships with Xcode; a tiny observable works everywhere.
@MainActor final class Hover<Value: Equatable>: ObservableObject {
    @Published var value: Value
    init(_ value: Value) { self.value = value }
}

struct Palette {
    let dark: Bool
    init(_ scheme: ColorScheme) { dark = scheme == .dark }
    var ink: Color { dark ? .white : Color(white: 0.09) }
    var secondary: Color { ink.opacity(dark ? 0.62 : 0.70) }
    var faint: Color { ink.opacity(dark ? 0.105 : 0.085) }
    var surface: Color { .white.opacity(dark ? 0.056 : 0.40) }
    var edge: Color { .white.opacity(dark ? 0.14 : 0.65) }
    var accent: Color { dark ? .runtimeBlue : Color(red: 0.0, green: 0.35, blue: 0.76) }
    var control: Color { dark ? .runtimeBlue : Color(red: 0.0, green: 0.52, blue: 1.0) }
    var buttonInk: Color { dark ? Color(red: 0.025, green: 0.08, blue: 0.17) : .white }
    var good: Color { dark ? .healthy : Color(red: 0.03, green: 0.42, blue: 0.25) }
    var alert: Color { dark ? .coral : Color(red: 0.68, green: 0.18, blue: 0.06) }
    var solid: Color { dark ? Color(white: 0.12) : Color(white: 0.95) }
}

private struct ProofKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    // ImageRenderer doesn't sample a desktop behind the popover.
    var proofing: Bool {
        get { self[ProofKey.self] }
        set { self[ProofKey.self] = newValue }
    }
}

extension View {
    func rowGroup(radius: CGFloat = 12) -> some View {
        modifier(RowSurface(radius: radius))
    }
}

private struct RowSurface: ViewModifier {
    @Environment(\.colorScheme) var scheme
    var radius: CGFloat
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content.background(Palette(scheme).surface, in: shape)
            .overlay(shape.strokeBorder(Palette(scheme).edge.opacity(0.48), lineWidth: 0.65))
    }
}

struct GlassPill: ViewModifier {
    @Environment(\.colorScheme) var scheme
    @Environment(\.accessibilityReduceMotion) var reduced
    @Environment(\.accessibilityReduceTransparency) var opaque
    @Environment(\.proofing) var proof
    var accented = false
    @ViewBuilder func body(content: Content) -> some View {
        let p = Palette(scheme)
        if #available(macOS 26, *), !opaque, !proof {
            content
                .background {
                    if accented { Capsule().fill(p.control.gradient) }
                }
                .glassEffect(.regular.interactive(!reduced), in: .capsule)
        } else {
            content.background {
                Capsule().fill(accented ? p.control : (opaque ? p.solid : .white.opacity(p.dark ? 0.14 : 0.72)))
                    .overlay(Capsule().strokeBorder(LinearGradient(colors: [.white.opacity(0.48), p.edge],
                                                           startPoint: .top, endPoint: .bottom), lineWidth: 0.7))
                    .shadow(color: .black.opacity(0.09), radius: 2, y: 1)
            }
        }
    }
}

// Hover lifts a button slightly and brightens it; plate adds a soft capsule behind text-only buttons.
struct Press: ButtonStyle {
    var plate = false
    func makeBody(configuration: Configuration) -> some View {
        PressBody(configuration: configuration, plate: plate)
    }
}

private struct PressBody: View {
    let configuration: ButtonStyleConfiguration
    let plate: Bool
    @StateObject private var hover = Hover(false)
    private var hovering: Bool { hover.value }
    @Environment(\.isEnabled) private var enabled
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduced
    var body: some View {
        let hot = hovering && enabled
        let pressed = configuration.isPressed
        configuration.label
            .background {
                if plate {
                    Capsule().fill(Palette(scheme).faint).padding(.horizontal, -7).padding(.vertical, -3)
                        .opacity(hot ? 1 : 0)
                }
            }
            .brightness(hot && !pressed ? (scheme == .dark ? 0.07 : 0.04) : 0)
            .opacity(pressed ? 0.64 : 1)
            .scaleEffect(reduced ? 1 : (pressed ? 0.96 : (hot && !plate ? 1.035 : 1)))
            .onHover { hover.value = $0 }
            .animation(reduced ? .easeInOut(duration: 0.12) : .spring(response: 0.28, dampingFraction: 0.7), value: hot)
            .animation(reduced ? .easeInOut(duration: 0.12) : .spring(response: 0.31, dampingFraction: 0.72), value: pressed)
    }
}

// Liquid Glass on macOS 26 and later, the frosted material before that.
struct GlassBackdrop<S: Shape>: View {
    let shape: S
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        if #available(macOS 26, *) {
            Color.clear.glassEffect(.regular, in: shape)
        } else {
            shape.fill(.ultraThinMaterial)
        }
    }
}

struct SwitchStyle: ToggleStyle {
    var large = false
    func makeBody(configuration: Configuration) -> some View {
        SwitchBody(configuration: configuration, large: large)
    }
}

private struct SwitchBody: View {
    let configuration: ToggleStyleConfiguration
    var large: Bool
    @StateObject private var hover = Hover(false)
    private var hovering: Bool { hover.value }
    @Environment(\.colorScheme) var scheme
    @Environment(\.accessibilityReduceMotion) var reduced
    var body: some View {
        let w: CGFloat = large ? 40 : 28
        let h: CGFloat = large ? 23 : 17
        let isOn = configuration.isOn
        return Button {
            configuration.$isOn.wrappedValue.toggle()
        } label: {
            HStack(spacing: 8) {
                if !large {
                    configuration.label
                    Spacer(minLength: 0)
                }
                ZStack {
                    Capsule().fill(isOn ? Palette(scheme).control : Palette(scheme).ink.opacity(0.18))
                        .overlay(Capsule().strokeBorder(.white.opacity(0.18), lineWidth: 0.6))
                    if reduced {
                        thumb(h).offset(x: (w-h)/2).opacity(isOn ? 1 : 0)
                        thumb(h).offset(x: -(w-h)/2).opacity(isOn ? 0 : 1)
                    } else {
                        thumb(h).offset(x: (isOn ? 1 : -1)*(w-h)/2)
                    }
                }.frame(width: w, height: h)
                    .brightness(hovering ? (scheme == .dark ? 0.06 : -0.03) : 0)
            }.contentShape(Rectangle())
        }.buttonStyle(.plain)
            .onHover { hover.value = $0 }
            .animation(.easeOut(duration: 0.15), value: hovering)
            .animation(reduced ? .easeInOut(duration: 0.16) : .spring(response: 0.44, dampingFraction: 0.71), value: isOn)
            .accessibilityRepresentation {
                Toggle(isOn: configuration.$isOn) { configuration.label }.toggleStyle(.switch)
            }
    }
    private func thumb(_ h: CGFloat) -> some View {
        Circle().fill(.white).frame(width: h - 4, height: h - 4)
            .scaleEffect(hovering && !reduced ? 1.08 : 1)
            .shadow(color: .black.opacity(0.18), radius: 1.5, y: 1)
    }
}

struct Segments<Option: Hashable>: View {
    var items: [Option]
    var selection: Option
    var label: (Option) -> String
    var pick: (Option) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.colorScheme) private var scheme
    @StateObject private var hover = Hover<Option?>(nil)
    private var hovered: Option? { hover.value }
    private var index: Int { items.firstIndex(of: selection) ?? -1 }

    private func selectionPill(_ p: Palette) -> some View {
        Capsule()
            .fill(LinearGradient(colors: [.white.opacity(p.dark ? 0.23 : 0.98),
                                           .white.opacity(p.dark ? 0.14 : 0.76)],
                                 startPoint: .top, endPoint: .bottom))
            .overlay(Capsule().strokeBorder(p.edge, lineWidth: 0.7))
            .shadow(color: .black.opacity(0.11), radius: 2, y: 1)
    }
    var body: some View {
        let p = Palette(scheme)
        // A glassEffect on the label's own background can cover the text on macOS.
        // Keep a single track below a fixed set of equally sized hit targets.
        HStack(spacing: 0) {
            ForEach(items, id: \.self) { item in
                let chosen = selection == item
                Button {
                    pick(item)
                } label: {
                    Text(label(item))
                        .font(.system(size: label(item) == "∞" ? 17 : 11.5, weight: .semibold))
                        .foregroundStyle(chosen || hovered == item ? p.ink : p.secondary)
                        .lineLimit(1).minimumScaleFactor(0.80)
                        .frame(minWidth: 0, maxWidth: .infinity).frame(height: 25)
                        .background {
                            if !chosen {
                                Capsule().fill(p.faint).opacity(hovered == item ? 1 : 0)
                            }
                        }
                        .contentShape(Rectangle())
                        .onHover { inside in
                            if inside { hover.value = item } else if hover.value == item { hover.value = nil }
                        }
                        .animation(.easeOut(duration: 0.15), value: hovered)
                }.buttonStyle(.plain)
                    .accessibilityLabel(label(item) == "∞" ? "Until stopped" : label(item))
                    .accessibilityAddTraits(chosen ? .isSelected : [])
            }
        }
        .background {
            GeometryReader { geometry in
                let width = geometry.size.width / CGFloat(max(1, items.count))
                if index == -1 {
                    Color.clear
                } else if reduced {
                    ForEach(items.indices, id: \.self) { i in
                        selectionPill(p).frame(width: width).offset(x: width * CGFloat(i))
                            .opacity(index == i ? 1 : 0)
                    }
                } else {
                    selectionPill(p).frame(width: width).offset(x: width * CGFloat(index))
                }
            }.allowsHitTesting(false).accessibilityHidden(true)
        }
        .padding(3).background(Color.black.opacity(p.dark ? 0.16 : 0.075), in: Capsule())
        .animation(reduced ? .easeInOut(duration: 0.18) : .spring(response: 0.50, dampingFraction: 0.72),
                   value: selection)
    }
}

struct PercentTrack: View {
    let title: String
    var value: Int
    var range: ClosedRange<Int>
    var step: Int
    var units = "percent"
    var set: (Int) -> Void
    @GestureState private var dragging = false
    @Environment(\.colorScheme) var scheme
    @Environment(\.accessibilityReduceMotion) var reduced

    var body: some View {
        GeometryReader { proxy in
            let width = max(1, proxy.size.width - 16)
            let count = max(1, CGFloat(range.upperBound - range.lowerBound))
            let x = width * CGFloat(value - range.lowerBound)/count
            ZStack(alignment: .leading) {
                Capsule().fill(Palette(scheme).ink.opacity(0.16)).frame(height: 4)
                Capsule().fill(Palette(scheme).control).frame(width: x+8, height: 4)
                Circle().fill(.white)
                    .overlay(Circle().strokeBorder(.black.opacity(0.09), lineWidth: 0.6))
                    .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
                    .frame(width: 16, height: 16)
                    .scaleEffect(dragging && !reduced ? 1.15 : 1)
                    .animation(.spring(response: 0.36, dampingFraction: 0.76), value: dragging)
                    .offset(x: x)
            }.frame(height: 24).contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).updating($dragging) { _, down, _ in down = true }.onChanged { change in
                    let position = min(1, max(0, (change.location.x - 8) / width))
                    set(min(range.upperBound, range.lowerBound + Int((position * count / CGFloat(step)).rounded()) * step))
                })
        }.frame(height: 24)
        .focusable()
        .onMoveCommand { direction in
            if direction == .right || direction == .up { set(min(value + step, range.upperBound)) }
            if direction == .left || direction == .down { set(max(value - step, range.lowerBound)) }
        }.accessibilityRepresentation {
            Slider(value: Binding(get: { Double(value) }, set: { set(Int($0)) }),
                   in: Double(range.lowerBound)...Double(range.upperBound), step: Double(step)) { Text(title) }
                .accessibilityValue("\(value) \(units)")
        }
    }
}
