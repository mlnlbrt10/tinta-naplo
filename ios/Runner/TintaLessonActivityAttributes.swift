import Foundation
#if canImport(ActivityKit)
import ActivityKit

@available(iOS 16.1, *)
public struct TintaLessonActivityAttributes: ActivityAttributes {
  public struct ContentState: Codable, Hashable {
    public var phase: String
    public var subjectName: String
    public var periodNumber: Int
    public var roomName: String
    public var teacherName: String
    public var nextSubject: String
    public var statusLabel: String
    public var startTimestamp: Double
    public var endTimestamp: Double
    public var accentHex: Int

    public init(
      phase: String,
      subjectName: String,
      periodNumber: Int,
      roomName: String,
      teacherName: String,
      nextSubject: String,
      statusLabel: String,
      startTimestamp: Double,
      endTimestamp: Double,
      accentHex: Int
    ) {
      self.phase = phase
      self.subjectName = subjectName
      self.periodNumber = periodNumber
      self.roomName = roomName
      self.teacherName = teacherName
      self.nextSubject = nextSubject
      self.statusLabel = statusLabel
      self.startTimestamp = startTimestamp
      self.endTimestamp = endTimestamp
      self.accentHex = accentHex
    }
  }

  public var activityId: String

  public init(activityId: String) {
    self.activityId = activityId
  }
}
#endif
