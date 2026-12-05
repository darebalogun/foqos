import BackgroundTasks
import Foundation
import OSLog

/// Background safety net for the iPad. CloudKit rate-limits visible pushes (about five per burst,
/// then roughly 13–19 minutes of nothing), so a lock or unlock can be missed. A periodic app refresh
/// re-runs the sync so a missed push is corrected without the user opening Foqos. iOS decides when
/// it actually runs; 15 minutes is only the earliest.
enum IPadSyncRefresh {
  static let identifier = "com.darebalogun.foqos.ipadSyncRefresh"
  static let interval: TimeInterval = 15 * 60

  private static let log = Logger(subsystem: "com.darebalogun.foqos", category: "IPadSync")

  static func makeRequest(now: Date = Date()) -> BGAppRefreshTaskRequest {
    let request = BGAppRefreshTaskRequest(identifier: identifier)
    request.earliestBeginDate = now.addingTimeInterval(interval)
    return request
  }

  static func succeeded(_ result: IPadSyncEngine.Result) -> Bool {
    result != .fetchFailed
  }

  /// Call before the app finishes launching, on iPad only.
  static func register() {
    BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: nil) { task in
      guard let task = task as? BGAppRefreshTask else {
        task.setTaskCompleted(success: false)
        return
      }
      handle(task)
    }
  }

  /// Replaces any pending request, so calling it repeatedly is safe.
  static func schedule() {
    do {
      try BGTaskScheduler.shared.submit(makeRequest())
    } catch {
      log.error("iPad sync refresh not scheduled: \(String(describing: error), privacy: .public)")
    }
  }

  private static func handle(_ task: BGAppRefreshTask) {
    schedule()
    let work = Task { @MainActor in
      let result = await IPadSyncController.shared.sync(.backgroundRefresh)
      task.setTaskCompleted(success: succeeded(result))
    }
    task.expirationHandler = {
      work.cancel()
      task.setTaskCompleted(success: false)
    }
  }
}
