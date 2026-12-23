import Foundation

typealias TurnClockDisplay = PilotClock.TurnClockDisplay

enum PilotClock {
  struct TurnClockDisplay: Equatable, Hashable {
    var seconds: Int
    var text: String
    var progress: Double
  }

  // Use the server's remaining duration rather than assuming a synchronized
  // wall clock. Recalculate from a deadline so hidden tabs never accumulate drift.
  static func deadlineFor(_ status: PilotStatus?, _ now: Double) -> Double? {
    guard let status = status,
      status.paused.isEmpty,
      !status.planning,
      let nextAt = status.nextAt,
      nextAt.isFinite
    else {
      return nil
    }
    let serverNow = status.serverNow.isFinite ? status.serverNow : now
    return now + max(0, nextAt - serverNow)
  }

  static func turnClock(
    _ deadline: Double?,
    _ now: Double,
    _ duration: Double
  ) -> TurnClockDisplay? {
    guard let deadline = deadline, deadline.isFinite, now.isFinite else { return nil }
    let remaining = deadline - now
    let seconds = max(0, Int(ceil(remaining / 1000.0)))
    let mins = seconds / 60
    let secs = seconds % 60
    let digits = secs < 10 ? "\(mins):0\(secs)" : "\(mins):\(secs)"
    let progress = min(1.0, max(0.0, 1.0 - remaining / max(1.0, duration)))
    return TurnClockDisplay(
      seconds: seconds,
      text: seconds != 0 ? digits : "Starting…",
      progress: progress
    )
  }

  static func pauseLabel(_ reason: String) -> String {
    if reason.hasPrefix("Server restarted") { return "Server restarted" }
    let lower = reason.lowercased()
    if lower.contains("limit") { return "Limit reached" }
    if lower.contains("treasury") { return "Budget at risk" }
    if lower.contains("storage") || lower.contains("save your") { return "Save failed" }
    if lower.contains("gemini") { return "Gemini error" }
    return "Planning stopped"
  }
}
