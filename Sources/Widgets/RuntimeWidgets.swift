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
                // Expanded: no app logo, per the mockups.
                DynamicIslandExpandedRegion(.leading) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(state.title).font(.system(size: 17, weight: .semibold)).lineLimit(1)
                        Text(state.detail).font(.system(size: 13.5)).foregroundStyle(.secondary)
                            .lineLimit(1).minimumScaleFactor(0.85)
                    }.padding(.leading, 6).padding(.top, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    ClockText(state: state, size: 34).foregroundStyle(state.tint).padding(.trailing, 6).padding(.top, 2)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack(spacing: 10) {
                        Text(state.stats).font(.system(size: 13.5)).foregroundStyle(.secondary).monospacedDigit()
                        Spacer()
                        ActionButtons(state: state)
                    }.padding(.horizontal, 6).padding(.top, 12).padding(.bottom, 6)
                }
            } compactLeading: {
                Glyph(state: state).frame(width: 16, height: 16)
            } compactTrailing: {
                ClockText(state: state, size: 14).foregroundStyle(state.tint).frame(maxWidth: 70)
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
    var title: String {
        switch kind {
        case .timed, .untilStopped: "Keeping Mac awake"
        case .agentWorking: "Claude is working"
        case .agentWaiting: "Claude is waiting for you"
        case .finished: "Sleep allowed again"
        }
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
        .font(.system(size: size, weight: .semibold, design: .rounded))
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
                pill("Start again", RuntimeURL.start, accent: true)
            case .timed:
                pill("+1 hr", RuntimeURL.extend, accent: false)
                pill("Stop", RuntimeURL.stop, accent: true)
            default:
                pill("Stop", RuntimeURL.stop, accent: true)
            }
        }
    }
    private func pill(_ title: String, _ url: URL, accent: Bool) -> some View {
        Link(destination: url) {
            Text(title).font(.system(size: 14, weight: .semibold))
                .foregroundStyle(accent ? Color.black : .white)
                .padding(.horizontal, 14).frame(height: 30)
                .background(Capsule().fill(accent ? state.tint : Color.white.opacity(0.16)))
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
            ClockText(state: state, size: 22).foregroundStyle(state.tint)
        }
        .padding(14)
        .foregroundStyle(.white)
    }
}
