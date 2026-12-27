import ActivityKit
import SwiftUI
import WidgetKit

@available(iOS 16.1, *)
struct TintaLessonLiveActivityWidget: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: TintaLessonActivityAttributes.self) { context in
      TintaLockScreenBannerView(state: context.state)
        .activityBackgroundTint(Color(red: 0.05, green: 0.07, blue: 0.09).opacity(0.88))
        .activitySystemActionForegroundColor(.white)
    } dynamicIsland: { context in
      let accent = tintaColorFromArgb(context.state.accentHex)
      let startDate = Date(timeIntervalSince1970: context.state.startTimestamp)
      let endDate = Date(timeIntervalSince1970: max(context.state.endTimestamp, context.state.startTimestamp + 1))

      return DynamicIsland {
        DynamicIslandExpandedRegion(.leading) {
          HStack(spacing: 6) {
            ZStack {
              Circle()
                .fill(accent.opacity(0.24))
                .frame(width: 28, height: 28)
              Text(context.state.periodNumber > 0 ? "\(context.state.periodNumber)." : "•")
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .foregroundStyle(accent)
            }
            Text(context.state.statusLabel.uppercased())
              .font(.system(size: 10, weight: .heavy))
              .foregroundStyle(accent)
              .lineLimit(1)
          }
        }
        DynamicIslandExpandedRegion(.trailing) {
          Text(timerInterval: startDate...endDate, countsDown: true)
            .font(.system(size: 13, weight: .bold, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(.white)
            .multilineTextAlignment(.trailing)
        }
        DynamicIslandExpandedRegion(.center) {
          VStack(alignment: .leading, spacing: 2) {
            Text(context.state.subjectName)
              .font(.system(size: 15, weight: .bold))
              .foregroundStyle(.white)
              .lineLimit(1)
            if !context.state.roomName.isEmpty {
              Text("Terem: \(context.state.roomName)")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(0.72))
                .lineLimit(1)
            }
          }
          .frame(maxWidth: .infinity, alignment: .leading)
        }
        DynamicIslandExpandedRegion(.bottom) {
          VStack(alignment: .leading, spacing: 6) {
            ProgressView(timerInterval: startDate...endDate, countsDown: false)
              .progressViewStyle(.linear)
              .tint(accent)
            if !context.state.nextSubject.isEmpty {
              Text("Következő: \(context.state.nextSubject)")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white.opacity(0.70))
                .lineLimit(1)
            }
          }
        }
      } compactLeading: {
        HStack(spacing: 4) {
          Circle()
            .fill(accent)
            .frame(width: 7, height: 7)
          Text(context.state.periodNumber > 0 ? "\(context.state.periodNumber)." : "T")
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
        Text(context.state.periodNumber > 0 ? "\(context.state.periodNumber)." : "T")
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

    VStack(alignment: .leading, spacing: 10) {
      HStack(alignment: .center, spacing: 10) {
        ZStack {
          Circle()
            .fill(accent.opacity(0.22))
            .frame(width: 36, height: 36)
            .overlay(
              Circle()
                .stroke(accent.opacity(0.45), lineWidth: 1)
            )
          Text(state.periodNumber > 0 ? "\(state.periodNumber)." : "•")
            .font(.system(size: 15, weight: .heavy, design: .rounded))
            .foregroundStyle(accent)
        }

        VStack(alignment: .leading, spacing: 2) {
          Text(state.statusLabel.uppercased())
            .font(.system(size: 10, weight: .heavy))
            .tracking(0.8)
            .foregroundStyle(accent)
          Text(state.subjectName)
            .font(.system(size: 16, weight: .bold))
            .foregroundStyle(.white)
            .lineLimit(1)
        }

        Spacer(minLength: 8)

        VStack(alignment: .trailing, spacing: 2) {
          Text(timerInterval: startDate...endDate, countsDown: true)
            .font(.system(size: 16, weight: .heavy, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(.white)
            .multilineTextAlignment(.trailing)
          if !state.roomName.isEmpty {
            Text(state.roomName)
              .font(.system(size: 11, weight: .semibold))
              .foregroundStyle(.white.opacity(0.68))
              .lineLimit(1)
          }
        }
      }

      ProgressView(timerInterval: startDate...endDate, countsDown: false)
        .progressViewStyle(.linear)
        .tint(accent)

      if !state.nextSubject.isEmpty {
        HStack {
          Text("Következő: \(state.nextSubject)")
            .font(.system(size: 11.5, weight: .semibold))
            .foregroundStyle(.white.opacity(0.72))
            .lineLimit(1)
          Spacer()
          Text("Tinta Napló")
            .font(.system(size: 10.5, weight: .bold))
            .foregroundStyle(.white.opacity(0.45))
        }
      }
    }
    .padding(.horizontal, 16)
    .padding(.vertical, 14)
  }
}

private func tintaColorFromArgb(_ argb: Int) -> Color {
  let r = Double((argb >> 16) & 0xFF) / 255.0
  let g = Double((argb >> 8) & 0xFF) / 255.0
  let b = Double(argb & 0xFF) / 255.0
  return Color(red: r, green: g, blue: b)
}
