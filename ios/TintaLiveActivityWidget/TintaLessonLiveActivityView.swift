import ActivityKit
import SwiftUI
import WidgetKit

@available(iOS 16.1, *)
struct TintaLessonLiveActivityWidget: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: TintaLessonActivityAttributes.self) { context in
      TintaLockScreenBannerView(state: context.state)
        .activityBackgroundTint(Color.black.opacity(0.88))
        .activitySystemActionForegroundColor(.white)
    } dynamicIsland: { context in
      let accent = tintaColorFromArgb(context.state.accentHex)
      let startDate = Date(timeIntervalSince1970: context.state.startTimestamp)
      let endDate = Date(timeIntervalSince1970: max(context.state.endTimestamp, context.state.startTimestamp + 1))
      let displayTitle = tintaDisplayTitle(for: context.state)

      return DynamicIsland {
        DynamicIslandExpandedRegion(.leading) {
          VStack(alignment: .leading, spacing: 2) {
            Text(displayTitle)
              .font(.system(size: 15, weight: .bold))
              .foregroundStyle(.white)
              .lineLimit(1)
            if !context.state.roomName.isEmpty {
              Text(context.state.roomName)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white.opacity(0.68))
                .lineLimit(1)
            }
          }
        }
        DynamicIslandExpandedRegion(.trailing) {
          Text(timerInterval: startDate...endDate, countsDown: true)
            .font(.system(size: 14, weight: .bold, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(accent)
            .multilineTextAlignment(.trailing)
        }
        DynamicIslandExpandedRegion(.bottom) {
          ProgressView(timerInterval: startDate...endDate, countsDown: false)
            .progressViewStyle(.linear)
            .tint(accent)
            .padding(.top, 2)
        }
      } compactLeading: {
        HStack(spacing: 4) {
          Circle()
            .fill(accent)
            .frame(width: 6, height: 6)
          Text(context.state.periodNumber > 0 ? "\(context.state.periodNumber)." : "•")
            .font(.system(size: 12, weight: .bold, design: .rounded))
            .foregroundStyle(.white)
        }
      } compactTrailing: {
        Text(timerInterval: startDate...endDate, countsDown: true)
          .font(.system(size: 12, weight: .bold, design: .rounded))
          .monospacedDigit()
          .foregroundStyle(accent)
          .frame(maxWidth: 46)
      } minimal: {
        Text(context.state.periodNumber > 0 ? "\(context.state.periodNumber)." : "•")
          .font(.system(size: 12, weight: .bold, design: .rounded))
          .foregroundStyle(accent)
      }
      .keylineTint(accent)
    }
  }
}

@available(iOS 16.1, *)
private struct TintaLockScreenBannerView: View {
  let state: TintaLessonActivityAttributes.ContentState

  var body: some View {
    let accent = tintaColorFromArgb(state.accentHex)
    let startDate = Date(timeIntervalSince1970: state.startTimestamp)
    let endDate = Date(timeIntervalSince1970: max(state.endTimestamp, state.startTimestamp + 1))
    let displayTitle = tintaDisplayTitle(for: state)

    VStack(alignment: .leading, spacing: 8) {
      HStack(alignment: .center, spacing: 10) {
        VStack(alignment: .leading, spacing: 2) {
          Text(displayTitle)
            .font(.system(size: 16, weight: .bold))
            .foregroundStyle(.white)
            .lineLimit(1)
          if !state.roomName.isEmpty {
            Text(state.roomName)
              .font(.system(size: 12, weight: .medium))
              .foregroundStyle(.white.opacity(0.68))
              .lineLimit(1)
          }
        }

        Spacer(minLength: 8)

        Text(timerInterval: startDate...endDate, countsDown: true)
          .font(.system(size: 15, weight: .bold, design: .rounded))
          .monospacedDigit()
          .foregroundStyle(accent)
          .multilineTextAlignment(.trailing)
      }

      ProgressView(timerInterval: startDate...endDate, countsDown: false)
        .progressViewStyle(.linear)
        .tint(accent)
    }
    .padding(.horizontal, 16)
    .padding(.vertical, 12)
  }
}

@available(iOS 16.1, *)
private func tintaDisplayTitle(for state: TintaLessonActivityAttributes.ContentState) -> String {
  if state.phase == "break" {
    return "Szünet • \(state.subjectName)"
  }
  return state.subjectName
}

private func tintaColorFromArgb(_ argb: Int) -> Color {
  let r = Double((argb >> 16) & 0xFF) / 255.0
  let g = Double((argb >> 8) & 0xFF) / 255.0
  let b = Double(argb & 0xFF) / 255.0
  return Color(red: r, green: g, blue: b)
}
