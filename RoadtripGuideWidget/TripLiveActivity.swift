import ActivityKit
import SwiftUI
import WidgetKit

@main
struct RoadtripWidgets: WidgetBundle {
    var body: some Widget {
        TripLiveActivity()
    }
}

/// The trip on the lock screen, in the Dynamic Island, and, through the small family,
/// on Apple Watch and the CarPlay dashboard. Same highway-sign look as the app.
struct TripLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: TripActivityAttributes.self) { context in
            TripSign(state: context.state)
                .activityBackgroundTint(signGreen)
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    ArrowBadge(arrow: context.state.arrow, isPlaying: context.state.isPlaying)
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(context.state.title).font(.headline).lineLimit(2)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Text(context.state.line).font(.subheadline)
                }
            } compactLeading: {
                ArrowBadge(arrow: context.state.arrow, isPlaying: context.state.isPlaying)
            } compactTrailing: {
                Text(context.state.title).font(.caption.bold()).lineLimit(1).frame(maxWidth: 90)
            } minimal: {
                ArrowBadge(arrow: context.state.arrow, isPlaying: context.state.isPlaying)
            }
            .keylineTint(signGreen)
        }
        .supplementalActivityFamilies([.small])
    }
}

private let signGreen = Color(red: 9 / 255, green: 90 / 255, blue: 65 / 255)

struct TripSign: View {
    let state: TripActivityAttributes.ContentState
    @Environment(\.activityFamily) private var family

    var body: some View {
        HStack(spacing: 12) {
            if let arrow = state.arrow {
                Image(systemName: arrow.symbol)
                    .font(.system(size: family == .small ? 28 : 40, weight: .black))
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(state.line)
                    .font(family == .small ? .caption.bold() : .subheadline.bold())
                    .textCase(.uppercase)
                Text(state.title)
                    .font(family == .small ? .headline : .title2.bold())
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(.white)
        .padding(family == .small ? 8 : 16)
        .accessibilityElement(children: .combine)
    }
}

struct ArrowBadge: View {
    let arrow: TripActivityAttributes.ContentState.Arrow?
    let isPlaying: Bool

    var body: some View {
        Image(systemName: arrow?.symbol ?? (isPlaying ? "waveform" : "car.fill"))
            .font(.body.bold())
            .foregroundStyle(.white)
            .padding(4)
            .background(signGreen, in: Circle())
            .accessibilityLabel(label)
    }

    private var label: String {
        switch arrow {
        case .left: "On your left"
        case .right: "On your right"
        case .ahead: "Ahead"
        case nil: "Roadtrip Guide"
        }
    }
}
