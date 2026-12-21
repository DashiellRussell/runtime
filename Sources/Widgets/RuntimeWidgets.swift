import SwiftUI
import WidgetKit
import ActivityKit

@main struct RuntimeWidgets: WidgetBundle {
    var body: some Widget { RuntimeLiveActivity() }
}

typealias RuntimeState = RuntimeActivityAttributes.ContentState

struct RuntimeLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: RuntimeActivityAttributes.self) { context in
            BannerView(state: context.state)
                .activityBackgroundTint(Color.black.opacity(0.55))
                .activitySystemActionForegroundColor(.white)
                .widgetURL(RuntimeURL.open)
        } dynamicIsland: { context in
            let state = context.state
            return DynamicIsland {
                // Expanded: one full-width card laid out like the mockup, no app logo.
                DynamicIslandExpandedRegion(.bottom) {
                    ExpandedCard(state: state)
                }
            } compactLeading: {
                Glyph(state: state).frame(width: 16, height: 16)
            } compactTrailing: {
                ClockText(state: state, size: 14).foregroundStyle(state.clockColor).frame(maxWidth: 70)
            } minimal: {
                Glyph(state: state).frame(width: 16, height: 16)
            }
            .keylineTint(state.tint)
            .widgetURL(RuntimeURL.open)
        }
    }
}

extension RuntimeState {
    var tint: Color {
        if warning || kind == .agentWaiting { return .coral }
        if kind == .finished { return .white.opacity(0.85) }
        return .runtimeBlue
    }
    // The countdown is white, as in the mockup; coral only when it needs attention.
    var clockColor: Color { warning || kind == .agentWaiting ? .coral : .white }
    var title: String {
        switch kind {
        case .timed, .untilStopped: "Keeping Mac awake"
        case .agentWorking: "Claude is working"
        case .agentWaiting: "Claude is waiting for you"
        case .finished: "Sleep allowed again"
        }
    }
}

private let secondaryGrey = Color(red: 0.63, green: 0.63, blue: 0.65)
private let pillGrey = Color(red: 0.17, green: 0.17, blue: 0.18)

// Title and status beside the timer, a time-left bar, then readings and buttons.
struct ExpandedCard: View {
    let state: RuntimeState
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(state.title).font(.system(size: 16, weight: .semibold)).lineLimit(1)
                    Text(state.detail).font(.system(size: 13)).foregroundStyle(secondaryGrey)
                        .lineLimit(1).minimumScaleFactor(0.85)
                }
                Spacer(minLength: 8)
                ClockText(state: state, size: 32).foregroundStyle(state.clockColor)
            }
            TimeBar(state: state)
            HStack(spacing: 8) {
                Text(state.stats).font(.system(size: 13)).foregroundStyle(secondaryGrey)
                    .monospacedDigit().lineLimit(1)
                Spacer(minLength: 8)
                ActionButtons(state: state)
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 10).padding(.top, 6).padding(.bottom, 8)
    }
}

// Time left for a timed session (the system moves it on its own); full otherwise.
struct TimeBar: View {
    let state: RuntimeState
    var body: some View {
        Group {
            if state.kind == .timed, let end = state.endsAt, end > state.startedAt, end > .now {
                ProgressView(timerInterval: state.startedAt...end, countsDown: true) { EmptyView() } currentValueLabel: { EmptyView() }
            } else {
                ProgressView(value: state.kind == .finished ? 0 : 1)
            }
        }
        .progressViewStyle(.linear)
        .tint(state.tint)
        .labelsHidden()
    }
}

// The half-full hourglass; drained (sand at the bottom) once the session has ended.
struct Glyph: View {
    let state: RuntimeState
    var body: some View {
        Hourglass(tint: state.tint, filled: true, small: true, drain: state.kind == .finished ? 1 : 0)
    }
}

// Counts on screen by itself between updates.
struct ClockText: View {
    let state: RuntimeState
    let size: CGFloat
    var body: some View {
        Group {
            switch state.kind {
            case .timed:
                if let end = state.endsAt, end > .now {
                    Text(timerInterval: Date.now...end, countsDown: true)
                } else {
                    Text("0:00")
                }
            case .untilStopped, .agentWorking:
                Text(state.startedAt, style: .timer)
            case .agentWaiting:
                Text("?")
            case .finished:
                Text("Done")
            }
        }
        .font(.system(size: size, weight: .semibold))
        .monospacedDigit()
        .multilineTextAlignment(.trailing)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }
}

struct ActionButtons: View {
    let state: RuntimeState
    var body: some View {
        HStack(spacing: 6) {
            switch state.kind {
            case .finished:
                pill("Start again", RuntimeURL.start, accent: false)
            case .timed:
                pill("+1 hr", RuntimeURL.extend, accent: true)
                pill("Stop", RuntimeURL.stop, accent: false)
            default:
                pill("Stop", RuntimeURL.stop, accent: false)
            }
        }
    }
    private func pill(_ title: String, _ url: URL, accent: Bool) -> some View {
        Link(destination: url) {
            Text(title).font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 16).frame(height: 32)
                .background(Capsule().fill(accent ? state.tint : pillGrey))
        }
    }
}

// Notification Center and, on Macs without a notch, the menu bar's expanded view.
struct BannerView: View {
    let state: RuntimeState
    var body: some View {
        HStack(spacing: 12) {
            Glyph(state: state).frame(width: 26, height: 26)
            VStack(alignment: .leading, spacing: 2) {
                Text(state.title).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                Text(state.kind == .finished ? state.detail : state.detail + " · " + state.stats)
                    .font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            ClockText(state: state, size: 24).foregroundStyle(state.clockColor)
        }
        .padding(14)
        .foregroundStyle(.white)
    }
}
