import Foundation
import UIKit
#if canImport(ActivityKit)
import ActivityKit
#endif

/// Manages iOS ActivityKit Live Activities for Tinta Napló's ongoing/upcoming
/// school lessons, syncing timetable snapshots from Flutter and keeping the
/// Lock Screen & Dynamic Island up to date.
@objc final class NativeIosLiveActivityManager: NSObject {
  @objc static let shared = NativeIosLiveActivityManager()

  static let appGroupId = "group.hu.mlnlbrt.tintanaplo"
  private static let keyTimetableJson = "tinta_live_timetable_json_v1"
  private static let keyAccentArgb = "tinta_live_accent_argb_v1"
  private static let keyEnabled = "tinta_live_activity_enabled_v1"
  private static let defaultAccentArgb: Int = 0xFF38BDF8

  private var defaults: UserDefaults {
    UserDefaults(suiteName: Self.appGroupId) ?? UserDefaults.standard
  }

  private struct ParsedLesson {
    let subjectName: String
    let roomName: String
    let teacher: String
    let lessonNumber: Int
    let startMs: Double
    let endMs: Double
    let cancelled: Bool
  }

  func areActivitiesEnabled() -> Bool {
    #if canImport(ActivityKit)
    if #available(iOS 16.1, *) {
      return ActivityAuthorizationInfo().areActivitiesEnabled
    }
    #endif
    return false
  }

  func isLiveActivityPreferenceEnabled() -> Bool {
    if defaults.object(forKey: Self.keyEnabled) == nil {
      return false
    }
    return defaults.bool(forKey: Self.keyEnabled)
  }

  func setLiveActivityEnabled(_ enabled: Bool) -> Bool {
    defaults.set(enabled, forKey: Self.keyEnabled)
    defaults.synchronize()
    if !enabled {
      endAllActivities()
      return true
    }
    return refreshLiveUpdateNow()
  }

  func syncTimetableData(
    timetableJson: String,
    accentColorArgb: Int?,
    liveActivityEnabled: Bool?,
    preserveExistingIfEmpty: Bool = true
  ) -> Bool {
    if let accent = accentColorArgb {
      defaults.set(accent, forKey: Self.keyAccentArgb)
    }
    if let enabled = liveActivityEnabled {
      defaults.set(enabled, forKey: Self.keyEnabled)
    }

    let parsedIncoming = parseLessons(from: timetableJson)
    if !parsedIncoming.isEmpty || !preserveExistingIfEmpty {
      defaults.set(timetableJson, forKey: Self.keyTimetableJson)
    }
    defaults.synchronize()

    if !isLiveActivityPreferenceEnabled() {
      endAllActivities()
      return true
    }
    return refreshLiveUpdateNow()
  }

  @discardableResult
  func refreshLiveUpdateNow() -> Bool {
    guard isLiveActivityPreferenceEnabled() else {
      endAllActivities()
      return false
    }
    guard let json = defaults.string(forKey: Self.keyTimetableJson), !json.isEmpty else {
      return false
    }
    let lessons = parseLessons(from: json)
    let accent = defaults.object(forKey: Self.keyAccentArgb) as? Int ?? Self.defaultAccentArgb
    return applyStateForLessons(lessons, accentArgb: accent)
  }

  @discardableResult
  func triggerTestLiveActivity(accentColorArgb: Int? = nil) -> Bool {
    #if canImport(ActivityKit)
    if #available(iOS 16.1, *) {
      guard ActivityAuthorizationInfo().areActivitiesEnabled else {
        return false
      }
      let nowSec = Date().timeIntervalSince1970
      let startSec = nowSec - (12 * 60)
      let endSec = nowSec + (33 * 60)
      let accent = accentColorArgb
        ?? (defaults.object(forKey: Self.keyAccentArgb) as? Int)
        ?? Self.defaultAccentArgb
      let state = TintaLessonActivityAttributes.ContentState(
        phase: "ongoing",
        subjectName: "Matematika (Teszt)",
        periodNumber: 3,
        roomName: "B-204",
        teacherName: "Tinta Napló",
        nextSubject: "Fizika • 10:50",
        statusLabel: "Folyamatban",
        startTimestamp: startSec,
        endTimestamp: endSec,
        accentHex: accent
      )
      startOrUpdateActivity(state: state, staleDate: Date(timeIntervalSince1970: endSec + 60))
      return true
    }
    #endif
    return false
  }

  func endAllActivities() {
    #if canImport(ActivityKit)
    if #available(iOS 16.1, *) {
      let existing = Activity<TintaLessonActivityAttributes>.activities
      guard !existing.isEmpty else { return }
      Task {
        for activity in existing {
          if #available(iOS 16.2, *) {
            await activity.end(nil, dismissalPolicy: .immediate)
          } else {
            await activity.end(dismissalPolicy: .immediate)
          }
        }
      }
    }
    #endif
  }

  private func parseLessons(from json: String) -> [ParsedLesson] {
    guard let data = json.data(using: .utf8),
          let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let rawList = root["lessons"] as? [[String: Any]] else {
      return []
    }
    var out: [ParsedLesson] = []
    for item in rawList {
      let subject = (item["subjectName"] as? String ?? item["name"] as? String ?? "")
        .trimmingCharacters(in: .whitespacesAndNewlines)
      let startMs = (item["startMs"] as? NSNumber)?.doubleValue ?? 0
      let endMs = (item["endMs"] as? NSNumber)?.doubleValue ?? 0
      if subject.isEmpty || startMs <= 0 || endMs <= startMs {
        continue
      }
      let cancelled = (item["cancelled"] as? Bool) ?? false
      let room = (item["roomName"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
      let teacher = (item["teacher"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
      let period = (item["lessonNumber"] as? NSNumber)?.intValue ?? 0
      out.append(
        ParsedLesson(
          subjectName: subject,
          roomName: room,
          teacher: teacher,
          lessonNumber: period,
          startMs: startMs,
          endMs: endMs,
          cancelled: cancelled
        )
      )
    }
    return out.sorted { $0.startMs < $1.startMs }
  }

  private func applyStateForLessons(_ lessons: [ParsedLesson], accentArgb: Int) -> Bool {
    #if canImport(ActivityKit)
    if #available(iOS 16.1, *) {
      guard ActivityAuthorizationInfo().areActivitiesEnabled else {
        return false
      }
      let nowMs = Date().timeIntervalSince1970 * 1000.0
      let activeLessons = lessons.filter { !$0.cancelled }
      guard !activeLessons.isEmpty else {
        endAllActivities()
        return false
      }

      let timeFmt = DateFormatter()
      timeFmt.dateFormat = "HH:mm"

      // 1. Ongoing lesson
      if let ongoingIdx = activeLessons.firstIndex(where: { $0.startMs <= nowMs && nowMs < $0.endMs }) {
        let current = activeLessons[ongoingIdx]
        let nextLesson = (ongoingIdx + 1 < activeLessons.count) ? activeLessons[ongoingIdx + 1] : nil
        let nextLabel: String
        if let nxt = nextLesson, Calendar.current.isDate(
          Date(timeIntervalSince1970: current.startMs / 1000.0),
          inSameDayAs: Date(timeIntervalSince1970: nxt.startMs / 1000.0)
        ) {
          let startStr = timeFmt.string(from: Date(timeIntervalSince1970: nxt.startMs / 1000.0))
          nextLabel = "\(nxt.subjectName) • \(startStr)"
        } else {
          nextLabel = "Utolsó óra ma"
        }

        let state = TintaLessonActivityAttributes.ContentState(
          phase: "ongoing",
          subjectName: current.subjectName,
          periodNumber: current.lessonNumber,
          roomName: current.roomName,
          teacherName: current.teacher,
          nextSubject: nextLabel,
          statusLabel: "Folyamatban",
          startTimestamp: current.startMs / 1000.0,
          endTimestamp: current.endMs / 1000.0,
          accentHex: accentArgb
        )
        startOrUpdateActivity(
          state: state,
          staleDate: Date(timeIntervalSince1970: (current.endMs / 1000.0) + 120)
        )
        return true
      }

      // 2. Break or upcoming lesson within 2 hours
      let twoHoursMs = 2.0 * 60.0 * 60.0 * 1000.0
      if let upcoming = activeLessons.first(where: { $0.startMs > nowMs && ($0.startMs - nowMs) <= twoHoursMs }) {
        let previous = activeLessons.last(where: { $0.endMs <= nowMs })
        let sameDayBreak = previous != nil && Calendar.current.isDate(
          Date(timeIntervalSince1970: previous!.endMs / 1000.0),
          inSameDayAs: Date(timeIntervalSince1970: upcoming.startMs / 1000.0)
        )
        let windowStartSec = sameDayBreak
          ? (previous!.endMs / 1000.0)
          : max((upcoming.startMs / 1000.0) - 3600.0, (nowMs / 1000.0) - 60.0)
        let windowEndSec = upcoming.startMs / 1000.0
        let state = TintaLessonActivityAttributes.ContentState(
          phase: sameDayBreak ? "break" : "upcoming",
          subjectName: upcoming.subjectName,
          periodNumber: upcoming.lessonNumber,
          roomName: upcoming.roomName,
          teacherName: upcoming.teacher,
          nextSubject: upcoming.roomName.isEmpty ? "Következő óra" : "Terem: \(upcoming.roomName)",
          statusLabel: sameDayBreak ? "Szünet" : "Következő óra",
          startTimestamp: windowStartSec,
          endTimestamp: windowEndSec,
          accentHex: accentArgb
        )
        startOrUpdateActivity(
          state: state,
          staleDate: Date(timeIntervalSince1970: windowEndSec + 120)
        )
        return true
      }

      endAllActivities()
      return false
    }
    #endif
    return false
  }

  #if canImport(ActivityKit)
  @available(iOS 16.1, *)
  private func startOrUpdateActivity(
    state: TintaLessonActivityAttributes.ContentState,
    staleDate: Date
  ) {
    let existing = Activity<TintaLessonActivityAttributes>.activities
    if let first = existing.first {
      Task {
        if #available(iOS 16.2, *) {
          await first.update(ActivityContent(state: state, staleDate: staleDate))
        } else {
          await first.update(using: state)
        }
        // Clean up any duplicate stray activities
        for extra in existing.dropFirst() {
          if #available(iOS 16.2, *) {
            await extra.end(nil, dismissalPolicy: .immediate)
          } else {
            await extra.end(dismissalPolicy: .immediate)
          }
        }
      }
      return
    }

    let attributes = TintaLessonActivityAttributes(activityId: "tinta_current_lesson")
    do {
      if #available(iOS 16.2, *) {
        let content = ActivityContent(state: state, staleDate: staleDate)
        _ = try Activity<TintaLessonActivityAttributes>.request(
          attributes: attributes,
          content: content,
          pushType: nil
        )
      } else {
        _ = try Activity<TintaLessonActivityAttributes>.request(
          attributes: attributes,
          contentState: state,
          pushType: nil
        )
      }
    } catch {
      NSLog("[TintaLiveActivity] Failed to request ActivityKit session: \(error.localizedDescription)")
    }
  }
  #endif
}
